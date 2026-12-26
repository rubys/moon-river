// The offline half in a real browser: npm --prefix test test (after bin/build-offline).
// A judge scores with the server there, gone, silent (packets taken, nothing answered) and deaf
// (requests land, answers don't), and nothing they enter may be lost or hold up the page.
import { chromium } from "@playwright/test";
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import net from "node:net";

const repo = new URL("..", import.meta.url).pathname;
const run = mkdtempSync(tmpdir() + "/moon-river-");
const SERVER = 5192, PROXY = 5191, url = `http://127.0.0.1:${PROXY}`;
const sleep = ms => new Promise(r => setTimeout(r, ms));

// The network between the browser and the server.
let mode = "open"; const open = new Set();
const proxy = net.createServer(c => {
  open.add(c); c.on("error", () => {}); c.on("close", () => open.delete(c));
  if (mode === "silent") { c.resume(); return; }
  const s = net.connect(SERVER, "127.0.0.1");
  s.on("error", () => c.destroy()); s.on("close", () => c.destroy()); c.on("close", () => s.destroy());
  c.on("data", d => { if (mode !== "silent") s.write(d); });
  s.on("data", d => { if (mode === "open") c.write(d); });
}).listen(PROXY, "127.0.0.1");
const network = m => { mode = m; for (const c of open) if (m === "open") c.destroy(); };

let server;
process.on("exit", () => server?.kill());
const up = async () => {
  server = spawn(repo + "_build/native/release/build/standin/server/server.exe", [String(SERVER), run + "/event.sqlite3"], { cwd: repo, stdio: "inherit" });
  for (let i = 0; i < 50; i++) { try { await fetch(`http://127.0.0.1:${SERVER}/judge/1`); return; } catch { await sleep(100); } }
  throw Error("the server did not start");
};
const down = async () => { server.kill(); await sleep(300); };
const there = path => `http://127.0.0.1:${SERVER}${path}`; // around the proxy, as someone else
const rows = async () => JSON.parse(await (await fetch(there("/judge/1/data"))).text()).scores.map(r => `heat${r[2]}=${r[5]}`).sort().join(" ");
const give = (heat, value) => fetch(there("/judge/1/score"), { method: "POST", body: `heat=${heat}&value=${value}`, redirect: "manual" });

setTimeout(() => { console.log("FAIL took more than 90 s"); server?.kill(); process.exit(1); }, 90_000).unref();
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const launch = () => chromium.launchPersistentContext(run + "/profile", { channel: "chromium", headless: true });
const place = p => p.innerText("#place"), value = (p, h) => p.inputValue("#heat" + h);
const score = async (p, h, v) => { const t = Date.now(); await p.fill("#heat" + h, v); await Promise.all([p.waitForNavigation(), p.locator("form").nth(h - 1).locator("button").click()]); return Date.now() - t; };
const sync = p => p.evaluate(() => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = () => r(); navigator.serviceWorker.controller.postMessage("sync", [c.port2]); }));

await up();
await give(1, "GH");
let c = await launch(), p = await c.newPage();
p.on("pageerror", e => console.log("  page error:", e.message));
c.on("serviceworker", w => w.on("console", m => console.log("  worker:", m.text())));
p.setDefaultTimeout(20_000);
await p.goto(url + "/judge/1"); is("the first page is the server's", await place(p), "server");
await p.waitForFunction(() => document.documentElement.dataset.offline === "ready");
await p.waitForFunction(() => navigator.serviceWorker.controller);
await p.reload(); is("then the browser's own", await place(p), "browser"); is("with the server's score", await value(p, 1), "GH");
await sync(p);

await down();
await p.reload(); is("server gone: the page still loads", await place(p), "browser");
await score(p, 1, ""); await score(p, 1, "G"); await score(p, 2, "S");
is("cleared, then given again", await value(p, 1) + "," + await value(p, 2), "G,S");
await c.close(); c = await launch(); p = await c.newPage(); await p.goto(url + "/judge/1");
is("browser restarted, still offline", await place(p) + " " + await value(p, 1) + "," + await value(p, 2), "browser G,S");
await up(); await give(3, "B"); // someone else, meanwhile
await sync(p); is("server back: all of it's there", await rows(), "heat1=G heat2=S heat3=B");
await sync(p); is("uploading again changes nothing", await rows(), "heat1=G heat2=S heat3=B");
await p.reload(); is("and the browser has it all", [await value(p, 1), await value(p, 2), await value(p, 3)].join(), "G,S,B");

network("silent"); await sleep(50);
const slow = Math.max(await score(p, 1, "B"), await score(p, 2, "B"), await score(p, 3, ""));
is("silent network: scoring isn't held up", slow < 2000, true); console.log(`     slowest answer ${slow} ms`);
network("open"); await sleep(11_000); await sync(p);
is("network back: it all landed", await rows(), "heat1=B heat2=B");

network("deaf"); await sleep(50);
await score(p, 3, "S"); await sleep(1000);
is("deaf network: the upload lands unanswered", await rows(), "heat1=B heat2=B heat3=S");
await score(p, 3, ""); // cleared before any answer
await c.close(); c = await launch(); p = await c.newPage(); await p.goto(url + "/judge/1");
is("browser restarted: it stays cleared", await value(p, 3), "");
network("open"); await sleep(11_000); await sync(p);
is("and is cleared on the server too", await rows(), "heat1=B heat2=B");
await p.reload(); is("and here", await value(p, 3), "");

await c.close(); await down(); proxy.close(); for (const s of open) s.destroy();
rmSync(run, { recursive: true, force: true });
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
