// What's the same for everyone, the front answers by itself: files, the pages about all the events, and the documentation. They're as a
// host has them, they're new once the index is, and they're there when nothing else is.
//   node pages.mjs DATABASE      after bin/build-object and bin/assets; works on copies
import { execFileSync } from "node:child_process"; import { createServer } from "node:http"; import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
process.env.PORTS ??= "5990"; const hosts = await import("./place.mjs"), { KEY, is, one, path, place, repo, sleep, soon, sql, theirs } = hosts, { run: front } = await import("../front/run.mjs");
const FRONT_KEY = execFileSync(repo + "bin/key", ["front"], { env: { ...process.env, ADMIN_KEY: KEY }, encoding: "utf8" }).trim();
const p = await place("pages", {}, () => "INSERT INTO users VALUES (1, 'some one', 'none', 'Alpha')"), set = { ADMIN_URL: `http://127.0.0.1:${p.ports.admin}`, FRONT_KEY, FRESH_FOR: "200" }; await p.start("admin"); await p.start("a", { LOG: "" }); await soon(async () => (await p.a.look(one)).status === 200);
// Another version of the files than the hosts have: one of them isn't there.
const assets = repo + "public/assets/", [css, gone] = readdirSync(assets).filter(f => f.endsWith(".css")), files = p.dir + "/files"; mkdirSync(files + "/assets", { recursive: true }); copyFileSync(assets + css, `${files}/assets/${css}`); writeFileSync(files + "/assets/only.css", "here"); writeFileSync(files + "/_headers", "/assets/*\n  Cache-Control: public, max-age=31536000, immutable\n");
let f = await front(set, p.dir + "/kept", undefined, p.ports.front, files);
const at = (page, more = {}, from = f.url) => fetch(from + page, { redirect: "manual", signal: AbortSignal.timeout(20_000), ...more }).then(async r => ({ status: r.status, text: await r.text(), headers: r.headers, to: r.headers.get("location") }), e => ({ status: 0, text: e.message }));
const asked = part => p.a.said.split("\n").filter(l => l.includes('"uri"') && l.includes(part)).length;
// (A host says on each that it's a trial, and its own address.)
const plain = text => text.replace(/<style>body::after.*?<\/style>\n?/s, "").replace(/127\.0\.0\.1:\d+/g, "HERE").replace(/\s+/g, " ");
const same = async page => { const [a, b] = [await at(page), await at(page, {}, `http://127.0.0.1:${p.ports.a}`)]; return a.status === b.status && a.status === 200 && plain(a.text) === plain(b.text) && a.text.length > 300; };

const pages = ["/studios/", "/studios/beta/", "/events/", "/2027/", "/2027/beta/", "/docs/", "/docs/" + (readdirSync(repo + "public/docs").find(n => n.endsWith(".html") && n !== "index.html") ?? "").replace(".html", "")];
for (const page of pages) is(`${page} is as a host has it`, await same(page), true);
is("without asking one", await (async () => { const n = asked("/studios/"); await at("/studios/"); await at("/studios/"); await sleep(100); return asked("/studios/") - n; })(), 0);
is("the address alone leads to the map", `${(await at("/")).status} ${(await at("/")).to}`, "302 /studios/"); is("what isn't there", `${(await at("/1999/")).status} ${(await at("/studios/nowhere/")).status} ${(await at("/docs/nowhere")).status}`, "404 404 404");
const had = asked(path(one)); is("an event is its host's, though a studio's year has the same address", `${await same(path(one) + "/")} ${await soon(() => asked(path(one)) === had + 2)}`, "true true");
is("only who signs in may have it: a page for all isn't kept with who asked", /some one|Authorization/.test((await at("/studios/", { headers: { Authorization: "Basic " + btoa("some one:x"), Cookie: "a=b" } })).text), false);
is("the admin's own list isn't shown", /"owner"|"heard"/.test((await at("/events", { headers: { Authorization: `Bearer ${KEY}` } })).text), false); is("nor is anything sent there", (await at("/studios/", { method: "POST", body: "x=1", headers: { "Content-Type": "application/x-www-form-urlencoded" } })).status >= 400, true);
const mine = await at("/assets/only.css"); is("a file is the front's own, and may be kept", `${mine.status} ${mine.text} ${/immutable/.test(mine.headers.get("cache-control"))}`, "200 here true");
is("one that it hasn't got is a host's", `${(await at("/assets/" + gone)).status} ${(await at("/assets/" + gone)).text === readFileSync(assets + gone, "utf8")} ${(await at("/assets/none.css")).status}`, "200 true 404");

// The index changes, and the admin's machine has it.
const change = async query => { await p.admin.stop("SIGTERM"); const g = p.dir + "/index-now.sqlite3"; writeFileSync(g, p.cloud.files.get("db/index.sqlite3").body); sql(g, query); p.cloud.put("db/index.sqlite3", readFileSync(g)); await p.start("admin"); };
const which = async () => (await p.ask("GET", "/where?after=0")).pages, before = await which();
await change("UPDATE users SET password = 'x'; UPDATE showcases SET host_id = 2 WHERE id = 3"); is("passwords and hosts make no difference to them", await which(), before);
const writes = () => existsSync(p.dir + "/kept") && readdirSync(p.dir + "/kept", { recursive: true }).length, n = writes(); await sleep(250); await at("/studios/"); await sleep(250); await at("/studios/"); is("so they aren't made again", writes(), n);
await change("INSERT INTO locations (id, key, name, trust_level) VALUES (3, 'gamma', 'Gamma Hall', 0); INSERT INTO showcases (id, year, key, name, location_id, \"order\") VALUES (4, 2028, 'showcase', 'Showcase', 3, 4)");
is("a studio that's new is soon on the list", await soon(async () => /Gamma Hall/.test((await at("/studios/")).text), 3000), true); is("and its event", `${/gamma/.test((await at("/2028/")).text)} ${/gamma/.test((await at("/events/")).text)} ${(await at("/studios/gamma/")).status}`, "true true 200");
await change("DELETE FROM showcases WHERE id = 4; DELETE FROM locations WHERE id = 3"); is("one that's gone isn't", await soon(async () => !/Gamma/.test((await at("/studios/")).text), 3000), true); is("nor its page", `${(await at("/studios/gamma/")).status} ${(await at("/2028/")).status}`, "404 404");

// Nothing else can be reached.
for (const page of pages) await at(page); await p.admin.stop("SIGTERM"); await sleep(250);
is("without the admin's machine they're there", (await Promise.all(pages.map(async q => (await at(q)).status))).join(), pages.map(() => 200).join()); is("one that was never asked for is a host's", `${(await at("/studios/alpha/")).status} ${asked("/studios/alpha/") > 0}`, "200 true");
await p.a.stop("SIGTERM"); is("without the hosts too", (await Promise.all(pages.map(async q => (await at(q)).status))).join(), pages.map(() => 200).join()); is("and the files", (await at("/assets/" + css)).status, 200);
await f.stop(); f = await front(set, p.dir + "/kept", undefined, p.ports.front, files); is("also from a front that has only just started", `${(await at("/studios/")).status} ${/Beta/.test((await at("/studios/")).text)}`, "200 true");
// An admin's machine that's far away, or doesn't answer: nobody waits for it.
const never = createServer(() => { }).listen(0, "127.0.0.1"); await f.stop(); f = await front({ ...set, ADMIN_URL: `http://127.0.0.1:${never.address().port}` }, p.dir + "/kept", undefined, p.ports.front, files);
const from = Date.now(), quick = await at("/studios/"); is("one that has just started doesn't wait for the admin's machine", `${quick.status} ${Date.now() - from < 1500}`, "200 true"); await sleep(4500); const then = Date.now(); await at("/2027/beta/"); await at("/2027/beta/"); is("nor does anyone wait again and again", Date.now() - then < 1500, true); never.closeAllConnections(); never.close();
await f.stop(); await p.end(); console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
