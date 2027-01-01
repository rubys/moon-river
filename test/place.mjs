// Hosts and an admin's machine, each a program with a disk of its own, and a cloud that's made up (bucket.mjs), for moves.mjs and
// front.mjs. Works on copies of the database that the test is given.
import { execFile, execFileSync, spawn } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { connect, createServer } from "node:net"; import { tmpdir } from "node:os";
import { bucket } from "./bucket.mjs";
export const repo = new URL("..", import.meta.url).pathname, given = process.argv[2]; if (!given) { console.log("usage: node TEST.mjs DATABASE"); process.exit(2); }
export const run = mkdtempSync(tmpdir() + "/moon-river-hosts-"), servers = new Set(), KEY = "a key for the checks only"; let next = +(process.env.PORTS || 5600);
process.on("exit", () => { servers.forEach(s => s.kill("SIGKILL")); if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit(1));
setTimeout(() => { console.log("FAIL took more than 120 s"); process.exit(1); }, 120_000).unref();
export let bad = 0;
export const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
export const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
export const sleep = ms => new Promise(r => setTimeout(r, ms)), soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(15); } return false; };
export const event = run + "/event.sqlite3"; copyFileSync(given, event); sql(event, "UPDATE events SET current_heat = 1");
export const [one, two, theirs] = ["2027-alpha", "2027-beta-spring", "2027-beta-fall"], path = name => "/" + name.replace(/^(\d+)-(\w+)-?/, "$1/$2/").replace(/\/$/, "");
/** `more`: rows for the index, given the ports. */
export const place = async (label, env = {}, more = () => "") => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(), first = next; next += 10; const ports = { admin: first, a: first + 1, b: first + 2, c: first + 3, cloudflare: first + 4, front: first + 5 }, p = { dir, cloud: b };
  const index = dir + "/index.sqlite3"; sql(index, `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
    CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
    CREATE TABLE hosts (id integer, key varchar, name varchar, kind varchar, app varchar, address varchar);
    CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar, host_id integer);
    INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en_US', NULL, NULL, 0, 40, -80), (2, 'beta', 'Beta', NULL, NULL, NULL, NULL, 0, NULL, NULL);
    INSERT INTO hosts VALUES ${["a", "b", "c"].map((h, i) => `(${i + 1}, '${h}', '${h}', 'server', 'moon-river', 'http://127.0.0.1:${ports[h]}')`).join()}, (4, 'iad', 'There', 'fly', 'showcase', NULL);
    INSERT INTO showcases VALUES (1, 2027, 'showcase', 'One', 1, 1, NULL, 1), (2, 2027, 'spring', 'Two', 2, 2, NULL, 1), (3, 2027, 'fall', 'Three', 2, 3, NULL, 4); ${more(ports)}`); p.ports = ports;
  b.put("db/index.sqlite3", readFileSync(index)); for (const name of [one, two, theirs]) b.put(`db/${name}.sqlite3`, readFileSync(event), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  // What a host has to reach the admin's machine through, so that it can be cut off.
  const through = {}; p.cut = new Set();
  for (const h of ["a", "b", "c"]) { const open = new Set(), s = createServer(c => { if (p.cut.has(h)) return c.destroy(); const o = connect(ports.admin, "127.0.0.1"); open.add(c).add(o); for (const x of [c, o]) x.on("error", () => { }).on("close", () => { c.destroy(); o.destroy(); open.delete(x); }); c.pipe(o); o.pipe(c); }); await new Promise(done => s.listen(0, "127.0.0.1", done)); s.unref(); through[h] = { port: s.address().port, off() { p.cut.add(h); open.forEach(c => c.destroy()); } }; }
  p.off = h => through[h].off();
  p.start = async (who, more = {}) => {
    const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|HOST$|ADMIN_)/.test(k))), volume = `${dir}/${who}`;
    const s = spawn(process.env.MOON_RIVER || repo + "bin/moon-river", who === "admin" ? ["--admin"] : more.LOGIN ? [] : ["--no-login"], { cwd: repo, env: { ...clean, PORT: ports[who], LOG: "problems", RAILS_DB_VOLUME: volume, BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url, ADMIN_KEY: KEY, RETRY_AFTER: 50, LOOK_AGAIN_AFTER: 100,
      ...(who === "admin" ? {} : { EVENTS_FROM: "cloud", HOST: who, ADMIN_URL: `http://127.0.0.1:${through[who].port}/`, SEND_AFTER: 60_000 }), ...env, ...more } });
    servers.add(s); s.said = ""; for (const o of [s.stdout, s.stderr]) o.on("data", d => s.said += d); s.ended = new Promise(done => s.on("exit", code => { servers.delete(s); done(code); }));
    if (!await soon(() => /on http/.test(s.said) || s.exitCode !== null) || s.exitCode !== null) throw new Error(`${who} did not start: ${s.said}`);
    p[who] = s; s.port = ports[who]; const at = `http://127.0.0.1:${s.port}`;
    s.stop = signal => { s.kill(signal); return s.ended; };
    s.look = (name, page = "/public/counter", more = {}) => fetch(at + path(name) + page, { redirect: "manual", signal: AbortSignal.timeout(5000), ...more }).then(async r => ({ status: r.status, to: r.headers.get("location"), text: await r.text() }), () => ({ status: "none", text: "" }));
    s.heat = (name, n) => s.look(name, "/event/start_heat", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
    s.is = async (...what) => { const r = await fetch(at + "/health"), said = await r.json(); return [r.status, ...what.map(w => said[w])].join(" "); };
    s.knows = async name => { const r = await s.look(name); return r.status !== 503; };
    return s;
  };
  p.here = (host, name) => { const f = `${dir}/${host}/${name}.sqlite3`; return existsSync(f) ? sql(f, "SELECT current_heat FROM events") : "nothing"; };
  const move = (...args) => new Promise(done => execFile(repo + "bin/move", args, { env: { ...process.env, ADMIN_URL: `http://127.0.0.1:${ports.admin}`, ADMIN_KEY: KEY }, encoding: "utf8" }, (e, out, err) => done(`${e?.code ?? 0} ${(out + err).trim()}`)));
  // The admin's machine knows that it's there a moment before its host hears so, and until then that refuses changes.
  p.move = async (...args) => { const said = await move(...args), h = said.match(/^0 .*: ([abc]) has it$/)?.[1]; if (h && args[1] !== "seen" && args[1] !== "cancel") await soon(async () => (await p[h].look(args[0].replaceAll("/", "-"))).status === 200); return said; };
  p.ask = async (method, at, key = KEY) => { const r = await fetch(`http://127.0.0.1:${ports.admin}${at}`, { method, headers: { Authorization: `Bearer ${key}` } }); return { status: r.status, ...await r.json() }; };
  p.said = async name => (await p.ask("GET", `/events/${name}`)).events[0]; p.owner = async name => { const s = await p.said(name); return s.to ? `${s.owner} to ${s.to}` : s.owner; };
  p.kept = key => { const f = dir + "/look.sqlite3"; writeFileSync(f, b.files.get(key).body); return sql(f, "SELECT current_heat FROM events"); };
  p.end = async () => { await Promise.all(["a", "b", "c", "admin"].map(h => p[h]?.exitCode === null && p[h].signalCode === null && p[h].stop("SIGKILL"))); await b.close(); };
  p.all = async (more = {}) => { await p.start("admin"); await Promise.all(["a", "b", "c"].map(h => p.start(h, more))); await soon(async () => Object.values((await p.ask("GET", "/events")).hosts).every(h => h.heard !== null) && (await Promise.all(["a", "b", "c"].map(h => p[h].look(one)))).every(r => r.status !== 503)); };
  return p;
};
