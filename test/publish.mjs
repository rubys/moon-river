// The Publish page in a real browser: what's changed there is saved at once, and every link gives what it says.
//   node publish.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node publish.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
const url = "http://127.0.0.1:5218/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5218" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1500 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422 && !r.url().endsWith("/events/console")) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const notice = async () => { await p.waitForSelector("#notice"); return p.innerText("#notice"); };
const open = async path => { await p.goto(url + path); await p.waitForTimeout(300); };
sql("UPDATE events SET font_family = 'Georgia', font_size = '100%', include_times = 1, print_studio_heats = 0, backnums = 1, judge_comments = 1, assign_judges = 1");
const saved = async (what, want) => { for (let i = 0; i < 30 && sql(`SELECT ${what} FROM events`) !== want; i++) await p.waitForTimeout(100); is(`${what} is saved`, sql(`SELECT ${what} FROM events`), want); };
await open("/event/publish"); if (shots) await p.screenshot({ path: `${shots}/publish.png`, fullPage: true });
await p.selectOption("#event_font_family", { label: "Verdana" }); await saved("font_family", "Verdana");
await p.fill("#event_font_size", "85%"); await p.press("#event_font_size", "Tab"); await saved("font_size", "85%");
await p.uncheck("#event_include_times"); await saved("include_times", "0");
await p.check("#event_print_studio_heats"); await saved("print_studio_heats", "1");
is("the others are as they were", sql("SELECT font_family || font_size || include_times FROM events"), "Verdana85%0");
await open("/event/publish");
is("and shown", await p.evaluate(() => [...document.querySelectorAll("form [id^=event_]")].map(x => x.type === "checkbox" ? x.checked : x.value).join()), "Verdana,85%,false,true");
const links = await p.evaluate(() => [...document.querySelectorAll("main ul.ml-8 li > a[href]")].map(a => [a.textContent, a.href]));
const kinds = { pdf: ["application/pdf", "%PDF"], xlsx: ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "PK"], csv: ["text/csv", ""], sqlite3: ["text/plain", "PRAGMA"] };
await Promise.all(links.filter(([, to]) => !/public|certificates/.test(to)).map(async ([name, to]) => {
  const r = await fetch(to), start = new TextDecoder("latin1").decode((await r.arrayBuffer()).slice(0, 8)), [kind, first] = kinds[to.match(/\.(\w+)(\?|$)/)[1]];
  is(name, `${r.status} ${r.headers.get("content-type").split(";")[0]} ${start.startsWith(first)}`, `200 ${kind} true`); }));
is("links", links.length >= 18, true);
// What showcase has a web page for goes to the PDF.
const student = sql("SELECT id FROM people WHERE type = 'Student' ORDER BY id LIMIT 1"), studio = sql("SELECT id FROM studios WHERE id > 0 ORDER BY id LIMIT 1"), pro = sql("SELECT id FROM people WHERE type = 'Professional' AND studio_id > 0 ORDER BY id LIMIT 1");
const pages = ["people/back-numbers", "people/labels", "people/heats", "people/scores", "people/guest-passes", "studios/invoices", "heats/book?type=judge", "heats/djlist", "answers/report",
  ...["heats", "scores", "invoice"].map(x => `people/${student}/${x}`), `people/${pro}/instructor_invoice`, ...["heats", "scores", "invoice", "student-invoices"].map(x => `studios/${studio}/${x}`)];
await Promise.all(pages.map(async page => { const r = await fetch(`${url}/${page}`); await r.arrayBuffer(); is(page, `${r.status} ${r.headers.get("content-type")} ${r.redirected} ${r.url.includes("type=judge")}`, `200 application/pdf true ${page.includes("judge")}`); }));
await p.click("a[href$='/event/qrcode']"); await p.waitForURL("**/event/qrcode"); is("the QR code's page", await p.innerText("main div.text-center:last-child"), "Scan QRCode to see list of heats"); await shot("qrcode");
// The heats that anyone may see.
const [number, name] = sql("SELECT h.number || '|' || p.name FROM heats h JOIN entries e ON e.id = h.entry_id JOIN people p ON p.id = e.lead_id WHERE h.number > 0 AND p.id > 0 AND h.number = round(h.number) ORDER BY h.number DESC LIMIT 1").split("|"), family = name.split(",")[0];
await p.goto(links.find(([n]) => n === "Heats")[1]); await p.waitForTimeout(500);
const rows = () => p.evaluate(() => [...document.querySelectorAll("tbody tr")].filter(r => r.style.display !== "none").map(r => r.querySelector("[data-index]").textContent));
is("a page of heats, at most 100 rows", (await rows()).length > 0 && (await rows()).length <= 100, true); await shot("heats");
await p.fill("input", family); await p.waitForTimeout(200); const found = await rows();
is("only theirs when searched", found.length > 0 && found.every(r => r.toLowerCase().includes(family.toLowerCase())), true);
await p.fill("input", ""); await p.waitForTimeout(200);
await fetch(`${url}/event/start_heat?heat=${parseInt(number)}`, { method: "POST", headers: { Origin: "http://127.0.0.1:5218" } }); await p.reload(); await p.waitForTimeout(1200);
is("goes to the heat on the floor", await p.evaluate(n => { const s = [...document.querySelectorAll("thead span")].find(s => s.textContent === n); return !!s && s.closest("thead").style.display !== "none"; }, String(parseInt(number))), true);
await open("/answers"); is("answers", await p.innerText("h1"), "Question Answers Summary");
// (A save goes on to the settings, which only Rails has so far. The page's script doesn't look.)
is("errors", errors.filter(e => !e.endsWith("/event/settings")).join("; "), "");
await browser.close(); server.kill(); console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
