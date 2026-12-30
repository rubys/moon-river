// The app on Cloudflare, in its own runtime on this machine: who gets in, bin/cloudflare, and live updates.
//   node cloudflare.mjs DATABASE    (after bin/build-object; works on copies)
import { chromium } from "@playwright/test";
import { execFile, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { KEY, run as begin } from "../object/run.mjs";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2];
if (!given) { console.log("usage: node cloudflare.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"), from = run + "/2027-alpha-ball.sqlite3";
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
for (const f of ["/2027-alpha-ball.sqlite3", "/2027-beta.sqlite3"]) copyFileSync(given, run + f);
sql(from, "UPDATE events SET current_heat = NULL"); sql(run + "/2027-beta.sqlite3", "UPDATE events SET current_heat = NULL, name = 'The Other One'");
const studio = sql(from, "SELECT name FROM studios WHERE id <> 0 ORDER BY id LIMIT 1").replaceAll("'", "''");
const line = (name, word) => `${name}:${execFileSync("openssl", ["passwd", "-apr1", "-stdin"], { input: word + "\n", encoding: "utf8" }).trim()}`;
const users = [["host one", "Alpha"], ["everyone", "index"], ["elsewhere", "Beta"], ["owner", ""], ["stranger", ""]];
sql(run + "/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer);
  ${users.map(([name, sites], i) => `INSERT INTO users VALUES (${i + 1}, '${name}', '${line(name, "right")}', '${sites}');`).join("\n")}
  INSERT INTO users VALUES (9, 'plain', 'secret', 'index');
  INSERT INTO locations VALUES (1, 'alpha', 'Alpha', 'intertwingly.png', 'en_US', NULL, NULL, 50), (2, 'beta', 'Beta', NULL, NULL, NULL, NULL, 0), (3, 'gamma', '${studio}', NULL, NULL, 4, NULL, 0), (4, 'delta', 'Delta', NULL, NULL, 5, NULL, 0);
  INSERT INTO showcases VALUES (1, 2027, 'ball', 'Ball', 1), (2, 2027, 'gala', 'Gala', 1), (3, 2027, 'showcase', 'Showcase', 2);`);
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
setTimeout(() => { console.log("FAIL took more than 90 s"); process.exit(1); }, 90_000).unref();
const sleep = ms => new Promise(r => setTimeout(r, ms));
const soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(25); } return false; };
const { url, stop } = await begin();
const tool = (...args) => new Promise(done => execFile(repo + "bin/cloudflare", args, { env: { ...process.env, MOON_RIVER_URL: url, MOON_RIVER_KEY: KEY }, encoding: "utf8" }, (e, out, err) => done({ code: e?.code ?? 0, out: (out + err).trim() })));
const ask = async (path, user, { word = "right", ...options } = {}) => { const r = await fetch(url + path, { redirect: "manual", ...options, headers: { ...user && { Authorization: "Basic " + Buffer.from(`${user}:${word}`).toString("base64") }, ...options.headers } }); return { status: r.status, text: await r.text(), headers: r.headers }; };
const status = async (...a) => (await ask(...a)).status;
const root = "/2027/alpha/ball", admin = "/_moon/events/2027-alpha-ball";

// Loading, with the key and without.
is("an event that isn't here", await status(root + "/", "everyone"), 404);
is("nobody else can load, copy or erase one", (await Promise.all([ask(admin), ask(admin, null, { method: "PUT", body: "{}" }), ask(admin, null, { method: "DELETE" }), ask(admin, null, { headers: { Authorization: "Bearer " } }), ask(admin, null, { headers: { Authorization: "Bearer undefined" } }), ask("/_moon/events", "everyone")])).map(r => r.status).join(), "404,404,404,404,404,404");
{
  const none = await begin({ ADMIN_KEY: undefined });
  is("nor can anyone, if there's no key", await (await fetch(none.url + admin, { headers: { Authorization: "Bearer undefined" } })).text(), "Not found");
  await none.stop();
}
const loaded = await tool("load", "2027/alpha/ball", run); console.log("    " + loaded.out.replaceAll("\n", "\n    "));
is("loading one, and reading it back", `${loaded.code} ${/read back, and it's the same/.test(loaded.out)}`, "0 true");
is("only those who might be let in came with it", loaded.out.match(/(\d+) people can sign in/)?.[1], "3");
const again = await tool("load", "2027/alpha/ball", run);
is("it isn't loaded over", `${again.code} ${/erase it first/.test(again.out)}`, "1 true");
is("another", (await tool("load", "2027/beta", run)).code, 0);
is("what's here", (await tool("list")).out, "2027-alpha-ball  /2027/alpha/ball/  never sent home\n2027-beta  /2027/beta/  never sent home");

// Who gets in.
is("without a password", `${await status(root + "/")} ${(await ask(root + "/people")).headers.get("www-authenticate")}`, '401 Basic realm="Application"');
is("with a wrong one, and after a right one", `${await status(root + "/people", "host one", { word: "wrong" })} ${await status(root + "/people", "host one")} ${await status(root + "/people", "host one", { word: "wrong" })}`, "401 200 401");
is("one that's listed for all", await status(root + "/people", "everyone"), 200);
is("one that's another event's", `${await status(root + "/people", "elsewhere")} ${await status("/2027/beta/people", "elsewhere")} ${await status("/2027/beta/people", "host one")}`, "401 200 401");
is("a studio's owner: their studio, and not the lists", `${await status(root + "/studios", "owner")} ${await status(root + "/people/staff", "owner")}`, "200 403");
is("one that owns nothing here", await status(root + "/studios", "stranger"), 401);
is("one whose password was never put away safely", await status(root + "/people", "plain", { word: "secret" }), 401);
is("what's for anyone", `${await status(root + "/public/heats")} ${await status(root + "/public/counter")} ${await status(root + "/up")}`, "200 200 200");
is("a path that's nearly an event's", `${await status("/2027/alpha/ballroom", "everyone")} ${await status("/2027/alpha", "everyone")} ${await status("/", "everyone")}`, "404 404 404");
const claim = encodeURIComponent(JSON.stringify({ name: "2027-alpha-ball", root, owner: "Alpha", locale: "en_US", logo: "x.png", open: true, user: "everyone", sites: "index", owned: ["index"], trust: 100 }));
is("saying who one is doesn't make it so", `${await status(root + "/people", null, { headers: { "X-Moon-Event": claim, "X-Forwarded-For": "127.0.0.1" } })} ${await status(root + "/people/staff", "owner", { headers: { "X-Moon-Event": claim, "X-Forwarded-For": "127.0.0.1" } })}`, "401 403");
is("a form from another site", await status(root + "/studios", "everyone", { method: "POST", headers: { "Sec-Fetch-Site": "cross-site", "Content-Type": "application/x-www-form-urlencoded" }, body: "studio[name]=Forged" }), 403);
const page = (await ask(root + "/public/counter", null, { headers: { "X-Forwarded-Host": "evil.example" } })).text;
is("its page asks for live updates here", page.includes(`content="${url.replace("http", "ws")}${root}/cable"`), true);
const style = page.match(/\/assets\/[^"]+\.css/)[0];
is("its style, which stays the same for good", `${await status(style)} ${/immutable/.test((await ask(style)).headers.get("cache-control"))}`, "200 true");
is("crawlers are asked to stay away", `${(await ask("/robots.txt")).status} ${(await ask("/robots.txt")).text}`, "200 User-agent: *\nDisallow: /\n");
is("nothing else that's in public/", `${await status("/demo.db")} ${await status("/docs-head.html")}`, "404 404");
is("a judge's page, without a network", `${(await ask(root + "/offline/offline.js")).status} ${(await ask(root + "/offline/offline.js")).headers.get("content-type")}`, "200 text/javascript");
is("a PDF, which it can't make yet", await status(root + "/people/labels.pdf", "everyone"), 501);

// Live updates.
const join = (path, streams, sleepy) => new Promise((yes, no) => {
  const ws = new WebSocket(url.replace("http", "ws") + path + "/cable"), it = { ws, got: [], open: true }; let left = streams.length;
  ws.onopen = () => streams.forEach(stream => ws.send(JSON.stringify({ type: "subscribe", stream })));
  ws.onmessage = e => { const m = JSON.parse(e.data); it.got.push(m); if (m.type === "subscribed" && !--left) yes(it); };
  ws.onclose = () => { it.open = false; }; ws.onerror = () => no(new Error(`${path}: no connection`));
});
const heat = m => m?.data?.match(/counter-number[^>]*>\s*(\d+)/)?.[1], told = (it, stream) => it.got.filter(m => m.type === "message" && m.stream.startsWith(stream));
const start = n => status(root + "/event/start_heat", "everyone", { method: "POST", body: new URLSearchParams({ heat: n }) });
const [a, b, spy] = await Promise.all([join(root, ["current-heat-2027-alpha-ball", "live-scores-2027-alpha-ball"]), join("/2027/beta", ["current-heat-2027-beta"]), join("/2027/beta", ["current-heat-2027-beta"])]);
spy.ws.send(JSON.stringify({ type: "subscribe", stream: "current-heat-2027-alpha-ball" })); spy.ws.send("not json"); spy.ws.send("null");
await soon(() => told(a, "current").length);
is("a page that joins is told what's on", `${heat(told(a, "current")[0])} ${told(a, "current")[0].now}`, "0 true");
is("starting a heat, and it's told", `${await start(3)} ${await soon(() => heat(told(a, "current").at(-1)) === "3")}`, "204 true");
await Promise.all(Array.from({ length: 30 }, (_, i) => start(i % 9 + 1))); await sleep(300);
const saved = async () => (await ask(root + "/public/counter")).text.match(/counter-number[^>]*>\s*(\d+)/)[1];
is("of thirty at once, the last told is the one that's saved", heat(told(a, "current").at(-1)), await saved());
is("another event's pages aren't told, and can't ask to be", `${told(b, "current").length} ${told(spy, "current").length} ${spy.open}`, "1 1 true");
const judge = sql(from, "SELECT id FROM people WHERE type = 'Judge' ORDER BY id LIMIT 1"), scored = sql(from, "SELECT id FROM heats WHERE number > 0 AND category IN ('Open', 'Closed') ORDER BY id LIMIT 8").split("\n");
const marks = await Promise.all(scored.map(h => status(`${root}/scores/${judge}/post`, "everyone", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ heat: +h, score: "G" }) })));
await sleep(1500);
is("eight scores at once are told of twice at most", `${marks.every(s => s < 300)} ${[1, 2].includes(told(a, "live").length)}`, "true true");
a.ws.send('{"type":"ping"}');
is("asking whether it's there", await soon(() => a.got.at(-1).type === "pong"), true);

// The same in a browser, while the event sleeps: the runtime puts it to sleep once nothing has happened for ten seconds.
const browser = await chromium.launch({ channel: "chromium", headless: true }), errors = [];
const p = await browser.newPage(), frames = []; p.on("pageerror", e => errors.push(e.message)); p.on("response", r => { if (r.status() >= 400) errors.push(`${r.status()} ${r.url()}`); });
p.on("websocket", ws => { ws.on("framesent", f => frames.push(`> ${f.payload}`)); ws.on("framereceived", f => frames.push(`< ${f.payload}`)); });
await p.clock.install(); await p.goto(url + root + "/public/counter");
await soon(() => frames.some(f => f.includes('"now":true')));
await p.clock.fastForward(50_000);
is("a page that hears nothing asks, and is answered", await soon(() => frames.includes('> {"type":"ping"}') && frames.includes('< {"type":"pong"}')), true);
const age = async () => { const c = await join(root, ["live-scores-2027-alpha-ball"]); c.ws.close(); return c.got[0].age; };
const before = await age(); await sleep(11_500); const after = await age();
is("it slept, with pages open", `${before > 1000} ${after < 5000}`, "true true");
is("and still tells them", `${await start(7)} ${await soon(() => heat(told(a, "current").at(-1)) === "7")} ${await soon(async () => (await p.locator("#counter-number, .counter-number").first().innerText()).trim() === "7")}`, "204 true true");
is("nothing went wrong in the browser", errors.join("; "), "");
await browser.close();

// Bringing it back, and taking it away.
const copy = run + "/copy.sqlite3", got = await tool("download", "2027-alpha-ball", copy);
is("downloading it", `${got.code} ${sql(copy, "PRAGMA integrity_check")} ${sql(copy, "SELECT current_heat FROM events")} ${sql(copy, "SELECT count(*) FROM scores WHERE value = 'G' AND judge_id = " + judge) >= 8}`, "0 ok 7 true");
const lines = (await tool("compare", from, copy)).out.split("\n").map(l => l.split(":")[0]).sort().join();
is("what differs is what changed", lines, "events,scores");
is("it's not erased unless there's a copy of it", `${(await tool("erase", "2027-alpha-ball", from)).code} ${await status(root + "/people", "host one")}`, "1 200");
const gone = await tool("erase", "2027-alpha-ball", copy);
is("erasing it", `${gone.code} ${await status(root + "/people", "host one")} ${await status(root + "/public/heats")} ${(await tool("list")).out}`, "0 404 404 2027-beta  /2027/beta/  never sent home");
is("its pages are let go, and nothing's left", `${await soon(() => !a.open)} ${(await tool("download", "2027-alpha-ball", run + "/none.sqlite3")).out}`, "true 404: there is no such event here");
is("the other is as it was", `${await status("/2027/beta/people", "elsewhere")} ${(await tool("download", "2027-beta", run + "/beta.sqlite3")).code} ${(await tool("compare", run + "/2027-beta.sqlite3", run + "/beta.sqlite3")).out}`, "200 0 the same");
await tool("load", "2027/alpha/ball", run);
is("it can come back, with what was saved before", `${await status(root + "/people", "host one")} ${await saved()}`, "200 0");
await stop();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
