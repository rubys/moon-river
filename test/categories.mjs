// The agenda in a real browser, with showcase's own scripts: a category's form, dragging heats with it, splitting it, the settings, and locking.
//   node categories.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node categories.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`UPDATE events SET locked = 0, date = '2026-12-04 - 2026-12-06', heat_length = 60, solo_length = 90, agenda_based_entries = 1, heat_range_cat = 0, include_closed = 1, include_open = 1, current_heat = NULL, max_heat_size = 9, dance_limit = 9;
  UPDATE dances SET open_category_id = NULL, closed_category_id = NULL, solo_category_id = NULL, multi_category_id = NULL, pro_open_category_id = NULL, pro_closed_category_id = NULL, pro_solo_category_id = NULL, pro_multi_category_id = NULL;
  UPDATE solos SET category_override_id = NULL; UPDATE dances SET heat_length = NULL; DELETE FROM cat_extensions; DELETE FROM categories; UPDATE heats SET number = 0;
  INSERT INTO categories (id, name, "order", day, time, created_at, updated_at) VALUES (9001, 'Test Smooth', 1, 'Friday', '9am', 0, 0), (9002, 'Test Rhythm', 2, NULL, NULL, 0, 0);
  INSERT INTO categories (id, name, "order", duration, created_at, updated_at) VALUES (9003, 'Test Lunch', 3, 30, 0, 0);
  INSERT INTO dances (id, name, "order", open_category_id, created_at, updated_at) VALUES (9001, 'Test Waltz', 9001, 9001, 0, 0), (9002, 'Test Rumba & "Co"', 9002, 9002, 0, 0);
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, back, created_at, updated_at) VALUES (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, 901, 0, 0), (9002, 'Follows, Fran', 'Student', 'Follower', 9001, NULL, 0, 0);
  INSERT INTO entries (id, age_id, level_id, lead_id, follow_id, created_at, updated_at) VALUES (9001, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels), 9001, 9002, 0, 0);
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (90001, 1, 'Open', 9001, 9001, 0, 0), (90002, 2, 'Open', 9001, 9001, 0, 0), (90003, 3, 'Open', 9001, 9001, 0, 0), (90004, 4, 'Open', 9002, 9001, 0, 0), (90005, -5, 'Open', 9002, 9001, 0, 0);`);
const url = "http://127.0.0.1:5198/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5198" } });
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


const numbers = () => sql("SELECT group_concat(CAST(number AS INTEGER), ' ') FROM (SELECT number FROM heats WHERE id > 90000 ORDER BY id)");
const rows = () => p.locator("tr[draggable=true]").evaluateAll(list => list.map(r => [...r.cells].map(c => c.textContent.trim()).join(" ")).join("; "));
const press = async text => { await Promise.all([p.waitForNavigation(), p.click(text)]); await p.waitForTimeout(300); };
const drag = async (from, to) => { await p.evaluate(() => document.querySelectorAll("#notice, #alert").forEach(n => n.remove())); await p.dragAndDrop(`tr[data-drag-id='${from}'] td:last-child`, `tr[data-drag-id='${to}'] td:last-child`); await p.waitForSelector("#notice, #alert"); return p.innerText("#notice, #alert"); };

await open("/categories"); await shot("agenda");
is("each is there, with its heats and times", await rows(), "Test Smooth 3 3 9:00 am 9:03 am; Test Rhythm 2 2 9:03 am 9:04 am; Test Lunch 0 0 9:04 am 9:34 am");
is("dragged", await drag(9002, 9001), "Test Rhythm was successfully moved."); is("with its heats, and the scratched one stays so", numbers(), "3 4 5 1 -2");
is("the new list can be dragged too", await drag(9003, 9001), "Test Lunch was successfully moved."); is("breaks move without heats", numbers(), "3 4 5 1 -2");

await press("tr a:text-is('Test Smooth')"); await shot("category-form");
is("Friday is a date now", await p.inputValue("#category_day"), "2026-12-04"); is("shown as the day", await p.locator("#category_day option:checked").innerText(), "Friday"); is("and 9am a time", await p.inputValue("#category_time"), "09:00");
is("its dances are checked", await p.isChecked("[id='category[include][Open][Test Waltz]']"), true); is("what's customized is hidden", await p.isVisible("#category_split"), false);
await p.check("#category_customize"); await p.fill("#category_split", "2"); await p.fill("#category_cost_override", "12.5"); await press("text=Update Category");
is("saved", await p.innerText("#notice"), "Test Smooth was successfully updated."); is("in two parts, the later one last", (await rows()).replace(/ Friday| \d+:\d+ [ap]m/g, ""), "Test Rhythm 2 2; Test Lunch 0 0; Test Smooth 2 2; Test Smooth - Part 2 1 1");
const part = sql("SELECT id FROM cat_extensions");
is("parts stay in order", (await drag(`${part}-2`, 9001)).includes("parts of a category need to stay in sequence"), true);
is("but can be apart", await drag(9002, `${part}-2`), "Test Rhythm was successfully moved.");
await drag(9003, `${part}-2`); is("a part's start is kept", sql("SELECT start_heat FROM cat_extensions"), "3");
await press("tr a:text-is('Test Smooth - Part 2')"); is("a part can't be removed by itself", await p.locator("text=Remove this category").count(), 0); await p.fill("#cat_extension_duration", "15"); await press("text=Update Cat extension");
is("its length is saved", sql("SELECT duration FROM cat_extensions"), "15");

await press("tr a:text-is('Test Rhythm')"); await p.check("#category_routines"); await press("text=Update Category");
const copy = sql(`SELECT dance_id FROM heats WHERE id = 90004`); is("its own dances have its heats", sql(`SELECT ("order" < 0) || name FROM dances WHERE id = ${copy}`), '1Test Rumba & "Co"');
await press("tr a:text-is('Test Rhythm')"); await press("text=Remove this category");
is("removed", await p.innerText("#notice"), "Test Rhythm was successfully removed."); is("the heats aren't", sql("SELECT count(*) || ' of ' || min(dance_id) FROM heats WHERE id IN (90004, 90005)"), "2 of 9002");
is("and are in no category", await p.locator("text=Uncategorized").count(), 1);

await press("text=New category"); is("a new one has nothing checked", await p.locator("input[id^='category[include]']:checked").count(), 0);
await p.fill("#category_name", "Test <Rhythm>"); await p.check("[id='category[include][Open][Test Rumba & \"Co\"]']"); await press("input[value='Create Category']"); is("created", await p.innerText("#notice"), "Test <Rhythm> was successfully created."); is("and has the heats", await p.locator("text=Uncategorized").count(), 0);
await press("a:text-is('Show Settings')"); is("settings are shown", await p.inputValue("#event_heat_length"), "60"); is("sliders have what's saved", await p.locator("input[type=range]").evaluateAll(all => all.map(e => e.value === e.getAttribute("value")).join(" ")), "true true true");
sql("UPDATE heats SET number = number + 40 WHERE id > 90000 AND number > 0"); const before = numbers();
await p.fill("#event_heat_length", "75"); await press("button[name=tab]"); is("times are saved", await p.innerText("#notice"), "Event was successfully updated."); is("and heats stay", numbers(), before); is("still shown", await p.inputValue("#event_heat_length"), "75");
await p.fill("#event_max_heat_size", "7"); await press("button[name=tab]"); is("a size makes them again", (await p.innerText("#notice")).endsWith("heats generated."), true); is("from the first", sql("SELECT CAST(min(number) AS INTEGER) FROM heats WHERE number > 0"), "1");
await press("button:text-is('Redo')"); is("as does Redo", (await p.innerText("#notice")).endsWith("heats generated."), true);
const stale = await browser.newPage(); await stale.goto(url + "/categories"); const made = numbers();
await press("a[href$='toggle_lock']"); is("locked", await p.innerText("#notice"), "Agenda locked."); await stale.click("button:text-is('Redo')"); await stale.waitForSelector("#notice"); is("a page from before is told so", await stale.innerText("#notice"), "The agenda is locked; unlock it to do that."); is("and nothing's redone", numbers(), made); await stale.close(); is("nothing to drag", await p.locator("tr[draggable]").count(), 0); is("or redo", await p.isDisabled("button:text-is('Redo')"), true);
await press("a:text-is('Show Settings')"); await shot("agenda-settings"); is("settings are shown", await p.inputValue("#event_heat_length"), "75"); is("without what would redo it", await p.locator("#event_max_heat_size").count(), 0);

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
