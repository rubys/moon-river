// Live updates in a real browser, with the real Navigator holding the WebSockets, or this app without it.
//   node live.mjs DATABASE [--alone] [SCREENSHOT_DIR]    (after bin/build and bin/assets; works on a copy)
// Navigator is built from NAVIGATOR (~/git/navigator) the first time, into .toolchain/.
import { chromium } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, alone = process.argv.includes("--alone"), [database, shots] = process.argv.slice(2).filter(a => a !== "--alone");
if (!database) { console.log("usage: node live.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const navigator = repo + ".toolchain/navigator";
if (!alone && !existsSync(navigator)) execFileSync("go", ["build", "-o", navigator, "./cmd/navigator"], { cwd: process.env.NAVIGATOR || homedir() + "/git/navigator", stdio: "inherit" });
const run = mkdtempSync(tmpdir() + "/moon-river-"), file = run + "/event.sqlite3"; copyFileSync(database, file);
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 3000", file, query]).toString().trim();
// A semi-final and its final, with two judges, by the first nine entries; two halves of a split final; and a picture.
const now = "'2026-01-01 00:00:00', '2026-01-01 00:00:00'";
const nine = sql("SELECT e.id FROM entries e JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE l.back IS NOT NULL AND f.id <> 0 GROUP BY l.back ORDER BY l.back LIMIT 9").split("\n");
if (nine.length < 9) { console.log("needs nine couples"); process.exit(1); }
const picture = "abcdefghijklmnopqrstuvwxyz12";
mkdirSync(`${run}/storage/ab/cd`, { recursive: true }); copyFileSync(repo + "public/intertwingly.png", `${run}/storage/ab/cd/${picture}`);
sql(`UPDATE events SET current_heat = NULL, multi_scoring = '1'; DELETE FROM active_storage_attachments;
  INSERT INTO active_storage_blobs (id, key, filename, content_type, service_name, byte_size, created_at) VALUES (900001, '${picture}', 'Poster (1).png', 'image/png', 'local', 1, '2026-01-01 00:00:00');
  INSERT INTO active_storage_attachments (name, record_type, record_id, blob_id, created_at) VALUES ('counter_art', 'Event', 1, 900001, '2026-01-01 00:00:00');
  INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (900001, 'Judge, First', 'Judge', 0, ${now}), (900002, 'Judge, Second', 'Judge', 0, ${now});
  INSERT INTO dances (id, name, "order", heat_length, semi_finals, created_at, updated_at) VALUES (900001, 'Test Semi', 90001, 1, 1, ${now}), (900002, 'Test Split', 90002, 1, 1, ${now}), (900003, 'Test Split', -90003, 1, 1, ${now});`);
let id = 900000;
const heat = (number, dance, entry) => { id++; sql(`INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (${id}, ${number}, 'Multi', ${dance}, ${entry}, ${now})`); return id; };
const semi = nine.map(e => heat(9001, 900001, e));
const score = (heat, judge, slot, value) => sql(`INSERT INTO scores (heat_id, judge_id, slot, value, created_at, updated_at) VALUES (${heat}, ${judge}, ${slot}, '${value}', ${now})`);
semi.slice(0, 5).forEach(h => score(h, 900001, 1, 1)); semi.forEach((h, i) => i && score(h, 900002, 1, 1)); score(semi[1], 900001, 2, 1);
for (const [i, dance] of [[0, 900002], [1, 900003]]) { const h = heat(9002 + i, dance, nine[i]); score(h, 900001, 1, 1); score(h, 900001, 2, 1); }

const root = "/showcase/2025/test", port = alone ? 5197 : 5195, url = `http://127.0.0.1:${port}${root}`;
writeFileSync(run + "/navigator.yml", `server:\n  listen: ${port}\n  hostname: 127.0.0.1\ncable:\n  enabled: true\n  path: ${root}/cable\n  broadcast_path: /_broadcast\nroutes:\n  reverse_proxies:\n    - name: moon-river\n      path: "^/"\n      target: http://127.0.0.1:${port + 1}\n`);
const servers = [
  ...(alone ? [] : [spawn(navigator, [run + "/navigator.yml"], { cwd: run, stdio: "ignore" })]),
  spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
    env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_STORAGE: run + "/storage", RAILS_APP_DB: "event", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: alone ? port : port + 1, ...(!alone && { TURBO_CABLE_BROADCAST_URL: `http://127.0.0.1:${port}/_broadcast` }) } })];
process.on("exit", () => servers.forEach(s => s.kill()));
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { if ((await fetch(url + "/up")).ok) break; } catch { } await new Promise(r => setTimeout(r, 100)); }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const errors = [];
const page = async path => {
  const p = await browser.newPage({ viewport: { width: 1180, height: 820 } }); p.setDefaultTimeout(8000);
  p.on("pageerror", e => errors.push(e.message)); p.on("response", r => { if (r.status() >= 400) errors.push(`${r.status()} ${r.url()}`); });
  const joined = new Promise(yes => p.on("websocket", ws => ws.on("framereceived", f => { if (`${f.payload}`.includes('"subscribed"')) yes(); })));
  await p.goto(url + path);
  if (!path.includes("/heat/")) await Promise.race([joined, new Promise((_, no) => setTimeout(() => no(new Error(`${path} never subscribed`)), 8000))]);
  return p;
};
const shot = async (p, name) => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };

// The callbacks page follows the judges.
const callbacks = await page("/scores/callbacks"); await shot(callbacks, "callbacks");
const called = () => callbacks.evaluate(() => [...[...document.querySelectorAll("h2")].find(h => h.innerText === "Test Semi").nextElementSibling.querySelectorAll("tbody tr")].map(r => r.cells[0].innerText + (r.innerText.includes("✓") ? "+" : "-")).join(" "));
is("four couples have two callbacks, and go on", await called(), "2+ 2+ 2+ 2+ 1- 1- 1- 1- 1-");
is("both halves of a split are listed", await callbacks.locator("h2", { hasText: "Test Split - Heat" }).count(), 2);
const judge = await page("/scores/900001/heat/9001/1");
await judge.waitForFunction(() => window.Turbo && !document.querySelector("input[type=checkbox]")?.disabled);
const before = await called();
await judge.check(`input[name="${semi[7]}"]`);
for (let i = 0; i < 80 && await called() === before; i++) await callbacks.waitForTimeout(100);
is("a judge's mark is on the page without a reload", await called(), "2+ 2+ 2+ 2+ 2+ 1- 1- 1- 1-");

// So does the counter, from the emcee's button, on every screen.
const counters = [await page("/public/counter"), await page("/event/counter?layout=split")];
const shown = p => p.innerText(".counter-number");
is("nothing has started", await shown(counters[0]), "0");
is("a picture whose name has parentheses is behind it", await counters[0].evaluate(async () => { const at = getComputedStyle(document.querySelector("[style*=background-image]")).backgroundImage; const r = await fetch(at.slice(5, -2)); return r.status + " " + r.headers.get("content-type"); }), "200 image/png");
const emcee = await page("/scores/900001/heat/9001/1?style=emcee");
await emcee.waitForFunction(() => window.Turbo); await emcee.waitForTimeout(300);
await emcee.getByRole("button", { name: "Start Heat" }).click();
for (const p of counters) await p.waitForFunction(() => document.querySelector(".counter-number").innerText === "9001");
is("both counters show the heat", (await Promise.all(counters.map(shown))).join(" "), "9001 9001");
is("with everyone in it", await counters[1].locator(".counter-couple").count(), 9);
await emcee.waitForFunction(() => { const b = [...document.querySelectorAll("button")].find(b => b.innerText.includes("Start Heat")); return !b || b.style.display === "none"; });
is("it's saved", sql("SELECT current_heat FROM events"), "9001");
await shot(counters[0], "counter"); await shot(counters[1], "counter-split");
await emcee.reload();
is("and the button is gone", await emcee.getByRole("button", { name: "Start Heat" }).count(), 0);
if (!alone) {
  // Navigator goes away for longer than one try, and a heat is started meanwhile. It can't say so when it's back, so the page asks.
  servers[0].kill(); await new Promise(r => setTimeout(r, 5000)); sql("UPDATE events SET current_heat = 9002");
  servers[0] = spawn(navigator, [run + "/navigator.yml"], { cwd: run, stdio: "ignore" });
  is("after Navigator was away, the counter has the heat that's on", await counters[0].waitForFunction(() => document.querySelector(".counter-number").innerText === "9002", null, { timeout: 15_000 }).then(() => true, () => false), true);
}
is("no errors in the pages", errors.join("; "), "");
await browser.close();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
