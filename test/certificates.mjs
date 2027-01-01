// Certificates in a real browser: a template is uploaded, and the name's box moved and resized, with showcase's own script. Needs the internet, for pdf.js.
//   node certificates.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node certificates.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
const url = "http://127.0.0.1:5217/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5217" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1500 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422 && !r.url().endsWith("/events/console")) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const notice = async () => { await p.waitForSelector("#notice"); return p.innerText("#notice"); };
// (Also until the page has its PDF reader, which comes from elsewhere. A file that's chosen before that isn't shown.)
const open = async path => { await p.goto(url + path, { waitUntil: "networkidle" }); await p.waitForTimeout(300); };
import { writeFileSync } from "node:fs";
sql(`PRAGMA foreign_keys = OFF; DELETE FROM people WHERE type = 'Student';
  INSERT INTO studios (id, name, created_at, updated_at) VALUES (9001, 'Test Alpha', 0, 0);
  INSERT INTO people (id, name, type, studio_id, created_at, updated_at) VALUES (9001, 'Alder, José', 'Student', 9001, 0, 0), (9002, 'Featherstonehaugh-Cholmondeley, Maximiliano', 'Student', 9001, 0, 0);`);
const typst = process.env.TYPST || "typst";
const make = (name, page, text) => { writeFileSync(`${run}/${name}.typ`, `#set page(${page}, margin: 40pt)\n${text}`); return `${run}/${name}`; };
const pdf = make("front", "width: 792pt, height: 612pt", "Front #pagebreak() Back"); execFileSync(typst, ["compile", pdf + ".typ", pdf + ".pdf"]);
const picture = make("picture", "width: 500pt, height: 400pt", "Picture"); execFileSync(typst, ["compile", "--ppi", "300", picture + ".typ", picture + ".png"]);

const fields = () => p.evaluate(() => ["x", "y", "width", "height"].map(id => +document.getElementById(id).value));
const near = (what, got, want, by) => is(what, got.length === want.length && got.every((g, i) => Math.abs(g - want[i]) <= by) ? "near" : `${got} for ${want}`, "near");
// Where a point of the page is on the screen.
const at = async (x, y) => p.evaluate(([x, y, wide]) => {
  const c = document.querySelector("canvas"), r = c.getBoundingClientRect(), by = r.width / wide; return [r.left + x * by, r.bottom - y * by, by]; }, [x, y, wide]);
const drag = async (from, to) => { await p.mouse.move(...(await at(...from)).slice(0, 2)); await p.mouse.down(); await p.mouse.move(...(await at(...to)).slice(0, 2), { steps: 5 }); await p.mouse.up(); await p.waitForTimeout(150); };
// The middle of the dark letters in the box, in points.
const shown = () => p.evaluate(wide => {
  const c = document.querySelector("canvas"), by = c.width / wide, [x, y, w, h] = ["x", "y", "width", "height"].map(id => +document.getElementById(id).value * by);
  const left = Math.round(x) + 3, top = Math.round(c.height - y - h) + 3, wd = Math.round(w) - 18, ht = Math.round(h) - 6, d = c.getContext("2d").getImageData(left, top, wd, ht).data;
  let a = 1e9, b = -1; for (let i = 0; i < wd * ht; i++) if (d[i * 4] + d[i * 4 + 1] + d[i * 4 + 2] < 200) { a = Math.min(a, i % wd); b = Math.max(b, i % wd); }
  return [(left + a) / by, (left + b) / by]; }, wide);
const made = async who => {
  const b64 = await p.evaluate(async who => { const form = new FormData(document.querySelector("form[enctype]")); form.set("person_id", who);
    const r = await fetch(document.querySelector("form[enctype]").action, { method: "POST", body: form }); const b = new Uint8Array(await r.arrayBuffer()); let s = ""; for (const x of b) s += String.fromCharCode(x); return r.status + " " + btoa(s); }, who);
  const [status, data] = b64.split(" "); if (status !== "200") return { status };
  writeFileSync(run + "/made.pdf", Buffer.from(data, "base64")); if (shots) writeFileSync(`${shots}/made-${who}.pdf`, Buffer.from(data, "base64"));
  const text = execFileSync("pdftotext", ["-bbox", run + "/made.pdf", "-"], { encoding: "utf8" }), pages = [...text.matchAll(/<page width="([\d.]+)" height="([\d.]+)">([\s\S]*?)<\/page>/g)].map(m => ({ size: [+m[1], +m[2]], words: [...m[3].matchAll(/xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">(.*?)</g)].map(w => ({ left: +w[1], top: +w[2], right: +w[3], bottom: +w[4], text: w[5] })) }));
  return { status, pages };
};
let wide = 792;
await open("/people/certificates"); await p.setInputFiles("#template", pdf + ".pdf"); await p.waitForFunction(() => document.querySelector("canvas").width > 1000); await p.waitForTimeout(400);
near("the box is where it starts", await fields(), [320, 222, 375, 58], 0);
await drag([400, 250], [300, 350]); near("moved with the pointer", await fields(), [220, 322, 375, 58], 2);
await drag([595 - 3, 322 + 3], [500 - 3, 282 + 3]); near("its corner moved, and not its top left", await fields(), [220, 282, 280, 98], 2); await shot("moved");
await p.selectOption("#studio_id", "9001"); await p.waitForSelector("#person_id"); is("the studio's students", (await p.locator("#person_id option").allInnerTexts()).join("; "), "-- all students --; José Alder; Maximiliano Featherstonehaugh-Cholmondeley");
for (const [who, name] of [["9001", "José Alder"], ["9002", "Maximiliano Featherstonehaugh-Cholmondeley"]]) {
  await p.fill("#sample_name", name); await p.waitForTimeout(150);
  const [x, y, w, h] = await fields(), [a, b] = await shown(), { pages } = await made(who), words = pages[0].words.filter(w => w.text !== "Front");
  is(`${name}, as spelled, and pages`, [words.map(w => w.text).join(" "), pages.length, pages[1]?.words.map(w => w.text).join(" ")].join("; "), `${name}; 2; Back`);
  near("across as in the preview", [words[0].left, words.at(-1).right], [a, b], 12);
  const middle = 612 - (words[0].top + words[0].bottom) / 2; near("and in the middle of the box", [middle], [y + h / 2], 5);
  is("within the box", words[0].left >= x - 1 && words.at(-1).right <= x + w + 1, true); await shot("name-" + who);
}
await open("/people/certificates"); await p.setInputFiles("#template", picture + ".png"); await p.waitForFunction(() => document.querySelector("canvas").width > 1000); await p.waitForTimeout(300); wide = 765;
await drag([400, 250], [250, 400]); await p.fill("#sample_name", "José Alder"); await p.waitForTimeout(150); await shot("picture");
{ const [x, y, w, h] = await fields(), [a, b] = await shown(), { pages } = await made("9001"), words = pages[0].words;
  near("a picture is as large as fits the paper", pages[0].size, [765, 612], 1); near("moved on it", [x, y], [170, 372], 2); near("across as in its preview", [words[0].left, words.at(-1).right], [a, b], 12); }
writeFileSync(run + "/junk.pdf", "%PDF-1.4 not really"); await open("/people/certificates"); await p.setInputFiles("#template", run + "/junk.pdf"); await p.waitForTimeout(300);
is("a template that can't be read is refused", (await made("")).status, "422");
is("nothing went wrong in the page", errors.join("; "), "");
await browser.close(); server.kill(); console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
