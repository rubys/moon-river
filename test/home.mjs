// Copies of events in the cloud, from a server: what's sent and when, that no change is lost and no copy replaced, whatever
// goes wrong, and what it says of its health. The cloud is made up (bucket.mjs).
//   node home.mjs DATABASE      works on copies
import { execFileSync, spawn } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { connect } from "node:net"; import { tmpdir } from "node:os";
import { differences } from "../object/event.mjs"; import { bucket } from "./bucket.mjs";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2]; if (!given) { console.log("usage: node home.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-home-"), servers = new Set(); let bad = 0, next = +(process.env.PORTS || 5260);
process.on("exit", () => { servers.forEach(s => s.kill("SIGKILL")); if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
setTimeout(() => { console.log("FAIL took more than 90 s"); process.exit(1); }, 90_000).unref();
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
const sleep = ms => new Promise(r => setTimeout(r, ms)), soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(15); } return false; };
const event = run + "/event.sqlite3"; copyFileSync(given, event); sql(event, "UPDATE events SET current_heat = 1");
sql(run + "/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
  CREATE TABLE hosts (id integer, key varchar, name varchar, kind varchar, app varchar);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar, host_id integer);
  INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en_US', NULL, NULL, 0, 40, -80), (2, 'beta', 'Beta', NULL, NULL, NULL, NULL, 0, NULL, NULL);
  INSERT INTO hosts VALUES (1, 'here', 'Here', 'fly', 'moon-river'), (2, 'iad', 'There', 'fly', 'showcase');
  INSERT INTO showcases VALUES (1, 2027, 'showcase', 'One', 1, 1, NULL, 1), (2, 2027, 'spring', 'Two', 2, 2, NULL, 1), (3, 2027, 'fall', 'Three', 2, 3, NULL, 2), (4, 2028, 'showcase', 'Four', 1, 4, NULL, NULL);`);
const all = ["2027-alpha", "2027-beta-spring", "2027-beta-fall", "2028-alpha"], path = name => "/" + name.replace(/^(\d+)-(\w+)-?/, "$1/$2/").replace(/\/$/, "");
/** A bucket with every event in it, and a server of them. */
const place = async (label, env = {}) => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket();
  b.put("db/index.sqlite3", readFileSync(run + "/index.sqlite3"));
  for (const name of all) b.put(`db/${name}.sqlite3`, readFileSync(event), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  const start = async (more = {}, how = ["--no-login"]) => {
    const port = next++, clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|HOST$|WEBHOOK)/.test(k)));
    const s = spawn(process.env.MOON_RIVER || repo + "bin/moon-river", how, { cwd: repo, env: { ...clean, PORT: port, LOG: "problems", EVENTS_FROM: "cloud", RAILS_DB_VOLUME: dir + "/volume", BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url,
      HOST: "here", SEND_AFTER: 200, LATE_AFTER: 1000, RETRY_AFTER: 50, ...env, ...more } });
    servers.add(s); s.said = ""; s.stdout.on("data", d => s.said += d); s.stderr.on("data", d => s.said += d); s.ended = new Promise(done => s.on("exit", code => { servers.delete(s); done(code); }));
    if (!await soon(() => /on http/.test(s.said) || s.exitCode !== null) || s.exitCode !== null) { s.failed = true; return s; }
    s.port = port;
    s.get = (name, page = "/public/counter") => fetch(`http://127.0.0.1:${port}${path(name)}${page}`).then(async r => ({ status: r.status, text: await r.text() }));
    s.heat = (name, n) => fetch(`http://127.0.0.1:${port}${path(name)}/event/start_heat`, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
    s.health = async () => { const r = await fetch(`http://127.0.0.1:${port}/health`); return { status: r.status, text: await r.text() }; };
    s.is = async (...what) => { const { status, text } = await s.health(), said = JSON.parse(text); return [status, ...what.map(w => said[w])].join(" "); };
    s.stop = signal => { s.kill(signal); return s.ended; };
    return s;
  };
  const heat = file => existsSync(file) ? sql(file, "SELECT current_heat FROM events") : "nothing";
  const kept = key => { if (!b.files.has(key)) return "nothing"; const f = `${dir}/look.sqlite3`; writeFileSync(f, b.files.get(key).body); return heat(f); };
  return { dir, b, start, kept, last: name => kept(b.copies(name).at(-1)), volume: name => `${dir}/volume/${name}.sqlite3`, here: name => heat(`${dir}/volume/${name}.sqlite3`), empty: () => rmSync(dir + "/volume", { recursive: true }), puts: b.puts };
};
const [one, two, theirs] = all;

const copy = (name, n) => `history/${name}/1-here/${String(n).padStart(6, "0")}.sqlite3`;

const trial = async () => {
  const p = await place("trial"), s = await p.start({ HOST: "" });
  is("a trial: what's changed is saved here", `${await s.heat(one, 7)} ${p.here(one)}`, "204 7");
  await sleep(600); is("it's healthy, with nothing to send", await s.is("ok", "events"), "200 true "); await s.stop("SIGTERM");
  is("and never sent, even when it stops", p.puts().length, 0);
  const wrong = await p.start({ HOST: "nowhere" }); is("a host that the index doesn't have", `${wrong.failed} ${/no such host/.test(wrong.said)}`, "true true");
  const other = await p.start({ HOST: "iad" }); is("one that's showcase's", other.failed, true);
  const folder = await p.start({ EVENTS_FROM: p.dir + "/volume" }); is("events that aren't from the cloud", folder.failed, true);
  await p.b.close();
};
const usual = async () => {
  const p = await place("usual"); let s = await p.start();
  is("looking changes nothing", `${(await s.get(one)).status} ${(await s.get(one, "/heats")).status} ${(await s.get(theirs)).status}`, "200 200 200");
  is("its own events don't say that they're a trial, and others do", `${/This is a trial/.test((await s.get(one)).text)} ${/This is a trial/.test((await s.get(theirs)).text)}`, "false true");
  await sleep(500); is("so nothing is sent, and that's no problem", `${p.puts().length} ${await s.is("ok", "events", "unsent", "oldest")}`, "0 200 true 2 0 0");
  await s.heat(one, 5); await s.heat(theirs, 5); is("a change waits for a while", `${p.puts().length} ${await s.is("ok", "unsent")}`, "0 200 true 1");
  is("then there's a copy of it, as it is here", `${await soon(() => p.last(one) === "5")} ${p.b.copies(one)} ${differences(p.volume(one), (writeFileSync(p.dir + "/sent.sqlite3", p.b.files.get(copy(one, 1)).body), p.dir + "/sent.sqlite3")).length}`, `true ${copy(one, 1)} 0`);
  await soon(async () => await s.is("unsent") === "200 0"); is("and nothing's left to send", await s.is("ok", "unsent", "oldest"), "200 true 0 0");
  for (let i = 0; i < 8; i++) { await s.heat(one, 10 + i); await sleep(150); }
  await soon(() => p.last(one) === "17"); const all = p.b.copies(one);
  is("many changes are a few copies, one after another", `${all.length > 2 && all.length < 8} ${all.every((k, i) => k === copy(one, i + 1))} ${p.kept(all[0])} ${p.kept(all.at(-1))}`, "true true 5 17");
  await sleep(500); is("then no more", p.b.copies(one).length, all.length);
  is("the event that it began from is as it was, and so is one that's another host's", `${p.kept(`db/${one}.sqlite3`)} ${p.puts().some(l => l.includes(theirs) || l.includes("db/"))}`, "1 false");
  await s.heat(two, 3); is("told to stop, it sends what's left first", `${await s.stop("SIGTERM")} ${p.last(two)} ${/everything is in the cloud/.test(s.said)}`, `${s.exitCode} 3 true`);
  // More copies than are listed at once.
  p.empty(); p.b.most = 2; s = await p.start(); await s.get(one); await s.get(two); is("a new machine starts from the last copies", `${p.here(one)} ${p.here(two)}`, "17 3");
  await s.heat(one, 18); await soon(() => p.last(one) === "18"); is("and goes on from there", `${p.b.copies(one).at(-1)} ${await s.is("doubts")}`, `${copy(one, all.length + 1)} 200 0`);
  const { text } = await s.health(); is("what it says of its health has no names", /alpha|beta|2027/.test(text), false);
  await s.stop("SIGTERM"); is("no copy was ever replaced", p.b.log.some(l => l.startsWith("REPLACED")), false); await p.b.close();
};
const wrong = async () => {
  const p = await place("wrong"); let s = await p.start();
  p.b.faults = ["refuse", "drop", "refuse"]; await s.heat(one, 21); is("if the cloud fails, it's tried again until it works", await soon(() => p.last(one) === "21"), true);
  p.b.faults = ["lose"]; await s.heat(one, 22); await soon(() => p.b.copies(one).length === 3); await sleep(100);
  is("if the answer's lost, there's one more copy, and no doubt", `${p.b.copies(one).map(p.kept)} ${await s.is("ok", "doubts")}`, "21,22,22 200 true 0");
  p.b.faults = Array(200).fill("refuse"); await s.heat(one, 23); await s.heat(two, 23); await soon(async () => await s.is("overdue") === "503 2");
  is("if it goes on failing, it's not healthy", (await s.is("ok", "unsent", "overdue")), "503 false 2 2"); is("and says for how long", JSON.parse((await s.health()).text).oldest >= 1, true);
  p.b.faults = []; await soon(() => p.last(one) === "23" && p.last(two) === "23"); is("until it works", `${await soon(async () => (await s.health()).status === 200)} ${await s.is("ok", "unsent", "overdue")}`, "true 200 true 0 0");
  p.b.faults = ["slow"]; await s.heat(two, 24); await soon(() => p.last(two) === "24"); await s.heat(two, 25); is("what changes while it's being sent is sent too", await soon(() => p.last(two) === "25"), true);
  // Something else that is this host too.
  const f = p.dir + "/other.sqlite3"; writeFileSync(f, p.b.files.get(copy(one, 4)).body); sql(f, "UPDATE events SET current_heat = 99"); p.b.put(copy(one, 5), readFileSync(f), { "x-amz-meta-writer": "someone" }); p.b.put(copy(one, 6), readFileSync(f), { "x-amz-meta-writer": "someone" });
  await s.heat(one, 24); await soon(() => p.b.copies(one).length === 7); await soon(async () => await s.is("unsent") === "503 0");
  is("a copy that something else sent isn't replaced, both are kept, and it's not healthy", `${p.b.copies(one).slice(4).map(p.kept)} ${await s.is("ok", "doubts")} ${/didn't send it/.test(s.said)}`, "99,99,24 503 false 1 true");
  await s.stop("SIGTERM"); s = await p.start(); is("which isn't forgotten", await s.is("doubts"), "503 1"); await s.stop("SIGTERM"); await p.b.close();
};
const lost = async () => {
  const p = await place("lost"); let s = await p.start({ SEND_AFTER: 60_000 });
  await s.heat(one, 31); await s.stop("SIGKILL"); is("a machine that ends at once hasn't sent it", p.puts().length, 0);
  s = await p.start({ SEND_AFTER: 5000 }); is("but does when it's back, without being asked or waiting again", await soon(() => p.last(one) === "31", 3000), true); await s.stop("SIGTERM"); s = await p.start();
  // Told to stop in the middle of sending.
  p.b.faults = ["hang"]; await s.heat(one, 32); await soon(() => p.b.log.some(l => l.includes("hangs"))); await s.stop("SIGTERM");
  is("stopped while it's sending, it sends that again before it ends", p.last(one), "32");
  // One that's still coming in while an earlier change is sent, and then the machine ends at once.
  s = await p.start({ SEND_AFTER: 400 }); await s.heat(one, 33); const slow = connect(s.port, "127.0.0.1"), many = p.puts().length;
  slow.write(`POST ${path(one)}/event/start_heat HTTP/1.1\r\nHost: x\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 7\r\n\r\nhea`);
  await soon(() => p.puts().length >= many + 1); await sleep(50); slow.write("t=34"); await new Promise(done => slow.once("data", done)); await s.stop("SIGKILL"); slow.destroy();
  is("(what came in last wasn't sent)", p.last(one), "33");
  s = await p.start(); is("a change that was on its way in while another was sent is sent later", await soon(() => p.last(one) === "34"), true);
  await s.stop("SIGKILL"); const n = p.puts().length; s = await p.start(); await s.get(one); await sleep(500); is("what was sent isn't sent again", p.puts().length, n);
  const noted = () => JSON.parse(readFileSync(`${p.dir}/volume/home/${one}.json`)).since > 0, before = noted(), part = connect(s.port, "127.0.0.1"); part.write(`POST ${path(one)}/event/start_heat HTTP/1.1\r\nHost: x\r\nContent-Length: 7\r\n\r\nhea`);
  is("what may change an event is noted before it's done", `${before} ${await soon(noted, 2000)}`, "false true"); part.destroy();
  // Its disk is lost, just after a copy whose answer was too.
  p.b.faults = ["lose"]; await s.heat(one, 35); await soon(() => p.b.log.some(l => l.includes("lost"))); await s.stop("SIGKILL"); p.empty(); s = await p.start(); await s.get(one); is("a new disk has what was last stored", p.here(one), "35");
  await s.stop("SIGTERM"); await p.b.close();
};
// Changes, faults, machines that end at once, and disks that are lost, in no order: what was answered for is there in the end, unless it was lost with a disk before it was sent.
const chaos = async seed => {
  const p = await place("chaos" + seed), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)], last = {}, quick = { SEND_AFTER: 40, RETRY_AFTER: 20 }; let s = await p.start(quick), n = 100, kills = 0, disks = 0;
  for (let i = 0; i < 90; i++) {
    const what = random(), name = pick([one, two]);
    if (what < 0.6) { const heat = ++n; if (await s.heat(name, heat) === 204) last[name] = String(heat); }
    else if (what < 0.82) p.b.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.88) { kills++; await s.stop(pick(["SIGKILL", "SIGTERM"])); s = await p.start(quick); }
    else if (what < 0.91) { disks++; p.b.faults = []; await soon(async () => await s.is("unsent") === "200 0"); await s.stop("SIGKILL"); p.empty(); s = await p.start(quick); }
    else await sleep(random() * 120);
  }
  p.b.faults = []; await soon(() => [one, two].every(name => p.last(name) === last[name]), 6000);
  is(`${n - 100} changes, ${p.b.log.filter(l => /503|lost|dropped/.test(l)).length} faults, ${kills} ends and ${disks} disks lost: the last of each is there, none was replaced, and there's no doubt`, `${p.last(one)} ${p.last(two)} ${p.b.log.some(l => l.startsWith("REPLACED"))} ${await s.is("doubts")}`, `${last[one]} ${last[two]} false 200 0`);
  await s.stop("SIGTERM"); await p.b.close();
};
// A disk that stays has the index from before.
const index = async () => {
  const p = await place("index"); let s = await p.start(); is("an event that isn't in the index yet", (await s.get("2029-alpha")).status, 404); await s.heat(one, 6); await s.stop("SIGTERM");
  const newer = p.dir + "/newer.sqlite3"; copyFileSync(run + "/index.sqlite3", newer); sql(newer, "INSERT INTO showcases VALUES (5, 2029, 'showcase', 'Five', 1, 5, NULL, 1); DELETE FROM showcases WHERE id = 4");
  const before = p.b.files.get("db/index.sqlite3").body; p.b.put("db/index.sqlite3", readFileSync(newer)); p.b.put("db/2029-alpha.sqlite3", readFileSync(event));
  s = await p.start(); is("is there after the next start, one that's gone from it isn't, and what's here stays", `${(await s.get("2029-alpha")).status} ${(await s.get("2028-alpha")).status} ${p.here(one)}`, "200 404 6"); await s.stop("SIGTERM");
  s = await p.start({ AWS_ENDPOINT_URL_S3: "http://127.0.0.1:9" }); is("if the cloud can't be reached it starts with the one it has, and says so", `${(await s.get("2029-alpha")).status} ${(await s.get(one)).status} ${/the index can't be fetched/.test(s.said)}`, "200 200 true"); await s.stop("SIGKILL");
  // Who may sign in, and with which password, is as the index has it now.
  const says = async word => { const f = p.dir + "/who.sqlite3"; copyFileSync(newer, f); sql(f, `INSERT INTO users VALUES (1, 'ann', '${execFileSync("htpasswd", ["-nbm", "ann", word], { encoding: "utf8" }).trim()}', 'Alpha')`); p.b.put("db/index.sqlite3", readFileSync(f)); s = await p.start({}, []); };
  const enter = async word => (await fetch(`http://127.0.0.1:${s.port}${path(one)}/people`, { headers: { Authorization: "Basic " + btoa("ann:" + word), "X-Forwarded-For": "192.0.2.1" } })).status;
  await says("first"); is("someone new may sign in", `${await enter("first")} ${await enter("other")}`, "200 401"); await s.stop("SIGTERM");
  await says("second"); is("a password that's changed is the one that counts", `${await enter("second")} ${await enter("first")}`, "200 401"); await s.stop("SIGTERM");
  p.b.put("db/index.sqlite3", readFileSync(newer)); s = await p.start({}, []); is("and who's gone from it may not", await enter("second"), 401); await s.stop("SIGTERM");
  p.b.put("db/index.sqlite3", Buffer.from("not a database")); s = await p.start(); is("so it does if what comes isn't one", (await s.get("2029-alpha")).status, 200); await s.stop("SIGTERM"); await p.b.close();
};
await Promise.all([index(), trial(), usual(), wrong(), lost()]); await Promise.all([1, 2, 3, 4].map(chaos));
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
