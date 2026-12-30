#!/usr/bin/env node
// Stands in for bin/moon-river: the event in a Durable Object, in Cloudflare's own runtime on this machine.
//   MOON_RIVER=object/serve.mjs bin/compare studios -- $(bin/sample)
import { DatabaseSync } from 'node:sqlite'; import { readFileSync } from 'node:fs'; import { createServer, connect } from 'node:net';
import { fill, read } from './event.mjs'; import { KEY, run } from './run.mjs';
const e = process.env, name = e.RAILS_APP_DB, file = `${e.RAILS_DB_VOLUME}/${name}.sqlite3`;
const { url, port, stop } = await run({ TESTING: true, UPDATES: e.TURBO_CABLE_BROADCAST_URL ?? '' });
// Without --no-login, everyone in the index comes too, with the passwords in the file that Apache's program would read.
let people = null;
if (!process.argv.includes('--no-login')) {
  const db = new DatabaseSync(`${e.RAILS_DB_VOLUME}/index.sqlite3`, { readOnly: true }), lines = readFileSync(`${e.RAILS_DB_VOLUME}/htpasswd`, 'utf8').split('\n');
  people = { users: db.prepare('SELECT id, userid, sites FROM users').all().map(u => [u.id, u.userid, lines.find(l => l.startsWith(u.userid + ':')) ?? null, u.sites]),
    locations: db.prepare('SELECT name, sisters, user_id, trust_level FROM locations').all().map(l => [l.name, l.sisters, l.user_id, l.trust_level]) };
  db.close();
}
const ask = (method, body) => fetch(`${url}/_moon/events/${name}`, { method, headers: { Authorization: `Bearer ${KEY}` }, body: body && JSON.stringify(body) });
const r = await ask('PUT', { event: { name, path: '', owner: e.RAILS_APP_OWNER ?? '', locale: e.RAILS_LOCALE || 'en_US', logo: 'intertwingly.png' }, people, ...read(file) });
if (!r.ok) { console.log('not loaded:', await r.text()); process.exit(1); }
createServer(c => { const o = connect(port, '127.0.0.1'); c.pipe(o).pipe(c); c.on('error', () => o.destroy()); o.on('error', () => c.destroy()); }).listen(+e.PORT, '127.0.0.1', () => console.log('ready'));
for (const x of ['SIGTERM', 'exit']) process.removeAllListeners(x); // the runtime's own, which would end this at once
process.on('SIGTERM', async () => {
  const { rows } = await (await ask('GET')).json(), db = new DatabaseSync(file, { enableForeignKeyConstraints: false });
  db.exec('BEGIN'); fill(db, rows); db.exec('COMMIT'); db.close(); await stop(); process.exit(0);
});
