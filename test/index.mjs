// From the map to an event in Chromium: the maps and their arrows, a studio's events, an event's front page, and the keys that go from one to another.
//   node index.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build and bin/assets; works on copies)
import { chromium } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node index.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-index-"), port = 5260, url = `http://127.0.0.1:${port}`; mkdirSync(run + "/from");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
for (const name of ["2026-alpha", "2027-alpha-spring", "2027-alpha-fall"]) {
  copyFileSync(database, `${run}/from/${name}.sqlite3`);
  execFileSync("sqlite3", [`${run}/from/${name}.sqlite3`, `UPDATE events SET name = 'Event ${name}'`]);
}
execFileSync("sqlite3", [run + "/from/index.sqlite3", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, latitude float, longitude float, user_id integer, sisters varchar, trust_level integer);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar);
  INSERT INTO locations (id, key, name, latitude, longitude) VALUES (1, 'alpha', 'Alpha Hall', 40, -80), (2, 'beta', 'Beta Hall', 50.4, 30.5);
  INSERT INTO showcases VALUES (1, 2026, 'showcase', 'Showcase', 1, 1, '2026-03-06'), (2, 2027, 'spring', 'Spring Fling', 1, 2, '2027-04-02 - 2027-04-03'), (3, 2027, 'fall', 'Fall Ball', 1, 3, NULL);`]);
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "ignore", env: { ...process.env, EVENTS_FROM: run + "/from", RAILS_DB_VOLUME: run + "/copies", RAILS_RELATIVE_URL_ROOT: "", PORT: port } });
process.on("exit", () => { server.kill(); });
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 100; i++) { try { if ((await fetch(url + "/up")).ok) break; } catch { } await new Promise(r => setTimeout(r, 50)); }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true }), p = await browser.newPage({ viewport: { width: 1180, height: 1000 } }), errors = [];
p.setDefaultTimeout(8000); // Turbo stumbles over a link in an SVG, and leaves it to the browser. showcase's page has the same, and reports it to an address that isn't here.
p.on("pageerror", e => { if (e.message !== "t.href.startsWith is not a function" || !e.stack.includes("/turbo.min-")) errors.push(e.message); });
// Live updates need Navigator, which isn't here.
p.on("response", r => { if (r.status() >= 400 && !/\/cable|\/events\/console$/.test(r.url())) errors.push(`${r.status()} ${r.url()}`); });
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const at = async path => { await p.waitForURL(url + path); return new URL(p.url()).pathname; };
await p.goto(url + "/");
is("the address alone leads to the map", await at("/studios/"), "/studios/");
const shown = () => p.evaluate(() => [...document.querySelectorAll("main svg")].findIndex(s => s.style.display !== "none"));
is("which has a coast", await p.evaluate(() => document.querySelectorAll("main svg")[0].querySelectorAll("path").length > 40), true);
is("and is of the United States", await shown(), 0); await shot("map");
await p.locator("a[rel=next]").click(); is("the arrow turns to Europe", await shown(), 1);
is("with a studio on it", await p.locator("main svg").nth(1).locator("a").count(), 1);
await p.locator("#studios-list a", { hasText: "Alpha Hall" }).hover();
is("pointing at a studio's name turns back to its map", await shown(), 0);
is("and lights its dot", await p.locator("main svg").first().locator("circle").evaluate(c => c.style.fill), "red");
await p.locator("main svg").first().locator("a").click(); is("its dot leads to its events", (await at("/studios/alpha")).length > 0, true);
await p.locator("h1").waitFor(); is("which are listed", (await p.locator("main ul ul a").allInnerTexts()).map(t => t.trim().replace(/\s+/g, " ")).join("; "), "Spring Fling - April 2 – 3; Fall Ball"); await shot("studio");
await p.locator("main a", { hasText: "Spring Fling" }).click(); is("an event's link is to its front page", await at("/2027/alpha/spring/"), "/2027/alpha/spring/");
is("that says which it is", await p.locator("h1").innerText(), "Event 2027-alpha-spring"); await shot("front");
await p.keyboard.press("ArrowRight"); await at("/2027/alpha/fall/"); is("right goes to the next", await p.locator("h1", { hasText: "fall" }).innerText(), "Event 2027-alpha-fall");
await p.keyboard.press("ArrowLeft"); await at("/2027/alpha/spring/"); await p.locator("h1", { hasText: "spring" }).waitFor();
await p.keyboard.press("ArrowLeft"); is("left goes back, into the year before", await at("/2026/alpha/"), "/2026/alpha/"); await p.locator("h1", { hasText: "2026" }).waitFor();
await p.keyboard.press("ArrowUp"); is("up goes to the studio", await at("/studios/alpha"), "/studios/alpha");
await p.goto(url + "/2026/alpha/"); await p.locator("main a", { hasText: "Studios" }).click(); is("the front page leads on", await at("/2026/alpha/studios"), "/2026/alpha/studios");
await p.locator("main a", { hasText: "Back to Event" }).click(); is("and is come back to", await at("/2026/alpha"), "/2026/alpha"); await p.locator("h1", { hasText: "2026" }).waitFor();
await p.goto(url + "/studios/"); await p.locator("a.btn-green:text-is('Documentation')").click(); is("the map leads to the documentation", await at("/docs/"), "/docs/");
await p.locator("main a", { hasText: "Glossary" }).first().click(); await at("/docs/Glossary"); await p.locator("body > a img").click(); is("and its logo back to the map", await at("/studios/"), "/studios/");
is("nothing went wrong on the way", errors.join("; "), "");
await browser.close(); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
