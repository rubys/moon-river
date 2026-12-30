// A judge's browser scoring without a network, on the real judging pages.
//   node offline.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build, bin/build-offline and bin/assets; works on a copy)
// The judge scores with the server there, gone, silent (packets taken, nothing answered), deaf
// (requests land, answers don't), and asking for a password. Nothing they enter may be lost or hold
// up the page. BROWSER=webkit tries Safari's engine.
import * as playwright from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import net from "node:net";
import { testEvent, JUDGE } from "./event.mjs";

const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node offline.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const { sql, closed, solos } = testEvent(database, run + "/event.sqlite3");
execFileSync("sqlite3", [run + "/index.sqlite3", "CREATE TABLE users (id integer, userid varchar, sites varchar); CREATE TABLE locations (id integer, name varchar, user_id integer, sisters varchar, trust_level integer)"]);
execFileSync("sqlite3", [run + "/index.sqlite3", "INSERT INTO users VALUES (1, 'judy', 'Test')"]);
execFileSync("htpasswd", ["-cbm", run + "/htpasswd", "judy", "right"], { stdio: "ignore" });
const SERVER = 5192, PROXY = 5191, root = "/showcase/2025/test", url = `http://127.0.0.1:${PROXY}${root}`;
const sleep = ms => new Promise(r => setTimeout(r, ms));

// The network between the browser and the server.
let mode = "open", setups = 0; const open = new Set();
const proxy = net.createServer(c => {
  open.add(c); c.on("error", () => {}); c.on("close", () => open.delete(c));
  if (mode === "silent") { c.resume(); return; }
  const s = net.connect(SERVER, "127.0.0.1");
  s.on("error", () => c.destroy()); s.on("close", () => c.destroy()); c.on("close", () => s.destroy());
  c.on("data", d => { if (/^GET \S+\/setup /.test(d.toString("latin1"))) setups++; if (mode !== "silent") s.write(d); });
  // As Apache does, a 304 loses the headers it isn't meant to have.
  s.on("data", d => { const t = d.toString("latin1"); if (mode === "open") c.write(/^HTTP\/1.1 304/.test(t) ? Buffer.from(t.replace(/x-setup:[^\r]*\r\n/i, ""), "latin1") : d); });
}).listen(PROXY, "127.0.0.1");
const network = m => { mode = m; if (m === "open") for (const c of open) c.destroy(); };

let server;
process.on("exit", () => server?.kill());
const up = async (...options) => {
  server = spawn(repo + "bin/moon-river", options, { cwd: repo, stdio: ["ignore", "ignore", "inherit"],
    env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_APP_OWNER: "Test", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: String(SERVER) } });
  for (let i = 0; i < 50; i++) { try { await fetch(`http://127.0.0.1:${SERVER}${root}/up`); return; } catch { await sleep(100); } }
  throw Error("the server did not start");
};
const down = async () => { const gone = new Promise(r => server.once("exit", r)); server.kill(); await gone; };
// What the server has, and someone else saving there meanwhile.
const row = (heat, columns = "value") => sql(`SELECT ${columns} FROM scores WHERE judge_id = ${JUDGE} AND heat_id = ${heat} ORDER BY id`);
const marks = () => closed.map(h => row(h) || "-").join("");
const elsewhere = (heat, score) => fetch(`http://127.0.0.1:${SERVER}${root}/scores/${JUDGE}/post`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ heat, score }) });

setTimeout(() => { console.log("FAIL took more than 120 s"); process.exit(1); }, 120_000).unref();
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const engine = process.env.BROWSER ?? "chromium";
const errors = []; let logged = 0;
const launch = async (more = {}) => {
  const c = await playwright[engine].launchPersistentContext(run + "/profile", { ...(engine === "chromium" && { channel: "chromium" }), headless: true, viewport: { width: 1180, height: 820 }, ...more });
  c.on("serviceworker", w => w.on("console", m => { if (m.type() === "error" && !/Failed to (load|fetch)/.test(m.text())) errors.push("worker: " + m.text()); }));
  c.on("request", r => { if (r.url().endsWith("/events/console") && !r.serviceWorker()) logged++; });
  const p = await c.newPage(); p.setDefaultTimeout(15_000); p.on("pageerror", e => errors.push(e.message));
  return [c, p];
};
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const line = () => p.innerText("#offline-status");
const says = text => p.waitForFunction(t => document.getElementById("offline-status")?.textContent.includes(t), text).then(() => text, async () => `"${await line()}"`);
const open_ = async path => { await p.goto(`${url}/scores/${JUDGE}/${path}`); await p.waitForFunction(() => window.Turbo && (!document.querySelector("[data-controller=score]") || document.querySelector(".cursor-wait") === null)); await sleep(300); };
const ask = what => p.evaluate(what => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = e => r(e.data); navigator.serviceWorker.controller.postMessage(what, [c.port2]); }), what);
const sync = () => ask("sync");
let slowest = 0;
const saved = async (action, to = "/post") => { const t = Date.now(); const [r] = await Promise.all([p.waitForResponse(r => new URL(r.url()).pathname.endsWith(to)), action()]); await r.finished(); slowest = Math.max(slowest, Date.now() - t); await p.waitForTimeout(50); return r; };
const box = (n, v) => p.locator(`input[name="${closed[n]}"][value="${v}"]`);
const mark = (n, v) => saved(() => box(n, v).check());
const shown = async () => (await Promise.all(closed.map(async h => (await p.locator(`input[name="${h}"]:checked`).getAttribute("value")) || "-"))).join("");

await up("--no-login");
let [c, p] = await launch();
await elsewhere(closed[0], "2");
await open_("heat/9001"); is("before it's asked for, pages are the server's", await p.locator("#offline-status").count(), 0);
await p.goto(`${url}/scores/${JUDGE}/heats`); await shot("offline-setup");
await p.waitForURL(/heatlist$/); is("once set up, it goes to the heats", await says("All sent"), "All sent"); await shot("offline-heatlist");
await open_("heat/9001"); is("with the server's score", await shown(), "2---"); await shot("offline-heat");
const r = await mark(1, "3");
is("the browser answers", r.fromServiceWorker(), true); await sync(); is("and the server has it", marks(), "23--");

await down();
await open_("heat/9001"); is("server gone: the page still opens", await shown(), "23--");
await mark(0, ""); await mark(0, "1"); await mark(2, "F"); await mark(1, "");
is("and says what's kept", await says("No network. 3 changes kept here"), "No network. 3 changes kept here"); await shot("offline-unsent");
await open_("heat/9002");
const part = (heat, name) => p.locator(`[data-solo="${heat}"] input[name=${name}]`);
const enter = async (field, text) => saved(async () => { await field.fill(text); await field.press("Escape"); });
await enter(part(solos[0], "technique"), "21"); await enter(p.locator(`[data-solo="${solos[1]}"] textarea`), "Lovely “frame”");
await open_("heat/9003/1");
const ranks = () => p.locator("tr[data-drag-id]").evaluateAll(rows => rows.map(r => r.dataset.dragId).join(" "));
const dealt = (await ranks()).split(" ");
await saved(() => p.dragAndDrop(`tr[data-drag-id="${dealt[3]}"]`, `tr[data-drag-id="${dealt[0]}"]`), "/update-rank");
const ranked = [dealt[3], dealt[0], dealt[1], dealt[2]].join(" ");
for (let i = 0; i < 50 && await ranks() !== ranked; i++) await sleep(100); // the page is redrawn after the answer
is("a final is dealt and ranked", await ranks(), ranked);
await open_("heatlist");
await p.check("input[name=sort][value=level]"); await p.waitForTimeout(500);
await open_("heatlist"); is("a setting is kept", await p.isChecked("input[name=sort][value=level]"), true);
await p.locator(`a[href*="/heat/9001"]`).first().click(); await p.waitForSelector("[data-controller=score]");
is("links between pages work", await shown(), "1-F-");
await c.close(); [c, p] = await launch(); await open_("heat/9001");
is("browser restarted, still no server", await shown(), "1-F-");
await up("--no-login"); await elsewhere(closed[3], "2"); // someone else, meanwhile
await sync();
is("server back: it has everything", marks(), "1-F2");
is("the solos too", row(solos[0]) + row(solos[1], "comments"), '{"technique":"21"}Lovely “frame”');
is("and the final", sql(`SELECT group_concat(heat_id, ' ') FROM (SELECT heat_id FROM scores WHERE judge_id = ${JUDGE} AND slot = 1 ORDER BY cast(value AS integer))`), ranked);
is("and the setting", sql(`SELECT sort FROM judges WHERE person_id = ${JUDGE}`), "level");
is("the page says so", await says("All sent"), "All sent");
const before = sql("SELECT group_concat(id || updated_at) FROM scores"); await sync(); is("sending again changes nothing", sql("SELECT group_concat(id || updated_at) FROM scores") === before, true);
await open_("heat/9001"); is("and the browser has the other's", await shown(), "1-F2");

slowest = 0; network("silent"); for (const s of open) s.pause?.();
await mark(0, "3"); await mark(1, "1"); await mark(3, "");
is("silent network: scoring isn't held up", slowest < 1000, true); console.log(`     slowest answer ${slowest} ms`);
network("open"); await sync(); await sync(); is("network back: it all landed", marks(), "31F-");

network("deaf");
await mark(3, "2");
for (let i = 0; i < 50 && marks()[3] === "-"; i++) await sleep(100);
is("deaf network: the upload lands unanswered", row(closed[3]) !== "", true);
await mark(3, "");
await c.close(); [c, p] = await launch(); await open_("heat/9001"); is("cleared, and restarted: it stays cleared", await shown(), "31F-");
network("open"); await sync(); await sync(); is("and is cleared on the server", marks(), "31F-");

await down(); await up(); // which asks for a password now
await mark(1, "2"); await sync();
is("signed out: it says so", await says("1 change not sent. Sign in again"), "1 change not sent. Sign in again"); await shot("offline-sign-in");
await open_("heat/9001"); is("and goes on scoring", await shown(), "32F-");
is("it won't stop with something to send", (await ask("stop")).unsent, 1);
is("nothing's lost by trying", await shown() + marks(), "32F-31F-");
// Chromium remembers a password in an address, as it does one that's typed; WebKit takes the test's.
if (engine !== "chromium") { await c.close(); [c, p] = await launch({ httpCredentials: { username: "judy", password: "right" } }); }
if (engine === "chromium") { const n = errors.length; await p.goto(`${url.replace("//", "//judy:right@")}/studios`); errors.length = n; } // Turbo minds such an address
await p.goto(`${url}/offline/${JUDGE}/sign-in`); await p.waitForURL(/heatlist$/);
await open_("heatlist"); is("signed in: back to the heats", await says("All sent"), "All sent"); is("and it's sent", marks(), "32F-");

sql(`UPDATE people SET name = 'Judge, Renamed' WHERE id = ${JUDGE}`); await sync(); await open_("heatlist");
is("a change to the event arrives", (await p.innerText("h1")).trim(), "Renamed Judge");
// A report from the worker in the middle of a click mustn't take what's being clicked away.
await p.hover("#offline-status a"); await p.mouse.down(); await sync(); await sleep(200); await p.mouse.up();
is("a click counts, whatever arrives meanwhile", await p.waitForURL(/stop$/, { timeout: 3000 }).then(() => true, () => false), true);
if (!/stop$/.test(p.url())) await p.click("#offline-status a");
await p.waitForSelector("[data-state=stopped]").catch(async e => { console.log("still at", p.url(), await p.locator("#offline-status, #offline-says").allInnerTexts()); throw e; });
await open_("heat/9001"); is("stopped: pages are the server's again", await p.locator("#offline-status").count(), 0);
is("with everything there", await shown(), "32F-");
is("its setup is fetched once", setups, 1);
// It can be set up again. A page that loads in full asks to stop twice, and the second may come when it's done.
await p.goto(`${url}/offline/${JUDGE}/sign-in`); await p.waitForURL(/heatlist$/); await open_("heat/9001"); is("set up again", await shown(), "32F-");
await mark(2, "3"); await sync(); const kept = marks();
is("asked to stop once it has stopped, it has", JSON.stringify([await ask("stop"), await ask("stop"), await p.evaluate(() => navigator.serviceWorker.getRegistrations().then(r => r.length))]), '[{"stopped":true},{"stopped":true},0]');
await sync(); is("and nothing's left behind, whatever else it's asked", await p.evaluate(async () => [...(await indexedDB.databases()).map(d => d.name), ...await caches.keys()].filter(n => n.startsWith("moon-river")).join()), "");
await open_("heat/9001"); is("and the scores are the server's", await shown() === kept, true);
is("the pages don't go on logging errors", logged < 60, true); console.log(`     ${logged} logged`);
is("no errors", errors.join("; "), "");
await c.close(); await down(); proxy.close(); for (const s of open) s.destroy();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
