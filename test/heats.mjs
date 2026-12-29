// The agenda's heats in a real browser, with showcase's own scripts: finding them, dragging heats and couples, typing a number, the buttons, and one heat's form.
//   node heats.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node heats.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`UPDATE events SET locked = 0, date = '2026-12-04', heat_length = 60, solo_length = 90, heat_range_cat = 0, heat_range_level = 9, current_heat = NULL, max_heat_size = 9, ballrooms = 1, backnums = 1, track_ages = 1, assign_judges = 0, column_order = 1;
  UPDATE dances SET open_category_id = NULL, closed_category_id = NULL, solo_category_id = NULL, multi_category_id = NULL, pro_open_category_id = NULL, pro_closed_category_id = NULL, pro_solo_category_id = NULL, pro_multi_category_id = NULL;
  DELETE FROM formations; DELETE FROM solos; DELETE FROM scores; DELETE FROM heats; DELETE FROM entries; DELETE FROM cat_extensions; DELETE FROM categories; DELETE FROM multis; DELETE FROM multi_levels;
  INSERT INTO categories (id, name, "order", time, created_at, updated_at) VALUES (9001, 'Test & Smooth', 1, '9:00', 0, 0), (9002, 'Test Solos', 2, NULL, 0, 0);
  INSERT INTO dances (id, name, "order", open_category_id, solo_category_id, created_at, updated_at) VALUES (9001, 'Test Waltz', 9001, 9001, 9002, 0, 0), (9002, 'Test Loose', 9002, NULL, NULL, 0, 0);
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, back, created_at, updated_at) VALUES (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, 901, 0, 0), (9002, 'Follows, Fran', 'Student', 'Follower', 9001, NULL, 0, 0), (9003, 'Other, Olly', 'Professional', 'Leader', 9001, 903, 0, 0), (9004, 'Friend, Flo', 'Student', 'Follower', 9001, NULL, 0, 0);
  INSERT INTO entries (id, age_id, level_id, lead_id, follow_id, created_at, updated_at) SELECT 9001, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels WHERE id > 0), 9001, 9002, 0, 0 UNION SELECT 9002, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels WHERE id > 0), 9003, 9004, 0, 0;
  INSERT INTO heats (id, number, prev_number, category, dance_id, entry_id, created_at, updated_at) VALUES (90001, 1, 1, 'Open', 9001, 9001, 0, 0), (90002, 2, 2, 'Open', 9001, 9001, 0, 0), (90003, 3, 3, 'Open', 9001, 9001, 0, 0), (90004, 3, 3, 'Open', 9001, 9002, 0, 0),
    (90005, 4, 4, 'Solo', 9001, 9001, 0, 0), (90006, 5, 5, 'Solo', 9001, 9002, 0, 0), (90007, 6, 6, 'Open', 9002, 9001, 0, 0), (90008, 7, 7, 'Open', 9002, 9001, 0, 0);
  INSERT INTO solos (id, heat_id, "order", created_at, updated_at) VALUES (9001, 90005, 1, 0, 0), (9002, 90006, 2, 0, 0);`);
const url = "http://127.0.0.1:5201/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5201" } });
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


const numbers = () => sql("SELECT group_concat(CAST(number AS TEXT), ' ') FROM (SELECT number FROM heats WHERE id > 90000 ORDER BY id)").replaceAll(".0", "");
const press = async text => { await Promise.all([p.waitForNavigation(), p.click(text)]); await p.waitForTimeout(300); };
const buttons = () => p.locator("#renumber button").allInnerTexts().then(all => all.join(" "));
const listed = () => p.locator(".heat-humber").allInnerTexts().then(all => all.join(" "));
// What a move answers takes the place of what's there, so wait for that.
const moved = async act => { await p.evaluate(() => document.querySelector("#renumber").setAttribute("data-old", "")); await act(); await p.waitForSelector("#renumber:not([data-old])", { state: "attached" }); await p.waitForTimeout(150); };
const drag = (from, to) => moved(() => p.dragAndDrop(from, to));
const heat = n => `tbody[data-drag-id='-${n}'] .text-xl`, couple = id => `tr[data-drag-id='${id}'] td:nth-child(4)`;

await open("/heats"); await shot("heats");
is("each category's heats", await p.locator("table").first().locator("tr").evaluateAll(all => all.slice(1).map(r => [...r.cells].map(c => c.textContent.trim()).join(" ")).join("; ")), "Test & Smooth 1 3 9:00 am 9:03 am; Test Solos 4 5 9:03 am 9:06 am; Uncategorized 6 7 9:06 am 9:08 am");
is("and none is open", await p.locator("tbody[id^=heat-]").count(), 0); is("no buttons that do nothing", await buttons(), "");
await press("a:text-is('Test & Smooth')"); await shot("heats-section");
is("one is, once clicked", await listed(), "1 2 3"); is("in view", await p.locator("#cat-test-smooth").isVisible(), true); is("nothing moves until it's locked", await p.locator("#cat-test-smooth [draggable=true]").count(), 0);
await press("a:text-is('Test Solos')"); is("but solos do", await p.locator("#cat-test-solos [draggable=true]").count(), 2);
await drag(heat(5), heat(4)); is("a solo's dragged", numbers(), "1 2 3 3 5 4 6 7"); is("and its order goes with it", sql('SELECT group_concat("order") FROM (SELECT "order" FROM solos ORDER BY id)'), "2,1"); is("now it can be undone", await buttons(), "Undo");
await press("button:text-is('Undo')"); is("undone", await notice(), "2 heats undone."); is("back where they were", numbers(), "1 2 3 3 4 5 6 7"); is("in the order they had", sql('SELECT group_concat("order") FROM (SELECT "order" FROM solos ORDER BY id)'), "1,2");

await press("a[href*='categories/toggle_lock']"); is("locked", await notice(), "Agenda locked."); is("no Redo", await p.isDisabled("button:text-is('Redo')"), true);
await open("/heats?cat=test-smooth"); const about = await p.locator("#heat_90004").innerText();
await drag(heat(3), heat(1)); is("a heat's dragged, and the others make room", numbers(), "2 3 1 1 4 5 6 7"); is("listed so", await listed(), "1 2 3"); is("the same is said of each couple", await p.locator("#heat_90004").innerText(), about); await shot("heats-moved");
await drag(couple(90004), heat(2)); is("a couple's dragged", numbers(), "2 3 1 2 4 5 6 7");
await moved(async () => { await p.click("#heat-1 .heat-humber"); await p.fill("#heat-1 input", "3"); await p.press("#heat-1 input", "Enter"); }); is("a number's typed", numbers(), "1 2 3 1 4 5 6 7");
await moved(async () => { await p.click("#heat-1 .heat-humber"); await p.fill("#heat-1 input", "2.5"); await p.press("#heat-1 input", "Enter"); }); is("one between two others", numbers(), "2.5 2 3 2.5 4 5 6 7"); is("is where it says", await listed(), "2 2.5 3");
// (The browser doesn't start a drag for this test's mouse with the key down, so this sends what a drag does.)
await moved(() => p.evaluate(() => {
  const at = n => document.querySelector(`tbody[data-drag-id='-${n}']`), dataTransfer = new DataTransfer();
  for (const [n, type] of [[3, "dragstart"], [2, "dragover"], [2, "drop"], [3, "dragend"]]) at(n).dispatchEvent(new DragEvent(type, { dataTransfer, shiftKey: true, bubbles: true, cancelable: true }));
})); is("with shift, two become one", numbers(), "2.5 2 2 2.5 4 5 6 7");
await open("/heats?cat=uncategorized"); await drag(heat(7), heat(6)); is("those in no category move too", numbers(), "2.5 2 2 2.5 4 5 7 6"); is("and stay in view", await listed(), "6 7");
await open("/heats"); is("someone's in a heat twice", (await p.locator("ul.list-disc li").allInnerTexts()).join("; ").replace(/\s+/g, " "), "Heat 2: Terry Teacher is on the floor twice; Heat 2: Fran Follows is on the floor twice");
await press("ul.list-disc a[href*='#heat-2']"); is("and that's where it goes", await listed(), "2 2.5");

sql("UPDATE heats SET number = -number WHERE id = 90003; UPDATE heats SET number = 0 WHERE id = 90001");
await open("/heats?cat=unscheduled"); await press("button:text-is('Schedule')"); is("late ones are scheduled where they can be", await notice(), "1 heats scheduled"); is("not with themselves, scratched or not", numbers(), "2.5 2 -2 2.5 4 5 7 6");
// The form for one of them.
sql("INSERT INTO dances (id, name, \"order\", closed_category_id, created_at, updated_at) VALUES (9003, 'Test Loose', -9002, 9001, 0, 0), (9004, 'Test Loose', -9003, 9002, 0, 0); UPDATE events SET agenda_based_entries = 1, dance_limit = 2");
const form = async (id, query) => open(`/heats/${id}/edit?${query}`), kept = id => sql(`SELECT h.number || ' ' || category || ' ' || dance_id || ' ' || lead_id FROM heats h JOIN entries e ON e.id = entry_id WHERE h.id = ${id}`).replace(".0 ", " ");
await form(90004, "primary=9004&return_to=%2Fshowcase%2F2025%2Ftest%2Fheats%3Fcat%3Dtest-smooth%23heat_90004"); await shot("heat-form"); const was = kept(90004);
await press("input[value='Update Heat']"); is("saved as it was", kept(90004), was); is("back to where it was", p.url().split("/").at(-1), "heats?cat=test-smooth#heat_90004"); is("and says so", await notice(), "Heat was successfully updated.");
await form(90004, "primary=9004"); await p.fill("#heat_number", "7"); await press("input[value='Update Heat']"); is("given a number", kept(90004), was.replace(/^\S+/, "7")); is("then to the student", p.url().endsWith("/people/9004"), true);
await form(90004, "primary=9004"); await p.selectOption("#heat_category", "Closed"); await p.selectOption("[data-controller=agenda-select] select", { label: "Test Loose" }); await p.waitForSelector("#category-override select");
is("another dance has its categories", (await p.locator("#category-override option").allInnerTexts()).join("; "), "Test & Smooth; Test Solos"); await p.selectOption("#category-override select", { label: "Test Solos" }); await press("input[value='Update Heat']"); is("which are saved, for it to be scheduled", kept(90004), "0 Closed 9004 9003");
await form(90004, "primary=9004"); await p.selectOption("#category-override select", { label: "Test & Smooth" }); await press("input[value='Update Heat']"); is("and can be changed", kept(90004), "0 Closed 9003 9003");
sql("INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (90011, 0, 'Open', 9003, 9001, 0, 0), (90012, 0, 'Open', 9003, 9001, 0, 0)");
await form(90001, "primary=9002&return_to=%2Fshowcase%2F2025%2Ftest%2Fheats"); await p.selectOption("[data-controller=agenda-select] select", "9002"); await p.waitForSelector("#category-override select"); await p.click("input[value='Update Heat']"); await p.waitForSelector("#error_explanation"); is("not more than the limit", await p.innerText("#error_explanation li"), "Dance limit of 2 reached for Open.");
await press("a:text-is('Back to heats')"); is("and still back to the agenda", p.url().endsWith("/heats"), true);
sql("UPDATE events SET dance_limit = 1, heat_range_cat = 0, include_open = 1, include_closed = 1"); await open("/dances/9003/heats"); await press("a:text-is('Limits')"); await shot("limits");
const over = p.locator("tbody tr", { hasText: "Follows, Fran" }).filter({ has: p.locator("a[href$='/dances/9003/heats']") }); is("the limits say who's over", (await over.locator("td").allInnerTexts()).join("; "), "Follows, Fran; Test Loose; Open; 2; 0 / 2; 1; +1");
await press("tbody a:text-is('Follows, Fran') >> nth=0"); is("and link to them", p.url().endsWith("/people/9002"), true); sql("UPDATE events SET dance_limit = 2");
await form(90004, "primary=9004"); const asked = p.waitForEvent("dialog"); await Promise.all([p.waitForURL("**/people/9004"), p.click("text=Remove this heat")]); is("asks before it's removed", (await asked).message(), "Are you sure?"); is("then it is", kept(90004), "");
is("no errors yet", errors.join("; "), "");
sql("INSERT INTO heats (id, number, prev_number, category, dance_id, entry_id, created_at, updated_at) VALUES (90004, 2.5, 3, 'Open', 9001, 9002, 0, 0); INSERT OR IGNORE INTO entries (id, age_id, level_id, lead_id, follow_id, created_at, updated_at) SELECT 9002, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels WHERE id > 0), 9003, 9004, 0, 0; DELETE FROM heats WHERE id IN (90011, 90012); DELETE FROM dances WHERE id IN (9003, 9004); UPDATE events SET agenda_based_entries = 0, dance_limit = NULL");
await open("/heats");

await press("a[href*='categories/toggle_lock']"); is("unlocked", await buttons(), "Clean Renumber Undo");
await press("button:text-is('Clean')"); is("cleaned", await notice(), "1 scratched heat removed."); await press("button:text-is('Renumber')"); is("renumbered", await notice(), "6 heats renumbered."); is("without gaps", numbers(), "2 1 2 3 4 6 5");
await press("button:text-is('Redo')"); is("made again", (await notice()).includes("heats generated"), true); is("for everyone", sql("SELECT count(*) FROM heats WHERE number > 0"), "7");
await open("/people/9002"); await press("a[href*='#heat-']"); is("a heat's link shows it", await p.locator("tbody[id^=heat-]").count() > 0, true);

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
