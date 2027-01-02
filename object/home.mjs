// Copies of an event in the cloud, from its object. What's sent, when, and under what name are as in server/home.mbt, which says why.
// An alarm does it, so that it's done even if the object sleeps, or Cloudflare moves it, in between.
import { Database } from './sqlite.mjs';
import { act, address, after, copy, listing, newest } from './object.js';
import { known } from './people.mjs';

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

/** What's in a database file, as the event's object is given it. */
function contents(db) {
  const things = db.run("SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite%' ORDER BY type = 'table' DESC, rowid"), names = things.filter(([type]) => type === 'table').map(([, name]) => name);
  if (things.some(([, , sql]) => /AUTOINCREMENT/i.test(sql))) names.push('sqlite_sequence');
  return { schema: things.map(([, , sql]) => sql), rows: names.map(name => [name, db.run(`SELECT * FROM ${q(name)}`)]) };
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
   *  turn     whose turn's it is: 57-cloudflare. And from, the copy that it began from
   *  said     what the admin's machine last said of it (moving/), if it's moved by that
   *  seq      goes up when what the list should say does; told is what it's known to say */
  constructor(object, ctx, env) {
    Object.assign(this, { object, ctx, env });
    this.all = sql => object.sql.exec(sql).raw().toArray();
    this.soon = +(env.SEND_AFTER ?? 300_000); this.log_soon = +(env.LOG_AFTER ?? 60_000); this.order = 0; this.retry = +(env.RETRY_AFTER ?? 10_000);
    this.host = env.HOST ?? 'cloudflare';
  }

  // One that was put here by hand is in its first turn.
  get turn() { return this.note?.turn ?? `1-${this.host}`; }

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

  /** Asks the cloud. (The last header is as in `strictly`, server/cloud.mbt.) */
  async ask(method, key, { signed = {}, headers = {}, query = '[]', body } = {}) {
    const e = this.env, cloud = { endpoint: e.AWS_ENDPOINT_URL_S3 || 'https://fly.storage.tigris.dev', bucket: e.BUCKET_NAME, region: e.AWS_REGION || 'auto', id: e.AWS_ACCESS_KEY_ID, secret: e.AWS_SECRET_ACCESS_KEY };
    return fetch(address(JSON.stringify(cloud), method, key, Math.floor(Date.now() / 1000), JSON.stringify(signed), query), { method, headers: { ...signed, ...headers, 'X-Tigris-Consistent': 'true' }, body, signal: AbortSignal.timeout(60_000) });
  }

  /** The number of the last copy after the `n`th that this turn has in the cloud, or `n` if there's none. */
  async newest(name, n, turn = this.turn) {
    for (;;) {
      const r = await this.ask('GET', '', { query: listing(name, turn, n) }), said = await r.text();
      if (!r.ok) throw new Error(`the cloud answered ${r.status} for what it has of ${name}`);
      const [last, more] = JSON.parse(newest(said, name, turn));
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

  /** One at a time, as the alarm and a move may both want to. */
  async send() {
    while (this.sending) await this.sending;
    if (!this.note?.changed) return;
    const sending = this.send_now(); this.sending = sending.catch(() => { }).finally(() => { this.sending = null; });
    await sending;
  }

  async send_now() {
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
    if (this.env.ADMIN_URL) return { error: "the admin's machine says which events are here: have it moved here (bin/move)" };
    if (this.note) return { error: 'it is sent already' };
    if (!this.env.AWS_ACCESS_KEY_ID || !this.env.AWS_SECRET_ACCESS_KEY || !this.env.BUCKET_NAME) return { error: 'the Worker has no key to the cloud' };
    let n; try { n = await this.newest(name, 0); } catch (e) { return { error: e.message }; }
    const r = await this.ask('GET', n ? copy(name, this.turn, n) : `db/${name}.sqlite3`);
    if (!r.ok) { await r.body?.cancel(); return { error: `the cloud answered ${r.status} for it` }; }
    const stamp = r.headers.get(CHANGED) ?? '', bytes = new Uint8Array(await r.arrayBuffer()); let theirs;
    try { const db = new Database(bytes); try { theirs = values(sql => db.run(sql)); } finally { db.close(); } } catch (e) { return { error: `what's in the cloud can't be read: ${e.message}` }; }
    if (values(this.all) !== theirs) return { error: "what's here isn't what's in the cloud: load it again" };
    this.set({ name, turn: this.turn, from: `db/${name}.sqlite3`, n, stamp, writer: `cloudflare-${crypto.randomUUID()}`, count: 0, changed: 0, since: 0, doubt: false, seq: 1, told: 0, failures: 0, next: 0 });
    this.plan(); await this.try_to_tell();
    return { home: true };
  }

  // Moving, as server/moves.mbt does it. The index (shell.mjs) hears what's decided, and has each event do its part.

  /** What there is to do, given what was last said. */
  next(said = this.note?.said) {
    const { note } = this, what = JSON.parse(act(JSON.stringify(said), this.host, note?.turn ?? '', note?.from ?? '') || 'null');
    if (!what) throw new Error("what's said of it can't be read");
    return what;
  }

  /** Whether it can be used here now: 'change', 'look' or null. */
  open() {
    const { note } = this;
    if (!note) return this.object.date() === null ? null : 'change';
    if (!note.said) return 'change';
    const { act } = this.next();
    return act === 'Open' ? 'change' : act === 'Close' || act === 'Wait' ? 'look' : null;
  }

  /** Does what's next for it. `listed`: whether the index has it, and who may sign in. What it answers is for the index:
   *  done     there's nothing more until there's news
   *  list     what the index has to know before it's said to be ready
   *  told     what the admin's machine answered
   *  left     it's another host's, and what was here can go */
  async settle(said, listed) {
    // From here on it takes no change that it shouldn't.
    if (this.note && !(this.note.said?.version > said.version)) this.set({ said });
    const what = this.next(said);
    switch (what.act) {
      case 'Close':
        while (this.note.changed) await this.send();
        return { told: await this.report(false) };
      case 'Again': case 'Load': case 'Newest':
        await this.fetch(said, what);
        return { list: this.ctx.storage.kv.get('about') };
      case 'Ready': return listed ? { told: await this.report(true) } : { list: this.ctx.storage.kv.get('about') };
      case 'Open': return listed ? { done: true } : { list: this.ctx.storage.kv.get('about') };
      case 'Away':
        // (Without a note it was put here by hand, and isn't the event.)
        if (!this.note) return { done: true, forget: true };
        // It may have been taken by force, with changes here that nobody has. They're sent, for the admin's machine to tell of.
        while (this.note.changed) await this.send();
        if (this.note.logged) await this.send_log();
        return { left: true };
    }
    return { done: true };
  }

  /** Who may sign in to it, as the index has it now. */
  async people() {
    const { event: { name } } = this.ctx.storage.kv.get('about'), r = await this.ask('GET', 'db/index.sqlite3'), body = new Uint8Array(await r.arrayBuffer()); if (!r.ok) throw new Error(`the cloud answered ${r.status} for the index`);
    const who = new Database(body); let about; try { about = known(sql => who.run(sql), this.all, path => path.replaceAll('/', '-') === name, name); } finally { who.close(); }
    this.ctx.storage.kv.put('about', about);
    return about.people;
  }

  /** Puts the copy here that it's to go on from. */
  async fetch(said, { act, copy: key, folder, next }) {
    const { name } = said;
    if (!this.note && this.object.tables().length) throw new Error('it was put here by hand: erase that first (bin/cloudflare)');
    if (this.note) { while (this.note.changed) await this.send(); if (this.note.logged) await this.send_log(); }
    let n = 0;
    if (act !== 'Load') { const last = await this.newest(name, 0, folder); key = last ? copy(name, folder, last) : said.from; if (act === 'Again') n = last; }
    const get = async key => { const r = await this.ask('GET', key), body = new Uint8Array(await r.arrayBuffer()); if (!r.ok) throw new Error(`the cloud answered ${r.status} for ${key}`); return { body, stamp: r.headers.get(CHANGED) ?? '' }; };
    const [{ body, stamp }, index] = await Promise.all([get(key), get('db/index.sqlite3')]);
    const db = new Database(body); let data, theirs, about;
    try {
      const all = sql => db.run(sql); data = contents(db); theirs = values(all);
      const who = new Database(index.body); try { about = known(sql => who.run(sql), all, path => path.replaceAll('/', '-') === name, name); } finally { who.close(); }
    } finally { db.close(); }
    await this.object.erase();
    // All of it, or nothing.
    this.ctx.storage.transactionSync(() => {
      this.object.fill(data);
      if (values(this.all) !== theirs) throw new Error("what's here isn't what's in the cloud");
      this.ctx.storage.kv.put('about', about);
      this.ctx.storage.kv.put('home', { name, turn: act === 'Again' ? folder : next, from: act === 'Again' ? said.from : key, said, n, stamp, writer: `cloudflare-${crypto.randomUUID()}`, count: 0, changed: 0, since: 0, doubt: false, seq: 1, told: 0, failures: 0, next: 0 });
    });
    this.log({ severity: 'INFO', message: `fetched ${key}: ${body.length} bytes` });
  }

  /** Tells the admin's machine how far this is, and gives what it says of the event now. */
  async report(ready) {
    const { name, said, turn, from, n } = this.note;
    const told = await tell_admin(this.env, '/reports', { host: this.host, name, version: said.version, turn, copy: ready || !n ? from : copy(name, turn, n), ready });
    return told.events[0];
  }

  /** For whoever looks after it. */
  state() {
    const { note } = this;
    return !note ? 'never sent' : `${note.changed ? `not sent yet${note.failures ? `, after ${note.failures} tries` : ''}` : note.n ? `sent, ${note.n} so far` : 'as it was in the cloud'}${note.doubt ? ', and there was a copy that something else sent' : ''}`;
  }
}

/** Asks the admin's machine something, or tells it. */
export async function tell_admin(env, path, body) {
  const r = await fetch(env.ADMIN_URL.replace(/\/$/, '') + path, { method: body ? 'POST' : 'GET', headers: { Authorization: `Bearer ${env.HOST_KEY}` }, body: body && JSON.stringify(body), signal: AbortSignal.timeout(15_000) }), said = await r.text();
  if (r.status !== 200) throw new Error(`the admin's machine answered ${r.status}: ${said.slice(0, 200)}`);
  return JSON.parse(said);
}
