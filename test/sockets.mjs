// This app's own WebSockets: several events from one program, hundreds of pages, and what goes wrong with connections.
//   node sockets.mjs DATABASE    (after bin/build and bin/assets; works on copies)
import { chromium } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { connect } from "node:net";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, given = process.argv[2], port = Number(process.env.SOCKETS_PORT || 5275);
if (!given) { console.log("usage: node sockets.mjs DATABASE"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"), copies = run + "/copies"; mkdirSync(run + "/from");
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", file, query], { encoding: "utf8" }).trim();
const names = ["alpha", "beta", "gamma", "delta"], event = name => `${copies}/2027-${name}.sqlite3`, now = "'2026-01-01 00:00:00', '2026-01-01 00:00:00'";
sql(run + "/from/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar);
  ${names.map((n, i) => `INSERT INTO locations VALUES (${i + 1}, '${n}', '${n}', NULL, 'en_US', NULL, NULL, 0, 40, -80); INSERT INTO showcases VALUES (${i + 1}, 2027, 'showcase', 'Showcase', ${i + 1}, 1, NULL);`).join("\n")}`);
for (const n of names) {
  copyFileSync(given, `${run}/from/2027-${n}.sqlite3`);
  sql(`${run}/from/2027-${n}.sqlite3`, `UPDATE events SET current_heat = NULL; INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (900001, 'Judge, Test', 'Judge', 0, ${now})`);
}
const heats = sql(run + "/from/2027-alpha.sqlite3", "SELECT id FROM heats WHERE number > 0 AND category IN ('Open', 'Closed') ORDER BY id LIMIT 40").split("\n");
const numbers = sql(run + "/from/2027-alpha.sqlite3", "SELECT DISTINCT number FROM heats WHERE number > 0 AND number = CAST(number AS integer) ORDER BY number LIMIT 30").split("\n").map(n => `${parseInt(n)}`);
let server; const PING = 1500;
const start = async (more = {}, limit) => {
  const env = { ...Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(RAILS_|AWS_|FLY_|BUCKET|EVENTS_|SHOWCASE_|TURBO_)/.test(k))), EVENTS_FROM: run + "/from", RAILS_DB_VOLUME: copies, EVENTS_OPEN: 2, PORT: port, LOG: "problems", ...more };
  server = limit ? spawn("sh", ["-c", `ulimit -n ${limit}; exec bin/moon-river`], { cwd: repo, env }) : spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, env });
  server.said = ""; for (const s of [server.stdout, server.stderr]) s.on("data", d => server.said += d);
  for (let i = 0; !/ on http/.test(server.said); i++) { if (i > 300) throw new Error("didn't start: " + server.said); await sleep(10); }
};
const stop = () => new Promise(r => { server.once("exit", r); server.kill(); });
process.on("exit", () => server?.kill());
setTimeout(() => { console.log("FAIL took more than 90 s"); process.exit(1); }, 90_000).unref();
const sleep = ms => new Promise(r => setTimeout(r, ms));
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const soon = async (f, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end;) { if (await f()) return true; await sleep(25); } return false; };
const at = name => `http://127.0.0.1:${port}/2027/${name}`;
const ask = async (name, path, options) => { const r = await fetch(at(name) + path, { redirect: "manual", signal: AbortSignal.timeout(15_000), ...options }); await r.arrayBuffer(); return r.status; };
const begin = (name, heat) => ask(name, "/event/start_heat", { method: "POST", body: new URLSearchParams({ heat }) });
const mark = (name, heat, score) => ask(name, "/scores/900001/post", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ heat: Number(heat), score }) });
// A page, as its script would be: answers pings unless it's told not to.
const join = (name, streams = [`current-heat-2027-${name}`], { answers = true } = {}) => new Promise((yes, no) => {
  const ws = new WebSocket(at(name).replace("http", "ws") + "/cable"), page = { ws, got: [], when: [], pings: 0, open: true }; let left = streams.length;
  ws.onopen = () => { streams.forEach(stream => ws.send(JSON.stringify({ type: "subscribe", stream }))); if (!answers || !left) yes(page); };
  ws.onmessage = e => { const m = JSON.parse(e.data);
    if (m.type === "ping") { page.pings++; if (answers) ws.send('{"type":"pong"}'); } else { page.got.push(m); page.when.push(performance.now()); }
    if (m.type === "subscribed" && !--left) yes(page); };
  ws.onclose = () => { page.open = false; }; ws.onerror = e => no(new Error(`${name}: ${e.message} ${e.error?.cause ?? e.error ?? ""}; ${server.said.slice(-300)}`));
});
const heat = m => m?.data?.match(/counter-number[^>]*>\s*(\d+)/)?.[1];
const told = (page, stream) => page.got.filter(m => m.type === "message" && m.stream.startsWith(stream));

await start({ LIVE_PING: PING });
{
  const [a, b, spy] = await Promise.all([join("alpha"), join("beta"), join("beta", ["current-heat-2027-beta"])]);
  spy.ws.send(JSON.stringify({ type: "subscribe", stream: "current-heat-2027-alpha" })); spy.ws.send("not json"); spy.ws.send("[1]");
  await soon(() => a.got.length > 1);
  is("a page that joins is told what's on", `${heat(told(a, "current")[0])} ${told(a, "current")[0].now}`, "0 true");
  is("starting a heat", await begin("alpha", numbers[3]), 204);
  is("tells that event's pages", await soon(() => heat(told(a, "current").at(-1)) === numbers[3]), true);
  // Several at once: the one that's saved is the one that's shown.
  for (let round = 0; round < 5; round++) await Promise.all(numbers.slice(0, 12).map(n => begin("alpha", n)));
  await sleep(200);
  is("of sixty heats at once, the last told is the one that's saved", heat(told(a, "current").at(-1)), sql(event("alpha"), "SELECT current_heat FROM events"));
  is("and another event's are told nothing", `${told(b, "current").length} ${told(spy, "current").length}`, "1 1");
  is("nor can they ask to be", spy.got.filter(m => m.stream?.includes("alpha")).length, 0);
  is("what isn't understood is passed over", spy.open, true);
  const late = await join("alpha"); await soon(() => told(late, "current").length);
  is("one that joins later has it too", heat(told(late, "current")[0]), heat(told(a, "current").at(-1)));
  late.ws.send("x".repeat(100_000)); is("one that says too much is let go", await soon(() => !late.open, 3000), true);

  // Marks come in faster than pages should ask for them.
  const scores = await join("alpha", ["live-scores-2027-alpha"]), began = performance.now(); let last = 0;
  is("how long since the scores changed is known", scores.got[0].age > 0, true);
  let codes = new Set(); for (const h of heats) { codes.add(await mark("alpha", h, "G")); last = performance.now(); await sleep(50); }
  await sleep(1300);
  const n = told(scores, "live").length, took = (last - began) / 1000;
  is(`${heats.length} marks in ${took.toFixed(1)} s, each saved`, `${[...codes]}`, "200");
  is(`tell pages of scores ${n} times, a second apart`, n >= 2 && n <= Math.ceil(took) + 2, true);
  is("the last of them after the last mark", scores.when.at(-1) > last - 50, true);
  const again = await join("alpha", ["live-scores-2027-alpha"]);
  is("and a page that joins now is told how long ago that was", again.got[0].age >= 1000 && again.got[0].age < 5000, true);

  // Connections that aren't there any more.
  const silent = await join("gamma", undefined, { answers: false });
  const stuck = connect(port, "127.0.0.1"); let stuckGone = false; stuck.on("close", () => { stuckGone = true; }); stuck.on("error", () => { });
  stuck.write("GET /2027/gamma/cable HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"); stuck.resume();
  is("a page that doesn't answer is let go", await soon(() => !silent.open && stuckGone, 3 * PING + 1000), true);
  is("and one that does isn't", `${a.open} ${a.pings > 2}`, "true true");
  is("an address that isn't an event's", await join("nowhere").then(() => "joined", () => "refused"), "refused");
  for (const p of [a, b, spy, scores, again]) p.ws.close();
}
{
  // An event's worth of phones, and then some, while scores are saved.
  // A hundred at a time: a system may have no more than 128 wait to be let in. (A page that isn't tries again.)
  const pages = []; for (let i = 0; i < 6; i++) pages.push(...await Promise.all(Array.from({ length: 100 }, async (_, i) => ({ name: names[i % 4], page: await join(names[i % 4]) }))));
  is("600 pages, of four events with two kept open", pages.filter(p => p.page.open).length, 600);
  await soon(() => pages.every(p => told(p.page, "current").length)); const slow = []; let wrong = 0, busy = true;
  const saving = (async () => { for (let i = 0; busy; i++) await mark(names[i % 4], heats[i % heats.length], "GSB"[i % 3]); })();
  for (const n of numbers.slice(0, 12)) for (const name of names) {
    const from = performance.now(); const mine = pages.filter(p => p.name === name), had = mine.map(p => p.page.got.length); await begin(name, n);
    if (!await soon(() => mine.every((p, i) => p.page.got.length > had[i]), 3000)) wrong++;
    mine.forEach((p, i) => { slow.push(p.page.when[had[i]] - from); if (heat(p.page.got[had[i]]) !== n) wrong++; });
  }
  busy = false; await saving; slow.sort((x, y) => x - y);
  console.log(`     ${slow.length} tellings: half within ${slow[slow.length >> 1].toFixed(0)} ms, the slowest ${slow.at(-1).toFixed(0)} ms; ${execFileSync("ps", ["-o", "rss=", "-p", server.pid], { encoding: "utf8" }).trim()} KB of memory`);
  is("every heat reaches every page of its event, and no other", wrong, 0);
  is("within a second", slow.at(-1) < 1000, true);
  is("and nobody's been let go", pages.filter(p => !p.page.open).length, 0);
  for (const p of pages) p.page.ws.close();
}
await stop();

// Fewer connections than there are pages: it waits, and doesn't end. This one asks for a password.
await start({}, 60);
{
  const anyone = await join("alpha"); await soon(() => told(anyone, "current").length);
  is("the heat that's on is for anyone, as on the counter", `${await ask("alpha", "/people")} ${told(anyone, "current").length}`, "401 1"); anyone.ws.close();
  const many = Array.from({ length: 100 }, () => { const s = connect(port, "127.0.0.1"); s.on("error", () => { }); return s; });
  is("too many connections at once", await soon(() => server.said.includes("no more connections"), 4000), true);
  many.forEach(s => s.destroy());
  is("and it goes on once there are fewer", await soon(async () => await ask("alpha", "/up").catch(() => 0) === 200), true);
}
await stop();

// In a browser, with the server away for longer than one try.
await start();
const browser = await chromium.launch({ channel: "chromium", headless: true }), errors = [];
const page = async (path, before) => {
  const context = await browser.newContext(), p = await context.newPage(); p.setDefaultTimeout(8000); p.on("pageerror", e => errors.push(e.message)); await before?.(p);
  p.sockets = 0; p.joined = 0; p.asked = 0; p.on("websocket", ws => { p.sockets++; ws.on("framereceived", f => { if (`${f.payload}`.includes('"subscribed"')) p.joined++; }); });
  p.on("request", r => { if (r.method() === "POST" && r.url().includes("/scores/")) p.asked++; });
  await p.goto(at("alpha") + path); if (!await soon(() => p.joined)) throw new Error(path + " never joined"); return p;
};
const shown = p => p.innerText(".counter-number");
{
  const [counter, phone, scores] = await Promise.all([page("/public/counter"), page("/public/heats"), page("/scores/callbacks")]);
  is("a page that's as it was made doesn't ask again", scores.asked, 0);
  await scores.evaluate(() => { document.body.dataset.kept = "yes"; }); await counter.evaluate(() => { document.body.dataset.kept = "yes"; });
  await begin("alpha", numbers[2]); is("the counter follows", await soon(async () => await shown(counter) === numbers[2]), true);
  await stop(); await sleep(6000);
  // What's saved while they're not joined, by another program.
  sql(event("alpha"), `UPDATE events SET current_heat = ${numbers[7]}; UPDATE scores SET value = 'S' WHERE judge_id = 900001`);
  await start();
  is("after six seconds without the server, the counter comes back with the heat that's on", await soon(async () => await shown(counter) === numbers[7], 12_000), true);
  is("and so does a phone", await soon(async () => (await phone.innerText("#current-heat")).trim().startsWith(numbers[7]), 12_000), true);
  is("and a page of scores asks for what it missed", await soon(() => scores.asked === 1, 12_000), true);
  is("without being loaded again", `${await counter.evaluate(() => document.body.dataset.kept)} ${await scores.evaluate(() => document.body.dataset.kept)}`, "yes yes");
  is("with one connection each", `${counter.joined} ${scores.joined}`, "2 2");

  // An answer that doesn't come, and one that comes late.
  let asks = 0; await scores.route("**/scores/callbacks", async r => { if (r.request().method() !== "POST") return r.continue(); asks++; if (asks === 1) return r.fulfill({ status: 503, body: "" }); if (asks === 2) await sleep(1500); return r.continue(); });
  await mark("alpha", heats[0], "B"); is("scores that couldn't be had are asked for again", await soon(() => asks >= 2, 6000), true);
  await mark("alpha", heats[1], "B"); await sleep(300); is("but not while an answer is on its way", asks, 2);
  is("only after it", await soon(() => asks === 3, 4000), true);
}
{
  // Going to another page of scores and back: what Turbo kept is out of date.
  const p = await page("/scores/callbacks"); const joined = p.joined;
  await p.evaluate(to => Turbo.visit(to), at("alpha") + "/public/counter"); await soon(() => p.joined > joined); await sleep(300);
  await mark("alpha", heats[2], "S"); await sleep(200); const asked = p.asked, before = p.joined;
  await p.goBack(); await soon(() => p.joined > before);
  is("a page gone back to asks for what changed meanwhile", await soon(() => p.asked > asked, 3000), true);
}
{
  // A connection that's lost without either end being told, as when a phone changes networks.
  let deaf = false, made = 0;
  const p = await page("/public/counter", async p => { await p.clock.install(); await p.routeWebSocket(/cable/, ws => { const mine = ++made, up = ws.connectToServer(); up.onMessage(m => { if (!(deaf && mine === 1)) ws.send(m); }); }); });
  deaf = true; await begin("alpha", numbers[9]); await sleep(300);
  is("a page that hears nothing doesn't know", await shown(p) !== numbers[9], true);
  await p.clock.fastForward(80_000); await sleep(100); await p.clock.fastForward(12_000);
  is("until it's been too quiet, and it joins again", await soon(async () => { await p.clock.fastForward(1000); return await shown(p) === numbers[9]; }), true);
}
is("no errors in the pages", errors.join("; "), "");
await browser.close(); await stop();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
