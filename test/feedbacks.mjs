// The editor of feedback buttons, in a real browser: naming, abbreviating, dragging, and what judges get.
//   node feedbacks.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node feedbacks.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`PRAGMA foreign_keys = OFF; DELETE FROM feedbacks; UPDATE events SET open_scoring = '&', closed_scoring = '=', heat_range_cat = 0;
  INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (9000, 'Judge, Judy', 'Judge', 0, 0, 0);`);
const heat = sql("SELECT min(number) FROM heats WHERE number > 0 AND category IN ('Open', 'Closed') AND number = cast(number AS integer) AND dance_id IN (SELECT id FROM dances WHERE heat_length IS NULL)").replace(".0", "");
const kept = () => sql('SELECT group_concat("order" || ":" || value || "=" || abbr, ", ") FROM (SELECT * FROM feedbacks ORDER BY "order")'.replaceAll('":"', "':'").replaceAll('"="', "'='").replace('", "', "', '"));
const url = "http://127.0.0.1:5272/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: ["ignore", "ignore", "inherit"],
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5272" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1400 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
// Live updates need Navigator, which isn't here.
p.on("response", r => { if (r.status() >= 400 && !/\/cable|\/events\/console$/.test(r.url())) errors.push(`${r.status()} ${r.url()}`); });
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png`, fullPage: true }); };
const names = () => p.locator("#buttons input").evaluateAll(all => all.map(x => x.value).join("|"));
const legend = () => p.locator("#abbreviations input").evaluateAll(all => all.map(x => x.value + (x.classList.contains("bg-red-300") ? "!" : "")).join(" "));
// Types something into a box, and waits for the page that comes of saving it.
const type = async (box, text) => { const [saved] = await Promise.all([p.waitForResponse(r => r.request().method() === "GET" && r.url().endsWith("/feedbacks")), (async () => { await p.fill(box, text); await p.locator(box).blur(); })()]); await saved.finished(); await p.waitForTimeout(200); };
const drag = async (from, to) => { const [r] = await Promise.all([p.waitForResponse(r => r.url().endsWith("/feedbacks/drop")), p.locator(`#buttons input[name="${from}"]`).dragTo(p.locator(`#buttons input[name="${to}"]`))]); await r.finished(); await p.waitForTimeout(200); };
const judged = async () => { const j = await browser.newPage(); await j.goto(`${url}/scores/9000/heat/${heat}`); const said = await j.locator(".good").first().locator("button").evaluateAll(all => all.map(b => b.querySelector("abbr").textContent + "=" + b.querySelector("span").textContent.replace(/\u200b/g, "")).join(", ")); await j.close(); return said; };

await p.goto(url + "/event/settings?tab=Advanced"); await p.click("a:text-is('Feedback')"); await p.waitForSelector("h1:text-is('Feedback Buttons')"); await p.waitForFunction(() => window.Turbo); await p.waitForTimeout(300); await shot("feedbacks");
const usual = "F=Frame, P=Posture, FW=Footwork, LF=Lead/Follow, T=Timing, S=Styling";
is("judges have the usual ones", await judged(), usual);
is("and so does the editor", await names(), "Frame|Posture|Footwork|Lead/Follow|Timing|Styling||||"); is("with nothing saved", kept(), "");
await type("#abbr-2", "PO"); is("an abbreviation alone leaves the names", kept(), "1:Frame=F, 2:Posture=PO, 3:Footwork=FW, 4:Lead/Follow=LF, 5:Timing=T, 6:Styling=S");
await type('#buttons input[name="8"]', "Big Smile"); is("one that's added goes by its capitals", await legend(), "BS F FW LF PO S T"); is("and the others by what they were given", kept().includes("2:Posture=PO, "), true);
await type('#buttons input[name="9"]', "smile"); is("without capitals it asks for one", (await legend()).split(" ")[0], "!"); await shot("feedbacks-unclear");
await type("#abbr-9", "F"); is("two that are the same show", await legend(), "BS F! F! FW LF PO S T");
await type("#abbr-9", "SM"); is("until they aren't", await legend(), "BS F FW LF PO S SM T");
await drag(1, 3); is("one is moved down", await names(), "Posture|Footwork|Frame|Lead/Follow|Timing|Styling||Big Smile|smile|"); await drag(9, 1);
is("and one up", await names(), "smile|Posture|Footwork|Frame|Lead/Follow|Timing||Styling|Big Smile|"); await drag(7, 2);
is("an empty place moves nothing", await names(), "smile|Posture|Footwork|Frame|Lead/Follow|Timing||Styling|Big Smile|"); await drag(1, 10);
is("past the last is last", await names(), "Posture|Footwork|Frame|Lead/Follow|Timing|Styling||Big Smile|smile|");
await type('#buttons input[name="1"]', ""); is("one that's made blank goes", await names(), "|Footwork|Frame|Lead/Follow|Timing|Styling||Big Smile|smile|");
is("that's what judges have", (await judged()).split(", ").filter(b => b !== "=").join(", "), "FW=Footwork, F=Frame, LF=Lead/Follow, T=Timing, S=Styling, BS=Big Smile, SM=smile");
p.once("dialog", d => d.dismiss()); await p.click("button:text-is('Reset')"); await p.waitForTimeout(300); is("a reset is asked about", kept() !== "", true);
p.once("dialog", d => d.accept()); await p.click("button:text-is('Reset')"); await p.waitForFunction(() => document.querySelector('#buttons input[name="1"]').value === "Frame"); is("and brings the usual ones back", kept(), ""); is("for judges too", await judged(), usual);
await drag(2, 1); is("moving one of those keeps them all", kept(), "1:Posture=P, 2:Frame=F, 3:Footwork=FW, 4:Lead/Follow=LF, 5:Timing=T, 6:Styling=S");
await p.click("a:text-is('Back to Settings')"); await p.waitForSelector("a:text-is('Feedback')");

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
