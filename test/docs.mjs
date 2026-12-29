// The documentation: that every link in it goes somewhere, and that people get to it from the app, signed in or not.
//   node docs.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build and bin/assets; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node docs.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copy of the event goes when it does, however it ends, unless KEEP says to leave it.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
execFileSync("sqlite3", [run + "/event.sqlite3", "UPDATE events SET open_scoring = '1'; UPDATE dances SET semi_finals = 1 WHERE id = (SELECT min(id) FROM dances); INSERT INTO billables (id, type, name, price, created_at, updated_at) VALUES (9001, 'Student', 'Test Package', 1, 0, 0);"]);
// (A folder each: one that asks makes an index if there's none.)
mkdirSync(run + "/open"); copyFileSync(run + "/event.sqlite3", run + "/open/event.sqlite3");
execFileSync("htpasswd", ["-cbB", run + "/htpasswd", "someone", "right"], { stdio: "ignore" });
// One that asks who's there, and one that doesn't.
const serve = (port, folder, ...args) => { const s = spawn(repo + "bin/moon-river", args, { cwd: repo, stdio: ["ignore", "ignore", "inherit"],
  env: { ...process.env, RAILS_DB_VOLUME: folder, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", RAILS_APP_OWNER: "Someone", PORT: port } }); process.on("exit", () => s.kill()); return `http://127.0.0.1:${port}/showcase`; };
const asking = serve(5273, run), open = serve(5274, run + "/open", "--no-login");
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (const at of [asking, open]) for (let i = 0; i < 50; i++) { try { await fetch(at + "/2025/test/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };

is("an event's pages ask who's there", (await fetch(asking + "/2025/test/studios")).status, 401);
is("the documentation doesn't", (await fetch(asking + "/docs/")).status, 200);
const bare = await fetch(asking + "/docs", { redirect: "manual" }); is("it's found without its last slash", `${bare.status} ${bare.headers.get("location")}`, "302 /showcase/docs/");
for (const path of ["nowhere", "tasks", "tasks/", "../../head", "..%2f..%2fhead", "tasks//Counter", "index.html"]) is(`there's no ${path}`, (await fetch(asking + "/docs/" + path.replace("../..", "%2e%2e/%2e%2e"))).status === 200, false);
is("nor can it be written to", (await fetch(asking + "/docs/", { method: "POST" })).status === 200, false);

// Every page there is, from the first by its links.
const pages = new Map(), wrong = [], waiting = [open + "/docs/"], anchors = [];
const read = async url => { const r = await fetch(url), text = await r.text(); return { status: r.status, text, ids: new Set([...text.matchAll(/ id="([^"]*)"/g)].map(m => m[1])) }; };
while (waiting.length) {
  const url = waiting.pop(); if (pages.has(url)) continue;
  const page = await read(url); pages.set(url, page); if (page.status !== 200) continue;
  for (const [, href] of page.text.slice(page.text.indexOf("<main>")).matchAll(/<a [^>]*?href="([^"]*)"/g)) {
    const to = new URL(href, url); if (!to.href.startsWith(open)) continue;
    const at = to.origin + to.pathname; waiting.push(at); if (to.hash.length > 1) anchors.push([url, at, to.hash.slice(1)]);
  }
}
for (const [url, { status }] of pages) if (status !== 200) wrong.push(`${status} ${url}`);
for (const [from, at, id] of anchors) if (!pages.get(at).ids.has(id)) wrong.push(`${from} -> ${at}#${id}`);
is("every link in it goes somewhere", wrong.join("; "), "");
const name = url => url.slice((open + "/docs/").length).replace(/\.md$/, "") || "index", read_ = new Set([...pages.keys()].map(name));
const made = readdirSync(repo + "public/docs", { recursive: true }).filter(f => f.endsWith(".html")).map(f => f.slice(0, -5));
console.log(`     ${read_.size} pages reached, ${made.length} made; not linked to: ${made.filter(m => !read_.has(m)).join(", ") || "none"}`);
is("nearly all are reached", read_.size > 35, true);

// And from the app's own pages.
const id = execFileSync("sqlite3", [run + "/event.sqlite3", "SELECT min(id) FROM dances"], { encoding: "utf8" }).trim(), missing = []; let links = 0;
for (const path of ["/", ...["Description", "Options", "Judging", "Staff", "Heats", "Prices"].map(t => `/event/settings?tab=${t}`), "/billables/9001/edit", "/scores/skating/" + id]) {
  const { status, text } = await read(open + "/2025/test" + path); let here = 0;
  for (const [, href] of text.matchAll(/href="([^"]*\/docs\/[^"]*)"/g)) {
    const to = new URL(href, open + "/2025/test" + path); if (!to.href.startsWith(open)) continue;
    const page = await read(to.href); here++; if (page.status !== 200 || to.hash && !page.ids.has(to.hash.slice(1))) missing.push(`${path}: ${href}`);
  }
  links += here; if (status !== 200 || !here) missing.push(`${path}: ${status}, ${here} links`);
}
is("the app's links to it do too", missing.join("; "), ""); is("all of them", links >= 10, true);

const browser = await chromium.launch({ channel: "chromium", headless: true }), p = await browser.newPage({ viewport: { width: 1100, height: 1000 } }), errors = []; p.setDefaultTimeout(8000);
p.on("pageerror", e => errors.push(e.message)); p.on("response", r => { if (r.status() >= 400 && !/\/cable|\/events\/console$/.test(r.url())) errors.push(`${r.status()} ${r.url()}`); });
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
await p.goto(open + "/2025/test/"); await p.locator("main a:text-is('docs')").first().click(); await p.waitForURL(open + "/docs/"); await p.locator("main h1").first().waitFor(); await shot("docs");
is("it has its own look", await p.evaluate(() => [...document.styleSheets].some(s => s.href?.includes("/docs-") && s.cssRules.length > 0)), true);
is("without a way back to itself", await p.locator("button:text-is('Back to Guide')").count(), 0);
await p.locator("main a[href='./tasks/Scoring']").first().click(); await p.waitForURL(open + "/docs/tasks/Scoring"); await p.locator("button:text-is('Back to Guide')").click(); await p.waitForURL(/\/docs\/\??$/); is("a page leads back to it", new URL(p.url()).pathname, "/showcase/docs/");
await p.locator("body > a img").click(); await p.waitForURL(open + "/2025/test/"); is("and the logo to the event", await p.locator("main a:text-is('docs')").count() > 0, true);
is("no errors in the pages", errors.join("; "), "");
await browser.close(); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
