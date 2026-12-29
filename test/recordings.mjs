// A judge recording what they have to say, in a real browser with a made-up microphone, and a student listening to it.
//   node recordings.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node recordings.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
const url = "http://127.0.0.1:5229/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5229", SECRET_KEY_BASE: "a secret" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };

// A judge, and two heats of their own.
sql(`UPDATE events SET judge_recordings = 1; DELETE FROM recordings; UPDATE heats SET number = number + 10 WHERE number >= 1;
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, back, created_at, updated_at) VALUES (9000, 'Judge, Judy', 'Judge', NULL, 0, NULL, 0, 0), (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, 9001, 0, 0),
    (9003, 'Student, Sam', 'Student', 'Follower', 9001, NULL, 0, 0), (9004, 'Extra, Lee', 'Student', 'Follower', 9001, NULL, 0, 0);
  INSERT INTO dances (id, name, "order", created_at, updated_at) VALUES (9001, 'Aa Test Waltz', 9001, 0, 0);
  INSERT INTO entries (id, lead_id, follow_id, age_id, level_id, created_at, updated_at) VALUES (9001, 9001, 9003, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels), 0, 0), (9002, 9001, 9004, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels), 0, 0);
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (9001, 1, 'Closed', 9001, 9001, 0, 0), (9002, 1, 'Closed', 9001, 9002, 0, 0), (9003, 2, 'Closed', 9001, 9001, 0, 0), (9004, 3, 'Closed', 9001, 9002, 0, 0);`);
const kept = () => sql("SELECT group_concat(heat_id) FROM (SELECT heat_id FROM recordings ORDER BY heat_id)");
const files = () => sql("SELECT count(*) FROM active_storage_attachments WHERE record_type = 'Recording'");

const browser = await chromium.launch({ channel: "chromium", headless: true, args: ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream", "--autoplay-policy=no-user-gesture-required"] });
const context = await browser.newContext({ permissions: ["microphone"], viewport: { width: 820, height: 1000 } });
const p = await context.newPage(); p.setDefaultTimeout(8000);
const errors = [], asked = []; p.on("pageerror", e => errors.push(e.message)); p.on("dialog", d => { asked.push(d.message()); d.accept(); });
p.on("response", r => { if (r.status() >= 400 && !r.url().endsWith("/events/console")) errors.push(`${r.status()} ${r.url()}`); });
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const until = async (what, get, want) => { let got = String(await get()); for (let i = 0; i < 40 && got !== String(want); i++) { await p.waitForTimeout(100); got = String(await get()); } is(what, got, String(want)); };
let uploads = 0; p.on("requestfinished", r => { if (r.url().endsWith("/upload")) uploads++; });
const clips = () => p.locator(".clip").count(), saved = () => p.locator(".clip[data-path]:not([data-unsaved])").count();
const record = async (ms = 700) => { await p.click(".record:not([disabled])"); await p.waitForTimeout(ms); await p.click(".stop"); };
const menu = () => p.$$eval("#subject-select option", all => all.map(o => o.value).join());
const plays = (at = ".clip audio, main audio") => p.evaluate(async at => { const a = [...document.querySelectorAll(at)].at(-1); a.preload = "auto"; a.load(); await a.play();
  return await new Promise(done => { a.ontimeupdate = () => a.currentTime > 0.05 && done("yes"); a.onerror = () => done(a.error.message); setTimeout(() => done("no"), 4000); }); }, at);

await p.goto(`${url}/people/9000`); await p.click("text=Record comments"); await p.waitForSelector("#heat_9001"); await p.click("#heat_9001 a");
await p.waitForSelector(".record:not([disabled])"); is("couples in heat 1", await menu(), "9001,9002");
await until("the page has its styles", () => p.evaluate(() => getComputedStyle(document.querySelector(".record")).backgroundColor), "rgb(0, 136, 204)");
await record(); await until("saved", saved, 1); is("for the first couple", kept(), "9001"); await shot("recording");
await record(); // (All but the count of uploads is so before it's sent, too.)
await until("again, in its place", async () => `${uploads} ${await clips()} ${await saved()} ${kept()} ${files()}`, "2 1 1 9001 1");
await p.selectOption("#subject-select", "9002"); await record(); await until("and for the second", kept, "9001,9002");

// On to the next heat, and on again without pressing Stop.
await p.click("a[rel=next]"); await until("couples in heat 2", menu, "9003"); is("nothing there yet", await clips(), 0);
await p.click(".record:not([disabled])"); await p.waitForTimeout(500); await p.click("a[rel=next]"); await until("couples in heat 3", menu, "9004"); await until("what was being said is kept", kept, "9001,9002,9003");

// The network goes.
await p.route("**/upload", r => r.abort()); await record(); await p.waitForSelector(".unsaved"); is("it says it isn't saved", kept(), "9001,9002,9003"); is("but plays", await plays(), "yes"); await shot("unsaved");
await p.unroute("**/upload"); await p.click(".unsaved button"); await until("until it is", kept, "9001,9002,9003,9004"); is("and says no more", await p.locator(".unsaved").count(), 0);
await p.click(".clip .delete"); await until("a new one can be deleted", kept, "9001,9002,9003"); is("after asking", asked.length, 1);

await p.goto(`${url}/recordings/9000/heat/1`); await p.waitForSelector(".record:not([disabled])"); is("they're there later", await clips(), 2); is("and play", await plays(), "yes");
await p.locator(".clip .delete").last().click(); await until("and can be deleted", kept, "9001,9003"); is("with their files", files(), "2");
is("where they're kept", sql("SELECT group_concat(DISTINCT content_type || ' ' || service_name) FROM active_storage_blobs b JOIN active_storage_attachments a ON a.blob_id = b.id WHERE record_type = 'Recording'").replace(/(mp4|webm)/, "x"), "audio/x local");
is("without a script", await p.evaluate(async at => { const r = await fetch(at, { method: "POST", body: new URLSearchParams({ _method: "delete" }) }); return `${r.url.split("test")[1]} ${/successfully destroyed/.test(await r.text())}`; }, `${url}/recordings/${sql("SELECT id FROM recordings WHERE heat_id = 9003")}`), "/recordings/9000/heat/2 true");

// The student, on their own phone.
await p.goto(`${url}/recordings/9000/heat/2`); await p.waitForSelector(".record:not([disabled])"); await record(); await until("one more", kept, "9001,9003");
await p.goto(`${url}/people/9003`); const link = await p.locator("a", { hasText: /^Recordings$/ }).getAttribute("href");
await p.goto("http://127.0.0.1:5229" + link); is("the student's page", await p.innerText("h1"), "Recordings for Sam Student");
is("what's on it", (await p.innerText("tbody")).replace(/\s+/g, " ").trim(), "1 Terry Teacher Judy Judge 2 Terry Teacher Judy Judge"); is("which plays", await plays("main audio"), "yes"); await shot("student");
is("its code", (await p.locator("[title*=recordings]").getAttribute("title")).startsWith(`${url}/public/recordings/student/9003-`), true);
const code = async at => (await fetch("http://127.0.0.1:5229" + at, { redirect: "manual" })).status, own = sql("SELECT id FROM recordings WHERE heat_id = 9001");
is("another student's page with it", await code(link.replace("/9003-", "/9004-")), 302); is("nobody else's sound", await code(`${link}/${sql("INSERT INTO recordings (judge_id, heat_id, created_at, updated_at) SELECT judge_id, 9004, 0, 0 FROM recordings LIMIT 1; SELECT max(id) FROM recordings")}`), 404);
is("their own", await code(`${link}/${own}`), 200); is("or a changed link", await code(link.slice(0, -1) + (link.endsWith("0") ? "1" : "0")), 302);
const send = (type, body) => fetch(`${url}/recordings/9000/heat/9001/upload`, { method: "POST", headers: { "Content-Type": type }, body }).then(r => r.status);
is("only sound is taken", `${await send("text/html", "<script>")} ${await send("audio/webm", "")}`, "422 422");
is("scripts' errors", errors.filter(e => !/ERR_FAILED/.test(e)).join("; "), "");
await browser.close(); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
