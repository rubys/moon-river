// Tables in a real browser, with showcase's own scripts: seating everybody, arranging the tables, moving people, and the public list.
//   node tables.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node tables.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`PRAGMA foreign_keys = OFF; DELETE FROM person_options; DELETE FROM tables; UPDATE people SET table_id = NULL; UPDATE events SET table_size = 3; DELETE FROM package_includes; DELETE FROM billables WHERE type = 'Option'; DELETE FROM studio_pairs;
  DELETE FROM people WHERE id > 40;
  INSERT INTO studios (id, name, created_at, updated_at) VALUES (9001, 'Test Alpha', 0, 0), (9002, 'Test & Beta', 0, 0);
  INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (9001, 'Alder, Ann', 'Guest', 9001, 0, 0), (9002, 'Birch, Bob', 'Guest', 9001, 0, 0), (9003, 'Cedar, Cat', 'Guest', 9001, 0, 0), (9004, 'Date, Dan', 'Guest', 9001, 0, 0), (9005, 'Elm, <Eve>', 'Guest', 9002, 0, 0);
  INSERT INTO billables (id, type, name, price, "order", created_at, updated_at) VALUES (9001, 'Option', 'Test Dinner', 30, 9001, 0, 0);
  INSERT INTO person_options (id, person_id, option_id, created_at, updated_at) VALUES (9001, 9001, 9001, 0, 0), (9002, 9005, 9001, 0, 0);`);
const url = "http://127.0.0.1:5202/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5202" } });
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
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const notice = async () => { await p.waitForSelector("#notice"); return p.innerText("#notice"); };
const open = async path => { await p.goto(url + path); await p.waitForTimeout(300); };


const press = async text => { await Promise.all([p.waitForNavigation(), p.click(text)]); await p.waitForTimeout(300); };
const at = id => sql(`SELECT ifnull(number, '') FROM people LEFT JOIN tables ON tables.id = table_id WHERE people.id = ${id}`);
const places = () => sql(`SELECT group_concat(number || ':' || "row" || ',' || col, ' ') FROM (SELECT * FROM tables WHERE option_id IS NULL ORDER BY id)`);

await open("/tables"); is("nobody has a table", await p.locator("#grid a").count(), 0);
await press("button:text-is('Assign Studios to Tables')"); is("assigned without being asked, as there were none", await notice(), "Tables have been assigned successfully."); await shot("tables");
is("everybody has one", sql("SELECT count(*) FROM people WHERE table_id IS NULL AND name <> 'Nobody'"), "0"); is("of three at most", sql("SELECT max(n) FROM (SELECT count(*) n FROM people GROUP BY table_id HAVING table_id IS NOT NULL)"), "3");
is("a studio of four needs two", new Set([9001, 9002, 9003, 9004].map(at)).size, 2);
await p.fill("#event_table_size", "4"); await Promise.all([p.waitForNavigation(), p.dispatchEvent("#event_table_size", "change")]); is("the size is saved when it's changed", await notice(), "Default table size updated."); is("as it says", sql("SELECT table_size FROM events"), "4");
const asked = p.waitForEvent("dialog"); await press("button:text-is('Pack People in Tables')"); is("asks before it seats them again", (await asked).message(), "This will delete all existing tables and reassign people. Are you sure?"); is("then packs them", await notice(), "Tables have been packed successfully.");

await press("a:text-is('Arrange Tables')"); await p.waitForTimeout(300); const before = places(); await p.click("#save"); await p.waitForFunction(() => document.getElementById("notice").textContent); is("saved", await p.innerText("#notice"), "Table positions updated"); is("where they were", places(), before);
const grid = id => p.evaluate(id => { const s = document.querySelector(`[data-id="${id}"]`).style; return parseInt(s.gridRow) + "," + parseInt(s.gridColumn); }, id);
const [one, two] = sql("SELECT id FROM tables WHERE option_id IS NULL ORDER BY id LIMIT 2").split("\n"); const [a, b] = [await grid(one), await grid(two)]; const hue = id => p.evaluate(id => document.querySelector(`[data-id="${id}"]`).className.includes("bg-yellow-200"), id);
await p.dragAndDrop(`[data-id='${one}']`, `[data-id='${two}']`); is("two change places", [await grid(one), await grid(two)].join(" "), `${b} ${a}`); await shot("tables-arranged");
await p.click("#save"); await p.waitForFunction(() => document.getElementById("notice").textContent); const moved = places(); await p.reload(); await p.waitForTimeout(300); is("and are there again", [await grid(one), await grid(two)].join(" "), `${b} ${a}`); is("as saved", places(), moved);
await press("#save-and-renumber"); is("renumbered", await notice(), "Tables have been renumbered successfully."); is("along the rows", sql(`SELECT group_concat(number, ' ') FROM (SELECT number FROM tables ORDER BY "row", col)`), sql("SELECT group_concat(number, ' ') FROM (SELECT number FROM tables ORDER BY number)"));

const mine = at(9001); await open("/tables"); await press(`#grid a:has(div:text-is("Table ${mine}"))`); await shot("table-form"); is("who's there", await p.locator("tbody a", { hasText: "Alder, Ann" }).count(), 1);
await p.check("#table_locked"); await p.fill("#table_size", "6"); await p.fill("#table_number", "77"); await press("button:text-is('Update Table')"); is("changed", sql("SELECT number || ' ' || size || ' ' || locked FROM tables WHERE number = 77"), "77 6 1");
await press("a:text-is('New Table')"); await p.fill("#table_number", "77"); await p.click("button:text-is('Create Table')"); await p.waitForSelector("#error_explanation"); errors.splice(0); is("no two of a number", await p.innerText("#error_explanation li"), "Number has already been taken");
await p.fill("#table_number", "80"); await press("button:text-is('Create Table')"); is("another", await notice(), "Table was successfully created."); is("without a place yet", await p.locator("#grid a", { hasText: "Table 80" }).innerText().then(t => t.replace(/\s+/g, " ")), "Table 80 Empty 0/4");
sql("UPDATE people SET table_id = (SELECT id FROM tables WHERE number = 80) WHERE id = 9002");

await open("/tables/studio/9001"); await shot("studio-tables"); await p.dragAndDrop("[data-drag-id='person-9002']", `[data-drag-id='table-${sql("SELECT table_id FROM people WHERE id = 9001")}'] >> nth=0`); await p.waitForFunction(() => document.getElementById("notice").textContent);
is("someone's moved", await p.innerText("#notice"), "Birch, Bob moved to Table 77"); is("to that table", at(9002), "77"); is("and the list says so", await p.locator("#studio-tables > div", { hasText: "Birch, Bob" }).locator("div.font-bold").innerText(), "Table 77"); is("an empty one goes", await p.locator("#studio-tables > div", { hasText: "Table 80" }).count(), 0);
await press("a:text-is('All Tables')"); const sure = p.waitForEvent("dialog"); await press("button:text-is('Reset Tables')"); is("asks before a reset", (await sure).message(), "This will delete all tables. Are you sure?"); is("a locked table stays", await notice(), "All unlocked tables have been deleted."); is("with who's there", at(9001) + at(9002), "7777"); is("and only that", sql("SELECT count(*) FROM tables"), "1");

await p.click("text=View Option Tables"); await press("a:text-is('Test Dinner')"); is("an option's have who has it", await p.innerText("ul.space-y-1").then(t => t.replace(/\s+/g, " ").trim()), "Elm, <Eve> (Test & Beta) - Guest Alder, Ann (Test Alpha) - Guest");
await press("button:text-is('Pack People in Tables')"); is("at one table", await p.locator("#grid a").innerText().then(t => t.replace(/\s+/g, " ")), "Table 1 Test & Beta, Test Alpha 2/4"); is("and the main one's as it was", at(9001), "77");
await press("a:text-is('Web View')"); await p.waitForTimeout(300); await shot("tables-public"); is("for anyone to see", await p.locator("tbody tr:visible").count(), 2); await p.fill("[data-table-search-target=input]", "eve"); is("and to search", await p.locator("tbody tr:visible td >> nth=0").innerText(), "Elm, <Eve>");
await open("/tables/qrcode?option_id=9001"); is("with an address to print", await p.locator("main a:has(svg)").getAttribute("href"), url + "/public/tables?option_id=9001"); await shot("tables-qrcode");
await open("/tables/by_studio"); await shot("tables-by-studio"); is("listed by studio", await p.locator(".studio-section h2", { hasText: "Test Alpha" }).count(), 2);

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
