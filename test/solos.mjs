// Solos in a real browser, with showcase's own scripts and styles: the form, a song, dragging, and the order.
//   node solos.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node solos.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
// Only these solos, in a category with a break after the third.
sql(`DELETE FROM formations; DELETE FROM solos; DELETE FROM heats WHERE category = 'Solo';
  UPDATE events SET agenda_based_entries = 0, solo_level_id = NULL, track_ages = 1, locked = 0; UPDATE categories SET routines = 0;
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, level_id, age_id, back, created_at, updated_at) VALUES
  (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, NULL, NULL, 9001, 0, 0), (9002, 'Aardvark, Al', 'Professional', 'Leader', 9001, NULL, NULL, 9002, 0, 0),
  (9003, 'Student, Sam', 'Student', 'Follower', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), NULL, 0, 0),
  (9004, 'Student, Lee', 'Student', 'Leader', 9001, (SELECT min(id) FROM levels), (SELECT min(id) FROM ages), 9004, 0, 0);
  INSERT INTO categories (id, name, "order", split, created_at, updated_at) VALUES (9001, 'Test Solos', 9001, '3', 0, 0);
  INSERT INTO categories (id, name, "order", routines, created_at, updated_at) VALUES (9002, 'Test Routines', 9002, 1, 0, 0);
  INSERT INTO dances (id, name, "order", solo_category_id, created_at, updated_at) VALUES (9001, 'Aa Test Waltz', 9001, 9001, 0, 0), (9002, 'Aa Test Tango', 9002, 9001, 0, 0);`);
const url = "http://127.0.0.1:5197/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5197" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
// A second of a tone, and enough of it that a browser asks for parts.
const samples = 44100 * 20, wav = Buffer.alloc(44 + samples * 2);
wav.write("RIFF", 0); wav.writeUInt32LE(36 + samples * 2, 4); wav.write("WAVEfmt ", 8); wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
wav.writeUInt32LE(44100, 24); wav.writeUInt32LE(88200, 28); wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34); wav.write("data", 36); wav.writeUInt32LE(samples * 2, 40);
for (let i = 0; i < samples; i++) wav.writeInt16LE(Math.round(8000 * Math.sin(i * 440 * 2 * Math.PI / 44100)), 44 + i * 2);
writeFileSync(run + "/Señor \"Song\".wav", wav);

const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1500 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const notice = async () => { await p.waitForSelector("#notice"); return p.innerText("#notice"); };
const open = async path => { await p.goto(url + path); await p.waitForTimeout(300); };

await open("/solos/new?primary=9003"); await shot("solo-new");
is("family comes first", await p.locator("#solo_partner option:checked").innerText(), "Lee Student");
await p.selectOption("#solo_partner", "9004");
is("two students need an instructor", await p.isVisible("#solo_instructor_id"), true);
await p.selectOption("#solo_instructor_id", "9001");
await p.selectOption("#solo_dance_id", "9001"); await p.selectOption("#solo_combo_dance_id", "9002");
await p.waitForSelector("#solo_category_override_id");
is("the dance's own category comes first", await p.locator("#solo_category_override_id option:checked").innerText(), "Test Solos");
await p.fill("#solo_song", "Señor <Song>"); await p.setInputFiles("#solo_song_file", run + "/Señor \"Song\".wav");
await p.click("input[value='Create Solo']"); is("added", await notice(), "Solo was successfully created.");
const id = sql("SELECT max(id) FROM solos");
is("with who and what was asked", sql(`SELECT lead_id || ' ' || follow_id || ' ' || instructor_id || ' ' || dance_id || ' ' || combo_dance_id || ' ' || song || ' ' || ifnull(category_override_id, '-') FROM solos s JOIN heats h ON h.id = heat_id JOIN entries e ON e.id = entry_id`), "9004 9003 9001 9001 9002 Señor <Song> -");
const [key, sum, size, name, service] = sql("SELECT key, checksum, byte_size, filename, service_name FROM active_storage_blobs ORDER BY id DESC LIMIT 1").split("|");
is("the song is kept as it was", readFileSync(`${run}/storage/${key.slice(0, 2)}/${key.slice(2, 4)}/${key}`).equals(wav), true);
is("and described", [sum, size, name, service].join(" "), [createHash("md5").update(wav).digest("base64"), wav.length, "Señor \"Song\".wav", "local"].join(" "));
const part = await fetch(`${url}/solos/${id}/song`, { headers: { Range: "bytes=100-199" } });
is("a part of it can be asked for", `${part.status} ${part.headers.get("content-range")} ${Buffer.from(await part.arrayBuffer()).equals(wav.subarray(100, 200))}`, `206 bytes 100-199/${wav.length} true`);
is("but not past its end", (await fetch(`${url}/solos/${id}/song`, { headers: { Range: `bytes=${wav.length}-` } })).status, 416);

const saved = () => sql("SELECT s.id, entry_id, dance_id, combo_dance_id, category_override_id, song, artist, number FROM solos s JOIN heats h ON h.id = heat_id");
const before = saved();
await open(`/solos/${id}/edit?primary=9003`); await shot("solo-edit");
is("the instructor is theirs, not the first", await p.locator("#solo_instructor_id option:checked").innerText(), "Terry Teacher");
is("the song plays", await p.evaluate(async () => { const a = document.querySelector("audio"); a.muted = true; await a.play(); a.currentTime = 15; await new Promise(r => a.addEventListener("seeked", r, { once: true })); a.pause(); return `${Math.round(a.duration)} ${Math.round(a.currentTime)}`; }), "20 15");
await p.click("input[value='Update Routine']"); is("saved as it was", await notice(), "Solo was successfully updated.");
is("nothing is different", saved(), before);
is("and it still has its song", sql("SELECT count(*) FROM active_storage_attachments WHERE name = 'song_file' AND record_id = " + id), "1");
await open(`/solos/${id}/edit?primary=9003`);
await p.selectOption("#solo_category_override_id", "9002"); await p.click("input[value='Update Routine']"); await notice();
is("a routine can be chosen", sql("SELECT category_override_id FROM solos"), "9002");
sql("UPDATE solos SET category_override_id = NULL; UPDATE heats SET number = 101 WHERE category = 'Solo'");
await open(`/solos/${id}/edit?primary=9003`); await p.getByRole("button", { name: "Scratch this routine" }).click(); is("scratched", await notice(), "Solo was successfully scratched.");
await open(`/solos/${id}/edit?primary=9003`); await p.getByRole("button", { name: "Restore this routine" }).click(); is("restored", await notice(), "Solo was successfully restored.");

// Six more, one of them without a number.
sql(`WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 6)
  INSERT INTO heats (id, number, entry_id, dance_id, category, created_at, updated_at) SELECT 99000 + i, CASE i WHEN 2 THEN 0 ELSE 101 + i END, (SELECT max(entry_id) FROM heats WHERE category = 'Solo'), 9001, 'Solo', 0, 0 FROM n;
  INSERT INTO solos (id, heat_id, "order", created_at, updated_at) SELECT id, id, (SELECT max("order") FROM solos) + id - 99000, 0, 0 FROM heats WHERE id > 99000;`);
const order = () => sql(`SELECT group_concat(CASE WHEN s.id = ${id} THEN 'a' ELSE s.id - 99000 END || ':' || CAST(number AS integer), ' ') FROM (SELECT * FROM solos ORDER BY "order") s JOIN heats h ON h.id = heat_id`);
is("to begin with", order(), "a:101 1:102 2:0 3:104 4:105 5:106 6:107");
await open("/solos"); await shot("solos");
is("the break is shown", await p.locator("tr.separator-row").count(), 1);
const drag = async (from, to) => { const answered = p.waitForResponse(/\/solos\/drop/); await p.dragAndDrop(`#solo_${from}`, `#solo_${to}`); await answered; await p.waitForTimeout(200); };
await drag(99005, 99001);
is("dragged up, and only those with numbers share them", order(), "a:101 5:102 1:104 2:0 3:105 4:106 6:107");
is("the page has them so", (await p.locator("tr[data-drag-id]").evaluateAll(rows => rows.map(r => r.dataset.dragId).slice(1).map(i => i - 99000))).join(" "), "5 1 2 3 4 6");
await drag(id, 99001);
is("and down, on the page as it's now", order(), "5:101 1:102 a:104 2:0 3:105 4:106 6:107");
await p.getByRole("button", { name: "Max Gap" }).click(); is("spread out", await notice(), "solos optimized for maximum gaps");
const halves = order().split(" ").map(s => s.split(":")[0]);
is("each on its side of the break", [halves.slice(0, 3), halves.slice(3)].map(h => h.sort().join("")).join(" "), "15a 2346");
is("numbers still go up", order().match(/:\d+/g).filter(n => n !== ":0").join(""), ":101:102:104:105:106:107");
await open("/studios/9001/solos"); await shot("studio-solos");
is("the studio's list has them all", await p.locator("tbody tr").count(), 7);
await p.hover(`#solo_${id}`); await p.click(`#solo_${id} button`); await p.click("input[value='Update Routine']"); await p.waitForURL(/studios\/9001\/solos/); is("and saving goes back to it", await notice(), "Solo was successfully updated.");
sql("UPDATE heats SET number = 0 WHERE id = 99002"); await open("/solos/99002/edit?primary=9003"); await p.getByRole("button", { name: "Remove this routine" }).click();
is("one without a number is removed", `${await notice()} ${sql("SELECT count(*) FROM solos")}`, "Solo was successfully removed. 6");
is("no errors in the browser", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
