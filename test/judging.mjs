// A judge scoring heats in a real browser, with showcase's own scripts, and what's saved.
//   node judging.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build and bin/assets; works on a copy)
import { chromium } from "@playwright/test";
import { execFileSync, spawn } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node judging.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"), file = run + "/event.sqlite3"; copyFileSync(database, file);
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 3000", file, query]).toString().trim();
// Heats of our own: a closed heat, two solos under one number, and a final, by the first four entries with a back number.
const now = "'2026-01-01 00:00:00', '2026-01-01 00:00:00'";
const four = sql("SELECT e.id FROM entries e JOIN people l ON l.id = lead_id JOIN people f ON f.id = follow_id WHERE l.back IS NOT NULL AND f.id <> 0 GROUP BY l.back ORDER BY l.back LIMIT 4").split("\n");
if (four.length < 4) { console.log("needs four couples"); process.exit(1); }
sql(`UPDATE events SET closed_scoring = '1', open_scoring = '1', multi_scoring = '1', solo_scoring = '4', assign_judges = 0, judge_comments = 0, student_judge_assignments = 0, heat_range_cat = 0, ballrooms = 1;
  UPDATE dances SET "order" = "order"; INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (900001, 'Judge, Test', 'Judge', 0, ${now});
  INSERT INTO dances (id, name, "order", heat_length, semi_finals, created_at, updated_at) VALUES (900001, 'Test Waltz', 90001, NULL, 0, ${now}), (900002, 'Test Final', 90002, 2, 1, ${now});`);
let id = 900000;
const heat = (number, category, dance, entry) => { id++; sql(`INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (${id}, ${number}, '${category}', ${dance}, ${entry}, ${now})`); return id; };
const closed = four.map(e => heat(9001, "Closed", 900001, e));
const solos = four.slice(0, 2).map(e => { const h = heat(9002, "Solo", 900001, e); sql(`INSERT INTO solos (heat_id, "order", created_at, updated_at) VALUES (${h}, ${h}, ${now})`); return h; });
const final = four.map(e => heat(9003, "Multi", 900002, e));

const root = "/showcase/2025/test", url = "http://127.0.0.1:5194" + root;
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5194" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1180, height: 820 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400) errors.push(`${r.status()} ${r.url()}`); });
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const open = async path => { await p.goto(`${url}/scores/900001/heat/${path}`); await p.waitForFunction(() => window.Turbo && document.querySelector("[data-controller=score]")); await p.waitForTimeout(300); };
const saved = async (action, what = "post") => { const [r] = await Promise.all([p.waitForResponse(r => r.url().endsWith("/" + what)), action()]); await r.finished(); await p.waitForTimeout(50); };
const row = (heat, columns = "value") => sql(`SELECT ${columns} FROM scores WHERE judge_id = 900001 AND heat_id = ${heat}`);
const enter = async (field, text) => { await field.fill(text); await field.press("Escape"); };

await open(9001); await shot("table");
await saved(() => p.check(`input[name="${closed[0]}"][value="2"]`));
is("a mark is saved", row(closed[0]), "2");
await saved(() => p.check(`input[name="${closed[0]}"][value="1"]`));
is("and changed", row(closed[0]), "1");
await saved(() => p.check(`input[name="${closed[1]}"][value="F"]`));
await p.reload();
is("it's there when the page is opened again", await p.isChecked(`input[name="${closed[1]}"][value="F"]`), true);
await p.waitForTimeout(300);
await saved(() => p.check(`input[name="${closed[1]}"][value=""]`));
is("and gone once it's cleared", row(closed[1]), "");

await open("9001?style=cards"); await shot("cards");
is("cards are under their marks", await p.locator(`[data-score="1"] [data-heat="${closed[0]}"]`).count(), 1);
await saved(() => p.dragAndDrop(`[data-heat="${closed[2]}"][draggable]`, `[data-score="3"] > span`));
is("a card is dragged to a mark", row(closed[2]), "3");

sql("UPDATE events SET closed_scoring = '#', judge_comments = 1"); await open(9001);
await saved(() => enter(p.locator(`input[name="${closed[3]}"]`), "87"));
is("a number is saved", row(closed[3]), "87");
await saved(() => enter(p.locator(`textarea[data-heat="${closed[3]}"]`), "Lovely <frame> & “poise”"));
is("with a comment", row(closed[3], "value, comments"), "87|Lovely <frame> & “poise”");
await open("9001?style=cards");
is("and both show in every style", await p.inputValue(`input[name="${closed[3]}"]`) + await p.inputValue(`textarea[data-heat="${closed[3]}"]`), "87Lovely <frame> & “poise”");

sql("UPDATE events SET closed_scoring = '&', judge_comments = 0; DELETE FROM feedbacks"); await open(9001); await shot("feedback");
const skills = p.locator(`tr.open-fb-row[data-heat="${closed[0]}"]`);
await saved(() => skills.locator(".good button").nth(0).click(), "post-feedback");
await saved(() => skills.locator(".bad button").nth(1).click(), "post-feedback");
await saved(() => skills.locator(".good button").nth(1).click(), "post-feedback");
is("a skill moves from bad to good", row(closed[0], "good, bad IS NULL"), "F P|1");
is("and the page shows it", await skills.locator(".good .selected").count() * 10 + await skills.locator(".bad .selected").count(), 20);

await open(9002); await shot("solos");
is("two solos under one number both show", await p.locator("[data-solo]").count(), 2);
const part = (heat, name) => p.locator(`[data-solo="${heat}"] input[name=${name}]`);
await saved(() => enter(part(solos[0], "technique"), "21"));
await saved(() => enter(part(solos[0], "poise"), "23"));
await saved(() => enter(part(solos[1], "technique"), "19"));
await saved(() => enter(p.locator(`[data-solo="${solos[1]}"] textarea`), "Second"));
is("each solo's score is its own", row(solos[0]) + row(solos[1], "value, comments"), '{"technique":"21","poise":"23"}{"technique":"19"}|Second');

await open("9003/1"); await shot("final");
const ranks = () => p.locator("tr[data-drag-id]").evaluateAll(rows => rows.map(r => r.dataset.dragId).join(" "));
const kept = () => sql("SELECT group_concat(heat_id, ' ') FROM (SELECT heat_id FROM scores WHERE judge_id = 900001 AND slot = 1 ORDER BY cast(value AS integer))");
const dealt = await ranks();
is("a final deals out ranks", await kept(), dealt);
const [a, b, c, d] = dealt.split(" ");
await saved(() => p.dragAndDrop(`tr[data-drag-id="${d}"]`, `tr[data-drag-id="${b}"]`), "update-rank");
await p.waitForFunction(was => [...document.querySelectorAll("tr[data-drag-id]")].map(r => r.dataset.dragId).join(" ") !== was, dealt);
is("last is dragged to second", await ranks(), [a, d, b, c].join(" "));
is("and saved", kept(), [a, d, b, c].join(" "));
await saved(() => p.dragAndDrop(`tr[data-drag-id="${a}"]`, `tr[data-drag-id="${c}"]`), "update-rank"); await p.waitForTimeout(200);
is("the redrawn list can be dragged too", await ranks(), [d, b, c, a].join(" "));
is("no errors in the page", errors.join("; "), "");
await browser.close(); rmSync(run, { recursive: true, force: true });
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
