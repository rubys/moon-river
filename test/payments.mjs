// Payments in a real browser: adding, changing and removing one.
//   node payments.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn, execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node payments.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const sql = query => execFileSync("sqlite3", ["-cmd", ".timeout 5000", run + "/event.sqlite3", query], { encoding: "utf8" }).trim();
sql(`DELETE FROM payments; INSERT INTO people (id, name, type, studio_id, level_id, created_at, updated_at) SELECT 9001, 'Test, Payer', 'Student', (SELECT min(id) FROM studios WHERE id > 0), (SELECT min(id) FROM levels), 0, 0;`);
const url = "http://127.0.0.1:5195/showcase/2025/test";
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_STORAGE: run + "/storage", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5195" } });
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
const press = async text => { await Promise.all([p.waitForNavigation(), p.click(text)]); await p.waitForTimeout(300); };

const paid = () => sql("SELECT group_concat(person_id || ' ' || amount || ' ' || date || ' ' || comment, '; ') FROM payments");
await open("/people/9001"); await press("text=Payments"); is("none yet", await p.innerText("main p"), "No payments found.");
await press("text=New Payment"); is("made today", await p.inputValue("#payment_date"), new Date().toISOString().slice(0, 10));
await p.click("text=Create Payment"); await p.waitForSelector("#error_explanation"); errors.splice(0);
is("an amount is needed", await p.innerText("#error_explanation li >> nth=0"), "Amount can't be blank");
await p.fill("#payment_amount", "1250.5"); await p.fill("#payment_date", "2026-02-22"); await p.fill("#payment_comment", "Check & <cash>"); await shot("payment-form"); await press("text=Create Payment");
is("created", await p.innerText("#notice"), "Payment was successfully created."); is("and kept", paid(), "9001 1250.5 2026-02-22 Check & <cash>");
is("listed", (await p.locator("tbody td").allInnerTexts()).join(" | "), "Feb 22, 2026 | $1,250.50 | Check & <cash>"); await shot("payments");
await press("tbody tr"); is("a row opens it", await p.inputValue("#payment_amount"), "1250.5");
await p.fill("#payment_amount", "99.99"); await press("text=Update Payment"); is("changed", paid(), "9001 99.99 2026-02-22 Check & <cash>");
await press("tbody tr"); await press("text=Remove Payment"); is("removed", await p.innerText("#notice") + paid(), "Payment was successfully destroyed.");
await press("text=Back to Person"); is("back to them", new URL(p.url()).pathname.endsWith("/people/9001"), true);

is("no errors in the page", errors.join("; "), "");
await browser.close(); server.kill();
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
