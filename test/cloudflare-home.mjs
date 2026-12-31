// Copies of events in the cloud, from Cloudflare, in its own runtime on this machine. The cloud is made up (bucket.mjs).
//   node cloudflare-home.mjs DATABASE      after bin/build-object; works on copies
import { execFile, execFileSync } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { createServer } from "node:http"; import { tmpdir } from "node:os"; import { gunzipSync } from "node:zlib";
import { differences } from "../object/event.mjs"; import { KEY, run as begin } from "../object/run.mjs"; import { bucket } from "./bucket.mjs";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2]; if (!given) { console.log("usage: node cloudflare-home.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-cloudflare-home-"); let bad = 0;
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
setTimeout(() => { console.log("FAIL took more than 90 s"); process.exit(1); }, 90_000).unref();
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
const sleep = ms => new Promise(r => setTimeout(r, ms)), soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(15); } return false; };
const names = ["2027-alpha", "2027-beta"], [one, two] = names;
for (const name of names) { copyFileSync(given, `${run}/${name}.sqlite3`); sql(`${run}/${name}.sqlite3`, "UPDATE events SET current_heat = 1"); }
const line = `host:${execFileSync("openssl", ["passwd", "-apr1", "-stdin"], { input: "right\n", encoding: "utf8" }).trim()}`;
sql(run + "/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer);
  CREATE TABLE hosts (id integer, key varchar, name varchar, kind varchar, app varchar);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, host_id integer);
  INSERT INTO users VALUES (1, 'host', '${line}', 'index'); INSERT INTO hosts VALUES (1, 'cloudflare', 'Cloudflare', 'cloudflare', 'moon-river'), (2, 'iad', 'There', 'fly', 'showcase');
  INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en_US', NULL, NULL, 0), (2, 'beta', 'Beta', NULL, 'en_US', NULL, NULL, 0);
  INSERT INTO showcases VALUES (1, 2027, 'showcase', 'One', 1, 1), (2, 2027, 'showcase', 'Two', 2, 2);`);
const copy = (name, n) => `history/${name}/1-cloudflare/${String(n).padStart(6, "0")}.sqlite3`;
// The same Worker, but for what goes wrong: `down` lists what doesn't answer, "list" or an event's name. "late": what the list is told next is only heard a second later.
const down = new Set(), said = createServer((q, r) => r.end(JSON.stringify([...down]))); await new Promise(done => said.listen(0, "127.0.0.1", done)); said.unref();
const around = `import worker, { Event as E, Index as I } from './worker.js'; export default worker;
  const down = async () => (await fetch('http://127.0.0.1:${said.address().port}/')).json();
  export class Event extends E {
    async fetch(q) { this.called = JSON.parse(decodeURIComponent(q.headers.get('x-moon-event'))).name; await this.up(); return super.fetch(q); }
    async state() { await this.up(); return super.state(); }
    async up() { if (this.called && (await down()).includes(this.called)) throw new Error('down'); } }
  export class Index extends I { async hear(...a) { const d = await down(); if (d.includes('list')) throw new Error('down'); if (d.includes('late') && !this.late) { this.late = true; await new Promise(r => setTimeout(r, 1000)); } return super.hear(...a); } }`;
const place = async (label, env = {}, module) => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(), p = { b, dir };
  for (const name of names) b.put(`db/${name}.sqlite3`, readFileSync(`${run}/${name}.sqlite3`), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  p.begin = async (more = {}) => { const it = await begin({ BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url, SEND_AFTER: "200", LATE_AFTER: "1000", RETRY_AFTER: "50", ...env, ...more }, 0, dir + "/kept", module); p.url = it.url; p.stop = it.stop; };
  p.tool = (...args) => new Promise(done => execFile(repo + "bin/cloudflare", args, { env: { ...process.env, MOON_RIVER_URL: p.url, MOON_RIVER_KEY: KEY }, encoding: "utf8" }, (e, out, err) => done(`${e?.code ?? 0} ${(out + err).trim()}`)));
  p.heat = (name, n) => fetch(`${p.url}/${name.replace("-", "/")}/event/start_heat`, { method: "POST", headers: { Authorization: "Basic " + Buffer.from("host:right").toString("base64"), "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
  p.kept = key => { if (!b.files.has(key)) return "nothing"; writeFileSync(dir + "/look.sqlite3", b.files.get(key).body); return sql(dir + "/look.sqlite3", "SELECT current_heat FROM events"); };
  p.last = name => p.kept(b.copies(name).at(-1)); p.puts = b.puts; p.state = async name => (await p.tool("list")).split("\n").find(l => l.includes(name)).replace(/.*\/  /, "");
  p.health = async () => { const r = await fetch(p.url + "/health"); return { status: r.status, text: await r.text() }; };
  p.is = async (...what) => { const { status, text } = await p.health(), said = JSON.parse(text); return [status, ...what.map(w => said[w])].join(" "); };
  await p.begin(); return p;
};
const logs = async () => {
  const p = await place("logs", { LOG_AFTER: "300" }), files = () => [...p.b.files.keys()].filter(k => k.startsWith("logs/")).sort(), lines = () => files().flatMap(k => gunzipSync(p.b.files.get(k).body).toString().split("\n").filter(Boolean).map(l => JSON.parse(l)));
  const ask = (page, body, type = "application/x-www-form-urlencoded") => fetch(`${p.url}/2027/alpha${page}`, { method: body === undefined ? "GET" : "POST", redirect: "manual", body, headers: { Authorization: "Basic " + Buffer.from("host:right").toString("base64"), "Content-Type": type } }).then(async r => { await r.text(); return r.status; });
  for (const name of names) await p.tool("load", name.replace("-", "/"), run); await p.heat(one, 2); await p.heat(one, 1); const f = p.dir + "/now.sqlite3"; await p.tool("download", one, f); p.b.put(`db/${one}.sqlite3`, readFileSync(f));
  await sleep(500); is("no log is kept of an event that isn't sent", files().length, 0); await p.tool("home", "2027/alpha", run);
  await p.heat(one, 5); await ask("/studios?token=sesame", new URLSearchParams({ "studio[name]": "Zanzibar & é", password: "sesame" })); await ask("/people");
  is("what may have changed something is in the log", await soon(() => lines().filter(l => l.uri).length >= 2), true); const [heat, form] = lines().filter(l => l.uri);
  is("as from a server", `${heat.method} ${heat.uri} ${heat.sent} ${heat.status} ${heat.remote_user} ${heat.tenant} ${heat.order < form.order} ${/^\d{16}$/.test(heat.order)}`, `POST /2027/alpha/event/start_heat heat=5 204 host ${one} true true`);
  is("but for what's secret", `${form.uri} ${form.sent} ${form.left_out}`, "/2027/alpha/studios?token=- studio%5Bname%5D=Zanzibar%20%26%20%C3%A9&password=- what's secret");
  is("a copy says which of that it has", await soon(() => lines().some(l => l.copy === copy(one, 1) && l.order > heat.order)), true);
  await sleep(700); const { length } = files(); await sleep(700); is("then it's quiet", files().length, length); rmSync(f); await p.tool("download", one, f); is("the event has none of it", execFileSync("sqlite3", [f, ".dump"], { encoding: "utf8", maxBuffer: 1e8 }).includes("heat=5"), false);
  // (A copy is sent first, so what goes wrong comes to that too.)
  p.b.faults = ["refuse", "lose", "refuse", "drop", "lose"]; for (let n = 11; n < 17; n++) { await p.heat(one, n); await sleep(120); } const heats = () => lines().filter(l => l.uri?.endsWith("/start_heat")).map(l => l.sent.slice(5)).join();
  is("whatever goes wrong, each line is there once", `${await soon(() => heats().endsWith("16"))} ${heats()}`, "true 5,11,12,13,14,15,16");
  // The same, when it's the log that isn't taken, and with changes that come while it's sent.
  p.b.log_faults = ["refuse", "lose"]; await p.heat(one, 17); await soon(() => heats().endsWith("17")); await sleep(700); p.b.log_faults = ["slow"]; await p.heat(one, 170); await soon(() => !p.b.log_faults.length); await p.heat(one, 18); is("and if it's only the log", `${await soon(() => heats().endsWith("18"))} ${heats()}`, "true 5,11,12,13,14,15,16,17,170,18");
  const had = p.b.copies(one).length; await sleep(700); p.b.faults = ["slow"]; await p.heat(one, 19); await soon(() => p.b.copies(one).length > had && !p.b.faults.length); await p.heat(one, 20);
  is("a change that comes while a copy is sent is after it", await soon(() => { const c = lines().find(l => l.copy === p.b.copies(one)[had]), h = lines().find(l => l.sent === "heat=20"); return c && h && c.order < h.order; }), true); await soon(() => heats().endsWith("20"));
  await p.heat(one, 21); await p.stop(); await p.begin(); await ask("/people"); is("also if it stops first", `${await soon(() => heats().endsWith("21"))} ${heats()}`, "true 5,11,12,13,14,15,16,17,170,18,19,20,21"); is("no file was put in the place of another", p.b.log.some(l => l.startsWith("REPLACED")), false); await p.stop(); await p.b.close();
};
const usual = async () => {
  const p = await place("usual"); for (const name of names) await p.tool("load", name.replace("-", "/"), run);
  await p.heat(one, 2); await sleep(500); is("until it's said to be on Cloudflare, nothing is sent", `${p.puts().length} ${await p.state(one)} ${await p.is("ok", "events", "unsent")}`, "0 never sent 200 true 0 0");
  is("one that the index has elsewhere can't be", /^1 .*isn't to be sent from there/.test(await p.tool("home", "2027/beta", run)), true);
  is("nor one that isn't as it is in the cloud", /^1 409: what's here isn't what's in the cloud/.test(await p.tool("home", "2027/alpha", run)), true);
  await p.heat(one, 1); const f = p.dir + "/now.sqlite3"; await p.tool("download", one, f); p.b.put(`db/${one}.sqlite3`, readFileSync(f));
  is("one that is, can", `${/^0 /.test(await p.tool("home", "2027/alpha", run))} ${await p.state(one)} ${await p.is("ok", "events", "unsent")}`, "true as it was in the cloud 200 true 1 0");
  await p.heat(two, 9); await sleep(500); is("and nothing's sent for that, or for another", p.puts().length, 0);
  await p.heat(one, 5); is("a change is listed", `${await soon(async () => await p.is("ok", "unsent") === "200 true 1")}`, "true");
  is("and there's a copy of it", `${await soon(() => p.b.copies(one).length)} ${p.b.copies(one)} ${p.last(one)}`, `true ${copy(one, 1)} 5`);
  is("then it's off the list", await soon(async () => await p.is("ok", "unsent", "oldest") === "200 true 0 0"), true);
  for (let i = 0; i < 8; i++) { await p.heat(one, 10 + i); await sleep(150); }
  await soon(() => p.last(one) === "17"); const all = p.b.copies(one);
  is("many changes are a few copies, one after another", `${all.length > 2 && all.length < 9} ${all.every((k, i) => k === copy(one, i + 1))} ${p.kept(all[0])} ${p.kept(all.at(-1))}`, "true true 5 17");
  rmSync(f); await p.tool("download", one, f); writeFileSync(p.dir + "/sent.sqlite3", p.b.files.get(all.at(-1)).body);
  is("and the last is a database that's the same", `${differences(f, p.dir + "/sent.sqlite3").length} ${sql(p.dir + "/sent.sqlite3", "PRAGMA integrity_check; PRAGMA foreign_key_check")} ${await p.state(one)}`, `0 ok sent, ${all.length} so far`);
  await sleep(600); is("then no more", p.b.copies(one).length, all.length); is("what it began from is as it was", p.puts().some(l => l.includes("db/")), false);
  is("what it says of its health has no names", /alpha|beta|2027/.test((await p.health()).text), false);
  // Taken away and loaded again, it goes on from the last copy, and not from what was there before.
  await p.tool("download", one, f); is("erased, it's off the list", `${/^0 /.test(await p.tool("erase", one, f))} ${await p.is("events")}`, "true 200 0");
  await p.tool("load", "2027/alpha", run); is("what it was before its last copy isn't taken for it", /^1 409: what's here isn't/.test(await p.tool("home", "2027/alpha", run)), true);
  await p.tool("erase", one, `${run}/${one}.sqlite3`); const again = p.dir + "/again"; mkdirSync(again); copyFileSync(f, `${again}/${one}.sqlite3`); copyFileSync(run + "/index.sqlite3", again + "/index.sqlite3"); await p.tool("load", "2027/alpha", again);
  p.b.most = 2; is("its last copy is", /^0 /.test(await p.tool("home", "2027/alpha", again)), true);
  await p.heat(one, 18); await soon(() => p.last(one) === "18"); is("and the next follows it", `${p.b.copies(one).at(-1)} ${p.b.log.some(l => l.startsWith("REPLACED"))} ${await p.is("doubts")}`, `${copy(one, all.length + 1)} false 200 0`);
  await p.stop(); await p.b.close();
};
const wrong = async () => {
  const p = await place("wrong", {}, around); await p.tool("load", "2027/alpha", run); await p.tool("home", "2027/alpha", run);
  p.b.faults = ["refuse", "drop", "refuse"]; await p.heat(one, 21); is("if the cloud fails, it's tried again until it works", await soon(() => p.last(one) === "21"), true);
  p.b.faults = ["lose"]; await p.heat(one, 22); await soon(() => p.b.copies(one).length === 3); is("if the answer's lost, there's one more copy, and no doubt", `${p.b.copies(one).map(p.kept)} ${await p.is("doubts")}`, "21,22,22 200 0");
  // Cloudflare keeps alarms, and what runs here doesn't. So this is one that was lost, and what's there is asked for something.
  await p.stop(); await p.begin({ SEND_AFTER: "1500" }); await p.heat(one, 23); await p.stop(); const none = p.last(one); await p.begin(); await p.state(one);
  is("if it ends first, and its alarm is lost too, it's sent when it next wakes", `${none} ${await soon(() => p.last(one) === "23")}`, "22 true");
  p.b.faults = Array(200).fill("refuse"); await p.heat(one, 24); await soon(async () => (await p.health()).status === 503);
  is("if it goes on failing, it's not healthy", `${await p.is("ok", "unsent", "overdue")} ${JSON.parse((await p.health()).text).oldest >= 1}`, "503 false 1 1 true");
  p.b.faults = []; is("until it works", `${await soon(async () => await p.is("ok", "unsent") === "200 true 0")} ${p.last(one)}`, "true 24");
  // The list doesn't answer.
  down.add("list"); is("if it can't be listed, a change is still saved", await p.heat(one, 25), 204); is("and copied", await soon(() => p.last(one) === "25"), true); is("(it isn't listed)", await p.is("unsent"), "200 0");
  p.b.faults = Array(200).fill("refuse"); await p.heat(one, 26); await sleep(600); is("(nor is one that isn't copied)", await p.is("unsent"), "200 0"); down.delete("list");
  is("but it is once that can be", await soon(async () => await p.is("unsent", "overdue") === "503 1 1"), true); p.b.faults = []; is("and off it once it's copied", await soon(async () => await p.is("ok", "unsent") === "200 true 0"), true);
  p.b.faults = ["slow"]; await p.heat(one, 28); await soon(() => p.last(one) === "28"); await p.heat(one, 29); is("what changes while it's being sent is sent too", await soon(() => p.last(one) === "29"), true); await soon(async () => await p.is("unsent") === "200 0");
  down.add("late"); await p.heat(one, 30); await soon(() => p.last(one) === "30"); await sleep(1300); down.delete("late"); is("what the list hears late doesn't put it back there", await p.is("ok", "unsent"), "200 true 0");
  // The event doesn't.
  down.add(one); is("an event that doesn't answer", await p.heat(one, 99), 500); is("isn't healthy", await p.is("ok", "failing"), "503 false 1"); down.delete(one); is("until it does, without waiting for someone to ask it for something", await p.is("ok", "failing"), "200 true 0");
  // Something else that has it too.
  const f = p.dir + "/other.sqlite3", n = p.b.copies(one).length; writeFileSync(f, p.b.files.get(copy(one, n)).body); sql(f, "UPDATE events SET current_heat = 99"); p.b.put(copy(one, n + 1), readFileSync(f), { "x-amz-meta-writer": "someone" });
  await p.heat(one, 27); await soon(() => p.last(one) === "27"); await soon(async () => await p.is("unsent", "doubts") === "503 0 1");
  is("a copy that something else sent isn't replaced, both are kept, and it's not healthy", `${p.b.copies(one).slice(n).map(p.kept)} ${await p.is("ok", "doubts")} ${/something else sent/.test(await p.state(one))}`, "99,27 503 false 1 true");
  is("no copy was ever replaced", p.b.log.some(l => l.startsWith("REPLACED")), false);
  await p.stop(); await p.b.close();
};
const chaos = async seed => {
  const p = await place("chaos" + seed, { SEND_AFTER: "40", RETRY_AFTER: "20" }), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)]; let n = 100, last, ends = 0;
  await p.tool("load", "2027/alpha", run); await p.tool("home", "2027/alpha", run);
  for (let i = 0; i < 90; i++) {
    const what = random();
    if (what < 0.6) { if (await p.heat(one, ++n) === 204) last = String(n); }
    else if (what < 0.86) p.b.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.9) { ends++; await p.stop(); await p.begin(); }
    else await sleep(random() * 120);
  }
  p.b.faults = []; await p.state(one); await soon(() => p.last(one) === last); await soon(async () => await p.is("unsent") === "200 0");
  is(`${n - 100} changes, ${p.b.log.filter(l => /503|lost|dropped/.test(l)).length} faults and ${ends} ends: the last is there, none was replaced, and there's no doubt`, `${p.last(one)} ${p.b.log.some(l => l.startsWith("REPLACED"))} ${await p.is("ok", "unsent", "doubts")}`, `${last} false 200 true 0 0`);
  await p.stop(); await p.b.close();
};
await Promise.all([usual(), wrong(), logs(), ...[1, 2, 3].map(chaos)]);
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
