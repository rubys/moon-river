// The log: a line for each request and for what goes wrong, there and in browsers, and nothing that's nobody's business.
//   node log.mjs DATABASE    (after bin/build and bin/assets; works on copies)
import { chromium } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2], port = 5276, url = `http://127.0.0.1:${port}`;
if (!given) { console.log("usage: node log.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"), file = run + "/event.sqlite3"; copyFileSync(given, file);
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
execFileSync("sqlite3", [run + "/index.sqlite3", "CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar); INSERT INTO users VALUES (1, 'ann', NULL, 'Here'); CREATE TABLE locations (id integer, name varchar, trust_level integer, sisters varchar, user_id integer)"]);
writeFileSync(run + "/htpasswd", execFileSync("htpasswd", ["-nbB", "ann", "hush-hush"], { encoding: "utf8" }));
const sleep = ms => new Promise(r => setTimeout(r, ms));
let server, bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const start = async (more = {}, args = []) => {
  const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|TURBO_|LOG$)/.test(k)));
  server = spawn(repo + "bin/moon-river", args, { cwd: repo, env: { ...env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_APP_OWNER: "Here", PORT: port, ...more } });
  server.said = ""; for (const s of [server.stdout, server.stderr]) s.on("data", d => server.said += d);
  for (let i = 0; !/ on http/.test(server.said); i++) { if (i > 300) throw new Error("didn't start: " + server.said); await sleep(10); }
};
const stop = () => new Promise(r => { server.once("exit", r); server.kill(); });
process.on("exit", () => server?.kill()); setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
const lines = () => server.said.split("\n").slice(0, -1).map(l => { try { return JSON.parse(l); } catch { return { broken: l }; } });
const soon = async f => { for (let i = 0; i < 200; i++) { const got = f(); if (got) return got; await sleep(25); } };
const about = (path, more = () => true) => soon(() => lines().find(l => l.uri === path && more(l)));
const sign = { Authorization: "Basic " + Buffer.from("ann:hush-hush").toString("base64") };
const ask = async (path, options = {}) => { const r = await fetch(url + path, { redirect: "manual", ...options, headers: { ...sign, ...options.headers } }); return { status: r.status, size: (await r.arrayBuffer()).byteLength }; };

await start();
{
  const got = await ask("/people", { headers: { "User-Agent": "a \"browser\"\nx".replace("\n", " "), "Fly-Request-Id": "01ABC-iad", "X-Forwarded-For": "192.0.2.1", Referer: url + "/x?token=abcdef" } }), l = await about("/people");
  is("a request is a line", `${l.method} ${l.status} ${l.remote_user} ${l.tenant} ${l.client_ip} ${l.fly_request_id}`, `GET ${got.status} ann event 192.0.2.1 01ABC-iad`);
  is("with the page's size", l.body_bytes_sent, got.size);
  is("when it was, and how long it took", /^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/.test(l["@timestamp"]) && Math.abs(Date.parse(l["@timestamp"]) - Date.now()) < 5000 && /^\d+\.\d{3}$/.test(l.request_time), true);
  is("what it asked of the database, and for how long", l.queries > 3 && /^\d+\.\d{6}$/.test(l.query_time) && +l.query_time > 0 && +l.query_time <= +l.request_time + 0.002, true);
  is("which build answered, and no region or reason if there's none", `${l.build} ${l.region} ${l.reason}`, `${readFileSync(repo + "server/build_gen.mbt", "utf8").match(/"(.+)"/)[1]} undefined undefined`);
  is("and where it's from, but not the key to that", l.referer, url + "/x?token=-");
  await ask("/people?password=hunter2&page=2&reset_token=zyx"); is("nor to anything else", (await about("/people?password=-&page=2&reset_token=-"))?.status, 200);
  await ask("/public/recordings/student/c2VjcmV0/12"); is("nor to a student's recordings", !!await about("/public/recordings/student/-/12"), true);
  await ask("/studios", { method: "POST", body: new URLSearchParams({ "studio[name]": "Zanzibar Quickstep" }) }); is("a form's address", !!await about("/studios", l => l.method === "POST"), true);
  await fetch(url + "/people", { headers: { Authorization: "Basic " + Buffer.from("ann:wrong-one").toString("base64") } });
  const wrong = await about("/people", l => l.status === 401); is("a wrong password has no name to it", `${wrong?.remote_user} ${wrong?.reason}`, "- the name or password is wrong");
  await fetch(url + "/people?nobody"); is("nor has none", (await about("/people?nobody"))?.reason, "no password given");
  await ask("/studios?empty", { method: "POST", body: new URLSearchParams({ x: "Zanzibar Quickstep" }) }); is("a form that can't be read says why", (await about("/studios?empty"))?.reason, "Bad request: param is missing or the value is empty or invalid: studio");
  is("one that's refused", (await ask("/studios?twice", { method: "POST", body: new URLSearchParams({ "studio[name]": "Zanzibar Quickstep" }) })).status, 422);
  is("says that it was, but not what was in it", (await about("/studios?twice"))?.reason, "the form was shown again, with what's wrong");
  is("none of that is anywhere in the log", ["hunter2", "zyx", "abcdef", "c2VjcmV0", "Zanzibar", "hush", "wrong-one", sign.Authorization.slice(6)].filter(w => server.said.includes(w)).join(), "");
  const css = (await (await fetch(url + "/public/counter")).text()).match(/\/assets\/[^"]+\.css/)[0]; await ask(css); await ask("/assets/none.css"); await about("/assets/none.css");
  is("a stylesheet isn't worth a line, unless it isn't there", lines().filter(l => l.uri?.startsWith("/assets")).map(l => l.status).join(), "404");
  const ws = new WebSocket(url.replace("http", "ws") + "/cable"); await new Promise(r => { ws.onopen = r; }); ws.close();
  is("a page that was joined, when it leaves", (await about("/cable"))?.status, 101);
  // What goes wrong.
  const holder = spawn("sqlite3", [file]); holder.stdin.write("BEGIN EXCLUSIVE;\n"); await sleep(200); const waiting = ask("/studios"); await sleep(1300); holder.stdin.end("COMMIT;\n"); await waiting;
  is("a slow one is remarked on", (await soon(() => lines().find(l => /^GET \/studios: took \d/.test(l.message))))?.severity, "WARN");
  is("and it's the database that was", +(await about("/studios", l => l.method === "GET")).query_time > 1, true);
  execFileSync("sqlite3", [file, "ALTER TABLE tables RENAME TO gone"]); is("a page that fails", (await ask("/tables", { headers: { "X-Request-Id": "abc-123" } })).status, 500);
  const why = await soon(() => lines().find(l => l.severity === "ERROR" && l.message.startsWith("GET /tables")));
  is("says why, for whom, and in which event", `${/no such table: tables/.test(why.message)} ${why.remote_user} ${why.tenant} ${why.request_id}`, "true ann event abc-123");
  const failed = await about("/tables"); is("under the same number as its line, which says why too", `${failed.request_id} ${failed.reason}`, "abc-123 no such table: tables"); execFileSync("sqlite3", [file, "ALTER TABLE gone RENAME TO tables"]);
}
{
  const browser = await chromium.launch({ channel: "chromium", headless: true }), p = await (await browser.newContext()).newPage(); let tries = 0; p.on("request", r => { if (r.url().endsWith("/events/console")) tries++; });
  await p.goto(url + "/public/counter?token=sesame"); await p.waitForFunction(() => window.Turbo && !console.warn.toString().includes("native code"));
  const from = kind => soon(() => lines().find(l => l.source === "browser" && l.message.startsWith(`browser ${kind}: `)));
  await p.evaluate(() => { setTimeout(() => { throw new TypeError("a button's gone"); }); Promise.reject(new Error("it never came")); console.warn("odd", { a: 1 }); console.log("nothing much"); });
  const e = await from("exception"); is("what goes wrong in a browser is here too", `${e.severity} ${/a button's gone/.test(e.message)} ${/Chrome/.test(e.user_agent)} ${e.location}`, `ERROR true true ${url}/public/counter?token=-`);
  is("and what a promise failed with", /it never came/.test((await from("promiseRejection")).message), true);
  is("warnings, as such", `${(await from("warn")).severity} ${(await from("warn")).message}`, 'WARN browser warn: odd {"a":1}');
  is("but not everything it says", server.said.includes("nothing much"), false);
  let refused = 0; await p.route("**/events/console", r => { refused++; return r.abort(); }); await p.evaluate(() => { Promise.reject(new Error("offline")); }); await sleep(700);
  is("one that can't be sent isn't told of in turn", refused, 1); // (`tries` may only hear of earlier ones now)
  await p.unroute("**/events/console"); await p.evaluate(() => { for (let i = 0; i < 100; i++) console.error("again"); }); await sleep(500);
  is("a broken page doesn't go on for ever", tries <= 20, true); await browser.close();
  is("another site's page can't add to it", (await ask("/showcase/events/console", { method: "POST", headers: { "Sec-Fetch-Site": "cross-site" }, body: '{"type":"error","value":"from elsewhere"}' })).status, 403);
  is("nor can too much be said", (await ask("/events/console", { method: "POST", body: "x".repeat(50_000) }).catch(() => ({ status: 413 }))).status, 413);
  const had = lines().filter(l => l.source === "browser").length; for (let i = 0; i < 150; i++) await fetch(url + "/events/console", { method: "POST", body: JSON.stringify({ type: "error", value: "flood\n" + i }) });
  await sleep(200); const flood = lines().filter(l => l.source === "browser").length - had; is("nor too often", flood > 0 && flood <= 120, true);
  is("each line is one, whatever is in it", lines().filter(l => l.broken).map(l => l.broken).join("|"), "");
}
// Nobody reading it doesn't matter.
server.stdout.destroy(); await sleep(50); for (let i = 0; i < 5; i++) { await ask("/people").catch(() => { }); await sleep(20); }
is("it goes on when nobody reads the log", (await ask("/people").catch(e => ({ status: e.cause?.code }))).status, 200);
await stop();
await start({ LOG: "problems", FLY_REGION: "iad" }); is("where it runs, on Fly", (await soon(() => lines().find(l => / on http/.test(l.message)))).region, "iad"); await ask("/people"); await ask("/assets/none.css"); await sleep(200);
is("LOG=problems leaves requests out", lines().filter(l => l.uri).length, 0); await stop();
await start({ LOG: "sql" }); const name = execFileSync("sqlite3", [file, "SELECT name FROM people WHERE id > 0 LIMIT 1"], { encoding: "utf8" }).trim().split(",")[0]; await ask("/people?search=" + encodeURIComponent("Zanzibar")); await sleep(300);
const sql = lines().filter(l => l.severity === "DEBUG"), line = lines().find(l => l.uri);
is("LOG=sql has the queries, under the request's number", sql.length > 3 && sql.filter(l => l.request_id === line.request_id).length > 3, true);
is("as many as its line says", sql.filter(l => l.request_id === line.request_id).length, line.queries);
is("without names", sql.some(l => l.message.includes(name) || l.message.includes("Zanzibar")), false); await stop();
await start({ PATH: "/nowhere" }); await ask("/people").catch(() => { }); const none = await about("/people");
is("one that wasn't answered says why", `${none?.status} ${/^not answered: ./.test(none?.reason)}`, "499 true"); console.log("    ", none?.reason); await stop();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
