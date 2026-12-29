// Formations in a real browser, with showcase's own scripts: adding and taking off dancers, and a studio's own.
//   node formations.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node formations.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`DELETE FROM formations; DELETE FROM solos; DELETE FROM heats WHERE category = 'Solo'; DELETE FROM people WHERE id = 0; DELETE FROM levels WHERE id = 0; DELETE FROM ages WHERE id = 0;
  UPDATE events SET agenda_based_entries = 0, solo_level_id = NULL, track_ages = 1, locked = 0; UPDATE categories SET routines = 0;
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, level_id, age_id, created_at, updated_at) VALUES
  (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, NULL, NULL, 0, 0), (9002, 'Aardvark, Al', 'Professional', 'Both', 9001, NULL, NULL, 0, 0),
  (9003, 'Student, Sam', 'Student', 'Follower', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 0, 0), (9004, 'Learner, Lee', 'Student', 'Leader', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 0, 0),
  (9005, 'O''Dancer <Dee> & Co', 'Student', 'Follower', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 0, 0), (9006, 'Early, Eve', 'Student', 'Follower', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 0, 0);`);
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

const boxes = () => p.locator("#solo-form select[title=instructor]:visible, #solo-form select[title=student]:visible, #solo-form select[name^='solo[formation]']:visible");
const chosen = () => p.locator("#solo-form select[name^='solo[formation]']").evaluateAll(all => all.map(s => s.value).join(" "));
const team = () => sql("SELECT group_concat(person_id || CASE on_floor WHEN 1 THEN '' ELSE '-' END, ' ') FROM (SELECT * FROM formations WHERE solo_id = (SELECT max(id) FROM solos) ORDER BY id)");
const entry = () => sql("SELECT lead_id || ' ' || follow_id || ' ' || ifnull(instructor_id, '-') || ' ' || level_id || ' ' || age_id FROM solos s JOIN heats h ON h.id = heat_id JOIN entries e ON e.id = entry_id ORDER BY s.id DESC LIMIT 1");
const add = async (what, who) => { await p.getByText(`Add ${what}`, { exact: true }).click(); if (who) await p.locator("#solo-form select[name^='solo[formation]']").last().selectOption(who); };

await open("/formations/new?primary=9004"); await shot("formation-new");
is("anyone can be asked, one of them is who's third", await boxes().count(), 1);
await p.selectOption("#solo_partner", "9003"); await p.locator("#solo-form select[name^='solo[formation]']").first().selectOption("9001");
await add("instructor", "9002"); await add("student", "9005"); await add("student", "9006"); await add("student");
is("nobody can be added twice", await chosen(), "9001 9002 9005 9006");
await p.locator("#solo-form select[name^='solo[formation]']").last().selectOption("x");
is("one can be taken off", await chosen(), "9001 9002 9005");
await p.check("#solo_on_floor_0"); await p.click("input[value='Create Formation']"); is("added", await notice(), "Formation was successfully created.");
is("with an instructor", entry().split(" ").slice(0, 3).join(" "), "9004 9003 9001");
is("and the others, instructors for credit only", team(), "9001- 9002- 9005");

let id = sql("SELECT max(id) FROM solos");
const everything = () => entry() + team() + sql("SELECT dance_id, song FROM solos JOIN heats h ON h.id = heat_id");
let before = everything();
await open(`/formations/${id}/edit`); await shot("formation-edit");
is("a name with quotes and brackets is shown as it is", await p.locator("#solo-form select[title=student] option:checked").innerText(), "O'Dancer <Dee> & Co");
await p.click("input[value='Update Formation']"); is("saved as it was", await notice(), "Formation was successfully updated."); is("nothing is different", everything(), before);
await open(`/formations/${id}/edit`); await p.check("#solo_on_floor_1"); await add("student", "9006");
await p.selectOption("#solo_level", "0"); await p.selectOption("#solo_age", "0"); await p.click("input[value='Update Formation']"); await notice();
is("on the floor, and one more", team(), "9001 9002 9005 9006");
is("at every level and age", entry(), "9004 9003 9001 0 0");
is("which are there now", sql("SELECT (SELECT name FROM levels WHERE id = 0) || ', ' || (SELECT description FROM ages WHERE id = 0)"), "All Levels, All Ages");
sql("UPDATE formations SET on_floor = 0 WHERE person_id = 9002"); before = everything();
await open(`/formations/${id}/edit`); is("neither is chosen if only some dance", await p.locator("input[type=radio]:checked").count(), 0);
await p.click("input[value='Update Formation']"); await notice(); is("and that's kept", everything(), before);

is("there's no Nobody yet", sql("SELECT count(*) FROM people WHERE id = 0"), "0");
await open("/formations/new?studio=9001"); await shot("formation-studio");
is("a studio's own", await p.innerText("h1"), "Test Studio Formation");
await add("student", "9003"); await add("student", "9005"); await p.click("input[value='Create Formation']"); is("is added", await notice(), "Formation was successfully created.");
is("with nobody as the couple", entry().split(" ").slice(0, 2).join(" "), "0 0"); is("and goes back to the studio", new URL(p.url()).pathname.endsWith("/studios/9001"), true);
id = sql("SELECT max(id) FROM solos"); sql(`UPDATE formations SET on_floor = 0 WHERE solo_id = ${id} AND person_id IN (9001, 9002)`); before = everything();
await open("/people/9003"); await p.locator(`form[action$="/formations/${id}/edit"] button`).first().evaluate(b => b.click()); await p.click("input[value='Update Formation']"); is("saved from a dancer's page", await notice(), "Formation was successfully updated.");
is("nothing is different, instructors' credit neither", everything(), before);
await open(`/formations/${id}/edit`); await p.getByRole("button", { name: "Remove this formation" }).click(); await p.waitForTimeout(300);
is("and removed", sql(`SELECT (SELECT count(*) FROM solos WHERE id = ${id}) + (SELECT count(*) FROM formations WHERE solo_id = ${id})`), "0");
is("no errors in the browser", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
