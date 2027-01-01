// The app on Cloudflare: a Worker in front, an object that knows which events there are and who may sign in to them, and
// one object for each event, holding its database. docs/DEVELOPING.md, "On Cloudflare", says how it's used.
import { DurableObject } from 'cloudflare:workers';
import { handle, heat_now, is_public, sign_in } from './object.js';
import { Home, tell_admin } from './home.mjs';
import head from './head.html';

const TOLD = 'x-moon-event'; // What the Worker tells an event of a request. It's always the Worker's own.
const tables = `SELECT name, sql FROM sqlite_master WHERE type = 'table' AND sql IS NOT NULL AND name NOT LIKE 'sqlite%' AND name NOT LIKE '\\_cf%' ESCAPE '\\' ORDER BY rowid`;
const NOT_HERE = 'X-Event-Not-Here'; // As server/moves.mbt says it, and for the same: the front asks again elsewhere.
const plain = (status, text) => new Response(text, { status, headers: { 'Content-Type': 'text/plain; charset=utf-8' } });

/** What was sent wasn't done, as the event isn't here now. */
const not_here = look => new Response(look ? '<!DOCTYPE html><meta http-equiv="refresh" content="2"><title>Just a moment</title><p>This event is being moved to another machine. This page comes back by itself in a few seconds.'
  : "<!DOCTYPE html><title>Not saved</title><p>This event is being moved to another machine, so what you sent was <b>not saved</b>. Go back in a few seconds, and send it again.",
{ status: 503, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Retry-After': '2', [NOT_HERE]: '1' } });

/** An event: its database, and the pages that are open on it. */
export class Event extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql; this.started = Date.now(); this.streams = new Map();
    if (env.TESTING) globalThis.dealInOrder = true;
    this.home = new Home(this, ctx, env);
    this.home.woken();
    // Answered without waking this, so that a page can tell that it's still connected.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"type":"ping"}', '{"type":"pong"}'));
    this.run = (sql, args) => {
      if (sql.startsWith('BEGIN')) return [];
      if (sql === 'COMMIT') { this.saved = true; return []; }
      if (sql === 'ROLLBACK') { if (this.saved) console.log('undoing more than asked'); this.undo = true; return []; }
      try { const c = this.sql.exec(sql, ...args), out = c.raw().toArray(); this.read += c.rowsRead; this.wrote += c.rowsWritten; return out; } catch (e) { console.log(`SQL: ${e.message} | ${args.length} values | ${sql.slice(0, 200)}`); throw e; }
    };
  }

  async fetch(request) {
    const url = new URL(request.url), told = decodeURIComponent(request.headers.get(TOLD));
    const look = request.method === 'GET' || request.method === 'HEAD';
    if (request.headers.get('upgrade')?.toLowerCase() === 'websocket') return this.home.open() ? this.join(told) : not_here(true);
    const body = new Uint8Array(await request.arrayBuffer());
    // Asked now, as nothing waits between this and what's done.
    const open = this.home.open();
    if (!open || (open === 'look' && !look)) return not_here(look);
    const headers = JSON.stringify(Object.fromEntries([...request.headers].filter(([name]) => name !== TOLD)));
    // A PDF is made from what Typst needs for it, and a workbook from its rows: the app only has those.
    const target = (request.method === 'GET' ? url.pathname.replace(/\.pdf$/, '.typst').replace(/\.xlsx$/, '.json') : url.pathname) + url.search;
    let answer;
    this.saved = this.undo = this.shut = false; this.read = this.wrote = 0;
    // Nothing waits from here until the pages have been told, so what's saved first is told first.
    try {
      this.ctx.storage.transactionSync(() => {
        answer = JSON.parse(handle(this, told, this.env.HEAD ?? head, String(this.started), request.method, target, headers, body));
        if (this.wrote && open === 'look') this.undo = this.shut = true;
        if (this.undo) throw new Undo();
        if (this.wrote) this.home.changed();
      });
    } catch (e) { if (!(e instanceof Undo)) throw e; }
    if (this.shut) return not_here(look);
    for (const { stream, data } of answer.updates) this.tell(stream, data);
    if (answer.asked) this.home.log({ client_ip: request.headers.get('cf-connecting-ip') ?? '', method: request.method, status: answer.status, request_id: request.headers.get('cf-ray') ?? '', ...answer.asked });
    // (Before the answer, so that nobody's told that a change is saved that won't be sent.)
    if (this.wrote && !this.undo) { this.home.plan(); this.ctx.waitUntil(this.home.try_to_tell()); }
    if (this.env.UPDATES && answer.updates.length) this.ctx.waitUntil((async () => {
      for (const u of answer.updates) await fetch(this.env.UPDATES, { method: 'POST', body: JSON.stringify(u), headers: { 'Content-Type': 'application/json' } });
    })());
    // (SQLite has to write a copy to a file for that one. bin/cloudflare makes one from the rows.)
    if (answer.status === 500 && url.pathname.endsWith('/event.sqlite3')) return plain(501, "The database can't be downloaded from here yet.\n");
    if (answer.print || (answer.status === 200 && url.pathname.endsWith('.xlsx'))) return plain(501, "PDFs and workbooks can't be made here yet.\n");
    if (answer.file) {
      const file = answer.file.startsWith('public/') && this.env.ASSETS ? await this.env.ASSETS.fetch(new URL(answer.file.slice(6), url)) : null;
      return file?.ok ? new Response(file.body, { status: answer.status, headers: answer.headers }) : plain(404, 'Not found');
    }
    if (this.env.TESTING) answer.headers.push(['X-Rows', `${this.read} read ${this.wrote} written`]);
    return new Response([204, 304].includes(answer.status) ? null : answer.body, { status: answer.status, headers: answer.headers });
  }

  // Live updates: what server/live.mbt says, to the same script. This may sleep while pages are open, so what it knows
  // of each is kept with its connection.

  join(told) {
    const { name, root, owner, locale, logo } = JSON.parse(told), [page, mine] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(mine);
    mine.serializeAttachment({ event: { name, root, owner, locale, logo }, streams: [] });
    return new Response(null, { status: 101, webSocket: page });
  }

  stream(name) {
    // When it last changed is when this woke, if it hasn't since. A page that's older than that asks again.
    if (!this.streams.has(name)) this.streams.set(name, { changed: this.started, told: 0, latest: '', waiting: false });
    return this.streams.get(name);
  }

  webSocketMessage(ws, said) {
    if (typeof said !== 'string' || said.length > 4096) return ws.close(1009, 'too long');
    let message; try { message = JSON.parse(said); } catch { return; }
    const { event, streams } = ws.deserializeAttachment(), stream = message?.stream, heats = `current-heat-${event.name}`;
    if (![heats, `live-scores-${event.name}`].includes(stream)) return;
    if (message.type === 'unsubscribe') ws.serializeAttachment({ event, streams: streams.filter(s => s !== stream) });
    if (message.type !== 'subscribe') return;
    ws.serializeAttachment({ event, streams: [...new Set([...streams, stream])] });
    ws.send(JSON.stringify({ type: 'subscribed', stream, age: Date.now() - this.stream(stream).changed }));
    if (stream !== heats) return;
    const now = heat_now(this, JSON.stringify({ ...event, open: false, owned: [], trust: 0 }));
    if (now) ws.send(JSON.stringify({ type: 'message', stream, data: JSON.parse(now).data, now: true }));
  }

  webSocketClose(ws) { try { ws.close(); } catch { /* It's closed. */ } }

  webSocketError() { }

  tell(name, data) {
    const stream = this.stream(name), now = Date.now();
    stream.changed = now; stream.latest = data;
    if (stream.waiting) return;
    // Each telling that scores have changed has every page of scores ask for them: one a second is enough.
    const wait = name.startsWith('live-scores-') ? stream.told + 1000 - now : 0;
    if (wait <= 0) return this.send(name, stream);
    stream.waiting = true;
    setTimeout(() => { stream.waiting = false; this.send(name, stream); }, wait);
  }

  send(name, stream) {
    stream.told = Date.now();
    const message = JSON.stringify({ type: 'message', stream: name, data: stream.latest });
    for (const ws of this.ctx.getWebSockets()) {
      if (!ws.deserializeAttachment()?.streams.includes(name)) continue;
      try { ws.send(message); } catch { /* It left. */ }
    }
  }

  alarm() { return this.home.alarm(); }

  tables() { return this.sql.exec(tables).raw().toArray(); }

  /** The event's own date, as it's written, or null if there's no event. */
  date() { const [row] = this.tables().some(([name]) => name === 'events') ? this.sql.exec('SELECT date FROM events').raw().toArray() : []; return row ? row[0] ?? '' : null; }

  // What only bin/cloudflare asks for.

  begin(name) { return this.home.begin(name); }

  state() { return this.home.state(); }

  /** Whether it's the admin's machine that says that it's here. */
  managed() { return !!this.home.note?.said; }

  settle(said, listed) { return this.home.settle(said, listed); }
  people() { return this.home.people(); }

  load({ schema, rows }) {
    if (this.sql.exec(tables).toArray().length) return { error: 'this event is here already: erase it first' };
    const written = this.ctx.storage.transactionSync(() => this.fill({ schema, rows }));
    return { written, bytes: this.sql.databaseSize };
  }

  /** Makes the tables and puts the rows in, in the transaction that this is in. */
  fill({ schema, rows }) {
    let written = 0;
    const run = (sql, ...args) => { const c = this.sql.exec(sql, ...args); c.toArray(); written += c.rowsWritten; };
    run('PRAGMA defer_foreign_keys = ON');
    for (const s of schema.filter(s => /^CREATE TABLE/i.test(s))) run(s);
    for (const [table, list] of rows) {
      // Its columns have no type to make a whole number of what's always given as a floating one.
      const sequence = table === 'sqlite_sequence';
      if (sequence) run('DELETE FROM sqlite_sequence');
      for (const r of list) run(sequence ? 'INSERT INTO sqlite_sequence VALUES (?, CAST(? AS INTEGER))' : `INSERT INTO "${table}" VALUES (${r.map(() => '?').join()})`, ...r);
    }
    for (const s of schema.filter(s => !/^CREATE TABLE/i.test(s))) run(s);
    return written;
  }

  dump() {
    const names = this.tables();
    if (!names.length) return null;
    const all = table => this.sql.exec(`SELECT * FROM "${table}"`).raw().toArray();
    const others = this.sql.exec("SELECT sql FROM sqlite_master WHERE type <> 'table' AND sql IS NOT NULL ORDER BY rowid").raw().toArray();
    const rows = names.map(([name]) => [name, all(name)]);
    if (names.some(([, sql]) => /AUTOINCREMENT/i.test(sql))) rows.push(['sqlite_sequence', all('sqlite_sequence')]);
    return { schema: [...names.map(([, sql]) => sql), ...others.map(([sql]) => sql)], rows };
  }

  async erase() {
    const had = this.sql.exec(tables).toArray().length > 0;
    for (const ws of this.ctx.getWebSockets()) ws.close(1001, 'this event is gone');
    this.streams.clear();
    await this.ctx.storage.deleteAlarm(); this.home.planned = undefined;
    await this.ctx.storage.deleteAll();
    return had;
  }
}
class Undo extends Error { }

/** Which events are here, and those who may be let in to each: they came with it, and go with it. And which of them have
 * something that isn't in the cloud yet, or don't answer, so that nobody has to ask them all. */
export class Index extends DurableObject {
  constructor(ctx, env) { super(ctx, env); this.sql = ctx.storage.sql; this.known = new Map(); this.make(); }

  make() {
    this.sql.exec(`CREATE TABLE IF NOT EXISTS events (name TEXT PRIMARY KEY, path TEXT NOT NULL UNIQUE, owner TEXT NOT NULL, locale TEXT NOT NULL, logo TEXT NOT NULL, open INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS event_users (event TEXT NOT NULL, id INTEGER, userid TEXT, password TEXT, sites TEXT);
      CREATE TABLE IF NOT EXISTS event_locations (event TEXT NOT NULL, name TEXT, sisters TEXT, user_id INTEGER, trust_level INTEGER);
      CREATE TABLE IF NOT EXISTS sending (event TEXT PRIMARY KEY, since INTEGER NOT NULL, doubt INTEGER NOT NULL, seq INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS failing (event TEXT PRIMARY KEY);
      CREATE TABLE IF NOT EXISTS moving (event TEXT PRIMARY KEY, said TEXT NOT NULL, again INTEGER NOT NULL, tries INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS passwords (userid TEXT PRIMARY KEY, line TEXT NOT NULL, at INTEGER NOT NULL)`);
  }

  // Which events are this host's, as the admin's machine decides (server/decide.mbt). A server waits for its answer. Here nothing can wait, so
  // it's asked when it says that there's news, each minute, and for as long as there's something to do.

  /** Hears what's new, and has it done. */
  follow() {
    this.more = true;
    return this.following ??= (async () => {
      try { while (this.more) { this.more = false; try { await this.hear_index(await this.hear_news()); } catch (e) { console.error(`the admin's machine can't be asked, so this goes on with what it was told: ${e.message}`); } await this.settle_all(); } } finally { this.following = null; }
    })();
  }

  async alarm() { await this.follow(); }

  /** Keeps what's said of an event, if it's newer than what's known, to be done. */
  keep(said) {
    const host = this.env.HOST ?? 'cloudflare', had = this.sql.exec('SELECT said FROM moving WHERE event = ?', said.name).toArray()[0];
    if (had ? JSON.parse(had.said).version >= said.version : said.owner !== host && said.to !== host) return false;
    this.sql.exec('INSERT OR REPLACE INTO moving VALUES (?, ?, 1, 0)', said.name, JSON.stringify(said));
    console.log(`told of ${said.name}: ${said.turn}-${said.owner} has it${said.to && `, and it's moving to ${said.to}${said.forced ? ', by force' : ''}`}`);
    return true;
  }

  async hear_news() {
    const host = this.env.HOST ?? 'cloudflare', version = this.ctx.storage.kv.get('version') ?? 0, people = this.ctx.storage.kv.get('people') ?? 0, told = await tell_admin(this.env, `/hosts?host=${host}&after=${version}&wait=0&people=${people}&index=${this.ctx.storage.kv.get('index') ?? ''}`);
    if (told.version < version) throw new Error(`it has decided ${told.version} times, and this host knows of ${version}`);
    // (With the alarm, so that it's done even if this ends now.)
    this.ctx.storage.transactionSync(() => { for (const said of told.events) this.keep(said); this.ctx.storage.kv.put('version', told.version); if (told.people) this.hear_passwords(told.people); this.wake(); });
    return told.index;
  }

  /** The index has changed, and with it may have who's let in to the events that came by being moved here. If one can't be asked, all are again the next time. */
  async hear_index(index) {
    if (!index) return;
    const events = this.sql.exec('SELECT name FROM events WHERE name IN (SELECT event FROM moving)').toArray();
    for (const { name } of events) {
      const people = await this.env.EVENT.get(this.env.EVENT.idFromName(name)).people();
      this.ctx.storage.transactionSync(() => {
        // (It may have left meanwhile.)
        if (this.sql.exec('SELECT 1 FROM events WHERE name = ?', name).toArray().length) this.let_in(name, people);
      });
    }
    this.ctx.storage.kv.put('index', index);
  }

  /** Lets these people in to an event, and nobody else. A password that was changed in the last hour may not have been in the index yet. Later it is, and may have been changed there since. */
  let_in(name, people) {
    this.sql.exec('DELETE FROM event_users WHERE event = ?', name); this.sql.exec('DELETE FROM event_locations WHERE event = ?', name);
    for (const u of people.users) this.sql.exec('INSERT INTO event_users VALUES (?, ?, ?, ?, ?)', name, ...u);
    for (const l of people.locations) this.sql.exec('INSERT INTO event_locations VALUES (?, ?, ?, ?, ?)', name, ...l);
    this.sql.exec('UPDATE event_users SET password = (SELECT line FROM passwords p WHERE p.userid = event_users.userid) WHERE event = ? AND userid IN (SELECT userid FROM passwords WHERE at > ?)', name, Date.now() - 3_600_000);
    this.known.clear();
  }

  /** Passwords that were changed. They count for the events that came by being moved here, and not for what was put here by hand. */
  hear_passwords({ n, lines }) {
    this.sql.exec('DELETE FROM passwords WHERE at < ?', Date.now() - 3_600_000);
    for (const [userid, line] of lines) {
      this.sql.exec('INSERT OR REPLACE INTO passwords VALUES (?, ?, ?)', userid, line, Date.now());
      this.sql.exec('UPDATE event_users SET password = ? WHERE userid = ? AND event IN (SELECT event FROM moving)', line, userid);
    }
    this.ctx.storage.kv.put('people', n); this.known.clear();
  }

  wake() { const [{ at }] = this.sql.exec('SELECT min(again) AS at FROM moving WHERE again > 0').toArray(); if (at) this.ctx.storage.setAlarm(Math.max(at, Date.now() + 1000)); }

  async settle_all() {
    for (;;) {
      const due = this.sql.exec('SELECT event FROM moving WHERE again > 0 AND again <= ? LIMIT 4', Date.now()).toArray();
      if (!due.length) break;
      await Promise.all(due.map(({ event }) => this.settle(event)));
    }
    this.wake();
  }

  /** Has one event do what's next. */
  async settle(name) {
    const row = this.sql.exec('SELECT said, tries FROM moving WHERE event = ?', name).toArray()[0], said = JSON.parse(row.said), retry = +(this.env.RETRY_AFTER ?? 10_000);
    // What's heard meanwhile is done after.
    const later = (again, tries = 0) => this.sql.exec('UPDATE moving SET again = ?, tries = ? WHERE event = ? AND said = ?', again, tries, name, row.said);
    try {
      const event = this.env.EVENT.get(this.env.EVENT.idFromName(name)), listed = this.sql.exec('SELECT 1 FROM events WHERE name = ?', name).toArray().length > 0;
      const { list, told, left, forget } = await event.settle(said, listed);
      if (list) {
        this.remove(name); this.add(list.event, list.people); this.let_in(name, list.people);
      }
      else if (told) { if (!this.keep(told)) later(Date.now() + Math.min(retry, 10_000)); }
      else if (left) {
        // It can't be asked for from here on.
        this.remove(name); await event.erase(); this.sql.exec('DELETE FROM moving WHERE event = ? AND said = ?', name, row.said);
      } else if (forget) this.sql.exec('DELETE FROM moving WHERE event = ? AND said = ?', name, row.said);
      else later(0);
    } catch (e) {
      console.error(`${name} isn't moved yet, try ${row.tries + 1}: ${e.message}`);
      later(Date.now() + Math.min(retry * 2 ** Math.min(row.tries, 5), 10_000), row.tries + 1);
    }
  }

  events() { return this.sql.exec('SELECT name, path FROM events ORDER BY path').toArray(); }

  /** Why an event can't be added, if it can't. */
  refuses({ name, path }) {
    const other = this.sql.exec('SELECT name FROM events WHERE name = ? OR path = ?', name, path).toArray()[0];
    return other ? `${other.name} is here already: erase it first` : null;
  }

  add({ name, path, owner, locale, logo }, people) {
    this.ctx.storage.transactionSync(() => {
      this.sql.exec('INSERT INTO events VALUES (?, ?, ?, ?, ?, ?)', name, path, owner, locale, logo, people ? 0 : 1);
      for (const u of people?.users ?? []) this.sql.exec('INSERT INTO event_users VALUES (?, ?, ?, ?, ?)', name, ...u);
      for (const l of people?.locations ?? []) this.sql.exec('INSERT INTO event_locations VALUES (?, ?, ?, ?, ?)', name, ...l);
    });
    this.known.clear();
  }

  remove(name) {
    this.ctx.storage.transactionSync(() => {
      this.sql.exec('DELETE FROM events WHERE name = ?', name);
      this.sql.exec('DELETE FROM event_users WHERE event = ?', name);
      this.sql.exec('DELETE FROM event_locations WHERE event = ?', name);
      this.sql.exec('DELETE FROM sending WHERE event = ?', name); this.sql.exec('DELETE FROM failing WHERE event = ?', name);
    });
    this.known.clear();
  }

  /** An event says since when it has something that isn't in the cloud, or 0. What it said earlier may come later: `seq` tells. */
  hear(name, since, doubt, seq) {
    if (this.sql.exec('SELECT 1 FROM events WHERE name = ?', name).toArray().length)
      this.sql.exec('INSERT INTO sending VALUES (?, ?, ?, ?) ON CONFLICT (event) DO UPDATE SET since = excluded.since, doubt = excluded.doubt, seq = excluded.seq WHERE excluded.seq > seq', name, since, doubt ? 1 : 0, seq);
  }

  /** An event didn't answer, or does again. */
  fails(name, does) { this.sql.exec(does ? 'INSERT OR IGNORE INTO failing SELECT name FROM events WHERE name = ?' : 'DELETE FROM failing WHERE event = ?', name); }

  /** What Home::health in server/home.mbt says, for all the events here. Only those that didn't answer are asked anything. */
  async health() {
    await Promise.all(this.sql.exec('SELECT event FROM failing').toArray().map(async ({ event }) => {
      try { await this.env.EVENT.get(this.env.EVENT.idFromName(event)).state(); this.fails(event, false); } catch { /* Still. */ }
    }));
    const now = Date.now(), all = this.sql.exec('SELECT since, doubt FROM sending').toArray(), waits = all.filter(e => e.since).map(e => now - e.since), late = +(this.env.LATE_AFTER ?? 900_000);
    const overdue = waits.filter(w => w > late).length, doubts = all.filter(e => e.doubt).length, failing = this.sql.exec('SELECT event FROM failing').toArray().length;
    return { ok: !overdue && !doubts && !failing, host: this.env.HOST ?? 'cloudflare', events: all.length, unsent: waits.length, oldest: Math.floor(Math.max(0, ...waits) / 1000), overdue, doubts, failing };
  }

  /** The event that a path is in, and what it needs to know of whoever is asking. null if there's no such event. */
  find(path, authorization, joining) {
    let found;
    for (const e of this.sql.exec('SELECT * FROM events').toArray()) {
      e.root = e.path && `/${e.path}`;
      if ((path === e.root || path.startsWith(`${e.root}/`)) && !(found?.root.length > e.root.length)) found = e;
    }
    if (!found) return null;
    const { name, root, owner, locale, logo } = found, open = found.open === 1 && !!this.env.TESTING;
    const event = { name, root, owner, locale, logo, open, owned: [], trust: 0 };
    if (open || is_public(root, path) || (joining && path === `${root}/cable`)) return { event };
    const who = authorization && this.check(name, owner, authorization);
    return who ? { event: { ...event, ...who } } : { refused: true };
  }

  check(name, owner, authorization) {
    const key = `${name} ${authorization}`;
    if (this.known.has(key)) return this.known.get(key);
    // The rules ask the index for `users` and `locations`. Here, those are the ones that came with this event.
    const mine = `WITH users AS (SELECT * FROM event_users WHERE event = '${name}'), locations AS (SELECT * FROM event_locations WHERE event = '${name}') `;
    const said = sign_in({ run: (sql, args) => this.sql.exec(mine + sql, ...args).raw().toArray() }, owner, authorization);
    if (!said) return null;
    if (this.known.size > 1000) this.known.clear();
    const who = JSON.parse(said);
    this.known.set(key, who);
    return who;
  }
}

const digest = text => crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));

/** What bin/cloudflare asks for: only with the key, and never if there's no key here. */
async function manage(request, env, path) {
  const given = request.headers.get('authorization') ?? '';
  if (!env.ADMIN_KEY || !crypto.subtle.timingSafeEqual(await digest(given), await digest(`Bearer ${env.ADMIN_KEY}`))) return plain(404, 'Not found');
  const index = env.INDEX.get(env.INDEX.idFromName('index')), [, name, home] = path.match(/^\/_moon\/events\/([A-Za-z0-9_-]+)(\/home)?$/) ?? [];
  if (path === '/_moon/events' && request.method === 'GET') return Response.json(await index.events());
  if (!name) return plain(404, 'Not found');
  const event = env.EVENT.get(env.EVENT.idFromName(name));
  if (home) {
    if (!(await index.events()).some(e => e.name === name)) return plain(404, 'there is no such event here');
    if (request.method === 'GET') return Response.json({ state: await event.state() });
    if (request.method !== 'POST') return plain(405, 'Not that');
    const begun = await event.begin(name);
    return begun.error ? plain(409, begun.error) : Response.json(begun);
  }
  switch (request.method) {
    case 'PUT': {
      const { event: about, people, schema, rows } = await request.json();
      if (!people && !env.TESTING) return plain(422, 'this says nothing of who may sign in');
      const why = about.name !== name ? 'the names differ' : await index.refuses(about);
      if (why) return plain(409, why);
      const loaded = await event.load({ schema, rows });
      if (loaded.error) return plain(409, loaded.error);
      // It can't be asked for until all of it is there.
      await index.add(about, people);
      return Response.json(loaded);
    }
    case 'GET': { const all = await event.dump(); return all ? Response.json(all) : plain(404, 'there is no such event here'); }
    // It can't be asked for from here on, whatever else goes wrong.
    case 'DELETE':
      if (await event.managed()) return plain(409, "it's here because the admin's machine says so: have it moved (bin/move)");
      await index.remove(name); return Response.json({ erased: await event.erase() });
  }
  return plain(405, 'Not that');
}

export default {
  async scheduled(_, env) { if (env.ADMIN_URL && env.HOST_KEY) await env.INDEX.get(env.INDEX.idFromName('index')).follow(); },

  async fetch(request, env, ctx) {
    const url = new URL(request.url), path = url.pathname;
    if (path === '/_moon/stir' && request.method === 'POST') {
      if (!env.HOST_KEY || !crypto.subtle.timingSafeEqual(await digest(request.headers.get('authorization') ?? ''), await digest(`Bearer ${env.HOST_KEY}`))) return plain(404, 'Not found');
      ctx.waitUntil(env.INDEX.get(env.INDEX.idFromName('index')).follow());
      return new Response(null, { status: 204 });
    }
    if (path.startsWith('/_moon/')) return manage(request, env, path);
    // For whoever looks after this. There are no names in it, as anyone may ask.
    if (['GET', 'HEAD'].includes(request.method) && path === '/health') {
      let health; try { health = await env.INDEX.get(env.INDEX.idFromName('index')).health(); } catch (e) { console.error(`health: ${e.message}`); health = { ok: false }; }
      return Response.json(health, { status: health.ok ? 200 : 503, headers: { 'Cache-Control': 'no-store' } });
    }
    // What goes wrong in a browser. showcase's pages have the one address for it, wherever they are.
    if (request.method === 'POST' && path === '/showcase/events/console') {
      if (!['same-origin', 'none'].includes(request.headers.get('sec-fetch-site'))) return plain(403, 'Forbidden');
      console.log(`browser: ${(await request.text()).slice(0, 4000)}`);
      return Response.json({ result: 'OK' }, { status: 202 });
    }
    const joining = request.method === 'GET' && request.headers.get('upgrade')?.toLowerCase() === 'websocket';
    const found = await env.INDEX.get(env.INDEX.idFromName('index')).find(path, request.headers.get('authorization'), joining);
    // (Where events come and go, one that isn't here may be elsewhere.)
    if (!found) return env.ADMIN_URL && /^\/\d{4}\//.test(path) ? not_here(['GET', 'HEAD'].includes(request.method)) : plain(404, 'Not found');
    // An event isn't woken by those who can't come in.
    if (found.refused) return new Response('Please sign in.\n', { status: 401, headers: { 'Content-Type': 'text/plain; charset=utf-8', 'WWW-Authenticate': 'Basic realm="Application"' } });
    if (joining && path !== `${found.event.root}/cable`) return plain(404, 'Not found');
    const headers = new Headers(request.headers);
    headers.set(TOLD, encodeURIComponent(JSON.stringify(found.event)));
    // Where the page is, which it's told for its WebSocket: not for whoever asks to say.
    headers.set('x-forwarded-proto', url.protocol.slice(0, -1));
    headers.delete('x-forwarded-host');
    const { name } = found.event;
    try { return await env.EVENT.get(env.EVENT.idFromName(name)).fetch(new Request(request, { headers })); } catch (e) {
      console.error(`${name} didn't answer: ${e.message}`);
      try { await env.INDEX.get(env.INDEX.idFromName('index')).fails(name, true); } catch { /* Whoever asks how it is finds out that way. */ }
      // (It may be only this that failed: what's saved against the database's own rules is taken back, and ends the object. Asked how it is, it starts again.)
      return plain(500, 'Something went wrong.');
    }
  }
};
