#!/usr/bin/env node
// Stands in for bin/moon-river: the event in a Durable Object, in Cloudflare's own runtime on this machine.
//   MOON_RIVER=object/serve.mjs bin/compare studios -- $(bin/sample)
import { execSync } from 'node:child_process'; import { createRequire } from 'node:module'; import { DatabaseSync } from 'node:sqlite'; import { readFileSync } from 'node:fs';
import { mkdtempSync, rmSync } from 'node:fs'; import { tmpdir } from 'node:os'; import { createServer, connect } from 'node:net';
const { Miniflare } = createRequire(`${process.env.WRANGLER ?? execSync('npm root -g').toString().trim() + '/wrangler'}/package.json`)('miniflare');
const e = process.env, file = `${e.RAILS_DB_VOLUME}/${e.RAILS_APP_DB}.sqlite3`, here = new URL('.', import.meta.url).pathname;
const keep = mkdtempSync(tmpdir() + '/object-');
const mf = new Miniflare({ port: 0, host: '127.0.0.1', cf: false, modules: true, script: readFileSync(here + 'worker.js', 'utf8'), compatibilityDate: '2026-04-01',
  durableObjects: { EVENT: { className: 'Event', useSQLite: true } }, durableObjectsPersist: keep, defaultPersistRoot: keep,
  bindings: { IN_ORDER: true, NAME: e.RAILS_APP_DB, LOCALE: e.RAILS_LOCALE || 'en_US', UPDATES: e.TURBO_CABLE_BROADCAST_URL ?? '' } });
const q = s => '"' + s + '"';
{
  const db = new DatabaseSync(file, { readOnly: true });
  const all = db.prepare("SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite%' ORDER BY type = 'table' DESC, rowid").all();
  const rows = all.filter(t => t.type == 'table').map(t => { const s = db.prepare(`SELECT * FROM ${q(t.name)}`); s.setReturnArrays(true); return [t.name, s.all()]; });
  try { const s = db.prepare('SELECT name, seq FROM sqlite_sequence'); s.setReturnArrays(true); rows.push(['sqlite_sequence', s.all()]); } catch {}
  const r = await mf.dispatchFetch('http://x/__load', { method: 'POST', body: JSON.stringify({ schema: all.map(t => t.sql), rows }) });
  if (await r.text() != 'ok') { console.log('not loaded'); process.exit(1); }
  db.close();
}
const inner = +(await mf.ready).port;
createServer(c => { const o = connect(inner, '127.0.0.1'); c.pipe(o).pipe(c); c.on('error', () => o.destroy()); o.on('error', () => c.destroy()); }).listen(+e.PORT, '127.0.0.1', () => console.log('ready'));
for (const x of ['SIGTERM', 'exit']) process.removeAllListeners(x); // the runtime's own, which would end this at once
process.on('SIGTERM', async () => {
  const rows = await (await mf.dispatchFetch('http://x/__dump')).json();
  const db = new DatabaseSync(file, { enableForeignKeyConstraints: false });
  db.exec('BEGIN');
  for (const [t, list] of rows) { db.exec(`DELETE FROM ${q(t)}`); if (!list.length) continue; const s = db.prepare(`INSERT INTO ${q(t)} VALUES (${list[0].map(() => '?').join()})`); for (const r of list) s.run(...r); }
  db.exec('COMMIT'); db.close(); await mf.dispose(); rmSync(keep, { recursive: true, force: true }); process.exit(0);
});
