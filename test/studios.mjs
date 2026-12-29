// The studios pages in a real browser, with showcase's own scripts and styles.
//   node studios.mjs DATABASE [SCREENSHOT_DIR]    (after bin/build; works on a copy)
import { chromium } from "@playwright/test";
import { spawn } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
const repo = new URL("..", import.meta.url).pathname, [database, shots] = process.argv.slice(2);
if (!database) { console.log("usage: node studios.mjs DATABASE [SCREENSHOT_DIR]"); process.exit(2); }
const run = mkdtempSync(tmpdir() + "/moon-river-"); copyFileSync(database, run + "/event.sqlite3");
// Its copies of the event go when it does, however it ends, unless KEEP says to leave them.
process.on("exit", () => { if (process.env.KEEP) console.log(run); else rmSync(run, { recursive: true, force: true }); });
const root = "/showcase/2025/test", url = "http://127.0.0.1:5193" + root;
const server = spawn(repo + "bin/moon-river", ["--no-login"], { cwd: repo, stdio: "inherit",
  env: { ...process.env, RAILS_DB_VOLUME: run, RAILS_APP_DB: "event", RAILS_RELATIVE_URL_ROOT: "/showcase", RAILS_APP_SCOPE: "2025/test", PORT: "5193" } });
process.on("exit", () => server.kill());
setTimeout(() => { console.log("FAIL took more than 60 s"); process.exit(1); }, 60_000).unref();
for (let i = 0; i < 50; i++) { try { await fetch(url + "/up"); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
let bad = 0;
const is = (what, got, want) => { const ok = got === want; if (!ok) bad++; console.log(ok ? "ok  " : "FAIL", what, "->", got, ok ? "" : `(wanted ${want})`); };
const browser = await chromium.launch({ channel: "chromium", headless: true });
const p = await browser.newPage({ viewport: { width: 1100, height: 1100 } }); p.setDefaultTimeout(8000);
const errors = []; p.on("pageerror", e => errors.push(e.message));
p.on("response", r => { if (r.status() >= 400 && r.status() !== 422) errors.push(`${r.status()} ${r.url()}`); });
p.on("dialog", d => d.accept());
const shot = async name => { if (shots) await p.screenshot({ path: `${shots}/${name}.png` }); };
const link = name => p.getByRole("link", { name, exact: true }).click();
const notice = () => p.innerText("#notice");

await p.goto(url + "/studios"); await shot("index");
is("the list has its styles", await p.evaluate(() => getComputedStyle(document.querySelector("a.btn-blue")).backgroundColor !== "rgba(0, 0, 0, 0)"), true);
const before = await p.locator("#studios tbody tr").count();
const other = await p.locator("#studios tbody tr td a").first().innerText();
await link("New studio"); await p.waitForURL(/studios\/new$/);
await p.click("input[value='Create Studio']"); await p.waitForSelector("#error_explanation");
is("a blank name is refused, and said so", await p.innerText("#error_explanation li"), "Name can't be blank"); await shot("error");
await p.fill("#studio_name", "O'Hara & <Sons>"); await p.selectOption("#studio_pair", other);
await p.click("input[value='Create Studio']"); await p.waitForSelector("#notice");
is("created", await notice(), "O'Hara & <Sons> was successfully created."); await shot("show");
await p.reload(); is("the notice is gone when it's reloaded", await p.locator("#notice").count(), 0);
await link("Edit this studio"); await p.waitForSelector("text=Associated studios");
is("it's paired", await p.innerText("ul.list-disc li span"), "•\u00a0" + other); await shot("edit");
is("prices are off until overridden", await p.isDisabled("#studio_heat_cost"), true);
await p.check("#studio_cost_override"); await p.fill("#studio_heat_cost", "19.99");
await p.click("input[value='Update Studio']"); await p.waitForSelector("#notice");
is("updated", await notice(), "O'Hara & <Sons> was successfully updated.");
await link("Edit this studio"); await p.waitForSelector("#studio_heat_cost");
is("the price stayed", await p.inputValue("#studio_heat_cost"), "19.99");
await p.hover("ul.list-disc li"); await p.getByRole("button", { name: "Unpair" }).click(); await p.waitForSelector("#studio-form"); await p.waitForFunction(() => !document.body.innerText.includes("Associated studios"));
is("unpaired", await p.locator("text=Associated studios").count(), 0);
await p.getByRole("button", { name: "Remove this studio" }).click(); await p.waitForURL(/studios$/);
is("removed", await notice(), "O'Hara & <Sons> was successfully removed.");
is("the list is as it was", await p.locator("#studios tbody tr").count(), before);
is("no errors in the page", errors.join("; "), "");
await browser.close();
console.log(bad ? `${bad} FAILED` : "all passed"); process.exit(bad ? 1 : 0);
