// The DJ's solos and a dance's songs in a real browser, with songs in the cloud: uploading, playing, keeping
// them in the browser, and the copy to take away.
//   node songs.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createHash, createHmac } from "node:crypto";
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node songs.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
const tone = (seconds, hz) => {
  const n = 44100 * seconds, wav = Buffer.alloc(44 + n * 2);
  wav.write("RIFF", 0); wav.writeUInt32LE(36 + n * 2, 4); wav.write("WAVEfmt ", 8); wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(44100, 24); wav.writeUInt32LE(88200, 28); wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34); wav.write("data", 36); wav.writeUInt32LE(n * 2, 40);
  for (let i = 0; i < n; i++) wav.writeInt16LE(Math.round(8000 * Math.sin(i * hz * 2 * Math.PI / 44100)), 44 + i * 2);
  return wav;
};

// Stands in for Tigris. It works out the signature for itself, and refuses what isn't signed right.
const bucket = new Map(), log = []; let drops = 0;
const cloud = createServer((q, r) => {
  const u = new URL(q.url, "http://" + q.headers.host), key = u.pathname.split("/")[2], v = n => u.searchParams.get("X-Amz-" + n);
  const cors = { "Access-Control-Allow-Origin": "*", "Accept-Ranges": "bytes" };
  const canonical = [q.method, u.pathname, u.search.slice(1).replace(/&X-Amz-Signature=.*/, ""), "host:" + q.headers.host, "", "host", "UNSIGNED-PAYLOAD"].join("\n");
  const [id, day, region] = v("Credential").split("/"), mac = (k, t) => createHmac("sha256", k).update(t).digest();
  const text = ["AWS4-HMAC-SHA256", v("Date"), `${day}/${region}/s3/aws4_request`, createHash("sha256").update(canonical).digest("hex")].join("\n");
  const want = mac(mac(mac(mac(mac("AWS4a+secret/", day), region), "s3"), "aws4_request"), text).toString("hex");
  const age = Date.now() - Date.parse(v("Date").replace(/(....)(..)(..)T(..)(..)(..)Z/, "$1-$2-$3T$4:$5:$6Z"));
  log.push(`${q.method} ${key}`);
  if (want !== v("Signature") || id !== "me" || u.pathname.split("/")[1] !== "songs" || age < -2000 || age > v("Expires") * 1000) { log.push("REFUSED"); r.writeHead(403, cors).end(); return; }
  if (q.method === "PUT" && q.headers["content-length"] === undefined) return r.writeHead(411).end();
  if (q.method === "PUT") {
    const parts = []; q.on("data", d => parts.push(d)); q.on("end", () => { bucket.set(key, { data: Buffer.concat(parts), kind: q.headers["content-type"] }); r.writeHead(200).end(); }); return;
  }
  const file = bucket.get(key); if (!file) { r.writeHead(404, cors).end(); return; }
  const m = /bytes=(\d+)-(\d*)/.exec(q.headers.range || ""), from = m ? +m[1] : 0, to = m && m[2] ? +m[2] : file.data.length - 1, part = file.data.subarray(from, to + 1);
  r.writeHead(m ? 206 : 200, { ...cors, "Content-Type": file.kind, "Content-Length": part.length, ...(m && { "Content-Range": `bytes ${from}-${to}/${file.data.length}` }) });
  // Now and then the connection goes, partway.
  if (drops > 0 && part.length > 200_000) { drops--; r.write(part.subarray(0, 150_000), () => setTimeout(() => r.destroy(), 50)); } else r.end(part);
});
await new Promise(done => cloud.listen(5198, "127.0.0.1", done));

// Three solos: one with a song in the cloud, one with a song that's missing from it, and one without.
sql(`DELETE FROM formations; DELETE FROM solos; DELETE FROM songs; DELETE FROM heats WHERE category = 'Solo'; DELETE FROM active_storage_attachments; DELETE FROM active_storage_blobs;
  INSERT INTO studios (id, name, tables, created_at, updated_at) VALUES (9001, 'Test Studio', 0, 0, 0);
  INSERT INTO people (id, name, type, role, studio_id, back, created_at, updated_at) VALUES (9001, 'Teacher, Terry', 'Professional', 'Leader', 9001, 9001, 0, 0),
    (9003, 'Student, Sam', 'Student', 'Follower', 9001, NULL, 0, 0), (9004, 'Extra, Lee', 'Student', 'Leader', 9001, 9004, 0, 0);
  INSERT INTO dances (id, name, "order", created_at, updated_at) VALUES (9001, 'Aa Test Waltz', 9001, 0, 0);
  INSERT INTO entries (id, lead_id, follow_id, age_id, level_id, created_at, updated_at) VALUES (9001, 9001, 9003, (SELECT min(id) FROM ages), (SELECT min(id) FROM levels), 0, 0);
  INSERT INTO heats (id, number, category, dance_id, entry_id, created_at, updated_at) VALUES (9001, 9, 'Solo', 9001, 9001, 0, 0), (9002, 12, 'Solo', 9001, 9001, 0, 0), (9003, 101.5, 'Solo', 9001, 9001, 0, 0), (9004, -4, 'Solo', 9001, 9001, 0, 0);
  INSERT INTO solos (id, heat_id, "order", song, artist, created_at, updated_at) VALUES (9001, 9001, 9001, 'Señor <Song>', 'A Band', 0, 0), (9002, 9002, 9002, NULL, NULL, 0, 0), (9003, 9003, 9003, 'Gone', NULL, 0, 0), (9004, 9004, 9004, 'Scratched', NULL, 0, 0);
  INSERT INTO formations (person_id, solo_id, on_floor, created_at, updated_at) VALUES (9004, 9001, 1, 0, 0);
  INSERT INTO active_storage_blobs (id, key, filename, content_type, service_name, byte_size, created_at) VALUES (1, 'solokey1', 'Señor: "Song" 100%.wav', 'audio/wav', 'tigris', 1764044, 0), (2, 'solokey2', 'gone.mp3', 'audio/mpeg', 'tigris', 999, 0);
  INSERT INTO active_storage_attachments (name, record_type, record_id, blob_id, created_at) VALUES ('song_file', 'Solo', 9001, 1, 0), ('song_file', 'Solo', 9003, 2, 0);`);
const wav = tone(20, 440); bucket.set("solokey1", { data: wav, kind: "audio/wav" });
const url = "http://127.0.0.1:5197/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5197",
    AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "a+secret/", BUCKET_NAME: "songs", AWS_ENDPOINT_URL_S3: "http://127.0.0.1:5198", FLY_REGION: "iad" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1200, height: 900 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const open = async path => { await p.goto(url + path); await p.waitForTimeout(400); };
const play = sel => p.evaluate(async sel => { const a = document.querySelector(sel); a.muted = true; await a.play(); a.currentTime = 1; await new Promise(r => a.addEventListener("seeked", r, { once: true })); a.pause(); return Math.round(a.duration); }, sel);

await open("/solos/djlist"); await shot("djlist");
is("solos in order, without the scratched one", (await p.locator("tbody tr td:first-child").allInnerTexts()).join(" "), "9 12 101.5");
is("who's on the floor", (await p.locator("#solo_9001 td").nth(3).innerText()).trim().replace(/\s+/g, " "), "Terry Teacher Lee Extra");
is("a song plays from the cloud", await play("#solo_9001 audio"), 20);
await p.click("button:text(\"Cache Songs Locally\")"); await p.waitForFunction(() => /1 failed|successfully/.test(document.querySelector("[data-progressive-audio-target=message]").textContent), null, { timeout: 20000 });
is("songs are kept in the browser", await p.locator("#solo_9001").evaluate(r => r.classList.contains("cached")), true);
log.length = 0; await open("/solos/djlist"); await p.waitForSelector("#solo_9001.cached");
is("and play from there", `${await play("#solo_9001 audio")} ${log.filter(l => l.includes("solokey1")).length}`, "20 0");
sql("UPDATE active_storage_blobs SET key = 'solokey3' WHERE id = 1"); bucket.set("solokey3", { data: tone(5, 660), kind: "audio/wav" });
await open("/solos/djlist");
is("but another song isn't taken for it", await play("#solo_9001 audio"), 5);
sql("UPDATE active_storage_blobs SET key = 'solokey1' WHERE id = 1");

drops = 2; const arrives = p.waitForEvent("download"); await p.click("a:text(\"Download Offline Version\")"); const zip = await arrives; await zip.saveAs(run + "/dj.zip");
is("the copy to take away", zip.suggestedFilename(), "dj-playlist event.zip"); is("though the connection was lost", drops, 0);
is("is whole", execFileSync("unzip", ["-tq", run + "/dj.zip"], { encoding: "utf8" }).startsWith("No errors"), true);
execFileSync("unzip", ["-q", run + "/dj.zip", "-d", run + "/out"]);
const dir = run + "/out/DJ Playlist", names = readdirSync(dir + "/songs");
is("has the song, by heat", names.join().normalize("NFC"), "Heat 009 - Señor_ _Song_ 100%.wav");
is("as it was", readFileSync(`${dir}/songs/${names[0]}`).equals(wav), true);
is("and says what's missing", /Heat 101\.5 - gone\.mp3/.test(readFileSync(run + "/out/NOT INCLUDED.txt", "utf8")), true);
if (process.platform === "darwin") { execFileSync("ditto", ["-xk", run + "/dj.zip", run + "/mac"]); is("opens on a Mac too", readFileSync(`${run}/mac/DJ Playlist/songs/${readdirSync(run + "/mac/DJ Playlist/songs")[0]}`).equals(wav), true); }
await p.goto(pathToFileURL(dir + "/dj-playlist.html").href); await p.waitForTimeout(300);
is("plays from its folder", await play("audio"), 20);
await p.evaluate(() => document.querySelectorAll("audio")[1]?.play().catch(() => {})); await p.waitForTimeout(500); await shot("djlist-offline");
is("and says a song isn't there", (await p.locator(".missing").innerText()).startsWith("This song isn't in"), true);

await open("/dances/9001/songs");
writeFileSync(run + "/One.wav", tone(3, 500)); writeFileSync(run + "/Two.wav", tone(4, 600));
await p.setInputFiles("#song_files", [run + "/One.wav", run + "/Two.wav"]); await p.click("text=Upload >> nth=-1");
await p.waitForSelector("#notice"); is("songs are uploaded", await p.innerText("#notice"), "2 songs successfully uploaded.");
for (let i = 0; i < 30 && sql("SELECT count(*) FROM active_storage_blobs WHERE service_name = 'local'") !== "0"; i++) await p.waitForTimeout(100);
const [k1, kind] = sql("SELECT key, content_type FROM active_storage_blobs WHERE filename = 'One.wav'").split("|");
is("and go to the cloud", `${bucket.get(k1)?.data.equals(tone(3, 500))} ${bucket.get(k1)?.kind === kind} ${sql("SELECT group_concat(DISTINCT service_name) FROM active_storage_blobs")}`, "true true tigris");
await open("/dances/9001/songs"); is("and play", await play("audio"), 3); await shot("dance-songs");
await p.setInputFiles("#song_files", [run + "/One.wav"]); await p.click("text=Upload >> nth=-1"); await p.waitForFunction(() => /Already/.test(document.querySelector("#notice")?.textContent));
is("but not twice", await p.innerText("#notice"), "0 songs successfully uploaded. Already there: One.");
await p.dragAndDrop("#dancelist tr:nth-child(2)", "#dancelist tr:nth-child(1)"); await p.waitForFunction(() => /Two/.test(document.querySelector("#dancelist tr").textContent));
is("dragged first", sql("SELECT group_concat(title, ' ') FROM (SELECT title FROM songs ORDER BY \"order\")"), "Two One");
await p.click("#dancelist a:text-is(\"One\")"); await p.waitForSelector("#song_title"); await p.fill("#song_title", "Two"); await p.click("[value='Update Song']"); await p.waitForSelector("#error_explanation");
is("two can't be called the same", await p.innerText("#error_explanation li"), "Title has already been taken"); await shot("song-edit");
await p.click("text=Remove this song"); await p.waitForSelector("#notice"); is("removed", await p.innerText("#notice") + " " + sql("SELECT count(*) FROM songs"), "Song was successfully destroyed. 1");
is("its file is still in the cloud", bucket.has(k1), true);
is("nothing was refused", log.includes("REFUSED"), false); is("no errors in the browser", errors.join("; "), "");
await browser.close(); server.kill(); cloud.close(); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
