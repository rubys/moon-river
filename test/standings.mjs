// The pages of scores that Summary links to, in a real browser: what they add up to, who ties, their links, and that an open one follows the judges.
//   node standings.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy. live.mjs has updates by way of Navigator)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node standings.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
const at = "'2026-01-01 00:00:00', '2026-01-01 00:00:00'";
// Two studios, a judge, two professionals, and three students at one level: two who dance with a professional, and a couple of the third with the first.
sql(`PRAGMA foreign_keys = OFF; DELETE FROM scores; DELETE FROM recordings; UPDATE events SET open_scoring = '1', closed_scoring = 'G', multi_scoring = '1', heat_range_cat = 0, pro_heats = 1, strict_scoring = 0, column_order = 1;
  INSERT INTO levels (id, name, created_at, updated_at) VALUES (9001, 'Test & Level', ${at}); INSERT INTO ages (id, category, description, created_at, updated_at) VALUES (9001, 'T', '100+', ${at});
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test East', 0, ${at}), (9002, 'Test West', 0, ${at});
  INSERT INTO people (id, name, type, role, studio_id, back, level_id, age_id, created_at, updated_at) VALUES (9000, 'Judge, Judy', 'Judge', NULL, 0, NULL, NULL, NULL, ${at}),
    (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, 9001, NULL, NULL, ${at}), (9002, 'Coach, Casey', 'Professional', 'Follower', 9002, NULL, NULL, NULL, ${at}),
    (9003, 'Student, Sam', 'Student', 'Follower', 9001, NULL, 9001, 9001, ${at}), (9004, 'Pupil, Pat', 'Student', 'Follower', 9002, NULL, 9001, 9001, ${at}), (9005, 'Student, Lee', 'Student', 'Leader', 9002, 9005, 9001, 9001, ${at});
  INSERT INTO categories (id, name, "order", created_at, updated_at) VALUES (9001, 'Test Category', 9001, ${at});
  INSERT INTO dances (id, name, "order", open_category_id, closed_category_id, pro_open_category_id, created_at, updated_at) VALUES (9001, 'Test Waltz', 9001, 9001, 9001, 9001, ${at}), (9002, 'Test Tango', 9002, 9001, 9001, 9001, ${at});
  INSERT INTO dances (id, name, "order", heat_length, multi_category_id, created_at, updated_at) VALUES (9003, 'Test All-Around', 9003, 2, 9001, ${at});
  INSERT INTO entries (id, lead_id, follow_id, age_id, level_id, created_at, updated_at) VALUES (9001, 9001, 9003, 9001, 9001, ${at}), (9002, 9001, 9004, 9001, 9001, ${at}), (9003, 9005, 9003, 9001, 9001, ${at}), (9004, 9001, 9002, 9001, 9001, ${at});
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (9001, 9001, 'Open', 9001, 9001, ${at}), (9002, 9001, 'Open', 9001, 9002, ${at}), (9003, 9002, 'Closed', 9001, 9003, ${at}),
    (9004, 9003, 'Open', 9001, 9004, ${at}), (9005, 9004, 'Open', 9001, 9004, ${at}), (9006, 9005, 'Open', 9002, 9004, ${at}), (9007, 9006, 'Multi', 9003, 9001, ${at}), (9008, 9006, 'Multi', 9003, 9002, ${at});`);
const score = (heat, value) => sql(`INSERT INTO scores (judge_id, heat_id, value, created_at, updated_at) VALUES (9000, ${heat}, '${value}', ${at})`);
for (const [heat, value] of [[9001, 1], [9002, 1], [9003, "G"], [9004, 1], [9005, 2], [9006, 3]]) score(heat, value);
const url = "http://127.0.0.1:5271/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: ["ignore", "ignore", "inherit"],
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5271" } });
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
// The rows of the table after a heading.
const rows = (heading, nth = 0) => p.evaluate(([heading, nth]) => {
  let at = [...document.querySelectorAll("h2, h3")].filter(h => h.innerText === heading)[nth]; if (!at) return `no ${heading}`;
  while (at && at.tagName !== "TABLE") at = at.nextElementSibling || at.parentElement;
  return [...at.querySelectorAll("tr")].filter(r => r.querySelector("td")).map(r => [...r.cells].map(c => c.innerText.trim()).filter(t => t).join(" ")).join("; ");
}, [heading, nth]);
const go = async link => { await p.goto(url + "/event/summary"); await p.click(`a:text-is("${link}")`); await p.waitForSelector("a:text-is('Back to summary')"); };

await go("Scores by level"); await shot("by-level");
is("everyone who ties for the most is there", await rows("Test & Level"), "Followers 5 Pat Pupil; Followers 5 Sam Student; Couples 3 Sam and Lee Student");
await p.click("a:text-is('Couples')"); await p.waitForSelector("h1:text-is('Scores by Level')"); is("their link is to their part of the page", new URL(p.url()).hash, "#Couples-Test-Level");
is("which is there", await p.locator("#Couples-Test-Level").innerText(), "Test & Level"); is("with a mark in its column", await rows("Test & Level", 1), "3 Sam and Lee Student 1"); await shot("by-level-all");
await p.click("a:text-is('By level scores')"); await p.waitForSelector("h1:text-is('Top Scores by Level')");
await p.click("a:text-is('Sam')"); await p.waitForURL(url + "/people/9003"); is("a name leads to the person", new URL(p.url()).pathname.split("/").at(-1), "9003");

// The page looks again when it hears of a score.
await go("Scores by level"); await p.waitForFunction(() => window.Turbo && window.Stimulus?.controllers?.some(c => c.identifier === "live-scores") !== false); await p.waitForTimeout(500);
score(9002, 1); await p.evaluate(() => document.getElementById("last-score-update").textContent = "now");
for (let i = 0; i < 50 && !(await rows("Test & Level")).startsWith("Followers 10"); i++) await p.waitForTimeout(100);
is("a new score is shown without a reload", await rows("Test & Level"), "Followers 10 Pat Pupil; Couples 3 Sam and Lee Student");

await go("Scores by age"); is("the same by age", await rows("100+"), "Followers 10 Pat Pupil; Couples 3 Sam and Lee Student");
await go("Scores by studio"); await shot("by-studio");
is("a couple's points are shared by their studios", await rows("Test & Level"), "12 Test West 1 2; 7 Test East 1 1"); is("and so is what they're averaged over", await rows("Overall Averages"), "4.60 Test West 100% 100%; 4.33 Test East 100% 100%");
is("the best is named", await p.locator("h1").first().innerText(), "Top Studio: Test West");
const hints = () => p.locator("[data-controller=info-box]").count(), before = await hints();
score(9001, 1); await p.waitForTimeout(500); await p.evaluate(() => document.getElementById("last-score-update").textContent = "now");
for (let i = 0; i < 50 && !(await rows("Test & Level")).includes("12 Test East"); i++) await p.waitForTimeout(100);
is("that page follows too", await rows("Test & Level"), "12 Test East 1 2; 12 Test West 1 2"); is("without another set of hints", await hints(), before);
is("and both are the best", await p.locator("h1").first().innerText(), "Top Studios: Test East, Test West");

await go("Pro Scores"); await shot("pros"); is("professionals' points are from every heat of a dance", await rows("Test Waltz"), "8 Terry Teacher Casey Coach 1 1"); is("and of another", await rows("Test Tango"), "2 Terry Teacher Casey Coach 1");
await go("Instructor Scores"); await shot("instructor");
is("an instructor has their students' points, and their own", await p.evaluate(() => [...document.querySelectorAll("#instructor-scores tr")].find(r => r.innerText.includes("Terry Teacher"))?.cells[0].innerText.trim()), "30");
await go("Multi Scores"); is("a competition without scores isn't there", await p.locator("text=No scores entered yet.").count(), 1);
score(9007, 1); score(9007, 2); score(9008, 1); await p.reload(); await shot("multis");
is("one with them is", await rows("Heat 9006: Test All-Around"), "8 Terry Teacher Sam Student");
await p.click("h2:text-is('Heat 9006: Test All-Around')"); await p.waitForSelector("h1:text-is('Multi Scores')"); is("and leads to everyone's", await rows("Heat 9006: Test All-Around"), "8 Terry Teacher Sam Student 1 1; 5 Terry Teacher Pat Pupil 1");
// A final in which one couple has no place in the first dance, and whose first couple is scratched.
sql(`PRAGMA foreign_keys = OFF; INSERT INTO dances (id, name, "order", heat_length, semi_finals, multi_category_id, created_at, updated_at) VALUES (9004, 'Test Final', 9004, 2, 1, 9001, ${at});
  INSERT INTO multis (id, parent_id, dance_id, created_at, updated_at) VALUES (9001, 9004, 9001, ${at}), (9002, 9004, 9002, ${at});
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (9009, -9007, 'Multi', 9004, 9004, ${at}), (9010, 9007, 'Multi', 9004, 9001, ${at}), (9011, 9007, 'Multi', 9004, 9002, ${at});
  INSERT INTO scores (judge_id, heat_id, slot, value, created_at, updated_at) VALUES (9000, 9010, 2, '1', ${at}), (9000, 9011, 1, '1', ${at}), (9000, 9011, 2, '2', ${at});`);
await p.reload(); const final = await p.locator("tr", { has: p.locator("th:text-is('Test Tango')") }).locator("xpath=ancestor::table").locator("tr").evaluateAll(all => all.map(r => [...r.cells].map(c => c.innerText.trim() || "-").join(" ")).join("; ")); await shot("multis-all");
is("a place is under its own dance", final, "Rank Lead Follow Test Waltz Test Tango; 1 Terry Teacher Sam Student - 1; 2 Terry Teacher Pat Pupil 1 2");
is("in the heat that's danced", await p.locator("h2", { hasText: "Test Final" }).innerText(), "Heat 9007: Test Final - Scrutineering");
// How its places were worked out. Another part of it shares its heat, and Terry leads both couples, so a number doesn't say which.
sql(`PRAGMA foreign_keys = OFF; INSERT INTO dances (id, name, "order", heat_length, semi_finals, multi_category_id, created_at, updated_at) VALUES (9005, 'Test Final', -9005, 2, 1, 9001, ${at});
  INSERT INTO multi_levels (id, name, dance_id, created_at, updated_at) VALUES (9004, 'Part One', 9004, ${at}), (9005, 'Part Two', 9005, ${at});
  INSERT INTO multis (id, parent_id, dance_id, created_at, updated_at) VALUES (9003, 9005, 9001, ${at}), (9004, 9005, 9002, ${at});
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (9012, 9007, 'Multi', 9005, 9003, ${at});
  INSERT INTO scores (judge_id, heat_id, slot, value, created_at, updated_at) VALUES (9000, 9012, 1, '3', ${at}), (9000, 9012, 2, '3', ${at});`);
await p.reload(); await p.locator("a:text-is('Calculations')").first().click(); await p.waitForSelector("h1:text-is('Skating System Calculations')"); await shot("skating");
const placed = () => p.locator("#skating-content tbody tr").evaluateAll(all => all.map(r => [...r.cells].map(c => c.innerText.trim() || "-").join(" ")).join("; "));
is("it's about one part", await p.locator("h2").first().innerText(), "Test Final (Part One)");
is("with its places", await placed(), "1 9001 Terry Teacher Sam Student - 1; 2 9001 Terry Teacher Pat Pupil 1 2");
const steps = title => p.locator("#skating-content .bg-white", { has: p.locator(`h3:text-is("${title}")`) }).last().locator("p.mb-1, li").evaluateAll(all => all.map(x => x.innerText.trim()).join(" / "));
is("and only its own couples' marks", await steps("Individual Dance: Test Tango"), "Starting single dance placement calculation (Rules 5-8) / Found 2 competitors with marks / Majority required: 1 mark / Examining place 1: / - Terry Teacher and Sam Student: 1 mark for place 1 or better / Rule 6: Terry Teacher and Sam Student has clear majority (1 mark) - assigned rank 1 / Examining place 2: / - Terry Teacher and Pat Pupil: 1 mark for place 2 or better / Rule 6: Terry Teacher and Pat Pupil has clear majority (1 mark) - assigned rank 2 / Final single dance rankings determined");
is("which come to its places", (await steps("Multi-Dance Compilation")).split("Final multi-dance rankings: / ")[1], "Terry Teacher and Sam Student: 1 / Terry Teacher and Pat Pupil: 2");
await p.waitForFunction(() => window.Turbo); await p.waitForTimeout(500);
sql("UPDATE scores SET value = '5' WHERE heat_id = 9010"); sql("UPDATE scores SET value = '1' WHERE heat_id = 9011"); score(9010, 1); sql("UPDATE scores SET slot = 1 WHERE heat_id = 9010 AND slot IS NULL AND value = '1'"); sql("UPDATE scores SET value = '4' WHERE heat_id = 9010 AND slot = 1");
await p.evaluate(() => document.getElementById("last-score-update").textContent = "now");
for (let i = 0; i < 50 && !(await placed()).startsWith("1 9001 Terry Teacher Pat"); i++) await p.waitForTimeout(100);
is("it follows the judges", await placed(), "1 9001 Terry Teacher Pat Pupil 1 1; 2 9001 Terry Teacher Sam Student 2 2");
await p.click("a:has-text('Back to Results')"); await p.waitForSelector("h1:text-is('Multi Scores')"); is("the way back is to its part", new URL(p.url()).hash, "#Test-Final-Part-One");
is("which is there", await p.locator("#Test-Final-Part-One").innerText(), "Heat 9007: Test Final (Part One) - Scrutineering");
await p.goto(url + "/scores/skating/9003"); is("one that isn't placed like that says so", await p.locator("text=This dance does not use skating system calculations.").count(), 1);
await p.click("a:text-is('Back to summary')"); await p.waitForSelector("h1:text-is('Event Summary')");

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
