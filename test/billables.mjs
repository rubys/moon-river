// Prices in a real browser, with showcase's own scripts: packages, options and their questions, dragging, who has what, and discounts by age.
//   node billables.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node billables.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`UPDATE events SET locked = 0, track_ages = 1, include_open = 1, heat_cost = 30, solo_cost = 40, multi_cost = 50, proam_studio_invoice = 'A';
  DELETE FROM package_includes; DELETE FROM person_options; DELETE FROM age_costs; DELETE FROM answers; DELETE FROM questions; UPDATE people SET package_id = NULL, table_id = NULL; DELETE FROM tables; UPDATE studios SET default_student_package_id = NULL, default_professional_package_id = NULL, default_guest_package_id = NULL; DELETE FROM billables;
  INSERT INTO billables (id, type, name, price, "order", couples, created_at, updated_at) VALUES (1, 'Student', 'Full & <Best>', 200, 1, 0, 0, 0), (2, 'Student', 'Friday', 100.5, 2, 0, 0, 0), (3, 'Option', 'Dinner', 30, 3, 0, 0, 0), (4, 'Option', 'Show', 20, 4, 0, 0, 0), (5, 'Option', 'Lunch', 10, 5, 0, 0, 0);
  INSERT INTO people (name, type, studio_id, level_id, created_at, updated_at) SELECT 'Test, ' || n.value, 'Student', (SELECT min(id) FROM studios WHERE id > 0), (SELECT min(id) FROM levels), 0, 0 FROM json_each('[1,2,3]') n;
  INSERT INTO package_includes (package_id, option_id, created_at, updated_at) VALUES (1, 3, 0, 0);`);
const url = "http://127.0.0.1:5196/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5196" } });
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

await open("/event/settings?tab=Prices"); await shot("prices");
is("the tab is open", await p.innerText("a[aria-current=page]"), "Prices"); is("a price as it's written here", await p.innerText("#billable_2 td:last-child"), "$100.50");
const order = type => sql(`SELECT group_concat(id, ' ') FROM (SELECT id FROM billables WHERE type = '${type}' ORDER BY "order")`);
await p.dragAndDrop("#billable_5 td:last-child", "#billable_3 td:last-child"); await p.waitForFunction(() => document.querySelector("#billable-options tr").id === "billable_5");
is("dragged up", order("Option"), "5 3 4");
await p.dragAndDrop("#billable_5 td:last-child", "#billable_4 td:last-child"); await p.waitForFunction(() => document.querySelector("#billable-options tr").id === "billable_3");
is("and the new list can be dragged too", order("Option"), "3 4 5"); is("the packages stay", order("Student"), "1 2");

await p.click("text=Professional Studio"); await p.fill("#event_heat_cost", "35.5"); await p.fill("#event_payment_due", "June 1"); await press("input[value='Update prices']");
is("saved", await p.innerText("#notice"), "Event was successfully updated."); is("the event's prices", sql("SELECT heat_cost, solo_cost, payment_due, proam_studio_invoice FROM events"), "35.5|40|June 1|P");

await press("text=New package"); is("a couples package is for students", await p.isVisible("#billable_couples"), true);
await p.check("#billable_couples"); await p.selectOption("#billable_type", "Guest"); is("not for guests", [await p.isVisible("#billable_couples"), await p.isChecked("#billable_couples")].join(" "), "false false");
await p.selectOption("#billable_type", "Student"); await p.fill("#billable_name", "Friday"); await p.fill("#billable_price", "75"); await p.check("[name='billable[options][4]'][type=checkbox]");
await p.click("text=Create package"); await p.waitForSelector("#error_explanation"); errors.splice(0);
is("not twice", await p.innerText("#error_explanation li"), "Name has already been taken"); is("still a package", await p.innerText("h1"), "New package");
is("what was typed and checked is kept", [await p.inputValue("#billable_price"), await p.isChecked("[name='billable[options][4]'][type=checkbox]"), await p.isChecked("[name='billable[options][3]'][type=checkbox]")].join(" "), "75.00 true false");
await p.fill("#billable_name", "Saturday"); await press("text=Create package"); is("created", await p.innerText("#notice"), "Saturday was successfully created.");
const id = sql("SELECT id FROM billables WHERE name = 'Saturday'"); is("with its option", sql(`SELECT group_concat(option_id) FROM package_includes WHERE package_id = ${id}`), "4");

await press("#billable_3 a"); await p.click("text=Add Question"); await p.fill("[id$=_question_text]", "Beef or fish?"); await p.fill("[id$=_choices]", "Beef\nFish");
await p.click("text=Add Question"); await p.locator("[id$=_question_text]").nth(1).fill("Allergies?"); await p.locator("[id$=_question_type]").nth(1).selectOption("textarea");
is("text needs no choices", await p.locator(".choices-container").nth(1).isVisible(), false); await shot("option-form");
await press("text=Update option"); const asked = () => sql("SELECT group_concat(question_text || ' ' || question_type || ' ' || ifnull(choices, '-'), '; ') FROM questions WHERE billable_id = 3");
is("questions are saved", asked(), 'Beef or fish? radio ["Beef","Fish"]; Allergies? textarea -'); is("and packages as they were", sql("SELECT group_concat(package_id) FROM package_includes WHERE option_id = 3"), "1");
await press("#billable_3 a"); await p.locator("text=Remove Question").nth(1).click(); is("one is taken away", await p.locator(".question-fields").nth(1).isVisible(), false);
await press("text=Update option"); is("and gone once saved", asked(), 'Beef or fish? radio ["Beef","Fish"]');

await press("#billable_1 a"); await press("text=Select people"); await shot("package-people");
const boxes = await p.locator("input[type=checkbox][name^=person]").count(); is("everyone who could have it", String(boxes), sql("SELECT count(*) FROM people WHERE type = 'Student'"));
await p.locator("input[type=checkbox][name^=person]").first().check(); await p.locator("input[type=checkbox][name^=person]").nth(1).check(); await press("input[value='Save ']");
is("given to two", await p.innerText("#notice"), "2 students added to Full & <Best> package"); is("who have it", sql("SELECT count(*) FROM people WHERE package_id = 1"), "2");
await open("/people/package/3"); const without = await p.innerText("a:text('Not included by')"); await press("a:text('Not included by')");
is("those without are counted and listed", "Not included by " + await p.locator("tbody tr").count(), without);

await open("/event/settings?tab=Prices"); await press("text=Age discounts"); is("an age starts with the event's prices", sql("SELECT heat_cost, solo_cost, multi_cost FROM age_costs"), "35.5|40|50");
await p.fill("input[name$='[heat_cost]'][name^=age]", ""); await p.fill("input[name$='[multi_cost]'][name^=age]", ""); await p.fill("input[name$='[solo_cost]'][name^=age]", "25"); await press("button[form=age-discounts]");
is("one only for solos is kept", sql("SELECT ifnull(heat_cost, '-'), solo_cost, ifnull(multi_cost, '-') FROM age_costs"), "-|25|-"); await shot("prices-ages");
await p.fill("input[name$='[solo_cost]'][name^=age]", ""); await press("button[form=age-discounts]"); is("and one with nothing goes", sql("SELECT count(*) FROM age_costs"), "0");

await press("#billable_1 a"); await press("text=Remove package"); is("removed", await p.innerText("#notice"), "Full & <Best> was successfully removed."); is("from people too", sql("SELECT count(*) FROM people WHERE package_id IS NOT NULL"), "0");

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
