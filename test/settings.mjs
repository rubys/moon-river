// An event's settings in a real browser: each tab, the counter's picture, the lists of ages, levels and dances, and starting from another event.
//   node settings.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on copies)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node settings.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/2025-test-spring.sqlite3"); copyFileSync(database, run + "/2025-test-fall.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const ask = (file, query) => execFileSync("sqlite3", ["-cmd", ".timeout 5000", `${run}/${file}.sqlite3`, query], { encoding: "utf8" }).trim();
const sql = query => ask("2025-test-spring", query), fall = query => ask("2025-test-fall", query);
ask("index", `CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar);
  CREATE TABLE locations (id integer, key varchar, name varchar, latitude float, longitude float, locale varchar, logo varchar, user_id integer, sisters varchar, trust_level integer);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, date varchar, "order" integer, location_id integer);
  INSERT INTO locations (id, key, name) VALUES (1, 'test', 'Test'); INSERT INTO showcases VALUES (1, 2025, 'spring', 'Spring', '2025-03-01', 1, 1), (2, 2025, 'fall', 'Fall', '2025-10-01', 2, 1);`);
sql(`UPDATE events SET track_ages = 1, include_open = 1, include_closed = 1, open_scoring = '1', partnerless_entries = 0, heat_range_cat = 0, date = '2025-03-01'`);
// An event with nothing in it.
fall(`PRAGMA foreign_keys = OFF; ${["heats", "scores", "solos", "formations", "entries", "people", "person_options", "answers", "judges", "payments", "studio_pairs", "recordings"].map(t => `DELETE FROM ${t};`).join(" ")} DELETE FROM studios WHERE name <> 'Event Staff';
  DELETE FROM multis; DELETE FROM multi_levels; DELETE FROM dances; UPDATE events SET name = 'Fall', theme = 'Leaves', date = '2025-10-01', column_order = 1;`);
sql("UPDATE events SET column_order = 2");
const url = "http://127.0.0.1:5270/showcase/2025/test/spring", other = "http://127.0.0.1:5270/showcase/2025/test/fall";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: ["ignore", "ignore", "inherit"],
  env: { ...process.env, EVENTS_FROM: run, RAILS_DB_VOLUME: "", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", PORT: "5270" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1500 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png`, fullPage: true }); };
const open = async path => { await p.goto(path.startsWith("http") ? path : url + path); await p.waitForTimeout(300); };
const press = async text => { await Promise.all([p.waitForResponse(r => r.request().method() === "POST"), p.click(text)]); await p.waitForTimeout(500); };
const notice = () => p.locator("#notice").innerText();

await open("/"); await p.click("a:text-is('Summary')"); await p.waitForSelector("h1:text-is('Event Summary')"); await shot("summary");
is("the summary counts students", await p.locator("li", { hasText: /^Student: \d+/ }).first().innerText().then(t => t.match(/\d+/)[0]), sql("SELECT count(*) FROM people WHERE type = 'Student' AND id <> 0"));
await open("/"); await p.click("a:text-is('Settings')"); await p.waitForSelector("h1:text-is('Event Description')"); await shot("settings-description");
await p.fill("#event_name", "Test <Showcase>"); await p.fill("#event_start_date", "2025-04-05"); await p.dispatchEvent("#event_start_date", "change");
await press("button:text-is('Save')"); is("the name's saved", await notice(), "Event was successfully updated."); is("with one day", sql("SELECT name || date FROM events"), "Test <Showcase>2025-04-05");
for (const tab of ["Options", "Judging", "Staff", "Prices", "Heats", "Advanced"]) { await p.click(`a:text-is("${tab}")`); await p.waitForSelector(`a[aria-current=page]:text-is("${tab}")`); await p.waitForTimeout(200); await shot("settings-" + tab.toLowerCase()); }
is("each tab opens", await p.locator("h1").first().innerText(), "Advanced");

await open("/event/settings?tab=Judging");
sql("DELETE FROM scores; INSERT INTO scores (judge_id, heat_id, value, created_at, updated_at) SELECT (SELECT id FROM people WHERE type = 'Judge' LIMIT 1), (SELECT id FROM heats WHERE category = 'Open' LIMIT 1), '2', 0, 0 WHERE EXISTS (SELECT 1 FROM heats WHERE category = 'Open')");
await p.check("#event_open_scoring_g"); await press("button:text-is('Save')");
is("marks change with how they're given", sql("SELECT value FROM scores"), sql("SELECT count(*) FROM heats WHERE category = 'Open'") === "0" ? "" : "G");

const red = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==", "base64");
writeFileSync(run + "/red.png", red); writeFileSync(run + "/notes.txt", "not a picture");
await open("/event/settings?tab=Heats"); await p.setInputFiles("#event_counter_art", run + "/notes.txt"); await p.fill("#event_current_heat", "0"); await press("button:text-is('Save')");
is("only a picture goes behind the counter", await p.innerText("#error_explanation li"), "Counter art Must be an image or video");
await open("/event/settings?tab=Heats"); await p.setInputFiles("#event_counter_art", run + "/red.png"); await press("button:text-is('Save')");
is("a picture's shown", await p.evaluate(() => document.querySelector("main form img").naturalWidth), 1);
is("and it's behind the counter", /counter-art/.test(await fetch(url + "/public/counter").then(r => r.text())), true);

// Two people in the first two ages: a new line before them, and those two the other way round.
const who = () => sql("SELECT group_concat(a.category, ' ') FROM (SELECT * FROM people WHERE id IN (9001, 9002) ORDER BY id) p JOIN ages a ON a.id = p.age_id");
const level = () => sql("SELECT l.name FROM people p JOIN levels l ON l.id = p.level_id WHERE p.id = 9001");
const studio = sql("SELECT min(id) FROM studios WHERE name <> 'Event Staff'"), ages = sql("SELECT id || ':' || category FROM ages ORDER BY id").split("\n").map(a => a.split(":"));
sql(`INSERT INTO people (id, name, type, studio_id, age_id, level_id, created_at, updated_at) VALUES (9001, 'Zz, One', 'Student', ${studio}, ${ages[0][0]}, (SELECT max(id) FROM levels), 0, 0), (9002, 'Zz, Two', 'Student', ${studio}, ${ages[1][0]}, (SELECT max(id) FROM levels), 0, 0)`);
sql("UPDATE people SET exclude_id = 9002 WHERE id = 9001");
const counts = () => sql("SELECT group_concat(n, ' ') FROM (SELECT a.category || count(*) AS n FROM people p JOIN ages a ON a.id = p.age_id GROUP BY a.id ORDER BY a.category)");
const entered = () => sql("SELECT group_concat(n, ' ') FROM (SELECT a.category || count(*) AS n FROM entries e JOIN ages a ON a.id = e.age_id GROUP BY a.id ORDER BY a.category)");
const [people, entries, was] = [counts(), entered(), who()];
await open("/event/ages"); await shot("ages"); const list = (await p.inputValue("#ages")).split("\n");
await p.fill("#ages", ["New: 0 to 5", list[1], list[0], ...list.slice(2)].join("\n")); await press("input[value=Save]");
is("ages can be added and moved", await notice(), "Ages successfully updated."); is("in that order", sql("SELECT group_concat(category, ' ') FROM (SELECT category FROM ages ORDER BY id LIMIT 3)"), `New ${ages[1][1]} ${ages[0][1]}`);
is("and everyone keeps theirs", who(), was); is("all of them", counts(), people); is("and so do entries", entered(), entries);
await open("/event/ages"); await p.fill("#ages", "New: 0 to 5"); await press("input[value=Save]");
is("one that's someone's stays", /^Not saved, as there are people or entries with /.test(await notice()), true); is("with nothing changed", counts(), people); is("and what was typed still there", await p.inputValue("#ages"), "New: 0 to 5");
const top = level(); await open("/event/levels"); await p.fill("#levels", "Zz First\n" + await p.inputValue("#levels")); await press("input[value=Save]");
is("a level can be put first", await notice(), "Levels successfully updated."); is("and nobody moves up", level(), top);

const multis = () => sql("SELECT count(*) FROM dances WHERE heat_length IS NOT NULL"), heats = () => sql("SELECT count(*) FROM heats");
sql("INSERT INTO dances (id, name, \"order\", heat_length, created_at, updated_at) VALUES (9009, 'Zz All Around', 9009, 3, 0, 0)"); sql(`UPDATE dances SET name = 'Waltz, Slow  (or not)' WHERE id = (SELECT dance_id FROM heats JOIN dances ON dances.id = dance_id WHERE "order" >= 0 AND heat_length IS NULL LIMIT 1)`); const [m, h] = [multis(), heats()];
await open("/event/dances"); await press("input[value=Save]"); is("saving the dances as they are", await notice(), "Dances successfully updated."); is("keeps the multi-dances", multis(), m); is("and every heat, even of a dance with a comma in its name", heats(), h);

await open(other + "/"); await p.click("a:text-is('Clone')"); await p.waitForSelector("h1:text-is('Copy data from another event')"); await shot("clone");
is("it's the other event that's offered", await p.locator("#source option").allInnerTexts().then(t => t.join()), "2025-test-spring");
await press("input[value=Clone]"); is("cloned", await notice(), "Cloned: settings, dances, agenda, packages, studios, people, ages, levels");
for (const [table, columns] of Object.entries({ studios: "id, trim(name)", people: "id, name, type, level_id, age_id, exclude_id", levels: "id, name", ages: "id, category", dances: 'id, name, "order", open_category_id', categories: "id, name", billables: "id, name, price", package_includes: "id, package_id, option_id", multis: "id, parent_id, dance_id", judges: "id, person_id", studio_pairs: "id, studio1_id, studio2_id" })) {
  const rows = of => of(`SELECT ${columns} FROM ${table} ORDER BY id`); is(`the same ${table}`, rows(fall) === rows(sql) && (rows(sql) !== "" || ["billables", "package_includes", "multis", "judges", "studio_pairs"].includes(table)), true);
}
is("but its own name and day", fall("SELECT name || theme || date || column_order FROM events"), "FallLeaves2025-10-012"); is("and no heats", fall("SELECT (SELECT count(*) FROM heats) + (SELECT count(*) FROM entries)"), "0");
is("nothing refers to what isn't there", fall("PRAGMA foreign_key_check"), "");
await open(other + "/"); is("then it has settings, not Clone", await p.locator("a:text-is('Settings')").count(), 1);

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
