// Multi-dances in a real browser, with showcase's own scripts: numbering the dances, and splitting a competition.
//   node multis.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node multis.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`UPDATE events SET track_ages = 1, locked = 0; DELETE FROM dances WHERE name LIKE 'Test %';
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, back, created_at, updated_at) VALUES (9001, 'Teacher, Terry', 'Professional', 'Both', 9001, 901, 0, 0),
  (9002, 'Leads, Low', 'Student', 'Leader', 9001, 902, 0, 0), (9003, 'Leads, High', 'Student', 'Leader', 9001, 903, 0, 0), (9004, 'Follows, Low', 'Student', 'Follower', 9001, NULL, 0, 0), (9005, 'Follows, High', 'Student', 'Follower', 9001, NULL, 0, 0);
  INSERT INTO dances (id, name, "order", created_at, updated_at) VALUES (9001, 'Test Waltz', 9001, 0, 0), (9002, 'Test Tango & "Co"', 9002, 0, 0), (9003, 'Test Waltz', -9001, 0, 0);`);
const [low, high] = ["9001", "9002"], age = "9001";
sql(`INSERT INTO levels (id, name, created_at, updated_at) VALUES (9001, 'Test Low', 0, 0), (9002, 'Test High', 0, 0); INSERT INTO ages (id, category, description, created_at, updated_at) VALUES (9001, 'T', 'Test Age', 0, 0);`);
const url = "http://127.0.0.1:5197/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5197" } });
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

const parts = () => sql("SELECT ifnull(l.couple_type, '-') || ' ' || l.start_level || '-' || l.stop_level || ' ' || (SELECT count(*) FROM heats WHERE dance_id = l.dance_id) FROM multi_levels l JOIN dances d ON d.id = l.dance_id WHERE d.name = 'Test Two Dance' ORDER BY l.id").replaceAll("\n", ", ");
const heats = () => sql("SELECT count(*) FROM heats JOIN dances d ON d.id = dance_id WHERE d.name = 'Test Two Dance'");
const dances = id => sql(`SELECT group_concat(dance_id || ':' || slot, ' ') FROM (SELECT * FROM multis WHERE parent_id = ${id} ORDER BY dance_id)`);
// Where it goes afterwards, the list of dances, isn't here yet.
const send = async button => { const [answer] = await Promise.all([p.waitForResponse(r => r.request().method() === "POST"), p.click(`input[value='${button}']`)]); await p.waitForTimeout(400); errors.splice(0); return answer.status(); };

await open("/multis/new"); await shot("multi-new");
is("a hidden copy of a dance isn't a choice", await p.locator("label", { hasText: "Test Waltz" }).count(), 1);
await p.check("[id='dance[multi][Test Waltz]']"); await p.click("input[value='Create Dance']"); await p.waitForSelector("#error_explanation");
is("it needs a name", await p.innerText("#error_explanation li"), "Name can't be blank");
is("and the dance is still chosen", await p.isChecked("[id='dance[multi][Test Waltz]']"), true);
await p.fill("#dance_name", "Test Two Dance"); await p.fill("#dance_heat_length", "2"); await p.fill("#dance_cost_override", "12.5"); await p.check("#dance_semi_finals");
await p.check(`[id='dance[multi][Test Tango & "Co"]']`); is("created", await send("Create Dance"), 302);
const id = sql("SELECT id FROM dances WHERE name = 'Test Two Dance'");
is("with its dances", dances(id), "9001:1 9002:1");
is("price and semi-finals", sql(`SELECT heat_length || ' ' || cost_override || ' ' || semi_finals FROM dances WHERE id = ${id}`), "2 12.5 1");
await open(`/multis/${id}/edit`); await p.focus("[id='dance[multi][Test Waltz]']"); await p.keyboard.press("2");
is("a number key makes them all numbers", await p.locator(`[id='dance[multi][Test Tango & "Co"]']`).inputValue(), "1");
await shot("multi-numbers"); await send("Update Dance"); is("numbered", dances(id), "9001:2 9002:1");

// Two who lead and two who follow, at two levels.
sql([[9002, 9001, low], [9003, 9001, high], [9001, 9004, low], [9001, 9005, high]].map(([lead, follow, level], i) => `INSERT INTO entries (id, lead_id, follow_id, level_id, age_id, created_at, updated_at) VALUES (${9001 + i}, ${lead}, ${follow}, ${level}, ${age}, 0, 0); INSERT INTO heats (number, dance_id, entry_id, category, created_at, updated_at) VALUES (1, ${id}, ${9001 + i}, 'Multi', 0, 0);`).join(""));
const table = "table.border-gray-300", choose = async (row, name, value) => { await Promise.all([p.waitForResponse(r => r.request().method() === "POST"), p.locator(`${table} tbody tr`).nth(row).locator(`select[name=${name}]`).selectOption(value)]); await p.waitForTimeout(500); };
await open(`/dances/${id}/entries`); await shot("entries");
is("four couples, not split", await p.locator(`${table} tbody tr td`).last().innerText(), "4");
await choose(0, "couple_split", "amateur_lead_follow"); await shot("split");
is("split by who leads", parts(), `Amateur Lead ${low}-${high} 2, Amateur Follow ${low}-${high} 2`);
is("a part has the numbers and the price", sql(`SELECT cost_override FROM dances WHERE name = 'Test Two Dance' AND "order" < 0`) + " " + dances(sql(`SELECT id FROM dances WHERE name = 'Test Two Dance' AND "order" < 0`)), "12.5 9001:2 9002:1");
await choose(1, "stop_level", low); is("and by level", parts(), `Amateur Lead ${low}-${low} 1, Amateur Follow ${low}-${high} 2, Amateur Lead ${high}-${high} 1`);
const name = p.locator(`${table} input[name=name]`).first(); await name.fill("Best <of> the & rest"); await Promise.all([p.waitForResponse(r => r.request().method() === "POST"), name.press("Enter")]); await p.waitForTimeout(500);
is("a part can be named", await p.locator(`${table} input[name=name]`).first().inputValue(), "Best <of> the & rest");
await p.setViewportSize({ width: 390, height: 900 }); await open(`/dances/${id}/entries`); await shot("split-phone");
is("a phone has the same levels to choose", await p.locator("div.rounded-lg select[name=stop_level]").nth(1).locator("option").count(), 2);
await p.setViewportSize({ width: 1100, height: 1500 }); await open(`/dances/${id}/entries`);
await choose(0, "couple_split", ""); is("All puts them together again", parts(), ""); is("and everyone's still in it", heats(), "4");
await choose(0, "stop_level", low); await Promise.all([p.waitForResponse(r => r.request().method() === "POST"), p.click("text=Reset Splits")]); await p.waitForTimeout(500);
is("reset", parts() + heats(), "4");
await open("/entries?dance=" + id + "&sort=lead"); is("sorted by leader", await p.locator("table.mx-auto >> nth=-1").locator("tbody tr td:first-child").allInnerTexts().then(t => t[0].trim()), "High Leads");
await open("/entries"); await Promise.all([p.waitForNavigation(), p.selectOption("#level", low)]); await p.waitForTimeout(300);
is("the filter chosen is shown", await p.inputValue("#level"), low); await shot("entries-filtered");

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
