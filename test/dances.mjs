// Dances in a real browser, with showcase's own scripts: the form, dragging them into order, and arranging them.
//   node dances.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node dances.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
const sql = query => execFileSync("sqlite3", [run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`UPDATE events SET locked = 0, heat_cost = 30, dance_limit = 9, include_closed = 1, include_open = 1; DELETE FROM dances WHERE name LIKE 'Test %';
  INSERT INTO categories (id, name, "order", created_at, updated_at) VALUES (9001, 'Test Smooth', 9001, 0, 0), (9002, 'Test Solos', 9002, 0, 0), (9003, 'Test Routines', 9003, 0, 0);
  INSERT INTO dances (id, name, "order", closed_category_id, open_category_id, solo_category_id, created_at, updated_at) VALUES
  (9001, 'Test Waltz', 9001, 9001, 9001, 9002, 0, 0), (9002, 'Test Tango & "Co"', 9002, 9001, 9001, 9002, 0, 0), (9003, 'Test Foxtrot', 9003, 9001, 9001, 9002, 0, 0), (9004, 'Test Waltz', -9001, NULL, NULL, 9003, 0, 0);`);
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

const boxes = () => p.locator("#solo-form select[title=instructor]:visible, #solo-form select[title=student]:visible, #solo-form select[name^='solo[formation]']:visible");
const chosen = () => p.locator("#solo-form select[name^='solo[formation]']").evaluateAll(all => all.map(s => s.value).join(" "));
const team = () => sql("SELECT group_concat(person_id || CASE on_floor WHEN 1 THEN '' ELSE '-' END, ' ') FROM (SELECT * FROM formations WHERE solo_id = (SELECT max(id) FROM solos) ORDER BY id)");
const entry = () => sql("SELECT lead_id || ' ' || follow_id || ' ' || ifnull(instructor_id, '-') || ' ' || level_id || ' ' || age_id FROM solos s JOIN heats h ON h.id = heat_id JOIN entries e ON e.id = entry_id ORDER BY s.id DESC LIMIT 1");
const add = async (what, who) => { await p.getByText(`Add ${what}`, { exact: true }).click(); if (who) await p.locator("#solo-form select[name^='solo[formation]']").last().selectOption(who); };

const dance = id => sql(`SELECT name || '|' || ifnull(cost_override, '') || '|' || ifnull("limit", '') || '|' || ifnull(solo_category_id, '') FROM dances WHERE id = ${id}`);
const order = () => sql(`SELECT group_concat(id, ' ') FROM (SELECT id FROM dances WHERE id > 9000 AND id < 9004 ORDER BY "order")`);
const press = async text => { await Promise.all([p.waitForNavigation(), p.click(text)]); await p.waitForTimeout(300); };

await open("/dances"); await shot("dances");
is("each dance is there once", await p.locator("tr a", { hasText: /^Test Waltz$/ }).count(), 1);
is("with its copy's category", await p.locator("tr[data-drag-id='9001'] td:nth-child(2) a").allInnerTexts().then(t => t.join(", ")), "Test Smooth, Test Smooth, Test Solos, Test Routines");
await p.dragAndDrop("tr[data-drag-id='9003'] td:last-child", "tr[data-drag-id='9001'] td:last-child"); await p.waitForSelector("#notice");
is("dragged up", await p.innerText("#notice"), "Test Foxtrot was successfully moved."); is("in order", order(), "9003 9001 9002");
await p.dragAndDrop("tr[data-drag-id='9003'] td:last-child", "tr[data-drag-id='9002'] td:last-child"); await p.waitForTimeout(500);
is("and the new list can be dragged too", order(), "9001 9002 9003");

await press("text=New dance"); is("a new dance has no name", await p.inputValue("#dance_name"), "");
await p.selectOption("#dance_closed_category_id", "9001");
is("the rest is filled in as for the others", [await p.inputValue("#dance_open_category_id"), await p.inputValue("#dance_solo_category_id")].join(" "), "9001 9002");
await p.fill("#dance_name", "Test Waltz"); await p.click("text=Create Dance"); await p.waitForSelector("#error_explanation"); errors.splice(0);
is("not twice", await p.innerText("#error_explanation li"), "Name already exists");
await p.fill("#dance_name", "Test <Zouk>"); await press("text=Create Dance"); is("created", await p.innerText("#notice"), "Test <Zouk> was successfully created.");

await press("tr[data-drag-id='9001'] a >> nth=0"); await p.fill("#dance_name", "Test Slow Waltz"); await p.fill("#dance_cost_override", "12.5"); await p.fill("#dance_limit", "3"); await shot("dance-form");
await press("text=Update Dance"); is("the name, price and limit are saved", dance(9001), "Test Slow Waltz|12.5|3|9002"); is("and its copy's", dance(9004), "Test Slow Waltz|12.5|3|9003");
await open("/dances/9004/edit"); is("a copy's form is the dance's", new URL(p.url()).pathname.endsWith("/dances/9001/edit"), true); is("with its price", await p.inputValue("#dance_cost_override"), "12.50");
await press("text=Remove this dance"); is("removed", await p.innerText("#notice"), "Test Slow Waltz was successfully removed."); is("copy and all", sql("SELECT count(*) FROM dances WHERE id IN (9001, 9004)"), "0");

await press("a.btn-green:text-is('Arrange')"); await p.fill("#columns", "3"); await p.dispatchEvent("#columns", "change");
const place = id => p.evaluate(id => { const s = document.querySelector(`[data-id="${id}"]`).style; return parseInt(s.gridRow) + "," + parseInt(s.gridColumn); }, id);
const [a, b] = [await place(9002), await place(9003)];
await p.dragAndDrop("[data-id='9002']", "[data-id='9003']"); await shot("dances-arranged"); is("two change places", [await place(9002), await place(9003)].join(" "), `${b} ${a}`);
await p.click("#save"); await p.waitForFunction(() => document.getElementById("notice").textContent); is("saved", await p.innerText("#notice"), "Dance form updated");
is("where they were put", sql(`SELECT "row" || ',' || col FROM dances WHERE id = 9002`), b);
await press("input[value=Reset]"); is("and reset", await p.innerText("#notice") + sql("SELECT count(*) FROM dances WHERE col IS NOT NULL"), "Form reset.0");

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill(); rmSync(run, { recursive: true });
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
