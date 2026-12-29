// The people pages in a real browser, with showcase's own scripts and styles.
//   node people.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node people.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
// A package with an option, which has a question; and an option with one of its own.
sql(`INSERT INTO billables (id, type, name, price, "order", created_at, updated_at) VALUES (9001, 'Student', 'Plain', 1, 9001, 0, 0), (9002, 'Student', 'With dinner', 2, 9002, 0, 0),
  (9003, 'Option', 'Dinner', 3, 9003, 0, 0), (9004, 'Option', 'Lunch', 3, 9004, 0, 0);
  INSERT INTO package_includes (package_id, option_id, created_at, updated_at) VALUES (9002, 9003, 0, 0);
  INSERT INTO questions (billable_id, question_text, question_type, choices, "order", created_at, updated_at) VALUES
  (9003, 'Fish or meat?', 'radio', '["Fish","Meat"]', 1, 0, 0), (9004, 'Any allergies?', 'textarea', NULL, 2, 0, 0);`);
const studio = sql("SELECT id FROM studios WHERE id <> 0 ORDER BY id LIMIT 1");
const root = "/showcase/2025/test", url = "http://127.0.0.1:5194" + root;
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5194" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1400 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const shown = async selector => await p.locator(selector).isVisible();
const notice = () => p.innerText("#notice");
// Filling in the form asks for its parts again: wait for them.
let asked = 0, last = 0; // still to be answered, and when that last changed
p.on("request", () => { asked++; last = Date.now(); }); for (const end of ["requestfinished", "requestfailed"]) p.on(end, () => { asked--; last = Date.now(); });
const settled = async () => { do await new Promise(r => setTimeout(r, 50)); while (asked > 0 || Date.now() - last < 200); };
const quiet = async act => { await act(); await settled(); };

await p.goto(`${url}/studios/${studio}`);
await quiet(async () => { await p.getByRole("link", { name: "Add Person" }).click(); await p.waitForSelector("#person-form"); });
is("a student has a level", await shown("#person_level_id"), true); await shot("new");
await quiet(() => p.selectOption("#person_type", "Guest"));
is("a guest doesn't", await shown("#person_level_id"), false);
is("a guest isn't offered students' packages", await p.locator("#person_package_id option", { hasText: "With dinner" }).count(), 0);
await quiet(() => p.selectOption("#person_type", "Student"));
await quiet(() => p.selectOption("#person_package_id", "9002"));
is("choosing a package ticks its option", await p.isChecked("#person_options_9003"), true);
is("and asks its question", (await p.innerText("#questions-section")).includes("Fish or meat?"), true);
await quiet(() => p.selectOption("#person_package_id", "9001"));
is("another package doesn't ask it", (await p.innerText("#questions-section")).trim(), "");
await quiet(() => p.selectOption("#person_role", "Follower"));
is("someone who follows has no number", await shown("#person_back"), false);
await p.fill("#person_name", "  O'Hara,Zoë <b> "); await p.click("input[value='Create Person']"); await p.waitForSelector("#notice");
is("added", await notice(), "Zoë <b> O'Hara was successfully added."); await shot("show");
const id = p.url().match(/people\/(\d+)/)[1];
await quiet(async () => { await p.getByRole("link", { name: "Edit this person" }).click(); await p.waitForSelector("#person-form"); });
await quiet(() => p.selectOption("#person_package_id", "9002"));
await quiet(() => p.check("#person_options_9004"));
is("both questions are asked", (await p.innerText("#questions-section")).includes("Any allergies?"), true);
await p.locator("input[type=radio][value=Meat]").check(); await p.fill("#questions-section textarea", "Nuts & <shellfish>"); await shot("edit");
await p.click("input[value='Update Person']"); await p.waitForSelector("#notice");
is("saved", await notice(), "Zoë <b> O'Hara was successfully updated.");
is("the answers were kept", sql(`SELECT group_concat(answer_value, ' | ') FROM (SELECT answer_value FROM answers WHERE person_id = ${id} ORDER BY question_id)`), "Meat | Nuts & <shellfish>");
await quiet(async () => { await p.getByRole("link", { name: "Edit this person" }).click(); await p.waitForSelector("#person-form"); });
is("and are shown", await p.isChecked("input[type=radio][value=Meat]"), true);
await p.fill("#person_name", "Smith, Fred & Wilma"); await p.click("input[value='Update Person']"); await p.waitForSelector("#error_explanation");
is("two people in one name are refused", await p.innerText("#error_explanation li"), "Name only one name per person");

await p.goto(url + "/people"); await p.fill("input[type=search]", "o'hara zo");
is("the search finds them", await p.locator("tbody tr:visible").count(), 1); await shot("people");
await p.click("tbody tr:visible a"); await p.waitForSelector("text=Edit this person");
await p.getByRole("link", { name: "Edit this person" }).click(); await p.waitForSelector("#person-form");
const locked = sql("SELECT locked FROM events") === "1";
if (!locked) { await p.getByRole("button", { name: "Remove this person" }).click(); await p.waitForURL(/studios\/\d+$/); is("removed", await notice(), "Zoë <b> O'Hara was successfully removed."); }

const judge = sql("SELECT id FROM people WHERE type = 'Judge' ORDER BY id LIMIT 1"); sql("UPDATE events SET assign_judges = 1");
sql("INSERT INTO people (name, type, studio_id, created_at, updated_at) VALUES ('Second, Judge', 'Judge', 0, 0, 0)");
sql(`INSERT INTO people (name, type, role, studio_id, created_at, updated_at) SELECT name, 'Professional', 'Both', ${studio}, 0, 0 FROM people WHERE id = ${judge} AND name NOT IN (SELECT name FROM people WHERE type = 'Professional')`);
await quiet(() => p.goto(`${url}/people/${judge}`));
const was = await p.isChecked("input[name=active]");
await quiet(() => p.click("input[name=active]"));
await p.waitForFunction(was => document.querySelector("input[name=active]").checked !== was, was);
is("a judge is marked as on the floor or not", sql(`SELECT present FROM judges WHERE person_id = ${judge}`), was ? "0" : "1");
await quiet(() => p.selectOption("#review_solos", "Odd"));
is("and which solos they take", sql(`SELECT review_solos FROM judges WHERE person_id = ${judge}`), "Odd");
await quiet(() => p.click("#dancing_judge")); await p.waitForFunction(() => document.querySelector("#dancing_judge").checked);
is("a judge who dances isn't given themselves", sql(`SELECT count(*) FROM people a JOIN people b ON b.id = a.exclude_id WHERE a.id = ${judge} AND b.name = a.name AND b.exclude_id = a.id`), "1"); await shot("judge");
is("no errors in the page", errors.join("; "), "");
await browser.close();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
