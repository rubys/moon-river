// One Durable Object for each event, holding its database. A prototype: no sign-in, files or WebSockets yet.
import { handle } from './object.js';
import head from './head.html';
const tables = `SELECT name, sql FROM sqlite_master WHERE type = 'table' AND sql IS NOT NULL AND name NOT LIKE 'sqlite%' AND name NOT LIKE '\\_cf%' ESCAPE '\\' ORDER BY rowid`;
class Undo { constructor(answer) { this.answer = answer; } }
export class Event {
  constructor(ctx, env) {
    this.ctx = ctx; this.env = env; this.sql = ctx.storage.sql; this.started = String(Date.now());
    if (env.IN_ORDER) globalThis.dealInOrder = true;
    this.run = (sql, args) => {
      if (sql.startsWith('BEGIN')) return [];
      if (sql === 'COMMIT') { this.saved = true; return []; }
      if (sql === 'ROLLBACK') { if (this.saved) console.log('undoing more than asked'); this.undo = true; return []; }
      try { const c = this.sql.exec(sql, ...args), out = c.raw().toArray(); this.read += c.rowsRead; this.wrote += c.rowsWritten; return out; } catch (e) { console.log(`SQL: ${e.message} | ${args.length} values | ${sql.slice(0, 200)}`); throw e; }
    };
  }
  async fetch(request) {
    const url = new URL(request.url);
    if (this.env.IN_ORDER && url.pathname === '/__load') return this.load(await request.json());
    if (this.env.IN_ORDER && url.pathname === '/__dump') return Response.json(this.sql.exec(tables).raw().toArray().map(([t]) => [t, this.sql.exec(`SELECT * FROM "${t}"`).raw().toArray()]));
    const body = new Uint8Array(await request.arrayBuffer());
    const headers = JSON.stringify(Object.fromEntries(request.headers));
    let answer;
    this.saved = this.undo = false; this.read = this.wrote = 0;
    try {
      this.ctx.storage.transactionSync(() => {
        answer = JSON.parse(handle(this, this.env.NAME ?? 'event', this.env.LOCALE ?? 'en_US', this.env.HEAD ?? head, this.started, request.method, url.pathname + url.search, headers, body));
        if (this.undo) throw new Undo();
      });
    } catch (e) { if (!(e instanceof Undo)) throw e; }
    if (answer.file) return new Response('Not found', { status: 404 });
    if (this.env.UPDATES && answer.updates.length) this.ctx.waitUntil((async () => {
      for (const u of answer.updates) await fetch(this.env.UPDATES, { method: 'POST', body: JSON.stringify(u), headers: { 'Content-Type': 'application/json' } });
    })());
    return new Response([204, 304].includes(answer.status) ? null : answer.body, { status: answer.status, headers: this.env.IN_ORDER ? [...answer.headers, ['X-Rows', `${this.read} read ${this.wrote} written`]] : answer.headers });
  }
  load({ schema, rows }) {
    this.ctx.storage.transactionSync(() => {
      this.sql.exec('PRAGMA defer_foreign_keys = ON');
      for (const s of schema.filter(s => /^CREATE TABLE/i.test(s))) this.sql.exec(s);
      for (const [t, list] of rows) { if (t === 'sqlite_sequence') this.sql.exec('DELETE FROM sqlite_sequence'); for (const r of list) this.sql.exec(`INSERT INTO "${t}" VALUES (${r.map(() => '?').join()})`, ...r); }
      for (const s of schema.filter(s => !/^CREATE TABLE/i.test(s))) this.sql.exec(s);
    });
    return new Response('ok');
  }
}
export default {
  fetch(request, env) {
    return env.EVENT.get(env.EVENT.idFromName(env.NAME ?? 'event')).fetch(request);
  }
};
