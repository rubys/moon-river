// Moving events between hosts: the admin's machine and up to three hosts, each a program with a disk of its own, and a cloud
// that's made up (bucket.mjs). models/moving.qnt says what has to hold.
//   node moves.mjs DATABASE      works on copies
import { execFile, execFileSync, spawn } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { createServer as createHttp } from "node:http"; import { connect, createServer } from "node:net"; import { tmpdir } from "node:os";
import { differences } from "../object/event.mjs"; import { bucket } from "./bucket.mjs";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2]; if (!given) { console.log("usage: node moves.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-moves-"), servers = new Set(), KEY = "a key for the checks only"; let bad = 0, next = +(process.env.PORTS || 5600);
process.on("exit", () => { servers.forEach(s => s.kill("SIGKILL")); if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit(1));
setTimeout(() => { console.log("FAIL took more than 120 s"); process.exit(1); }, 120_000).unref();
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
const sleep = ms => new Promise(r => setTimeout(r, ms)), soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(15); } return false; };
const event = run + "/event.sqlite3"; copyFileSync(given, event); sql(event, "UPDATE events SET current_heat = 1");
const [one, two, theirs] = ["2027-alpha", "2027-beta-spring", "2027-beta-fall"], path = name => "/" + name.replace(/^(\d+)-(\w+)-?/, "$1/$2/").replace(/\/$/, "");
const place = async (label, env = {}) => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(), first = next; next += 10; const ports = { admin: first, a: first + 1, b: first + 2, c: first + 3 }, p = { dir, cloud: b };
  const index = dir + "/index.sqlite3"; sql(index, `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
    CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
    CREATE TABLE hosts (id integer, key varchar, name varchar, kind varchar, app varchar, address varchar);
    CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar, host_id integer);
    INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en_US', NULL, NULL, 0, 40, -80), (2, 'beta', 'Beta', NULL, NULL, NULL, NULL, 0, NULL, NULL);
    INSERT INTO hosts VALUES ${["a", "b", "c"].map((h, i) => `(${i + 1}, '${h}', '${h}', 'server', 'moon-river', 'http://127.0.0.1:${ports[h]}')`).join()}, (4, 'iad', 'There', 'fly', 'showcase', NULL);
    INSERT INTO showcases VALUES (1, 2027, 'showcase', 'One', 1, 1, NULL, 1), (2, 2027, 'spring', 'Two', 2, 2, NULL, 1), (3, 2027, 'fall', 'Three', 2, 3, NULL, 4);`);
  b.put("db/index.sqlite3", readFileSync(index)); for (const name of [one, two, theirs]) b.put(`db/${name}.sqlite3`, readFileSync(event), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  // What a host has to reach the admin's machine through, so that it can be cut off.
  const through = {}; p.cut = new Set();
  for (const h of ["a", "b", "c"]) { const open = new Set(), s = createServer(c => { if (p.cut.has(h)) return c.destroy(); const o = connect(ports.admin, "127.0.0.1"); open.add(c).add(o); for (const x of [c, o]) x.on("error", () => { }).on("close", () => { c.destroy(); o.destroy(); open.delete(x); }); c.pipe(o); o.pipe(c); }); await new Promise(done => s.listen(0, "127.0.0.1", done)); s.unref(); through[h] = { port: s.address().port, off() { p.cut.add(h); open.forEach(c => c.destroy()); } }; }
  p.off = h => through[h].off();
  p.start = async (who, more = {}) => {
    const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|HOST$|ADMIN_)/.test(k))), volume = `${dir}/${who}`;
    const s = spawn(process.env.MOON_RIVER || repo + "bin/moon-river", who === "admin" ? ["--admin"] : ["--no-login"], { cwd: repo, env: { ...clean, PORT: ports[who], LOG: "problems", RAILS_DB_VOLUME: volume, BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url, ADMIN_KEY: KEY, RETRY_AFTER: 50, LOOK_AGAIN_AFTER: 100,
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
  p.move = (...args) => new Promise(done => execFile(repo + "bin/move", args, { env: { ...process.env, ADMIN_URL: `http://127.0.0.1:${ports.admin}`, ADMIN_KEY: KEY }, encoding: "utf8" }, (e, out, err) => done(`${e?.code ?? 0} ${(out + err).trim()}`)));
  p.ask = async (method, at, key = KEY) => { const r = await fetch(`http://127.0.0.1:${ports.admin}${at}`, { method, headers: { Authorization: `Bearer ${key}` } }); return { status: r.status, ...await r.json() }; };
  p.said = async name => (await p.ask("GET", `/events/${name}`)).events[0]; p.owner = async name => { const s = await p.said(name); return s.to ? `${s.owner} to ${s.to}` : s.owner; };
  p.kept = key => { const f = dir + "/look.sqlite3"; writeFileSync(f, b.files.get(key).body); return sql(f, "SELECT current_heat FROM events"); };
  p.end = async () => { await Promise.all(["a", "b", "c", "admin"].map(h => p[h]?.exitCode === null && p[h].signalCode === null && p[h].stop("SIGKILL"))); await b.close(); };
  p.all = async (more = {}) => { await p.start("admin"); await Promise.all(["a", "b", "c"].map(h => p.start(h, more))); await soon(async () => Object.values((await p.ask("GET", "/events")).hosts).every(h => h.heard !== null) && (await Promise.all(["a", "b", "c"].map(h => p[h].look(one)))).every(r => r.status !== 503)); };
  return p;
};
const copies = p => p.cloud.copies(one).map(k => k.replace(/^history\/[^/]+\//, "").replace(/\/0+/, "/").replace(".sqlite3", "")).sort((x, y) => parseInt(x) - parseInt(y)).join(" ");

const usual = async () => {
  const p = await place("usual"); await p.all();
  is("a host starts with what the index says", `${await p.a.is("ok", "events")}, ${await p.b.is("ok", "events")}`, "200 true 2, 200 true 0");
  is("one that's asked for elsewhere is sent to where it is", (({ status, to }) => `${status} ${to}`)(await p.b.look(one, "/heats?x=1")), `307 http://127.0.0.1:${p.a.port}${path(one)}/heats?x=1`);
  is("but a form isn't", await p.b.heat(one, 3), 503);
  is("showcase's are a trial's, everywhere", `${/This is a trial/.test((await p.b.look(theirs)).text)} ${/This is a trial/.test((await p.a.look(one)).text)}`, "true false");
  is("without the key nothing's said or done", `${(await p.ask("GET", "/events", "x")).status} ${(await p.ask("POST", `/events/${one}/move?to=b`, "")).status} ${(await p.ask("GET", "/hosts?host=a", KEY + "x")).status} ${await p.owner(one)}`, "401 401 401 a");
  is("what can't be moved", [await p.move("2027/nothing", "b"), await p.move(one, "iad"), await p.move(one, "a"), await p.move(theirs, "a"), await p.move(one, "cancel")].join("; "), "1 there's no such event (409); 1 there's no such host (409); 1 it's there already (409); 1 it's showcase's, which can't hand it over yet (409); 1 it isn't being moved (409)");
  is("one that never changed moves as it was", `${await p.move("2027/beta/spring", "b")} ${p.cloud.puts().length} ${await p.b.heat(two, 4)} ${await p.a.heat(two, 5)}`, "0 2027-beta-spring: b has it 0 204 503");
  await p.a.heat(one, 5); const f = p.dir + "/before.sqlite3"; copyFileSync(`${p.dir}/a/${one}.sqlite3`, f);
  const page = new WebSocket(`ws://127.0.0.1:${p.a.port}${path(one)}/cable`); let left = false; page.onclose = () => { left = true; }; await new Promise(done => { page.onopen = () => { page.send(JSON.stringify({ type: "subscribe", stream: `current-heat-${one}` })); }; page.onmessage = done; });
  is("one that did moves with its changes", `${await p.move(one, "b")} ${p.here("b", one)} ${differences(f, `${p.dir}/b/${one}.sqlite3`).length}`, "0 2027-alpha: b has it 5 0");
  is("the pages that were open on it are let go", await soon(() => left), true);
  is("the host it left sends people there, and takes nothing", `${(await p.a.look(one)).to === `http://127.0.0.1:${p.b.port}${path(one)}/public/counter`} ${await p.a.heat(one, 6)} ${await p.b.heat(one, 7)}`, "true 503 204");
  is("on to a third, and back", `${await p.move(one, "c")}, ${await p.c.heat(one, 8)}, ${await p.move(one, "a")}, ${await p.a.heat(one, 9)} ${p.here("a", one)}`, "0 2027-alpha: c has it, 204, 0 2027-alpha: a has it, 204 9");
  is("each turn has a folder", copies(p).replace(/\b\d+-/g, "N-"), "N-a/1 N-b/1 N-c/1"); is("and no copy was ever replaced", p.cloud.log.some(l => l.startsWith("REPLACED")), false);
  // A form that's still coming in when it's closed.
  const slow = connect(p.a.port, "127.0.0.1"); slow.write(`POST ${path(one)}/event/start_heat HTTP/1.1\r\nHost: x\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 7\r\n\r\nhea`); await sleep(100);
  const moving = p.move(one, "b"); await soon(async () => await p.owner(one) === "a to b"); await sleep(150); const waits = `${await p.owner(one)} ${await p.a.heat(one, 50)} ${(await p.a.look(one)).status} ${(await p.b.look(one)).status}`; const said = new Promise(done => slow.once("data", d => done(String(d).slice(9, 12)))); slow.write("t=21");
  is("while someone's change is on its way it waits, takes no others, and can be looked at", waits, "a to b 503 200 503"); is("and then that's in it", `${await said} ${await moving} ${p.here("b", one)}`, "204 0 2027-alpha: b has it 21"); slow.destroy();
  // The cloud doesn't answer for one of them.
  await p.b.heat(one, 22); await p.b.heat(two, 23); p.cloud.faults = ["hang"]; await p.ask("POST", `/events/${one}/move?to=c`); await soon(() => !p.cloud.faults.length);
  is("one that has to wait doesn't hold up another", `${await p.move(two, "c")} ${p.here("c", two)} ${await p.owner(one)}`, "0 2027-beta-spring: c has it 23 b to c");
  await sleep(1100); await p.move(two, "a"); is("that hosts wait for news isn't a problem, or worth a line", /\/hosts|took/.test(p.admin.said), false);
  is("the admin's machine is healthy", await p.admin.is("ok", "events", "moving", "late"), "200 true 3 1 0");
  await p.end();
};
const away = async () => {
  const p = await place("away"); await p.all({ SEND_AFTER: 200 });
  await p.a.heat(one, 11); await soon(() => copies(p).includes("1-a/1")); await p.b.stop("SIGKILL");
  await p.ask("POST", `/events/${one}/move?to=b`); await soon(async () => (await p.said(one)).last); is("moved to a host that's just gone, it waits, and can be looked at", `${await p.owner(one)} ${(await p.a.look(one)).status} ${await p.a.heat(one, 12)}`, "a to b 200 503");
  is("until that's cancelled", `${await p.move(one, "cancel")} ${await soon(async () => await p.a.heat(one, 13) === 204)}`, "0 2027-alpha: a has it true");
  await p.start("b", { SEND_AFTER: 200 }); is("what it began to load then isn't used", `${await soon(async () => (await p.b.look(one)).status === 307)} ${await p.move(one, "b")} ${p.here("b", one)}`, "true 0 2027-alpha: b has it 13");
  // The host is gone, with a change that nobody else has.
  await p.b.heat(one, 14); await soon(() => p.kept(p.cloud.copies(one).at(-1)) === "14"); await p.b.stop("SIGKILL"); await p.start("b", { SEND_AFTER: 60_000 }); await soon(async () => await p.b.heat(one, 15) === 204); await p.b.stop("SIGKILL");
  await p.ask("POST", `/events/${one}/move?to=a`); await sleep(200); is("a host that's gone can't close it", await p.owner(one), "b to a");
  is("so it's taken by force, from the last copy there is", `${await p.move(one, "force")} ${p.here("a", one)} ${await p.a.heat(one, 16)}`, "0 2027-alpha: a has it 14 204"); is("(nothing's wrong yet)", await p.admin.is("ok", "late"), "200 true 0");
  await p.start("b", { SEND_AFTER: 60_000 }); is("back again, it's told, and what it had is sent and told of", `${await soon(async () => await p.admin.is("ok", "late") === "503 false 1")} ${await p.b.heat(one, 17)} ${/late: history\/2027-alpha\/\d+-b\/000002/.test(await p.move())} ${p.kept((await p.ask("GET", "/events")).late[0])}`, "true 503 true 15");
  is("the event isn't changed by that", p.here("a", one), "16"); await p.admin.stop("SIGKILL"); await p.start("admin"); is("nor is it forgotten", await soon(async () => await p.admin.is("ok", "late") === "503 false 1"), true);
  await p.move(one, "seen"); await sleep(300); is("until someone says that they've looked", await p.admin.is("ok", "late"), "200 true 0");
  // Cut off from the admin's machine, and not from people.
  await p.a.heat(one, 18); await soon(() => p.kept(p.cloud.copies(one).filter(k => k.includes("-a/")).at(-1)) === "18"); p.off("a"); await p.ask("POST", `/events/${one}/move?to=c&forced=1`); await soon(async () => await p.owner(one) === "c");
  is("a host that's cut off goes on, and so does the new one", `${await p.a.heat(one, 19)} ${await p.c.heat(one, 20)} ${p.here("c", one)}`, "204 204 20"); p.cut.delete("a");
  is("both are kept, and it's told of", `${await soon(async () => await p.admin.is("late") === "503 1")} ${p.kept((await p.ask("GET", "/events")).late[0])} ${await p.a.heat(one, 21)} ${p.here("c", one)}`, "true 19 503 20");
  // It comes back to a host that still has changes of its own from before, which it couldn't send.
  await p.move(one, "seen"); await p.move(one, "b"); await p.b.heat(one, 41); p.off("b"); await p.move(one, "a", "force"); p.cloud.faults = Array(400).fill("refuse"); p.cut.delete("b");
  await p.ask("POST", `/events/${one}/move?to=b`); await soon(async () => (await p.said(one)).last); await sleep(300); is("what a host has of an earlier turn isn't written over", `${await p.owner(one)} ${p.here("b", one)}`, "a to b 41"); p.cloud.faults = [];
  is("until it's sent, and told of", `${await soon(async () => await p.owner(one) === "b" && await p.b.heat(one, 42) === 204)} ${await soon(async () => (await p.ask("GET", "/events")).late.length === 1)} ${p.kept((await p.ask("GET", "/events")).late[0])} ${p.here("b", one)}`, "true true 41 42");
  // Its next copy would be a minute off.
  await p.move(one, "seen"); p.off("b"); await p.b.heat(one, 43); await p.move(one, "c", "force"); p.cut.delete("b"); is("what's left on a host that it was taken from is sent as soon as that hears", `${await soon(async () => (await p.ask("GET", "/events")).late.length === 1, 5000)} ${p.kept((await p.ask("GET", "/events")).late[0] ?? p.cloud.copies(one)[0])}`, "true 43");
  await p.end();
};
const down = async () => {
  const p = await place("down"); await p.all(); const song = "abcdefghij0123456789abcdefgh";
  await p.move(one, "b"); await p.admin.stop("SIGKILL"); await p.b.heat(one, 31); await p.b.stop("SIGTERM"); await p.start("b"); await p.a.stop("SIGKILL"); await p.start("a");
  is("while the admin's machine is away, hosts go on with what they were told, also after a restart", `${await p.b.heat(one, 32)} ${await p.a.heat(one, 33)} ${await p.a.heat(two, 33)}`, "204 503 204");
  await p.start("admin"); await soon(async () => Object.values((await p.ask("GET", "/events")).hosts).filter(h => h.heard !== null).length === 3); is("it's back, and knows", `${await p.owner(one)} ${await p.move(one, "c")} ${p.here("c", one)}`, "b 0 2027-alpha: c has it 32");
  // A disk that's lost.
  await p.c.heat(one, 34); await p.c.stop("SIGTERM"); rmSync(p.dir + "/c", { recursive: true }); await p.start("c"); is("a new disk has its events again", `${await soon(async () => (await p.c.look(one)).status === 200)} ${p.here("c", one)}`, "true 34");
  // An admin's machine that gives an old answer after a newer one.
  const said = (version, owner) => ({ name: one, version, owner, turn: 1, from: `db/${one}.sqlite3`, to: "", next: 0, forced: false, last: "" }), answers = [{ version: 5, addresses: {}, events: [said(5, "a")] }, { version: 6, addresses: {}, events: [said(3, "b")] }]; let given = 0;
  const odd = await place("odd"), it = createHttp((q, r) => { const a = answers[given++]; if (a) r.end(JSON.stringify(a)); }); await new Promise(done => it.listen(0, "127.0.0.1", done)); it.unref();
  await odd.start("a", { ADMIN_URL: `http://127.0.0.1:${it.address().port}` }); await soon(() => given === 3); is("an old answer isn't believed", `${given} ${await odd.a.heat(one, 2)}`, "3 204"); await odd.end();
  const fresh = await place("fresh"); await fresh.start("a"); is("a host that was never told who has an event doesn't guess", `${(await fresh.a.look(one)).status} ${await fresh.a.heat(one, 2)}`, "503 503"); await fresh.end();
  // Songs that are only on the disk of the host that it's on.
  await p.a.stop("SIGTERM"); mkdirSync(`${p.dir}/songs/ab/cd`, { recursive: true }); writeFileSync(`${p.dir}/songs/ab/cd/${song}`, "a song"); const f = `${p.dir}/a/${two}.sqlite3`;
  sql(f, `INSERT INTO active_storage_blobs (id, key, filename, content_type, service_name, byte_size, checksum, created_at) VALUES (9001, '${song}', 'a.mp3', 'audio/mpeg', 'local', 6, 'x', 0); INSERT INTO active_storage_attachments (id, name, record_type, record_id, blob_id, created_at) VALUES (9001, 'song_file', 'Solo', 1, 9001, 0)`);
  await p.start("a", { RAILS_STORAGE: p.dir + "/songs" }); p.cloud.faults = ["refuse"]; is("its songs go first", `${await p.move(two, "b")} ${p.cloud.files.get(song)?.body} ${sql(`${p.dir}/b/${two}.sqlite3`, "SELECT service_name FROM active_storage_blobs WHERE id = 9001")}`, "0 2027-beta-spring: b has it a song tigris");
  await p.end();
  // Put back to how it was before, its decisions would be taken for old ones.
  const q = await place("older"); await q.all(); await q.admin.stop("SIGTERM"); copyFileSync(q.dir + "/admin/moving.sqlite3", q.dir + "/kept"); await q.start("admin"); await soon(async () => Object.values((await q.ask("GET", "/events")).hosts).every(h => h.heard !== null)); await q.move(one, "b"); await q.admin.stop("SIGTERM"); copyFileSync(q.dir + "/kept", q.dir + "/admin/moving.sqlite3"); await q.start("admin");
  is("a host sees that the admin's machine has forgotten something", await soon(() => /it has decided 3 times, and this host knows of 6/.test(q.b.said)), true); is("and goes on", await q.b.heat(one, 3), 204); await q.end();
};
// Someone changes an event all the time while it's moved about.
const busy = async () => {
  const p = await place("busy"); await p.all(); let n = 100, last, going = true, refused = 0, longest = 0, since = 0, at = "a";
  const writer = (async () => { while (going) { n++; let ok = false; for (const h of [at, "a", "b", "c"]) if (await p[h].heat(one, n) === 204) { last = String(n); at = h; ok = true; break; } if (ok) { if (since) longest = Math.max(longest, Date.now() - since); since = 0; } else { refused++; since ||= Date.now(); } } })();
  const readers = ["a", "b", "c"].map(async h => { while (going) await p[h].look(one, "/heats"); }), hosts = ["b", "c", "a"]; let moved = 0;
  for (let i = 0; i < 15; i++) if ((await p.move(one, hosts[i % 3])).startsWith("0 ")) moved++; going = false; await Promise.all([writer, ...readers]);
  is(`moved 15 times while it was changed ${n - 100 - refused} times (${refused} tries weren't taken, for ${longest} ms at most): the last change is there`, `${moved} ${p.here(await p.owner(one), one) === last} ${await p.admin.is("ok", "late")}`, "15 true 200 true 0");
  await p.end();
};
// Moves, changes, faults, programs that end at once and disks that are lost, in no order. Nothing's forced, so nothing that was answered for is lost, unless it was with a disk before it was sent.
const chaos = async seed => {
  const p = await place("chaos" + seed), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)], quick = { SEND_AFTER: 40, RETRY_AFTER: 20 }; await p.all(quick);
  let n = 100, possible = ["1"], ends = 0, disks = 0, asked = 0; const names = ["a", "b", "c"], ready = h => soon(async () => (await p[h].look(one)).status !== 503 || (await p.said(one)).to, 3000);
  for (let i = 0; i < 110; i++) {
    const what = random(), h = pick(names);
    if (what < 0.5) { n++; for (const h of names) { const status = await p[h].heat(one, n); if (status === 204) { possible = [String(n)]; break; } if (status === "none") possible.push(String(n)); } }
    else if (what < 0.64) { asked++; await p.ask("POST", `/events/${one}/move?to=${h}`); }
    else if (what < 0.67) await p.ask("POST", `/events/${one}/cancel`);
    else if (what < 0.77) p.cloud.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.87) { ends++; await p[h].stop(pick(["SIGKILL", "SIGTERM"])); await p.start(h, quick); }
    else if (what < 0.9) { ends++; await p.admin.stop("SIGKILL"); await p.start("admin"); }
    else if (what < 0.94) { p.cloud.faults = []; if (await soon(async () => await p[h].is("unsent") === "200 0", 2000)) { disks++; await p[h].stop("SIGKILL"); rmSync(`${p.dir}/${h}`, { recursive: true }); await p.start(h, quick); } }
    else await sleep(random() * 120);
  }
  p.cloud.faults = []; const settled = await soon(async () => !(await p.said(one)).to, 10_000), owner = await p.owner(one); await soon(async () => (await p[owner]?.look(one))?.status === 200);
  const open = (await Promise.all(names.map(h => p[h].look(one)))).filter(r => r.status === 200).length;
  is(`${n - 100} changes, ${asked} moves asked for (${(await p.said(one)).turn > 1 ? "some" : "none"} done), ${ends} ends and ${disks} disks lost: the last change is there, in one place`, `${settled} ${possible.includes(p.here(owner, one))} ${open} ${p.cloud.log.some(l => l.startsWith("REPLACED"))} ${await p.admin.is("ok")}`, "true true 1 false 200 true");
  await p.end();
};
await Promise.all([usual(), away(), down(), busy()]); await Promise.all([1, 2, 3, 4].map(chaos));
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
