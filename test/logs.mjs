// The log that's kept: on the disk first, then in the cloud, with what each request sent and without what's secret. And that with an
// event's last copy it's enough to make the event again as it was. The cloud is made up (bucket.mjs).
//   node logs.mjs DATABASE      works on copies
import { execFile, execFileSync, spawn, spawnSync } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs"; import { tmpdir } from "node:os"; import { randomBytes } from "node:crypto"; import { gunzipSync, gzipSync } from "node:zlib";
import { bucket } from "./bucket.mjs";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2]; if (!given) { console.log("usage: node logs.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-logs-"), servers = new Set(); let bad = 0, next = +(process.env.PORTS || 5820);
process.on("exit", () => { servers.forEach(s => s.kill("SIGKILL")); if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit(1)); setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
const sleep = ms => new Promise(r => setTimeout(r, ms)), soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { const got = await f(); if (got) return got; await sleep(15); } return false; };
const one = "2027-alpha", place = async label => {
  const dir = `${run}/${label}`; mkdirSync(dir); const b = await bucket(), index = dir + "/index.sqlite3";
  sql(index, `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar); CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
    CREATE TABLE hosts (id integer, key varchar, name varchar, kind varchar, app varchar, address varchar); CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar, host_id integer);
    INSERT INTO locations VALUES (1, 'alpha', 'Alpha', NULL, 'en_US', NULL, NULL, 0, 40, -80); INSERT INTO hosts VALUES (1, 'here', 'Here', 'server', 'moon-river', NULL); INSERT INTO showcases VALUES (1, 2027, 'showcase', 'One', 1, 1, NULL, 1);`);
  b.put("db/index.sqlite3", readFileSync(index)); b.put(`db/${one}.sqlite3`, readFileSync(given), { "x-amz-meta-last-modified": "2026-12-01 10:00:00.123456789 UTC" });
  const p = { dir, b, folder: dir + "/volume/logs", sent: () => [...b.files.keys()].filter(k => k.startsWith("logs/")).sort(), start: async (more = {}, args = ["--no-login"]) => {
    const port = next++, clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|HOST$|ADMIN_|LOG)/.test(k)));
    const s = spawn(process.env.MOON_RIVER || repo + "bin/moon-river", args, { cwd: repo, env: { ...clean, PORT: port, EVENTS_FROM: "cloud", RAILS_DB_VOLUME: dir + "/volume", BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: b.url, HOST: "here", SEND_AFTER: 60_000, LOG_AFTER: 60_000, RETRY_AFTER: 50, ...more } });
    servers.add(s); s.said = ""; for (const o of [s.stdout, s.stderr]) o.on("data", d => s.said += d); s.ended = new Promise(done => s.on("exit", code => { servers.delete(s); done(code); }));
    if (!await soon(() => /on http/.test(s.said) || s.exitCode !== null) || s.exitCode !== null) throw new Error(s.said);
    s.ask = (page, body, type = "application/x-www-form-urlencoded", method = body === undefined ? "GET" : "POST") => fetch(`http://127.0.0.1:${port}/2027/alpha${page}`, { method, redirect: "manual", body, headers: type ? { "Content-Type": type } : {} }).then(async r => { await r.text(); return r.status; });
    s.heat = n => s.ask("/event/start_heat", `heat=${n}`); s.stop = signal => { s.kill(signal); return s.ended; };
    s.health = async () => { const r = await fetch(`http://127.0.0.1:${port}/health`); return { status: r.status, ...await r.json() }; };
    return s;
  } };
  p.disk = () => existsSync(p.folder) ? readdirSync(p.folder).sort().map(f => readFileSync(`${p.folder}/${f}`, "utf8")).join("") : "";
  p.cloud = () => p.sent().map(k => gunzipSync(b.files.get(k).body).toString()).join("");
  p.lines = text => text.split("\n").filter(Boolean).map(l => JSON.parse(l)); p.heats = text => p.lines(text).filter(l => l.uri?.endsWith("/start_heat")).map(l => l.sent.slice(5)).join();
  return p;
};
const what = async () => {
  const p = await place("what"), s = await p.start(); const about = page => soon(() => p.lines(p.disk()).find(l => l.uri === "/2027/alpha" + page));
  await s.heat(5); const l = await about("/event/start_heat");
  is("what's sent is on the disk", `${l.sent} ${l.sent_as} ${l.status} ${l.tenant} ${/^\d{16}$/.test(l.order)} ${l.left_out}`, `heat=5 application/x-www-form-urlencoded 204 ${one} true undefined`);
  is("which nobody else can read", `${(statSync(p.folder).mode & 0o777).toString(8)} ${(statSync(`${p.folder}/${readdirSync(p.folder)[0]}`).mode & 0o777).toString(8)}`, "700 600");
  await s.ask("/studios?a=1", new URLSearchParams({ "studio[name]": "Zanzibar & Quickstep é", authenticity_token: "sesame1", password: "sesame2" }));
  const form = await about("/studios?a=1"); is("a form, as it was, but for what's secret", `${form.sent} | ${form.left_out}`, "studio%5Bname%5D=Zanzibar%20%26%20Quickstep%20%C3%A9&password=- | what's secret");
  await s.ask("/scores/0/post", '{"heat": 1.0, "deep": [{"apiToken": "sesame3", "x": "é"}]}', "application/json"); const j = await about("/scores/0/post"); is("what a script sent", `${j.sent} ${j.sent_as}`, '{"heat":1,"deep":[{"apiToken":"-","x":"é"}]} application/json');
  await s.ask("/scores/1/post", '{ "heat": 12,  "comments": "as typed" }', "application/json"); is("which is as it was if there's nothing secret in it", (await about("/scores/1/post")).sent, '{ "heat": 12,  "comments": "as typed" }');
  const parts = new FormData(); parts.append("solo[song]", "A song"); parts.append("solo[song_file]", new Blob(["x".repeat(5000)], { type: "audio/mpeg" }), "a b.mp3"); await s.ask("/solos/0", parts, null);
  const m = await about("/solos/0"); is("a file is only told of", `${m.sent} | ${m.left_out}`, "solo%5Bsong%5D=A%20song | solo[song_file], the file a b.mp3, 5000 bytes");
  await s.ask("/scores/2/post", `x=${"y".repeat(300_000)}`); is("nor is there too much of anything", (({ sent, left_out }) => `${sent} ${left_out}`)(await about("/scores/2/post")), "undefined 300002 characters");
  await s.ask("/people"); is("looking has a line too", `${(await about("/people")).method} ${(await about("/people")).sent}`, "GET undefined");
  is("none of it is where the log is printed", ["Zanzibar", "sesame", "heat=5", "as typed", "a b.mp3", '"order"', '"sent"'].filter(w => s.said.includes(w)).join(), ""); is("nor what's secret anywhere", /sesame/.test(p.disk()), false);
  is("nothing is sent yet, and that's no problem", `${p.sent().length} ${(await s.health()).ok} ${(await s.health()).log < 60}`, "0 true true");
  const orders = p.lines(p.disk()).map(l => l.order).filter(Boolean); is("each has its place", new Set(orders).size === orders.length && orders.every((o, i) => !i || o > orders[i - 1]), true);
  await s.stop("SIGTERM"); is("told to stop, it sends what there is", `${p.sent().length} ${/^logs\/here\/20\d\d-\d\d-\d\d\/\d{9}-[a-z0-9]{28}\.jsonl\.gz$/.test(p.sent()[0])} ${p.heats(p.cloud())} ${readdirSync(p.folder).length}`, "1 true 5 0");
  is("the end of its log as well", p.lines(p.cloud()).some(l => l.copy?.endsWith("/1-here/000001.sqlite3") && l.order), true);
  const quiet = await p.start({ LOG: "problems" }); await quiet.heat(6); await soon(() => p.heats(p.disk()) === "6"); is("LOG=problems is for what's printed", `${p.heats(p.disk())} ${quiet.said.includes("start_heat")}`, "6 false"); await quiet.stop("SIGTERM");
  const trial = await p.start({ HOST: "" }); await trial.heat(7); await sleep(100); is("a trial keeps none", `${readdirSync(p.folder).length} ${p.heats(p.cloud())} ${(await trial.health()).log}`, "0 5,6 undefined"); await trial.stop("SIGTERM"); await p.b.close();
};
const trouble = async () => {
  const p = await place("trouble"); let s = await p.start({ LOG_AFTER: 60_000 });
  await s.heat(1); await soon(() => p.heats(p.disk()) === "1"); await s.stop("SIGKILL"); is("a host that ends at once", `${p.sent().length} ${p.heats(p.disk())}`, "0 1");
  s = await p.start({ LOG_AFTER: 150 }); is("sends that when it's back", await soon(() => p.heats(p.cloud()) === "1"), true);
  for (const [n, fault] of [[2, "refuse"], [3, "lose"], [4, "drop"]]) { p.b.faults = [fault]; await s.heat(n); await soon(() => p.heats(p.cloud()).endsWith(String(n))); }
  await soon(() => readdirSync(p.folder).length === 0); is("whatever goes wrong, each line is there once", p.heats(p.cloud()), "1,2,3,4");
  is("no file was ever put in the place of another", p.b.log.some(l => l.startsWith("REPLACED")), false); await s.stop("SIGTERM");
  // One that's as large as this isn't read to its end if its name's taken.
  s = await p.start({ LOG_AFTER: 300 }); p.b.faults = ["lose"]; const had = p.sent().length; for (let i = 0; i < 6; i++) await s.ask("/scores/3/post", `x=${randomBytes(75_000).toString("hex")}`); is("nor does a large one get stuck", `${await soon(() => p.sent().length > had && p.b.files.get(p.sent().at(-1)).body.length > 300_000)} ${await soon(() => readdirSync(p.folder).length === 0)}`, "true true"); await s.stop("SIGTERM");
  s = await p.start({ LOG_AFTER: 50, LATE_AFTER: 1000 }); p.b.faults = Array(200).fill("refuse"); await s.ask("/people?5"); is("while the cloud won't have it, that's told after a while", `${await soon(async () => (await s.health()).status === 503)} ${(await s.health()).ok} ${p.disk().includes("/people?5")}`, "true false true");
  p.b.faults = []; is("and is over once it does", `${await soon(async () => (await s.health()).status === 200)} ${await soon(() => p.cloud().includes("/people?5"))}`, "true true"); await s.stop("SIGTERM");
  // As a burst of scores: what showcase's logs lost most of.
  s = await p.start({ LOG_AFTER: 1 }); await Promise.all([...Array(40)].map(async (_, i) => { for (let j = 0; j < 75; j++) await s.heat(10_000 + i * 75 + j); })); await s.stop("SIGTERM");
  const burst = p.heats(p.cloud()).split(",").map(Number).filter(n => n >= 10_000); is("3,000 at once are all there", `${burst.length} ${new Set(burst).size} ${/left out|isn't kept/.test(s.said)}`, "3000 3000 false");
  // A disk that can't be written to.
  s = await p.start(); rmSync(p.folder, { recursive: true }); writeFileSync(p.folder, "in the way"); is("events go on without it", `${await s.heat(1)} ${await s.heat(2)} ${await s.heat(3)}`, "204 204 204"); await sleep(200); is("and it's told once", s.said.split("the log isn't kept for now").length - 1, 1);
  rmSync(p.folder); mkdirSync(p.folder); await s.heat(4); is("when it can be again, so is how many are missing", await soon(() => /[3-9] lines aren't in the log/.test(p.disk())), true); await s.stop("SIGKILL"); await p.b.close();
};
const again = async () => {
  const p = await place("again"), s = await p.start({ SEND_AFTER: 60_000 }), file = `${p.dir}/volume/${one}.sqlite3`;
  await s.ask("/studios", new URLSearchParams({ "studio[name]": "Before the copy" })); await s.stop("SIGTERM"); const copy = p.b.copies(one).at(-1), last = p.dir + "/copy.sqlite3"; writeFileSync(last, p.b.files.get(copy).body);
  const t = await p.start(); const judge = sql(file, "SELECT id FROM people WHERE type = 'Judge' LIMIT 1"), heats = sql(file, "SELECT id FROM heats WHERE number > 0 ORDER BY id LIMIT 40").split("\n");
  const add = name => t.ask("/studios", new URLSearchParams({ "studio[name]": name })), done = []; done.push(await add("After & later"), await add("Gone again"));
  const id = sql(file, "SELECT id FROM studios WHERE name = 'Gone again'"), mine = sql(file, "SELECT id FROM studios WHERE name = 'After & later'");
  done.push(await t.ask(`/studios/${id}`, "_method=delete"), await t.ask(`/studios/${mine}`, new URLSearchParams({ _method: "patch", "studio[name]": "Changed “twice” é" })));
  done.push(...await Promise.all(heats.map((heat, i) => t.ask(`/scores/${judge}/post`, JSON.stringify({ heat: +heat, slot: null, score: ["1", "2", "3"][i % 3] }), "application/json")))); await t.heat(9);
  is("things were done", `${done.every(s => s < 400)} ${+sql(file, `ATTACH '${last}' AS was; SELECT count(*) FROM (SELECT id, value, good, bad FROM main.scores EXCEPT SELECT id, value, good, bad FROM was.scores)`) > 20}`, "true true");
  // The machine is gone, disk and all, before the next copy: the log had been sent.
  await soon(() => p.heats(p.disk()).endsWith("9")); const logs = p.dir + "/logs"; mkdirSync(logs); p.sent().forEach((k, i) => writeFileSync(`${logs}/${i}.jsonl.gz`, p.b.files.get(k).body)); readdirSync(p.folder).forEach(f => copyFileSync(`${p.folder}/${f}`, `${logs}/${f}`)); await t.stop("SIGKILL");
  const files = readdirSync(logs).sort().reverse().map(f => `${logs}/${f}`), r = spawnSync(repo + "bin/rebuild", [last, copy, ...files], { encoding: "utf8", env: { ...process.env, LOG: "" } }), made = p.dir + "/copy-rebuilt.sqlite3";
  is("the last copy and the log", r.stdout.trim().split("\n").at(-1).replace(/.*rebuilt.sqlite3: /, ""), `${done.length + 1} requests asked for again, 0 answered differently`); if (r.status) console.log(r.stderr);
  const all = f => { const tables = sql(f, "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name").split("\n"); return tables.map(t => { const c = sql(f, `SELECT group_concat('quote("' || name || '")') FROM pragma_table_info('${t}') WHERE name NOT IN ('created_at', 'updated_at')`); return `${t}: ${sql(f, `SELECT ${c} FROM "${t}" ORDER BY 1`)}`; }); };
  const [x, y, z] = [file, made, last].map(all); is("are the event as it was, but for the times", `${x.filter((t, i) => t !== y[i]).map(t => t.split(":")[0])} ${x.filter((t, i) => t !== z[i]).length > 2}`, " true"); await p.b.close();
};
const collected = async () => {
  const p = await place("collected"), s = await p.start({ LOG_AFTER: 100 }), at = p.dir + "/collected", tool = (...args) => new Promise(done => execFile(repo + "bin/logs", args, { encoding: "utf8", env: { ...process.env, LOGS: at, BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: p.b.url } }, (e, out, err) => done(`${e?.code ?? 0} ${(out + err).trim()}`)));
  p.b.most = 2; for (let n = 1; n < 6; n++) { await s.heat(n); await soon(() => p.heats(p.cloud()).endsWith(String(n))); } await s.ask("/studios", new URLSearchParams({ "studio[name]": "Zanzibar & é" })); await s.ask("/people"); await s.stop("SIGTERM");
  p.b.put("logs/../../out/2027-01-01/000000000-x.jsonl.gz", gzipSync("x")); const { length } = p.sent();
  is("they're fetched, more than are listed at once", `${length > 5} ${await tool("collect")}`, `true 0 ${length - 1} new`); is("once", await tool("collect"), "0 0 new");
  is("found by event, and what was typed", /^0 \S+Z here POST \/2027\/alpha\/studios \d+ - studio\[name\]=Zanzibar & é$/.test(await tool("find", "2027/alpha", "--text", "zanzibar & é")), true);
  const count = async (...args) => (await tool("find", ...args)).slice(2).split("\n").filter(Boolean).length; is("by what they did, host, person and time", [await count("2027/alpha", "--changes"), await count("2027/beta"), await count("--host", "there"), await count("--who", "ann"), await count("--since", new Date(Date.now() + 864e5).toISOString().slice(0, 10)), await count("--changes", "--since", new Date(Date.now() - 36e5).toISOString())].join(), "6,0,0,0,0,6");
  is("as they came", (await tool("find", "--changes", "--json")).slice(2).split("\n").map(l => JSON.parse(l).order).every((o, i, all) => !i || o > all[i - 1]), true);
  const old = "logs/here/2026-01-02/000000001-a.jsonl.gz", other = "logs/here/2026-01-02/000000002-b.jsonl.gz"; p.b.put(old, gzipSync("{}\n")); await tool("collect"); p.b.put(other, gzipSync("{}\n")); is("old ones go, if they're here", `${await tool("prune", "30")} ${p.b.files.has(old)} ${p.b.files.has(other)} ${p.sent().length >= length}`, "0 1 taken away, and 1 left there that are not here false true true");
  p.b.put("logs/here/2026-01-03/000000003-c.jsonl.gz", gzipSync("x".repeat(1000)).subarray(0, 20)); is("one that's cut short isn't kept", `${(await tool("collect")).slice(0, 2)} ${existsSync(at + "/here/2026-01-03")}`, "1  false"); await p.b.close();
};
await Promise.all([what(), trouble(), again(), collected()]); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
