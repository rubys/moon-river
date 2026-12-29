// The form for entries in a real browser, with showcase's own scripts and styles.
//   node entries.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node entries.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
// A studio with an instructor who leads, one who does either, and two students; and a competition in two parts.
sql(`UPDATE events SET agenda_based_entries = 0, include_open = 1, include_closed = 1, dance_limit = NULL, solo_level_id = NULL, track_ages = 1, locked = 0;
  UPDATE dances SET "limit" = NULL;
  INSERT INTO levels (id, name, created_at, updated_at) VALUES (9001, 'Test Level', 0, 0);
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, level_id, age_id, back, created_at, updated_at) VALUES
  (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, NULL, NULL, 9001, 0, 0), (9002, 'Teacher, Both', 'Professional', 'Both', 9001, NULL, NULL, 9002, 0, 0),
  (9003, 'Student, Sam', 'Student', 'Follower', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), NULL, 0, 0),
  (9004, 'Student, Lee', 'Student', 'Leader', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 9004, 0, 0);
  INSERT INTO dances (id, name, "order", closed_category_id, open_category_id, created_at, updated_at) SELECT 9001, 'Test Waltz', 9001, min(id), min(id), 0, 0 FROM categories;
  INSERT INTO dances (id, name, "order", closed_category_id, open_category_id, created_at, updated_at) SELECT 9002, 'Test Tango', 9002, min(id), min(id), 0, 0 FROM categories;
  INSERT INTO dances (id, name, "order", heat_length, multi_category_id, created_at, updated_at) SELECT 9003, 'Test Multi', 9003, 1, min(id), 0, 0 FROM categories;
  INSERT INTO dances (id, name, "order", heat_length, multi_category_id, created_at, updated_at) SELECT 9004, 'Test Multi', -9003, 1, min(id), 0, 0 FROM categories;`);
const url = "http://127.0.0.1:5195/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5195" } });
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
const shown = selector => p.locator(selector).isVisible();
const notice = async () => { await p.waitForSelector("#notice"); return p.innerText("#notice"); };
const box = (category, dance) => p.locator(`[id="entry[entries][${category}][${dance}]"]`);
const heats = () => sql(`SELECT group_concat(category || ' ' || dance_id || ' ' || number, ', ') FROM (SELECT h.* FROM heats h JOIN entries e ON e.id = entry_id WHERE 9003 IN (lead_id, follow_id) ORDER BY category, dance_id, h.id)`);
const edit = async () => { const id = sql("SELECT max(id) FROM entries WHERE 9003 IN (lead_id, follow_id)"); await p.goto(`${url}/entries/${id}/edit?primary=9003`); await p.waitForSelector("#entry-form"); await p.waitForTimeout(300); };
const save = async () => { await p.click("input[type=submit][value='Update Entry']"); return notice(); };

await p.goto(`${url}/people/9003`);
await p.goto(`${url}/entries/new?primary=9003`); await p.waitForSelector("#entry-form"); await p.waitForTimeout(300);
is("nothing can be chosen before a partner", await box("Closed", 9001).isDisabled(), true); await shot("entry-new");
await p.selectOption("#entry_partner", "9001");
is("then it can", await box("Closed", 9001).isDisabled(), false);
is("a professional partner is the instructor", await shown("#entry_instructor_id"), false);
await p.selectOption("#entry_partner", "9004");
is("two students need one", await shown("#entry_instructor_id"), true);
await p.selectOption("#entry_partner", "9001");
is("no copying before there's something to copy", await shown("#copy-from-closed"), false);
await box("Closed", 9001).check();
await box("Closed", 9002).press("3");
is("a number can be typed over a box", await box("Closed", 9002).inputValue(), "3");
await p.click("#copy-from-closed");
is("closed is copied to open", `${await box("Open", 9001).isChecked()} ${await box("Open", 9002).inputValue()}`, "true 3"); await shot("entry-filled");
await p.click("input[value='Create Entry']");
is("added", await notice(), "8 heats successfully created."); await shot("entry-person");
is("as asked", heats(), "Closed 9001 0.0, Closed 9002 0.0, Closed 9002 0.0, Closed 9002 0.0, Open 9001 0.0, Open 9002 0.0, Open 9002 0.0, Open 9002 0.0");

// Scheduled, with a solo, and in one part of the competition.
sql(`UPDATE heats SET number = 9000 + id WHERE entry_id = (SELECT max(id) FROM entries WHERE follow_id = 9003);
  INSERT INTO heats (id, number, entry_id, dance_id, category, created_at, updated_at) SELECT 99001, 99001, max(id), 9001, 'Solo', 0, 0 FROM entries WHERE follow_id = 9003;
  INSERT INTO solos (id, heat_id, "order", created_at, updated_at) VALUES (99001, 99001, 99001, 0, 0);
  INSERT INTO heats (id, number, entry_id, dance_id, category, created_at, updated_at) SELECT 99002, 99002, max(id), 9004, 'Multi', 0, 0 FROM entries WHERE follow_id = 9003;`);
const before = heats();
await edit(); is("the whole competition is ticked for a part of it", await box("Multi", 9003).isChecked(), true); await shot("entry-edit");
is("saved as it was", await save(), "0 heats added.");
is("and nothing is different", heats(), before);
await edit(); const level = await p.locator("#entry_level option").nth(1).getAttribute("value"); await p.selectOption("#entry_level", level); await save();
is("another level keeps every heat and its number", heats(), before);
is("and the solo", sql("SELECT count(*) FROM solos WHERE id = 99001"), "1");
is("at that level", sql("SELECT max(level_id) FROM entries WHERE follow_id = 9003"), level);
// By keyboard: Tab passes over a ticked box, Space changes it, and a digit starts a count.
await edit(); await box("Closed", 9001).focus(); await p.keyboard.press("Tab");
is("Tab leaves a box as it is", await box("Closed", 9001).getAttribute("type"), "checkbox");
await box("Open", 9001).focus(); await p.keyboard.press("Space"); is("Space unticks it", await box("Open", 9001).isChecked(), false);
await box("Open", 9001).press("2"); is("a digit counts", await box("Open", 9001).inputValue(), "2");
await p.goto(url + "/people/9003"); await edit();
await box("Closed", 9001).uncheck(); await save();
is("a scheduled heat that's dropped is scratched", heats().split(", ").filter(h => h.startsWith("Closed 9001 -")).length, 1);
await edit(); await p.getByRole("button", { name: "Restore this entry" }).click(); await notice(); is("and can be restored", heats(), before);
await edit(); await p.getByRole("button", { name: "Scratch this entry" }).click(); is("scratched", (await notice()).includes("scratched"), true); await shot("entry-scratched");
await edit(); await p.getByRole("button", { name: "Restore this entry" }).click(); is("restored", (await notice()).includes("restored"), true);
is("every heat is back again", heats(), before);
is("no errors in the browser", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
