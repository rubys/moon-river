// Sending an event home from its object. What's sent, when, and what's refused are as in server/home.mbt, which says why.
// An alarm does it, so that it's done even if the object sleeps, or Cloudflare moves it, in between.
import { Database } from './sqlite.mjs';
import { address, after, inventory } from './object.js';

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
  /** `object`: the event's. What has to be known is kept with the event, and goes with it. */
  constructor(object, ctx, env) {
    Object.assign(this, { object, ctx, env });
    this.all = sql => object.sql.exec(sql).raw().toArray();
    this.soon = +(env.SEND_AFTER ?? 60_000); this.quiet = +(env.TELL_AFTER ?? 900_000); this.retry = +(env.RETRY_AFTER ?? 10_000);
  }

  get note() { return this.ctx.storage.kv.get('home') ?? null; }

  set(changes) { const note = { ...this.note, ...changes }; this.ctx.storage.kv.put('home', note); return note; }

  /** The event changed, in the transaction that this is in: what's kept of that is saved with it, or not at all. */
  changed() {
    const { note } = this, now = Date.now();
    if (!note) return;
    this.set({ count: note.count + 1, last: now, changed: note.changed || now });
  }

  /** When there's next something to do, or null. */
  at({ changed, rest, last, next }) {
    if (!changed && !rest) return null;
    return Math.max(changed ? changed + this.soon : rest === 2 ? 0 : last + this.quiet, next);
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

  async alarm() {
    const { note } = this;
    this.planned = undefined;
    if (!note || this.at(note) === null) return;
    // (One that was set for an earlier change may be early.)
    if (this.at(note) <= Date.now()) {
      try {
        if (note.changed) await this.send(); else if (note.rest === 2) await this.enter(); else await this.tell();
        if (this.note) this.set({ failures: 0, next: 0 });
      } catch (e) {
        const failures = (this.note?.failures ?? 0) + 1;
        console.error(`${note.name} isn't home yet, try ${failures}: ${e.message}`);
        if (this.note) this.set({ failures, next: Date.now() + Math.min(this.retry * 2 ** Math.min(failures - 1, 5), PATIENCE) });
      }
    }
    this.planned = undefined; this.plan();
  }

  async ask(method, key, { signed = {}, headers = {}, body } = {}) {
    const e = this.env, cloud = { endpoint: e.AWS_ENDPOINT_URL_S3 || 'https://fly.storage.tigris.dev', bucket: e.BUCKET_NAME, region: e.AWS_REGION || 'auto', id: e.AWS_ACCESS_KEY_ID, secret: e.AWS_SECRET_ACCESS_KEY };
    return fetch(address(JSON.stringify(cloud), method, key, Math.floor(Date.now() / 1000), JSON.stringify(signed)), { method, headers: { ...signed, ...headers }, body, signal: AbortSignal.timeout(60_000) });
  }

  /** The status of putting a file there: 412 if `whole` is false and it isn't the version this came from. */
  async put(key, body, changed, whole = false) {
    const { from, writer } = this.note;
    const r = await this.ask('PUT', key, { signed: { [CHANGED]: changed, [WRITER]: writer }, headers: whole ? {} : { 'If-Match': from }, body });
    await r.body?.cancel();
    if (r.status === 200 && !whole) { if (!r.headers.get('etag')) throw new Error("the cloud doesn't say which version it now has"); this.set({ from: r.headers.get('etag') }); }
    return r.status;
  }

  /** Whether what's in the cloud was sent from here, by a try whose answer never came. This is then what comes after it. */
  async own(key) {
    const r = await this.ask('GET', key, { headers: { Range: 'bytes=0-0' } }); await r.body?.cancel();
    if (!r.ok || r.headers.get(WRITER) !== this.note.writer || !r.headers.get('etag')) return false;
    this.set({ from: r.headers.get('etag'), stamp: r.headers.get(CHANGED) ?? '' });
    return true;
  }

  async send() {
    // Nothing waits between these, so the copy is of one moment.
    const { name, count, apart } = this.note, data = this.object.dump(), date = this.object.date();
    if (date === null) throw new Error("there's no event in it");
    const body = file(data, this.all), key = `db/${name}.sqlite3`, now = Math.floor(Date.now() / 1000);
    let stamp = after(now, this.note.stamp), status = apart ? 412 : await this.put(key, body, stamp);
    if (status === 412 && !apart && await this.own(key)) { stamp = after(now, this.note.stamp); status = await this.put(key, body, stamp); }
    // Only now is it known to be stored. What's changed meanwhile isn't.
    const sent = () => this.note.count === count ? 0 : Date.now();
    if (status === 412) {
      this.set({ apart: true });
      const aside = `apart/${name}.${this.note.writer}.sqlite3`; status = await this.put(aside, body, stamp, true);
      if (status !== 200) throw new Error(`the cloud answered ${status}`);
      console.error(`${name} was changed by someone else since it came here. What's here is kept apart, as ${aside}, and hasn't replaced theirs`);
      return this.set({ changed: sent() });
    }
    if (status !== 200) throw new Error(`the cloud answered ${status}`);
    this.set({ stamp, rest: 2, changed: sent() });
    console.log(`sent ${name}: ${body.length} bytes`);
    await this.enter();
  }

  async enter() {
    const { name, from, stamp } = this.note, [key, entry] = JSON.parse(inventory(name, from, this.object.date() ?? '', stamp));
    const r = await this.ask('PUT', key, { headers: { 'Content-Type': 'application/json' }, body: entry }); await r.body?.cancel();
    if (r.status !== 200) throw new Error(`the cloud answered ${r.status} for ${key}`);
    this.set({ rest: this.env.WEBHOOK ? 1 : 0 });
  }

  async tell() {
    const { stamp, name } = this.note, r = await fetch(this.env.WEBHOOK, { signal: AbortSignal.timeout(120_000) }); await r.body?.cancel();
    if (r.status !== 200) throw new Error(`the webhook answered ${r.status}`);
    if (this.note?.stamp === stamp && this.note.rest === 1) this.set({ rest: 0 });
    console.log(`told of ${name}`);
  }

  /** From now on it's sent home: if what's here is what's in the cloud, value for value, and so comes from that version. */
  async begin(name) {
    if (this.note) return { error: 'it is sent home already' };
    if (!this.env.AWS_ACCESS_KEY_ID || !this.env.AWS_SECRET_ACCESS_KEY || !this.env.BUCKET_NAME) return { error: 'the Worker has no key to the cloud' };
    const r = await this.ask('GET', `db/${name}.sqlite3`);
    if (!r.ok) { await r.body?.cancel(); return { error: `the cloud answered ${r.status} for it` }; }
    const from = r.headers.get('etag'), stamp = r.headers.get(CHANGED) ?? '', bytes = new Uint8Array(await r.arrayBuffer()); let theirs;
    try { const db = new Database(bytes); try { theirs = values(sql => db.run(sql)); } finally { db.close(); } } catch (e) { return { error: `what's in the cloud can't be read: ${e.message}` }; }
    if (values(this.all) !== theirs) return { error: "what's here isn't what's in the cloud: load it again" };
    if (!from) return { error: "the cloud doesn't say which version it has" };
    this.set({ name, from, stamp, writer: `cloudflare-${crypto.randomUUID()}`, count: 0, changed: 0, last: 0, rest: 0, apart: false, failures: 0, next: 0 });
    return { home: true };
  }

  /** For whoever looks after it. */
  state() {
    const { note } = this;
    return !note ? 'never sent home' : note.apart ? "kept apart: someone else changed it" : note.changed ? `not sent yet${note.failures ? `, after ${note.failures} tries` : ''}` : note.rest ? 'sent, and not copied on yet' : 'home';
  }
}
