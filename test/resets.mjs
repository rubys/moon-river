// Someone who forgot their password: through the front they're sent a link, and choose a new one with it, which counts on every
// host. Nobody finds out from it who has an account, and a link is for one person, once, and for an hour.
//   node resets.mjs DATABASE      after bin/build-object; works on copies
import { execFileSync } from "node:child_process"; import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
process.env.PORTS ??= "5970"; const hosts = await import("./place.mjs"), { KEY, event, is, one, path, place, repo, sleep, soon, sql, theirs, two } = hosts;
const { run: worker, KEY: MINE } = await import("../object/run.mjs"), { run: front } = await import("../front/run.mjs");
const key = (...what) => execFileSync(repo + "bin/key", what, { env: { ...process.env, ADMIN_KEY: KEY }, encoding: "utf8" }).trim(), line = (name, word) => execFileSync("htpasswd", ["-nbm", name, word], { encoding: "utf8" }).trim();
const people = [["some one", "some@example.com"], ["twin", "Both@Example.com"], ["twin2", "both@example.com"], ["quiet", "quiet@example.com"], ["bad", "bad@example.com\r\nBcc: other@example.com"], ["<b>odd</b>", "odd@example.com"]];
const p = await place("resets", {}, ports => `ALTER TABLE users ADD COLUMN updated_at varchar; ALTER TABLE users ADD COLUMN email varchar; INSERT INTO users (id, userid, password, sites, email) VALUES ${people.map(([name, email], i) => `(${i + 1}, '${name}', '${line(name, "first")}', 'index', '${email}')`).join()}; INSERT INTO hosts VALUES (5, 'cloudflare', 'Cloudflare', 'cloudflare', 'moon-river', 'http://127.0.0.1:${ports.cloudflare}/');`);
const admin = `http://127.0.0.1:${p.ports.admin}`, folder = p.dir + "/mail", LOGIN = { LOGIN: "1" }, MAIL = { MAIL_DIR: folder, MAIL_ONLY: "some one, twin,twin2,bad,<b>odd</b>", LINK_AGAIN_AFTER: 300, LOG: "" };
await p.start("admin", MAIL); const cf = await worker({ ADMIN_URL: admin, HOST_KEY: key("host", "cloudflare"), BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: p.cloud.url, RETRY_AFTER: "100" }, p.ports.cloudflare, p.dir + "/cf"); await cf.minute();
const index = p.cloud.files.get("db/index.sqlite3").body, own = p.dir + "/own"; mkdirSync(own); writeFileSync(own + "/index.sqlite3", index); copyFileSync(event, `${own}/${theirs}.sqlite3`);
execFileSync(repo + "bin/cloudflare", ["load", theirs.replaceAll("-", "/"), own], { env: { ...process.env, MOON_RIVER_URL: cf.url, MOON_RIVER_KEY: MINE } }); const by_hand = async word => (await at(path(theirs) + "/people", basic("some one", word), cf.url)).status;
await p.start("a", LOGIN); const f = await front({ ADMIN_URL: admin, FRONT_KEY: key("front") }, p.dir + "/kept", p.ports.cloudflare);
const at = (page, more = {}, from = f.url) => fetch(from + page, { redirect: "manual", signal: AbortSignal.timeout(20_000), ...more }).then(async r => ({ status: r.status, text: await r.text(), headers: r.headers }));
const form = (page, fields, more = {}, from) => at(page, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded", ...more }, body: String(new URLSearchParams(fields)) }, from);
const basic = (name, word) => ({ headers: { Authorization: "Basic " + Buffer.from(`${name}:${word}`).toString("base64") } }), may = async (word, event = one, name = "some one") => (await at(path(event) + "/people", basic(name, word))).status;
const mails = () => existsSync(folder) ? readdirSync(folder).filter(n => n.endsWith(".eml")).sort().map(n => readFileSync(`${folder}/${n}`, "utf8")) : [], text = (m, kind = "plain") => Buffer.from(m.split(`text/${kind}`)[1].split("\r\n\r\n")[1].split("--")[0], "base64").toString();
const to = m => /^To: <(.*)>\r$/m.exec(m)[1], link = m => /https?:\S+/.exec(text(m))[0], token = m => /token=(\w+)/.exec(link(m))[1];
/** Asks, and waits for so many emails: those that came. */
const ask = async (who, count = 1, more = {}) => { const before = new Set(mails()), r = await form("/password/reset", { who, ...more }); await soon(() => mails().length >= before.size + count, 3000); await sleep(150); return { ...r, mails: mails().filter(m => !before.has(m)) }; };

await soon(async () => await may("first") === 200); is("it's moved to Cloudflare, and they sign in at both", `${(await p.move(two, "cloudflare")).split(" ")[0]} ${await may("first")} ${await may("first", two)}`, "0 200 200");
const stopped = await at(path(one) + "/people"); is("who can't sign in is shown where to go", `${stopped.status} ${/^Basic/.test(stopped.headers.get("www-authenticate"))} ${stopped.text.includes(`/password/reset?link=${encodeURIComponent(path(one) + "/people")}`)}`, "401 true true");
const page = await at(`/password/reset?link=${path(one)}`); is("the page asks who they are", `${page.status} ${/name="who"/.test(page.text)} ${page.text.includes(`value="${path(one)}"`)}`, "200 true true");

const asked = await ask("Some One", 1, { link: path(one) + "/people" }), mail = asked.mails[0];
is("they're sent an email", `${asked.status} ${asked.mails.length} ${to(mail)}`, "200 1 some@example.com"); is("with a link to where they came", link(mail).startsWith(f.url + "/password/verify?token="), true);
is("nobody could guess it", /^[0-9a-f]{32}$/.test(token(mail)), true); is("as a page too", text(mail, "html").includes(link(mail)), true);
is("its lines aren't too long, and end as they should", mail.split("\r\n").every(l => l.length < 200 && !/[\r\n]/.test(l)), true);
is("the admin's disk hasn't got it", sql(`${p.dir}/admin/moving.sqlite3`, "SELECT count(*) FROM resets") + sql(`${p.dir}/admin/moving.sqlite3`, `SELECT count(*) FROM resets WHERE hash = '${token(mail)}'`), "10");
const nobody = await ask("nobody at all", 0), quiet = await ask("quiet", 0);
is("the answer doesn't say whether there's someone", `${nobody.status} ${nobody.text === asked.text.replaceAll(path(one) + "/people", "/studios/")}`, "200 true"); is("nor whether they may be written to, and they aren't", `${quiet.text === nobody.text} ${quiet.mails.length + nobody.mails.length}`, "true 0");

const there = link(mail).slice(f.url.length), choose = await at(there); is("the link asks for a new password", `${choose.status} ${/name="again"/.test(choose.text)} ${choose.headers.get("referrer-policy")} ${choose.headers.get("cache-control")}`, "200 true no-referrer no-store");
const t = token(mail), set = (password, again = password, k = t, more = {}) => form("/password/verify", { token: k, password, again, userid: "twin" }, more);
is("what can't be used is said, and changes nothing", `${(await set("x1", "x2")).status} ${(await set(" ")).status} ${(await set("a\tb")).status} ${await may("first")}`, "422 422 422 200");
is("another site's page can't", (await set("theirs", "theirs", t, { Origin: "https://elsewhere.example" })).status, 403); is("nor what isn't a link that was sent", `${(await set("theirs", "theirs", "0".repeat(32))).status} ${(await set("theirs", "theirs", "")).status}`, "410 410");
const done = await set("second word"); is("it's changed, and they go back to where they were", `${done.status} ${done.text.includes(`href="${path(one)}/people"`)}`, "200 true");
is("it counts on a server and on Cloudflare", `${await soon(async () => await may("second word") === 200, 3000)} ${await soon(async () => await may("second word", two) === 200, 5000)} ${await may("first")} ${await may("first", two)}`, "true true 401 401");
is("but not for an event that was put there by hand", `${await by_hand("first")} ${await by_hand("second word")}`, "200 401");
is("and is nobody else's, whatever the form says", `${await may("first", one, "twin")} ${await may("first", two, "twin")}`, "200 200");
is("the link is used up", `${(await at(there)).status} ${(await set("third")).status} ${await may("second word")}`, "410 410 200");

const both = await ask("BOTH@example.com", 2); is("two with one address have an email each", both.mails.map(m => /user id (\S+)\./.exec(text(m))[1]).sort().join(), "twin,twin2");
await form("/password/verify", { token: token(both.mails.find(m => /user id twin\./.test(text(m)))), password: "mine", again: "mine" }); is("each for one of them", `${await soon(async () => await may("mine", one, "twin") === 200)} ${await may("first", one, "twin2")}`, "true 200");
const again = await ask("some one"); is("no second email at once", `${again.mails.length} ${(await ask("some one", 0)).mails.length}`, "1 0");
await sleep(300); const newer = await ask("some one"); await set("fourth", "fourth", token(newer.mails[0])); is("a new password ends the links from before", `${newer.mails.length} ${(await set("fifth", "fifth", token(again.mails[0]))).status}`, "1 410");
let sent = 0; for (let i = 0; i < 8; i++) { await sleep(310); sent += (await ask("twin", i < 5 ? 1 : 0)).mails.length; } is("nor more than five in an hour", sent, 5);
sql(`${p.dir}/admin/moving.sqlite3`, "UPDATE resets SET at = at - 3600001"); const stale = (await set("late", "late", token(both.mails.find(m => /user id twin2\./.test(text(m)))))).status, fresh = await ask("twin2"); is("after an hour it's no use, and they can have another", `${stale} ${fresh.mails.length}`, "410 1");
// (By now nothing else has Cloudflare ask for news.)
await set("quietly", "quietly", token(fresh.mails[0])); is("Cloudflare is told at once", await soon(async () => await may("quietly", two, "twin2") === 200, 3000), true);
const bad = await ask("bad", 0); is("an address that's more than one is never written to", `${bad.status} ${bad.mails.length} ${await soon(() => /wasn't sent/.test(p.admin.said))}`, "200 0 true");
const odd = await ask("<b>odd</b>"); is("a name is only text", `${/<b>odd/.test(text(odd.mails[0], "html"))} ${/<b>odd/.test((await at(link(odd.mails[0]).slice(f.url.length))).text)}`, "false false");
is("it only goes on to what's here", (await Promise.all(["https://elsewhere.example/", "//elsewhere.example/", "/\\elsewhere.example", "javascript:alert(1)"].map(async l => /elsewhere|alert/.test((await at("/password/reset?link=" + encodeURIComponent(l))).text)))).join(), "false,false,false,false");

is("only the front may ask", `${(await at("/password/reset", {}, admin)).status} ${(await at("/password/reset", { headers: { "X-Front-Key": key("host", "a") } }, admin)).status}`, "401 401");
const before = mails().length; await sleep(310); await form("/password/reset", { who: "some one" }, { "X-Forwarded-Host": "elsewhere.example", "X-Forwarded-Proto": "gopher" }); await soon(() => mails().length > before);
is("nobody else can say where a link leads", mails().slice(-1).concat(mails()).every(m => link(m).startsWith(f.url + "/")), true);
const passed = async (page, more = {}) => { const r = await at(page, { ...more, headers: { Authorization: `Bearer ${KEY}` } }); return `${r.status} ${/"owner"|"heard"|"error"|it needs/.test(r.text)}`; };
is("nothing else of the admin's is passed on", [await passed("/events"), await passed("/password/../events"), await passed("/passwords", { method: "POST", body: "{}" }), await passed("/password/other"), await passed("/where")].filter(r => / true/.test(r)).join(), ""); is("though the admin's would have answered", /"heard"/.test((await at("/events", { headers: { Authorization: `Bearer ${KEY}` } }, admin)).text), true);
const log = p.admin.said; is("no link, password or address is in the log", `${/verify\?token=-/.test(log)} ${mails().some(m => log.includes(token(m)))} ${/second word|fourth|@example/.test(log)}`, "true false false");

// A password that's changed when the index can't be reached, and an event that comes to Cloudflare after that.
await p.admin.stop("SIGTERM"); is("without the admin's machine it says so, and events go on", `${(await at("/password/reset")).status} ${(await form("/password/reset", { who: "x" })).status} ${await may("fourth")}`, "503 502 200");
await p.start("admin", MAIL); await cf.minute(); await soon(async () => (await p.ask("GET", "/events")).hosts.a.heard !== null);
// (As if the index in the cloud hadn't got it yet: it's the one from before.)
await p.move(two, "a"); p.cloud.put("db/index.sqlite3", index); await p.move(two, "cloudflare"); is("an event that comes before the index has it has the new one", `${await may("fourth", two)} ${await may("first", two)}`, "200 401");
await f.stop(); await cf.stop(); await p.end(); console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
