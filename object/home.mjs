// Copies of an event in the cloud, from its object. What's sent, when, and under what name are as in server/home.mbt, which says why.
// An alarm does it, so that it's done even if the object sleeps, or Cloudflare moves it, in between.
import { Database } from './sqlite.mjs';
import { address, after, copy, listing, newest } from './object.js';

const CHANGED = 'x-amz-meta-last-modified', WRITER = 'x-amz-meta-writer', PATIENCE = 300_000;
const q = s => '"' + s.replaceAll('"', '""') + '"';

/** Every value in a database, as SQLite writes it, to see whether two are the same: 1 isn't 1.0. */
function values(all) {
  const names = all("SELECT name FROM sqlite_master WHERE type = 'table' AND sql IS NOT NULL AND name NOT LIKE 'sqlite%' AND name NOT LIKE '\\_cf%' ESCAPE '\\' ORDER BY name");
  return JSON.stringify(names.map(([name]) => {
    const columns = all(`SELECT name FROM pragma_table_info('${name.replaceAll("'", "''")}')`).map(([c]) => `quote(${q(c)})`);
    // (A row at a time as text, but for a table that's wider than one expression may be deep.)
    const parts = []; while (columns.length) parts.push(columns.splice(0, 50).join(" || char(9) || "));
    return [name, all(`SELECT ${parts.join()} FROM ${q(name)}`).map(r => r.join('\t')).sort()];
  }));
}

/** A database file of what an event's object has, once it's known to have the same in it. */
export function file({ schema, rows }, all) {
  const db = new Database();
  try {
    db.run('PRAGMA foreign_keys = OFF'); db.run('BEGIN');
    const tables = schema.filter(s => /^CREATE TABLE/i.test(s));
    for (const s of tables) db.run(s);
    for (const [name, list] of rows) {
      db.run(`DELETE FROM ${q(name)}`);
      if (list.length) db.run(name === 'sqlite_sequence' ? 'INSERT INTO sqlite_sequence VALUES (?, CAST(? AS INTEGER))' : `INSERT INTO ${q(name)} VALUES (${list[0].map(() => '?').join()})`, list);
    }
    for (const s of schema.filter(s => !tables.includes(s))) db.run(s);
    db.run('COMMIT');
    if (db.run('PRAGMA integrity_check')[0][0] !== 'ok') throw new Error("the copy isn't sound");
    if (values(sql => db.run(sql)) !== values(all)) throw new Error("the copy isn't the same as what's here");
    return db.file();
  } finally { db.close(); }
}

export class Home {
  /** `object`: the event's. What has to be known is kept with the event, and goes with it:
   *  n        the last copy of this turn that's known to be in the cloud, or 0
   *  stamp    when that says the event was changed
   *  writer   what's signed with, to know its own if the answer to a sending is lost
   *  count    how many changes there have been
   *  changed  when the first was that isn't in the cloud, or 0; and since, the same, for the list
   *  doubt    there was a copy that this didn't know of and didn't send
   *  logged   when the first line of its log was written that isn't in the cloud, or 0
   *  seq      goes up when what the list should say does; told is what it's known to say */
  constructor(object, ctx, env) {
    Object.assign(this, { object, ctx, env });
    this.all = sql => object.sql.exec(sql).raw().toArray();
    this.soon = +(env.SEND_AFTER ?? 300_000); this.log_soon = +(env.LOG_AFTER ?? 300_000); this.order = 0; this.retry = +(env.RETRY_AFTER ?? 10_000);
    // Until events can be moved, it's everyone's first turn.
    this.host = env.HOST ?? 'cloudflare'; this.turn = `1-${this.host}`;
  }

  get note() { return this.ctx.storage.kv.get('home') ?? null; }

  set(changes) { const note = { ...this.note, ...changes }; this.ctx.storage.kv.put('home', note); return note; }

  /** The event changed, in the transaction that this is in: what's kept of that is saved with it, or not at all. */
  changed() {
    const { note } = this, now = Date.now();
    if (!note) return;
    this.set({ count: note.count + 1, ...(note.changed ? {} : { changed: now, since: now, seq: note.seq + 1 }) });
  }

  /** When there's next something to do, or null. */
  at({ changed, next, seq, told, logged }) {
    const all = [changed && changed + this.soon, seq > told && 1, logged && logged + this.log_soon].filter(Boolean);
    return all.length ? Math.max(Math.min(...all), next) : null;
  }

  /** The next number for something that's done to the event: server/log.mbt says what they're for. */
  after() { this.order = Math.max(this.order + 1, Date.now() * 1000); return String(this.order).padStart(16, '0'); }

  /** Keeps a line of the log with the event, until it's in the cloud. As on a server (server/logs.mbt), but only for what may have
   * changed something: each is a row written. What's only looked at is in Cloudflare's own logs. It isn't in the event's tables, so no copy has it. */
  log(line, order = this.after()) {
    const { note } = this;
    if (!note) return;
    const whole = { '@timestamp': new Date().toISOString(), ...line, tenant: note.name, order };
    this.ctx.storage.kv.put(`log ${order}`, JSON.stringify(Object.fromEntries(Object.entries(whole).filter(([, v]) => v !== ''))));
    if (!note.logged) this.set({ logged: Date.now() });
    this.plan();
  }

  /** Puts what there is of the log in the cloud, as a new file. */
  async send_log() {
    const kv = this.ctx.storage.kv;
    // It has the same name if it's tried again, and the same lines.
    const { file, last } = this.note.log ?? (() => {
      const at = new Date().toISOString(), log = { file: `logs/${this.host}/${at.slice(0, 10)}/${at.slice(11, 23).replace(/[:.]/g, '')}-${crypto.randomUUID().replaceAll('-', '')}.jsonl.gz`, last: [...kv.list({ prefix: 'log ' })].at(-1)[0] };
      this.set({ log }); return log;
    })();
    const lines = [...kv.list({ prefix: 'log ', end: `${last}~` })];
    const body = await new Response(new Blob([lines.map(([, line]) => line + '\n').join('')]).stream().pipeThrough(new CompressionStream('gzip'))).arrayBuffer();
    const r = await this.ask('PUT', file, { headers: { 'If-None-Match': '*' }, body }); await r.body?.cancel();
    if (![200, 412].includes(r.status)) throw new Error(`the cloud answered ${r.status} for the log`);
    if (!this.note) return;
    for (const [key] of lines) kv.delete(key);
    const more = [...kv.list({ prefix: 'log ', limit: 1 })].length;
    this.set({ log: null, logged: more ? Date.now() : 0 });
  }

  /** Has the alarm go off when it should. Without a pause after what it's for, the two are saved together. */
  plan() {
    const { note } = this, at = note && this.at(note);
    if (at === null || at === this.planned) return;
    this.planned = at; this.ctx.storage.setAlarm(at);
  }

  /** The alarm should be set still. But it's given up on if it fails too often in ways that can't be caught here, so it's
   * set again, for now: it finds out itself when there's something to do. (The same time again wouldn't count as a change.) */
  woken() { if (this.note && this.at(this.note) !== null) this.ctx.storage.setAlarm(Date.now() + 1); }

  /** Has the list of what isn't in the cloud yet say how it is here. The list is one for all events, so that how
   * they are can be asked without waking any. */
  async tell() {
    const { note } = this;
    if (!note || note.told >= note.seq) return;
    const { name, since, doubt, seq } = note;
    await this.env.INDEX.get(this.env.INDEX.idFromName('index')).hear(name, since, doubt, seq);
    if (this.note && this.note.told < seq) this.set({ told: seq });
  }

  /** The same, right after a change, when nothing waits for it: if it fails, the alarm does it. */
  async try_to_tell() { try { await this.tell(); } catch (e) { console.error(`${this.note?.name} couldn't be listed: ${e.message}`); } }

  async alarm() {
    const { note } = this;
    this.planned = undefined;
    if (!note || this.at(note) === null) return;
    // (One that was set for an earlier change may be early.)
    if (this.at(note) <= Date.now()) {
      try {
        // First, as sending may fail.
        await this.try_to_tell();
        if (note.changed && note.changed + this.soon <= Date.now()) await this.send();
        await this.tell();
        // (After the copy, so that it says which that has.)
        if (this.note?.logged && this.note.logged + this.log_soon <= Date.now()) await this.send_log();
        if (this.note) this.set({ failures: 0, next: 0 });
      } catch (e) {
        const failures = (this.note?.failures ?? 0) + 1;
        console.error(`${note.name} isn't in the cloud yet, try ${failures}: ${e.message}`);
        if (this.note) this.set({ failures, next: Date.now() + Math.min(this.retry * 2 ** Math.min(failures - 1, 5), PATIENCE) });
      }
    }
    this.planned = undefined; this.plan();
  }

  async ask(method, key, { signed = {}, headers = {}, query = '[]', body } = {}) {
    const e = this.env, cloud = { endpoint: e.AWS_ENDPOINT_URL_S3 || 'https://fly.storage.tigris.dev', bucket: e.BUCKET_NAME, region: e.AWS_REGION || 'auto', id: e.AWS_ACCESS_KEY_ID, secret: e.AWS_SECRET_ACCESS_KEY };
    return fetch(address(JSON.stringify(cloud), method, key, Math.floor(Date.now() / 1000), JSON.stringify(signed), query), { method, headers: { ...signed, ...headers }, body, signal: AbortSignal.timeout(60_000) });
  }

  /** The number of the last copy after the `n`th that this turn has in the cloud, or `n` if there's none. */
  async newest(name, n) {
    for (;;) {
      const r = await this.ask('GET', '', { query: listing(name, this.turn, n) }), said = await r.text();
      if (!r.ok) throw new Error(`the cloud answered ${r.status} for what it has of ${name}`);
      const [last, more] = JSON.parse(newest(said, name, this.turn));
      if (!more) return Math.max(n, last);
      if (last <= n) throw new Error(`the cloud has more of ${name}, and doesn't say what`);
      n = last;
    }
  }

  /** Whether a copy that's there was sent from here, by a try whose answer never came. */
  async own(key) {
    const r = await this.ask('GET', key, { headers: { Range: 'bytes=0-0' } }); await r.body?.cancel();
    if (!r.ok) throw new Error(`the cloud answered ${r.status} for ${key}`);
    return r.headers.get(WRITER) === this.note.writer;
  }

  async send() {
    // Nothing waits between these, so the copy is of one moment.
    const { name, count, writer, n: before, stamp: last } = this.note, data = this.object.dump(), order = this.after();
    if (this.object.date() === null) throw new Error("there's no event in it");
    const body = file(data, this.all), stamp = after(Math.floor(Date.now() / 1000), last); let n = before + 1, key;
    for (let tries = 1; ; tries++) {
      key = copy(name, this.turn, n);
      const r = await this.ask('PUT', key, { signed: { [CHANGED]: stamp, [WRITER]: writer }, headers: { 'If-None-Match': '*' }, body }); await r.body?.cancel();
      if (r.status === 200) break;
      if (r.status !== 412 || tries === 5) throw new Error(`the cloud answered ${r.status}`);
      // There's one by that name. If it's this one's own, one more does no harm.
      if (!await this.own(key) && !this.note.doubt) {
        this.set({ doubt: true, seq: this.note.seq + 1 });
        console.error(`${key} was there already, and this didn't send it. Something else has the event too, or what's here began from an older copy. Both are kept`);
      }
      n = await this.newest(name, n) + 1;
    }
    // Only now is it known to be stored. What's changed meanwhile isn't.
    if (!this.note) return;
    const since = this.note.count === count ? 0 : Date.now();
    this.set({ n, stamp, changed: since, since, seq: this.note.seq + 1 });
    console.log(`sent ${key}: ${body.length} bytes`);
    this.log({ severity: 'INFO', message: `sent ${key}: ${body.length} bytes`, copy: key }, order);
  }

  /** From now on it's copied to the cloud when it changes: if what's here is what's there, value for value, so that nothing's lost by going on from it. */
  async begin(name) {
    if (this.note) return { error: 'it is sent already' };
    if (!this.env.AWS_ACCESS_KEY_ID || !this.env.AWS_SECRET_ACCESS_KEY || !this.env.BUCKET_NAME) return { error: 'the Worker has no key to the cloud' };
    let n; try { n = await this.newest(name, 0); } catch (e) { return { error: e.message }; }
    const r = await this.ask('GET', n ? copy(name, this.turn, n) : `db/${name}.sqlite3`);
    if (!r.ok) { await r.body?.cancel(); return { error: `the cloud answered ${r.status} for it` }; }
    const stamp = r.headers.get(CHANGED) ?? '', bytes = new Uint8Array(await r.arrayBuffer()); let theirs;
    try { const db = new Database(bytes); try { theirs = values(sql => db.run(sql)); } finally { db.close(); } } catch (e) { return { error: `what's in the cloud can't be read: ${e.message}` }; }
    if (values(this.all) !== theirs) return { error: "what's here isn't what's in the cloud: load it again" };
    this.set({ name, n, stamp, writer: `cloudflare-${crypto.randomUUID()}`, count: 0, changed: 0, since: 0, doubt: false, seq: 1, told: 0, failures: 0, next: 0 });
    this.plan(); await this.try_to_tell();
    return { home: true };
  }

  /** For whoever looks after it. */
  state() {
    const { note } = this;
    return !note ? 'never sent' : `${note.changed ? `not sent yet${note.failures ? `, after ${note.failures} tries` : ''}` : note.n ? `sent, ${note.n} so far` : 'as it was in the cloud'}${note.doubt ? ', and there was a copy that something else sent' : ''}`;
  }
}
