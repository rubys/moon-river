// Many events from one program (EVENTS_FROM): each answer has to be what a program with only that event gives, while
// others are asked at the same time, and what's saved has to go to that event's copy and nowhere else.
//   node many.mjs DATABASE       events made from copies of it, and an index of its own; also passwords, saving and the cloud
//   node many.mjs --from DIR     every event in DIR's index.sqlite3, such as ~/git/showcase/db. DIR is only read
import { execFileSync, spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { createServer, request } from "node:http";
import { networkInterfaces, tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, real = process.argv[2] === "--from", given = process.argv[real ? 3 : 2];
if (!given) { console.log("usage: node many.mjs DATABASE | --from DIR"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-many-"), port = 5230, prefix = "/showcase";
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8", maxBuffer: 1e9 }).trim();
const hash = file => createHash("sha256").update(readFileSync(file)).digest("hex");
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const servers = new Set();
setTimeout(() => { console.log("FAIL took more than 90 s"); process.exit(1); }, 90_000).unref();
process.on("exit", () => { servers.forEach(s => s.kill()); });
const start = async (port, args, env) => {
  const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_)/.test(k)));
  const s = spawn(repo + "bin/moon-river", args, { cwd: repo, env: { ...clean, RAILS_RELATIVE_URL_ROOT: prefix, PORT: port, LOG: "problems", ...env } });
  s.said = ""; s.stdout.on("data", d => s.said += d); s.stderr.on("data", d => s.said += d); servers.add(s);
  s.stop = () => new Promise(done => { servers.delete(s); s.on("exit", done); s.kill(); });
  for (let i = 0; !/ on http/.test(s.said); i++) {
    if (i === 500) throw new Error("no word from it in 5 s: " + s.said);
    if (s.exitCode !== null) throw new Error("didn't start: " + s.said);
    await new Promise(r => setTimeout(r, 10));
  }
  return s;
};
const each = async (list, n, f) => { const left = [...list]; await Promise.all(Array.from({ length: n }, async () => { while (left.length) await f(left.shift()); })); };
const ask = async (port, path, options) => { const r = await fetch(`http://127.0.0.1:${port}${path}`, { redirect: "manual", signal: AbortSignal.timeout(20_000), ...options, headers: { "X-Forwarded-Host": "events.example", ...options?.headers } }); return { status: r.status, body: await r.text() }; };

// Where events come from, and which there are.
const from = real ? given : run + "/from"; let events;
if (real) {
  events = JSON.parse(execFileSync("sqlite3", ["-readonly", "-json", from + "/index.sqlite3", `SELECT s.year, l.key AS place, s.key, l.name AS owner, coalesce(l.locale, 'en_US') AS locale, coalesce(l.logo, '') AS logo,
    (SELECT count(*) FROM showcases o WHERE o.year = s.year AND o.location_id = l.id) AS n FROM showcases s JOIN locations l ON l.id = location_id`], { encoding: "utf8" }))
    .map(e => ({ ...e, path: e.key === "showcase" && e.n === 1 ? `${e.year}/${e.place}` : `${e.year}/${e.place}/${e.key}` }));
} else {
  mkdirSync(from);
  events = [["2027/alpha", "Alpha"], ["2027/beta/spring", "Beta"], ["2027/beta/fall", "Beta"], ["2028/alpha/showcase-ball", "Alpha"]].map(([path, owner]) => ({ path, owner, locale: "en_US", logo: "" }));
  const line = (name, password) => execFileSync("htpasswd", ["-nbB", name, password], { encoding: "utf8" }).trim();
  sql(from + "/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar); CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
    CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar);
    INSERT INTO users VALUES (1, 'ann', '${line("ann", "a")}', 'Alpha'), (4, 'cut short', 'not a name and password', 'Beta'), (2, 'bob', '${line("bob", "b")}', 'Beta'), (3, 'nobody', NULL, 'Beta');
    INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en-US', NULL, NULL, 0, 40, -80), (2, 'beta', 'Beta', '', NULL, NULL, NULL, 0, NULL, NULL);
    INSERT INTO showcases VALUES (1, 2027, 'showcase', 'Showcase', 1, 1, NULL), (2, 2027, 'spring', 'Spring', 2, 2, '2027-04-02'), (3, 2027, 'fall', 'Fall', 2, 3, NULL), (4, 2028, 'showcase-ball', 'Ball', 1, 4, NULL), (5, 2028, 'showcase', 'Not there', 2, 5, NULL);`);
  for (const [i, e] of events.entries()) {
    const file = `${from}/${e.path.replaceAll("/", "-")}.sqlite3`; copyFileSync(given, file);
    // What one event has, no other does.
    sql(file, `UPDATE events SET name = 'Event No. ${i + 1}', current_heat = ${i + 1}; UPDATE studios SET name = name || ' ${i + 1}' WHERE id > 0; UPDATE people SET name = name || ' ${i + 1}' WHERE id > 0;`);
  }
}
for (const e of events) { e.name = e.path.replaceAll("/", "-"); e.file = `${from}/${e.name}.sqlite3`; }
const missing = events.filter(e => !existsSync(e.file)); events = events.filter(e => existsSync(e.file));
console.log(`${events.length} events, and ${missing.length} in the index without a database`);
const originals = () => events.map(e => [e.file, ...[e.file + "-wal"].filter(existsSync)].map(hash).join()).join() + hash(from + "/index.sqlite3");
const before = originals();

// Every event's pages at once, in no order, with only a few kept open.
const pages = ["", "/", "/studios", "/people", "/people/students", "/heats", "/public/heats", "/public/counter", "/solos/djlist", "/event/publish", "/categories", "/scores/callbacks"];
const banner = /\n?<style>body::after.*?<\/style>/s;
{
  const many = await start(port, ["--no-login"], { EVENTS_FROM: from, RAILS_DB_VOLUME: run + "/copies", EVENTS_OPEN: real ? 20 : 2 });
  const asks = events.flatMap(e => pages.map(page => ({ e, page }))); let seed = 7;
  const random = () => (seed = seed * 48271 % 2147483647) / 2147483647;
  for (let i = asks.length - 1; i > 0; i--) { const j = Math.floor(random() * (i + 1)); [asks[i], asks[j]] = [asks[j], asks[i]]; }
  const began = Date.now();
  await each(asks, 24, async a => { a.got = await ask(port, `${prefix}/${a.e.path}${a.page}`); });
  console.log(`     ${asks.length} pages in ${Date.now() - began} ms; ${execFileSync("ps", ["-o", "rss=", "-p", many.pid], { encoding: "utf8" }).trim()} KB of memory`);
  is("no page is without the notice that it's a trial", asks.filter(a => a.got.status === 200 && a.got.body.includes("<head") && !banner.test(a.got.body)).length, 0);
  is("each database was fetched once", (many.said.match(/"message":"fetched 20/g) || []).length, events.length);
  is("and events with a page that worked", new Set(asks.filter(a => a.got.status === 200).map(a => a.e.path)).size, events.length);
  if (many.said.replace(/^.*"message":"(fetched|\d+ events on).*\n/gm, "")) console.log(many.said.replace(/^.*"message":"(fetched|\d+ events on).*\n/gm, "").split("\n").slice(0, 10).join("\n"));
  await many.stop();
  // The same from a program for each.
  mkdirSync(run + "/one"); copyFileSync(from + "/index.sqlite3", run + "/one/index.sqlite3"); let next = port + 1; const ports = Array.from({ length: 8 }, () => next++), different = [], statuses = {};
  await each(events, 8, async e => {
    const at = ports.pop();
    copyFileSync(e.file, `${run}/one/${e.name}.sqlite3`); if (existsSync(e.file + "-wal")) copyFileSync(e.file + "-wal", `${run}/one/${e.name}.sqlite3-wal`);
    const logo = e.logo || "arthur-murray-logo.gif";
    const one = await start(at, ["--no-login"], { RAILS_DB_VOLUME: run + "/one", RAILS_APP_DB: e.name, RAILS_APP_SCOPE: e.path, RAILS_LOCALE: e.locale.replace("-", "_"), ...(existsSync(`${repo}public/${logo}`) && { SHOWCASE_LOGO: logo }) });
    for (const a of asks.filter(a => a.e === e)) {
      const want = await ask(at, `${prefix}/${e.path}${a.page}`), got = a.got.body.replace(banner, "");
      statuses[want.status] = (statuses[want.status] || 0) + 1;
      if (want.status !== a.got.status || want.body !== got) different.push(`${e.path}${a.page} (${a.got.status}, ${want.status})`);
    }
    await one.stop(); ports.push(at);
  });
  console.log("     answers:", JSON.stringify(statuses));
  is(`of ${asks.length} pages, those unlike what a program for one event says`, different.length, 0); different.slice(0, 10).forEach(d => console.log("     ", d));
}

if (!real) {
  const [alpha, spring, fall] = events, at = e => `${prefix}/${e.path}`, copy = e => `${run}/signed/${e.name}.sqlite3`;
  const many = await start(port, [], { EVENTS_FROM: from, RAILS_DB_VOLUME: run + "/signed", EVENTS_OPEN: 1 });
  const crawler = await ask(port, "/robots.txt"); is("crawlers are asked to stay away", `${crawler.status} ${crawler.body}`, "200 User-agent: *\nDisallow: /\n");
  // As a proxy passes on someone who isn't on this machine.
  const as = (who, more = {}) => ({ ...more, headers: { "X-Forwarded-For": "192.0.2.1", ...(who && { Authorization: "Basic " + Buffer.from(who).toString("base64") }), ...more.headers } });
  const status = async (path, options) => (await ask(port, path, options)).status;
  is("twenty at once for one event", (await Promise.all(Array.from({ length: 20 }, () => status(at(alpha) + "/public/counter")))).every(s => s === 200), true);
  is("fetch it once", (many.said.match(/"message":"fetched 2027-alpha:/g) || []).length, 1);
  is("without a name", await status(at(alpha) + "/people"), 401);
  is("with a wrong password", await status(at(alpha) + "/people", as("ann:b")), 401);
  is("Alpha's staff at Alpha", await status(at(alpha) + "/people", as("ann:a")), 200);
  is("Alpha's staff at Beta", await status(at(spring) + "/people", as("ann:a")), 403);
  is("Beta's staff at Beta", await status(at(spring) + "/people", as("bob:b")), 200);
  is("Beta's staff at Alpha", await status(at(alpha) + "/people", as("bob:b")), 403);
  const heat = e => sql(copy(e), "SELECT current_heat FROM events"), form = { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" } };
  await status(at(fall) + "/public/counter");
  is("Alpha's staff can't start Beta's heat", await status(at(spring) + "/event/start_heat", as("ann:a", { ...form, body: "heat=41" })), 403);
  const all = events.slice(0, 3); await Promise.all(all.map((e, i) => status(at(e) + "/event/start_heat", as(i ? "bob:b" : "ann:a", { ...form, body: `heat=${50 + i}` }))));
  is("heats started at once, each in its own", all.map(heat).join(), "50,51,52");
  // Only one is kept open here, but not at the cost of one that's in use.
  const slow = await new Promise((done, no) => {
    const q = request({ port, host: "127.0.0.1", path: at(alpha) + "/event/start_heat", ...as("ann:a", { ...form, headers: { ...form.headers, "Content-Length": 7 } }) }, r => { r.resume(); r.on("end", () => done(r.statusCode)); });
    q.on("error", e => done(e.code)); q.write("heat");
    setTimeout(async () => { for (const e of [spring, fall, spring]) await status(at(e) + "/public/counter").catch(() => { }); q.end("=60"); }, 200);
  });
  is("a form that comes slowly, while others are visited", `${slow} ${heat(alpha)}`, "204 60");
  is("a path that climbs", await status(prefix + "/2027/..%2Findex/studios"), 404);
  is("the index isn't an event", await status(prefix + "/index/studios"), 404);
  is("a studio with several, without saying which", await status(prefix + "/2027/beta/studios"), 404);
  is("an event without a database", await status(prefix + "/2028/beta/studios"), 404);
  is("leaves no database behind", existsSync(run + "/signed/2028-beta.sqlite3"), false);
  is("nobody's asked for a name to see the map", await status(prefix + "/studios/", as()), 200);
  is("or a studio's events", await status(prefix + "/studios/beta/", as()), 200);
  is("but are for an event's front page", await status(at(alpha) + "/", as()), 401);
  is("which another's staff can't see, and may sign in again for", await status(at(alpha) + "/", as("bob:b")), 401);
  is("a studio that isn't there", await status(prefix + "/studios/gamma/", as()), 404);
  is("nothing is saved in the index", await status(prefix + "/studios/", as("ann:a", form)), 404);
  const around = async e => [...(await ask(port, at(e) + "/", as(e.owner === "Alpha" ? "ann:a" : "bob:b"))).body.matchAll(/<a rel="(up|prev|next)" href="([^"]*)"/g)].map(m => `${m[1]} ${m[2]}`).join(", ");
  is("Beta's first event leads to its next", await around(spring), `up ${prefix}/studios/beta, next ${at(fall)}/`);
  is("Alpha's to the year after", await around(alpha), `up ${prefix}/studios/alpha, next ${at(events[3])}/`);
  is("and back", await around(events[3]), `up ${prefix}/studios/alpha, prev ${at(alpha)}/`);
  is("the program is up", await status(prefix + "/up"), 200);
  await many.stop();

  // The demo: anyone may change it, and it starts afresh when nobody has asked for it for a while.
  {
    const demo = prefix + "/demo", files = readdirSync(from).join(), there = originals();
    const s = await start(port, [], { EVENTS_FROM: from, RAILS_DB_VOLUME: run + "/demo", EVENTS_OPEN: 1, DEMO_IDLE: 1500, RAILS_STORAGE: run + "/songs" });
    const page = async (path, more) => { const r = await ask(port, demo + path, as(null, more)); return { ...r, has: what => r.body.includes(what) }; };
    const add = name => page("/studios", { ...form, body: new URLSearchParams({ "studio[name]": name }) }).then(r => r.status);
    is("the map leads to the demo", [...(await ask(port, prefix + "/studios/", as())).body.matchAll(/href="([^"]*)">Demo</g)].map(m => m[1]).join(), `${demo}/,${demo}/`);
    const front = await page("/"); is("which asks nobody for a name, and says what becomes of it", `${front.status} ${front.has("visible to everyone, and will be discarded")}`, "200 true");
    is("a studio that's added", await add("Wobble Hall"), 302); is("is there for the next visitor", (await page("/studios")).has("Wobble Hall"), true);
    await status(at(alpha) + "/public/counter"); await status(at(spring) + "/public/counter"); is("and after it was closed, for other events", (await page("/studios")).has("Wobble Hall"), true);
    is("the events still ask", `${await status(at(alpha) + "/people", as())} ${await status(at(alpha) + "/studios", as(null, { ...form, body: "studio[name]=x" }))}`, "401 401");
    is("no event can be started from there, or copied to it", await page("/event/clone").then(r => r.status !== 200 || !r.has("2027-alpha")), true);
    const art = () => existsSync(run + "/songs") ? readdirSync(run + "/songs").length : 0, send = (where, who, id) => { const body = new FormData(); body.append("event[counter_art]", new Blob([new Uint8Array(99)], { type: "image/png" }), "x.png"); return ask(port, `${where}/event/${id}?tab=Advanced`, as(who, { method: "PATCH", body })); };
    const sent = await send(demo, null, sql(repo + "public/demo.db", "SELECT id FROM events")); is("a file isn't kept, and it says so", `${sent.status} ${sent.body.includes("Files can't be kept here")} ${art()}`, "422 true 0");
    is("as an event's is", `${(await send(at(alpha), "ann:a", sql(from + "/2027-alpha.sqlite3", "SELECT id FROM events"))).status} ${art() > 0}`, "302 true");
    for (let i = 0; i < 5; i++) { await new Promise(r => setTimeout(r, 500)); await page("/public/counter"); } is("it stays while it's in use", (await page("/studios")).has("Wobble Hall"), true);
    await new Promise(r => setTimeout(r, 1800)); const after = await Promise.all(Array.from({ length: 10 }, () => page("/studios"))); is("and is discarded when it isn't", after.every(r => r.status === 200 && !r.has("Wobble Hall")), true);
    is("once, though ten asked", (s.said.match(/the demo starts afresh/g) || []).length, 2); is("then it can be used again", `${await add("Wobble Hall")} ${(await page("/studios")).has("Wobble Hall")}`, "302 true");
    is("nothing of it is among the events", `${existsSync(run + "/demo/demo.sqlite3")} ${readdirSync(from).join() === files} ${originals() === there}`, "false true true"); await s.stop();
  }

  // Reached from outside, by this machine's own address on its network.
  const outside = Object.values(networkInterfaces()).flat().find(a => a.family === "IPv4" && !a.internal)?.address;
  const reach = (host, who, more = {}) => fetch(`http://${host}:${port}${at(alpha)}/people`, { headers: { Authorization: "Basic " + Buffer.from(who).toString("base64"), ...more }, signal: AbortSignal.timeout(5000) }).then(r => r.status, e => e.cause?.code || e.name);
  is("this machine is on a network, to try it from", !!outside, true);
  const signed = { EVENTS_FROM: from, RAILS_DB_VOLUME: run + "/signed" }, near = await start(port, [], signed);
  is("without LISTEN, it can't be reached from there", await reach(outside, "ann:a"), "ECONNREFUSED"); await near.stop();
  const open = await start(port, [], { ...signed, LISTEN: "0.0.0.0" });
  is("with it, Alpha's staff can see Alpha", await reach(outside, "ann:a"), 200);
  is("Beta's can't, though no proxy says who they are", await reach(outside, "bob:b"), 403);
  is("nor by saying that they're on this machine", await reach(outside, "bob:b", { "X-Forwarded-For": "127.0.0.1" }), 403);
  is("nor anyone with a wrong password", await reach(outside, "ann:b"), 401);
  is("those who are on it can, as in showcase", await reach("127.0.0.1", "bob:b"), 200);
  is("but not through a proxy on it", await reach("127.0.0.1", "bob:b", { "X-Forwarded-For": "192.0.2.1" }), 403);
  await open.stop();
  is("it won't be open to all without passwords", await start(port, ["--no-login"], { ...signed, LISTEN: "0.0.0.0" }).then(() => "started", e => /--no-login is only for this machine/.test(e.message)), true);
  is("but may be on this machine", await start(port, ["--no-login"], { ...signed, LISTEN: "127.0.0.1" }).then(async s => { const got = await reach("127.0.0.1", "x:y"); await s.stop(); return got; }), 200);

  // From a stand-in for the cloud. It only gives; whatever else it's asked is noted.
  const asked = []; let broken = true;
  const cloud = createServer((q, r) => {
    const u = new URL(q.url, "http://cloud"), name = u.pathname.replace("/events/db/", ""), file = `${from}/${name}`; asked.push(`${q.method} ${name}`);
    if (!u.searchParams.get("X-Amz-Signature") || q.method !== "GET") return r.writeHead(403).end();
    if (!existsSync(file)) return r.writeHead(404).end();
    const data = readFileSync(file); r.writeHead(200, { "Content-Length": data.length });
    if (broken && name.includes("alpha")) { broken = false; r.write(data.subarray(0, 50_000), () => setTimeout(() => r.destroy(), 50)); } else r.end(data);
  });
  await new Promise(done => cloud.listen(port + 20, "127.0.0.1", done));
  const far = await start(port, ["--no-login"], { EVENTS_FROM: "cloud", RAILS_DB_VOLUME: run + "/far", BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: `http://127.0.0.1:${port + 20}`, FLY_REGION: "iad" });
  is("a download that's cut short", await status(at(alpha) + "/studios"), 503);
  is("isn't kept", existsSync(`${run}/far/${alpha.name}.sqlite3`), false);
  is("and the next one is right", (await ask(port, at(alpha) + "/public/counter")).status, 200);
  is("an event that isn't in the cloud", await status(prefix + "/2028/beta/studios"), 404);
  is("the cloud was only read", asked.filter(a => !a.startsWith("GET")).length, 0);
  await far.stop(); cloud.close();
  // Without a place for copies, a folder is used as it is.
  const place = run + "/place"; mkdirSync(place); for (const file of readdirSync(from)) copyFileSync(`${from}/${file}`, `${place}/${file}`);
  writeFileSync(place + "/htpasswd", execFileSync("htpasswd", ["-nbB", "ann", "there"]));
  const there = hash(place + "/htpasswd"), files = readdirSync(place).join(), here = await start(port, [], { EVENTS_FROM: place });
  is("the folder's own passwords count", `${await status(at(alpha) + "/", as("ann:a"))} ${await status(at(alpha) + "/", as("ann:there"))}`, "401 200");
  await status(at(alpha) + "/event/start_heat", as("ann:there", { ...form, body: "heat=70" }));
  is("what's saved is in the folder", sql(`${place}/${alpha.name}.sqlite3`, "SELECT current_heat FROM events"), "70");
  is("nothing was copied, or added to it", `${/fetched/.test(here.said)} ${readdirSync(place).join() === files}`, "false true");
  is("nor its passwords changed", hash(place + "/htpasswd") === there, true);
  await here.stop();
}
is("the originals are as they were", originals() === before, true);
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
