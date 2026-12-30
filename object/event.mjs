// An event's database, as it's sent to Cloudflare and back: every table's rows, and what made the tables.
import { DatabaseSync } from 'node:sqlite'; import { existsSync, renameSync, rmSync } from 'node:fs';
const q = s => '"' + s.replaceAll('"', '""') + '"';
const open = file => { if (!existsSync(file)) throw new Error(`there's no ${file}`); return new DatabaseSync(file, { readOnly: true }); };
const all = (db, sql, ...args) => { const s = db.prepare(sql); s.setReturnArrays(true); return s.all(...args); };
const made = db => all(db, "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite%' ORDER BY type = 'table' DESC, rowid");

export function read(file) {
  const db = open(file), things = made(db), names = things.filter(([type]) => type === 'table').map(([, name]) => name);
  if (things.some(([, , sql]) => /AUTOINCREMENT/i.test(sql))) names.push('sqlite_sequence');
  const rows = names.map(name => [name, all(db, `SELECT * FROM ${q(name)}`)]);
  // It goes as JSON, which hasn't these. No event has had any.
  for (const [name, list] of rows) for (const r of list) for (const v of r) if (v instanceof Uint8Array) throw new Error(`${name} has something that isn't text or a number`);
  db.close();
  return { schema: things.map(([, , sql]) => sql), rows };
}

export function write({ schema, rows }, file) {
  if (existsSync(file)) throw new Error(`${file} is there already`);
  const part = `${file}.part`; rmSync(part, { force: true });
  const db = new DatabaseSync(part, { enableForeignKeyConstraints: false });
  db.exec('BEGIN');
  const tables = schema.filter(s => /^CREATE TABLE/i.test(s));
  for (const s of tables) db.exec(s);
  fill(db, rows);
  for (const s of schema.filter(s => !tables.includes(s))) db.exec(s);
  db.exec('COMMIT');
  const wrong = [...all(db, 'PRAGMA integrity_check').flat().filter(s => s !== 'ok'), ...all(db, 'PRAGMA foreign_key_check').map(r => `${r[0]} ${r[1]} names something in ${r[2]} that isn't there`)];
  db.close();
  renameSync(part, file);
  return wrong;
}

/** Puts these rows in place of those in the tables. */
export function fill(db, rows) {
  for (const [name, list] of rows) {
    db.exec(`DELETE FROM ${q(name)}`);
    if (!list.length) continue;
    // Numbers are given as floating ones, and its columns have no type to make them whole again.
    const s = db.prepare(name === 'sqlite_sequence' ? 'INSERT INTO sqlite_sequence VALUES (?, CAST(? AS INTEGER))' : `INSERT INTO ${q(name)} VALUES (${list[0].map(() => '?').join()})`);
    for (const r of list) s.run(...r);
  }
}

/** How two databases differ: a line for each table that does. As SQLite writes values, so 1 isn't 1.0. */
export function differences(one, two) {
  const [a, b] = [one, two].map(file => {
    const db = open(file), things = made(db), found = new Map([['how it was made', things.map(([, , sql]) => sql).sort()]]);
    for (const name of [...things.filter(([type]) => type === 'table').map(([, name]) => name), ...(things.some(([, , sql]) => /AUTOINCREMENT/i.test(sql)) ? ['sqlite_sequence'] : [])]) {
      const columns = all(db, 'SELECT name FROM pragma_table_info(?)', name).flat();
      found.set(name, all(db, `SELECT ${columns.map(c => `quote(${q(c)})`).join()} FROM ${q(name)}`).map(r => r.join('\t')).sort());
    }
    db.close();
    return found;
  });
  const lines = [];
  for (const name of new Set([...a.keys(), ...b.keys()])) {
    const [x, y] = [a.get(name), b.get(name)];
    if (!x || !y) { lines.push(`${name}: only in ${x ? one : two}`); continue; }
    const left = new Map(); for (const r of x) left.set(r, (left.get(r) ?? 0) + 1);
    let added = 0; for (const r of y) { const n = left.get(r) ?? 0; if (n) left.set(r, n - 1); else added++; }
    const gone = x.length - (y.length - added);
    if (added || gone) lines.push(`${name}: ${x.length} and ${y.length} rows; ${gone} only in the first, ${added} only in the second`);
  }
  return lines;
}

export const size = ({ rows }) => rows.reduce((n, [, list]) => n + list.length, 0);

const PATH = `s.year || '/' || l.key || CASE WHEN s.key = 'showcase' AND (SELECT count(*) FROM showcases o WHERE o.year = s.year AND o.location_id = l.id) = 1 THEN '' ELSE '/' || s.key END`;

/** The kind of host that the index has an event on, if it's one of this app's: fly, server or cloudflare. */
export function hosted(index, path) {
  const db = open(index);
  try { return all(db, `SELECT ${PATH}, h.kind FROM showcases s JOIN locations l ON l.id = s.location_id JOIN hosts h ON h.id = s.host_id WHERE h.app = 'moon-river'`).find(([p]) => p === path)?.[1]; } finally { db.close(); }
}

/** What the index says of an event, and of those who might be let in to it. Nobody else's name or password goes with it. */
export function about(index, path, database) {
  const db = open(index);
  const found = all(db, `SELECT ${PATH},
    l.name, coalesce(l.locale, 'en_US'), coalesce(l.logo, 'arthur-murray-logo.gif') FROM showcases s JOIN locations l ON l.id = s.location_id`).find(([p]) => p === path);
  if (!found) throw new Error(`the index has no ${path}`);
  const [, owner, locale, logo] = found, event = open(database), here = new Set([owner, 'index', ...all(event, 'SELECT name FROM studios').flat()]); event.close();
  const list = s => (s ?? '').split(',');
  const locations = all(db, 'SELECT name, sisters, user_id, trust_level FROM locations');
  const owners = new Set(locations.filter(([name, sisters]) => [name, ...list(sisters)].some(n => here.has(n))).map(l => l[2]));
  const users = all(db, 'SELECT id, userid, password, sites FROM users').filter(([id, name, password, sites]) =>
    password?.startsWith(`${name}:$apr1$`) && (owners.has(id) || list(sites).some(s => s === owner || s === 'index')));
  const ids = new Set(users.map(u => u[0]));
  db.close();
  return { event: { name: path.replaceAll('/', '-'), path, owner, locale: locale.replaceAll('-', '_'), logo },
    people: { users, locations: locations.filter(([name, , user]) => name === owner || ids.has(user)) } };
}
