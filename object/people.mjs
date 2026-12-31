// What the index says of an event, and of those who might be let in to it. For bin/cloudflare, and for the event's object.
const PATH = `s.year || '/' || l.key || CASE WHEN s.key = 'showcase' AND (SELECT count(*) FROM showcases o WHERE o.year = s.year AND o.location_id = l.id) = 1 THEN '' ELSE '/' || s.key END`;

/** Each event's place in addresses and the kind of host that it's on, of those on this app's. */
export const hosts = `SELECT ${PATH}, h.kind FROM showcases s JOIN locations l ON l.id = s.location_id JOIN hosts h ON h.id = s.host_id WHERE h.app = 'moon-river'`;

/** `index` and `event` ask a database for rows. Nobody else's name or password is in what comes of it. */
export function known(index, event, is, what) {
  const found = index(`SELECT ${PATH}, l.name, coalesce(l.locale, 'en_US'), coalesce(l.logo, 'arthur-murray-logo.gif') FROM showcases s JOIN locations l ON l.id = s.location_id`).find(([path]) => is(path));
  if (!found) throw new Error(`the index has no ${what}`);
  const [path, owner, locale, logo] = found, here = new Set([owner, 'index', ...event('SELECT name FROM studios').flat()]);
  const list = s => (s ?? '').split(',');
  const locations = index('SELECT name, sisters, user_id, trust_level FROM locations');
  const owners = new Set(locations.filter(([name, sisters]) => [name, ...list(sisters)].some(n => here.has(n))).map(l => l[2]));
  const users = index('SELECT id, userid, password, sites FROM users').filter(([id, name, password, sites]) =>
    password?.startsWith(`${name}:$apr1$`) && (owners.has(id) || list(sites).some(s => s === owner || s === 'index')));
  const ids = new Set(users.map(u => u[0]));
  return { event: { name: path.replaceAll('/', '-'), path, owner, locale: locale.replaceAll('-', '_'), logo },
    people: { users, locations: locations.filter(([name, , user]) => name === owner || ids.has(user)) } };
}
