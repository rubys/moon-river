// Sending events home, from a server: what's sent and when, and that no change is lost and nobody else's replaced,
// whatever goes wrong. Where they're sent is made up (bucket.mjs).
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
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(dir + "/admin");
  b.put("db/index.sqlite3", readFileSync(run + "/index.sqlite3"));
  for (const name of all) b.put(`db/${name}.sqlite3`, readFileSync(event), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  const start = async (more = {}) => {
    const port = next++, clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|HOST$|WEBHOOK)/.test(k)));
    const s = spawn(process.env.MOON_RIVER || repo + "bin/moon-river", ["--no-login"], { cwd: repo, env: { ...clean, PORT: port, LOG: "problems", EVENTS_FROM: "cloud", RAILS_DB_VOLUME: dir + "/volume", BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url,
      HOST: "here", WEBHOOK: b.url + "/webhook", SEND_AFTER: 200, TELL_AFTER: 900, RETRY_AFTER: 50, ...env, ...more } });
    servers.add(s); s.said = ""; s.stdout.on("data", d => s.said += d); s.stderr.on("data", d => s.said += d); s.ended = new Promise(done => s.on("exit", code => { servers.delete(s); done(code); }));
    if (!await soon(() => /on http/.test(s.said) || s.exitCode !== null) || s.exitCode !== null) { s.failed = true; return s; }
    s.port = port;
    s.get = (name, page = "/public/counter") => fetch(`http://127.0.0.1:${port}${path(name)}${page}`).then(async r => ({ status: r.status, text: await r.text() }));
    s.heat = (name, n) => fetch(`http://127.0.0.1:${port}${path(name)}/event/start_heat`, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
    s.stop = signal => { s.kill(signal); return s.ended; };
    return s;
  };
  const heat = file => existsSync(file) ? sql(file, "SELECT current_heat FROM events") : "nothing";
  const kept = (key, query = "SELECT current_heat FROM events") => { const f = `${dir}/look.sqlite3`; writeFileSync(f, b.files.get(key).body); return sql(f, query); };
  return { dir, b, start, kept, home: name => heat(`${dir}/admin/${name}.sqlite3`), volume: name => `${dir}/volume/${name}.sqlite3`, admin: name => `${dir}/admin/${name}.sqlite3`, puts: () => b.log.filter(l => l.startsWith("PUT")) };
};
const [one, two, theirs] = all;

const trial = async () => {
  const p = await place("trial"), s = await p.start({ HOST: "" });
  is("a trial: what's changed is saved here", `${await s.heat(one, 7)} ${sql(p.volume(one), "SELECT current_heat FROM events")}`, "204 7");
  await sleep(600); await s.stop("SIGTERM");
  is("and never sent, even when it stops", `${p.puts().length} ${p.b.told}`, "0 0");
  const wrong = await p.start({ HOST: "nowhere" }); is("a host that the index doesn't have", `${wrong.failed} ${/no such host/.test(wrong.said)}`, "true true");
  const other = await p.start({ HOST: "iad" }); is("one that's showcase's", other.failed, true);
  const folder = await p.start({ EVENTS_FROM: p.dir + "/admin" }); is("events that aren't from the cloud", folder.failed, true);
  await p.b.close();
};
const usual = async () => {
  const p = await place("usual"), s = await p.start();
  is("looking changes nothing", `${(await s.get(one)).status} ${(await s.get(one, "/heats")).status} ${(await s.get(theirs)).status}`, "200 200 200");
  is("its own events don't say that they're a trial, and others do", `${/This is a trial/.test((await s.get(one)).text)} ${/This is a trial/.test((await s.get(theirs)).text)}`, "false true");
  await sleep(500); is("so nothing is sent", p.puts().length, 0);
  await s.heat(one, 5); await s.heat(theirs, 5);
  is("a change is sent", await soon(() => p.b.files.has(`inventory/${one}.json`)), true);
  is("as it is here", `${p.kept(`db/${one}.sqlite3`)} ${differences(p.volume(one), (writeFileSync(p.dir + "/sent.sqlite3", p.b.files.get(`db/${one}.sqlite3`).body), p.dir + "/sent.sqlite3")).length}`, "5 0");
  is("the admin's machine isn't told yet", `${p.b.told} ${existsSync(p.admin(one))}`, "0 false");
  for (let i = 0; i < 8; i++) { await s.heat(one, 10 + i); await sleep(150); }
  is("nor while there are changes, which are sent a few at a time", `${p.b.told} ${p.puts().filter(l => l.includes("db/")).length < 8}`, "0 true");
  is("once it's quiet, it is", await soon(() => p.b.told > 0), true);
  is("and has the event as it is here", `${p.home(one)} ${differences(p.volume(one), p.admin(one)).length}`, "17 0");
  await sleep(1200); is("once", p.b.told, 1);
  is("an event that's another host's isn't sent", p.puts().some(l => l.includes(theirs)), false);
  await s.heat(two, 3); is("told to stop, it sends what's left first, and tells", `${await s.stop("SIGTERM")} ${p.home(two)} ${/everything is home/.test(s.said)}`, `${s.exitCode} 3 true`);
  await p.b.close();
};
const wrong = async () => {
  const p = await place("wrong"), s = await p.start({ TELL_AFTER: 300 });
  p.b.faults = ["refuse", "drop", "refuse"]; p.b.deaf = 2; await s.heat(one, 21);
  is("if the cloud fails, it's tried again until it works, and so is telling", `${await soon(() => p.b.told > 0)} ${p.home(one)}`, "true 21");
  p.b.faults = ["lose"]; await s.heat(one, 22);
  is("if the answer's lost, it knows its own", `${await soon(() => p.home(one) === "22")} ${p.b.log.some(l => l.includes("apart/"))}`, "true false");
  // Someone else's change.
  const f = p.dir + "/other.sqlite3"; writeFileSync(f, p.b.files.get(`db/${one}.sqlite3`).body); sql(f, "UPDATE events SET current_heat = 99"); p.b.put(`db/${one}.sqlite3`, readFileSync(f), { "x-amz-meta-last-modified": "2026-12-31 10:00:00 UTC" });
  await s.heat(one, 23); await soon(() => /changed by someone else/.test(s.said));
  const apart = [...p.b.files.keys()].find(k => k.startsWith("apart/"));
  is("someone else's change isn't replaced, and this one is kept apart", `${p.kept(`db/${one}.sqlite3`)} ${apart && p.kept(apart)} ${/changed by someone else/.test(s.said)}`, "99 23 true");
  await s.heat(one, 24); is("and later ones too", await soon(() => p.kept(apart) === "24"), true); is("theirs still is", p.kept(`db/${one}.sqlite3`), "99");
  await s.stop("SIGTERM"); await p.b.close();
};
const lost = async () => {
  const p = await place("lost"); let s = await p.start({ SEND_AFTER: 60_000 });
  await s.heat(one, 31); await s.stop("SIGKILL"); is("a machine that ends at once hasn't sent it", p.puts().length, 0);
  s = await p.start(); is("but does when it's back, without being asked", `${await soon(() => p.b.told > 0)} ${p.home(one)}`, "true 31");
  // Told to stop in the middle of sending.
  p.b.faults = ["hang"]; await s.heat(one, 32); await soon(() => p.b.log.some(l => l.includes("hangs"))); await s.stop("SIGTERM");
  is("stopped while it's sending, it sends that again before it ends", p.home(one), "32");
  // One that's still coming in while an earlier change is sent, and then the machine ends at once.
  s = await p.start({ SEND_AFTER: 400 }); await s.heat(one, 33); const slow = connect(s.port, "127.0.0.1"), many = p.puts().length;
  slow.write(`POST ${path(one)}/event/start_heat HTTP/1.1\r\nHost: x\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 7\r\n\r\nhea`);
  await soon(() => p.puts().length >= many + 2); await sleep(50); slow.write("t=34"); await new Promise(done => slow.once("data", done)); await s.stop("SIGKILL"); slow.destroy();
  is("(what came in last wasn't sent)", p.kept(`db/${one}.sqlite3`), "33");
  s = await p.start(); is("a change that was on its way in while another was sent is sent later", await soon(() => p.kept(`db/${one}.sqlite3`) === "34"), true); await s.stop("SIGTERM");
  // Showcase's clock was ahead, so each time that's written is a second after the one before.
  const ahead = { "x-amz-meta-last-modified": "2099-01-01 10:00:00 UTC" }; p.b.put(`db/${two}.sqlite3`, readFileSync(event), ahead); s = await p.start({ TELL_AFTER: 100 });
  p.b.faults = ["lose"]; const quick = p.b.told; await s.heat(two, 41); await soon(() => p.b.log.some(l => l.includes("lost"))); await s.stop("SIGKILL");
  p.b.put(`inventory/${two}.json`, JSON.stringify({ [`${two}.sqlite3`]: { last_modified: p.b.files.get(`db/${two}.sqlite3`).meta["x-amz-meta-last-modified"] } })); p.b.copy();
  s = await p.start({ TELL_AFTER: 100 }); await s.heat(two, 42); await soon(() => p.b.told > quick); await sleep(300);
  is("a time that was stored, unknown to it, isn't used twice", p.home(two), "42");
  await s.stop("SIGKILL"); const n = p.puts().length; s = await p.start(); await s.get(one); await sleep(500); is("what was sent isn't sent again", p.puts().length, n);
  await s.stop("SIGTERM"); await p.b.close();
};
// Changes, faults, and machines that end at once, in no order: what was answered for is there in the end.
const chaos = async seed => {
  const p = await place("chaos" + seed), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)], last = {}; let s = await p.start({ TELL_AFTER: 150, SEND_AFTER: 40, RETRY_AFTER: 20 }), n = 100, kills = 0;
  for (let i = 0; i < 90; i++) {
    const what = random(), name = pick([one, two]);
    if (what < 0.6) { const heat = ++n; if (await s.heat(name, heat) === 204) last[name] = String(heat); }
    else if (what < 0.8) p.b.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.84) p.b.deaf++;
    else if (what < 0.92) { kills++; await s.stop(pick(["SIGKILL", "SIGTERM"])); s = await p.start({ TELL_AFTER: 150, SEND_AFTER: 40, RETRY_AFTER: 20 }); }
    else await sleep(random() * 120);
  }
  p.b.faults = []; p.b.deaf = 0;
  await soon(() => [one, two].every(name => p.home(name) === last[name]), 6000);
  is(`${n - 100} changes, ${p.b.log.filter(l => /503|lost|dropped/.test(l)).length} faults and ${kills} ends: the last of each is on the admin's machine, and none was kept apart`, `${p.home(one)} ${p.home(two)} ${p.b.log.some(l => l.includes("apart/"))}`, `${last[one]} ${last[two]} false`);
  await s.stop("SIGTERM"); await p.b.close();
};
await Promise.all([trial(), usual(), wrong(), lost()]); await Promise.all([1, 2, 3, 4].map(chaos));
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
