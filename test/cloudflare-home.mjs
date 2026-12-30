// Sending events home from Cloudflare, in its own runtime on this machine. Where they're sent is made up (bucket.mjs).
//   node cloudflare-home.mjs DATABASE      after bin/build-object; works on copies
import { execFile, execFileSync } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"; import { tmpdir } from "node:os";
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
const place = async (label, env = {}) => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(dir + "/admin"), p = { b, dir };
  for (const name of names) b.put(`db/${name}.sqlite3`, readFileSync(`${run}/${name}.sqlite3`), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  p.begin = async (more = {}) => { const it = await begin({ BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url, WEBHOOK: b.url + "/webhook", SEND_AFTER: "200", TELL_AFTER: "900", RETRY_AFTER: "50", ...env, ...more }, 0, dir + "/kept"); p.url = it.url; p.stop = it.stop; };
  p.tool = (...args) => new Promise(done => execFile(repo + "bin/cloudflare", args, { env: { ...process.env, MOON_RIVER_URL: p.url, MOON_RIVER_KEY: KEY }, encoding: "utf8" }, (e, out, err) => done(`${e?.code ?? 0} ${(out + err).trim()}`)));
  p.heat = (name, n) => fetch(`${p.url}/${name.replace("-", "/")}/event/start_heat`, { method: "POST", headers: { Authorization: "Basic " + Buffer.from("host:right").toString("base64"), "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
  const heat = file => existsSync(file) ? sql(file, "SELECT current_heat FROM events") : "nothing";
  p.home = name => heat(`${dir}/admin/${name}.sqlite3`);
  p.kept = key => { if (!b.files.has(key)) return "nothing"; writeFileSync(dir + "/look.sqlite3", b.files.get(key).body); return heat(dir + "/look.sqlite3"); };
  p.puts = () => b.log.filter(l => l.startsWith("PUT")); p.state = async name => (await p.tool("list")).split("\n").find(l => l.includes(name)).replace(/.*\/  /, "");
  await p.begin(); return p;
};
const usual = async () => {
  const p = await place("usual"); for (const name of names) await p.tool("load", name.replace("-", "/"), run);
  await p.heat(one, 2); await sleep(500); is("until it's said to be on Cloudflare, nothing is sent", `${p.puts().length} ${await p.state(one)}`, "0 never sent home");
  is("one that the index has elsewhere can't be", /^1 .*isn't to be sent home from there/.test(await p.tool("home", "2027/beta", run)), true);
  is("nor one that isn't as it is in the cloud", /^1 409: what's here isn't what's in the cloud/.test(await p.tool("home", "2027/alpha", run)), true);
  await p.heat(one, 1); const f = p.dir + "/now.sqlite3"; await p.tool("download", one, f); p.b.put(`db/${one}.sqlite3`, readFileSync(f), { "x-amz-meta-last-modified": "2026-12-02 10:00:00 UTC" });
  is("one that is, can", `${/^0 /.test(await p.tool("home", "2027/alpha", run))} ${await p.state(one)}`, "true home");
  await p.heat(two, 9); await sleep(500); is("and nothing's sent for that, or for another", p.puts().length, 0);
  await p.heat(one, 5); is("a change is sent", `${await soon(() => p.b.files.has(`inventory/${one}.json`))} ${p.kept(`db/${one}.sqlite3`)} ${p.b.told}`, "true 5 0");
  for (let i = 0; i < 8; i++) { await p.heat(one, 10 + i); await sleep(150); }
  is("the admin's machine isn't told while there are changes, which are sent a few at a time", `${p.b.told} ${p.puts().filter(l => l.includes("db/")).length < 8}`, "0 true");
  is("once it's quiet, it is", `${await soon(() => p.b.told > 0)} ${p.home(one)}`, "true 17"); rmSync(f); await p.tool("download", one, f);
  is("and what it has is a database that's the same", `${differences(f, `${p.dir}/admin/${one}.sqlite3`).length} ${sql(`${p.dir}/admin/${one}.sqlite3`, "PRAGMA integrity_check; PRAGMA foreign_key_check")} ${await p.state(one)}`, "0 ok home");
  await sleep(1200); is("once", p.b.told, 1);
  await p.stop(); await p.b.close();
};
const wrong = async () => {
  const p = await place("wrong", { TELL_AFTER: "200" }); await p.tool("load", "2027/alpha", run); await p.tool("home", "2027/alpha", run);
  p.b.faults = ["refuse", "drop", "refuse"]; p.b.deaf = 2; await p.heat(one, 21);
  is("if the cloud fails, it's tried again until it works, and so is telling", `${await soon(() => p.b.told > 0)} ${p.home(one)}`, "true 21");
  p.b.faults = ["lose"]; await p.heat(one, 22); is("if the answer's lost, it knows its own", `${await soon(() => p.home(one) === "22")} ${p.b.log.some(l => l.includes("apart/"))}`, "true false");
  // Cloudflare keeps alarms, and what runs here doesn't. So this is one that was lost, and what's there is asked for something.
  await p.stop(); await p.begin({ SEND_AFTER: "1500" }); await p.heat(one, 23); await p.stop(); const none = p.kept(`db/${one}.sqlite3`); await p.begin(); await p.state(one);
  is("if it ends first, and its alarm is lost too, it's sent when it next wakes", `${none} ${await soon(() => p.home(one) === "23")}`, "22 true");
  const f = p.dir + "/other.sqlite3"; writeFileSync(f, p.b.files.get(`db/${one}.sqlite3`).body); sql(f, "UPDATE events SET current_heat = 99"); p.b.put(`db/${one}.sqlite3`, readFileSync(f), { "x-amz-meta-last-modified": "2026-12-31 10:00:00 UTC" });
  await p.heat(one, 24); const apart = () => [...p.b.files.keys()].find(k => k.startsWith("apart/")); await soon(apart); await sleep(100);
  is("someone else's change isn't replaced, and this one is kept apart", `${p.kept(`db/${one}.sqlite3`)} ${p.kept(apart())} ${await p.state(one)}`, "99 24 kept apart: someone else changed it");
  await p.stop(); await p.b.close();
};
const chaos = async seed => {
  const p = await place("chaos" + seed, { TELL_AFTER: "150", SEND_AFTER: "40", RETRY_AFTER: "20" }), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)]; let n = 100, last, ends = 0;
  await p.tool("load", "2027/alpha", run); await p.tool("home", "2027/alpha", run);
  for (let i = 0; i < 90; i++) {
    const what = random();
    if (what < 0.6) { if (await p.heat(one, ++n) === 204) last = String(n); }
    else if (what < 0.82) p.b.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.86) p.b.deaf++;
    else if (what < 0.9) { ends++; await p.stop(); await p.begin(); }
    else await sleep(random() * 120);
  }
  p.b.faults = []; p.b.deaf = 0; await p.state(one); await soon(() => p.home(one) === last);
  is(`${n - 100} changes, ${p.b.log.filter(l => /503|lost|dropped/.test(l)).length} faults and ${ends} ends: the last is on the admin's machine, and none was kept apart`, `${p.home(one)} ${p.b.log.some(l => l.includes("apart/"))}`, `${last} false`);
  await p.stop(); await p.b.close();
};
await Promise.all([usual(), wrong(), ...[1, 2, 3].map(chaos)]);
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
