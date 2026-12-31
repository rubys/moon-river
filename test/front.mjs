// The front (front/worker.mjs), in Cloudflare's own runtime, before two hosts and an admin's machine: people have one address,
// and needn't notice that an event moves.
//   node front.mjs DATABASE      works on copies
import { execFileSync } from "node:child_process"; import { readFileSync, readdirSync } from "node:fs"; import { createServer } from "node:http";
process.env.PORTS ??= "5750";
const hosts = await import("./place.mjs"), { KEY, is, one, path, place, repo, sleep, soon, theirs, two } = hosts, { run } = await import("../front/run.mjs");
const key = (...what) => execFileSync(repo + "bin/key", what, { env: { ...process.env, ADMIN_KEY: KEY }, encoding: "utf8" }).trim();
const p = await place("front"); await p.start("admin"); for (const h of ["a", "b", "c"]) await p.start(h, { ADMIN_KEY: key("host", h) });
is("a host with a key of its own is told", await soon(async () => (await p.a.look(one)).status === 200), true);
const admin = `http://127.0.0.1:${p.admin.port}`, FRONT_KEY = key("front"), set = { ADMIN_URL: admin, FRONT_KEY }, first = await run(set, p.dir + "/kept");
const at = (f, name, page = "/public/counter", more = {}) => fetch(f.url + (name.startsWith("/") ? name : path(name)) + page, { redirect: "manual", signal: AbortSignal.timeout(20_000), ...more }).then(async r => ({ status: r.status, to: r.headers.get("location"), text: await r.text(), headers: r.headers }), e => ({ status: 0, text: e.message }));
const form = (n, more = {}) => ({ method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded", ...more }, body: `heat=${n}` }), heat = async (f, name, n) => (await at(f, name, "/event/start_heat", form(n))).status;

// Keys that are only for what each asks.
const may = async (k, method, where, body) => (await fetch(admin + where, { method, headers: { Authorization: `Bearer ${k}` }, body })).status, report = host => JSON.stringify({ host, name: one, version: 1, turn: "1-a", copy: "", ready: false });
is("the front's key says where events are, and nothing else", [await may(FRONT_KEY, "GET", "/where"), await may(FRONT_KEY, "GET", "/hosts?host=a&after=0"), await may(FRONT_KEY, "GET", "/events"), await may(FRONT_KEY, "POST", `/events/${one}/move?to=b`), await may(FRONT_KEY, "POST", "/reports", report("a"))].join(), "200,403,403,403,403");
is("a host's is for its own news and reports", [await may(key("host", "a"), "GET", "/hosts?host=a&after=0"), await may(key("host", "a"), "GET", "/hosts?host=b&after=0"), await may(key("host", "a"), "GET", "/where"), await may(key("host", "a"), "GET", "/events"), await may(key("host", "a"), "POST", `/events/${one}/move?to=b`), await may(key("host", "a"), "POST", "/reports", report("b")), await may(key("host", "a"), "POST", "/reports", report("a"))].join(), "200,403,403,403,403,403,200");
is("and none for a host that there isn't", `${await may(key("host", "z"), "GET", "/hosts?host=z&after=0")} ${await may("", "GET", "/where")}`, "401 401");

// What people ask for.
is("a page is as its host has it, but for the address", (await at(first, one)).text.replaceAll(first.url.slice(7), "HERE") === (await p.a.look(one)).text.replaceAll(`127.0.0.1:${p.a.port}`, "HERE"), true);
is("where it says to go is for the browser", (await at(first, "/", "")).status, 302);
is("the list of events, and a file", `${(await at(first, "/studios/", "")).status} ${(await at(first, "/assets/" + readdirSync(repo + "public/assets").find(f => f.endsWith(".css")), "")).status} ${(await at(first, "/assets/none.css", "")).status}`, "200 200 404");
is("links are to the front", (await at(first, one, "/heats/")).text.includes(`127.0.0.1:${p.a.port}`), false);
is("a form is taken", `${await heat(first, one, 11)} ${p.here("a", one)}`, `${await p.a.heat(one, 11)} 11`);
is("a form from the front's own page is", (await at(first, one, "/event/start_heat", form(12, { Origin: first.url }))).status < 400 && p.here("a", one), "12");
is("one from another's isn't", `${(await at(first, one, "/event/start_heat", form(13, { Origin: "https://elsewhere.example" }))).status} ${p.here("a", one)}`, "403 12");
is("nor if it says that it came by way of there", `${(await at(first, one, "/event/start_heat", form(13, { Origin: "https://elsewhere.example", "X-Forwarded-Host": "elsewhere.example" }))).status} ${p.here("a", one)}`, "403 12");
await at(first, one, "/public/counter?whose", { headers: { "X-Forwarded-For": "192.0.2.99", "Fly-Request-Id": "192.0.2.98" } });
is("nobody says for themselves where they are", readdirSync(`${p.dir}/a/logs`).map(f => readFileSync(`${p.dir}/a/logs/${f}`, "utf8")).join("").split("\n").filter(l => /counter\?whose/.test(l)).some(l => /192\.0\.2/.test(l)), false);

// A page that's open, as the pages' script has it: it joins again when it's let go.
const heard = []; let joined = 0, closing = false;
const join = () => { const s = new WebSocket(first.url.replace("http", "ws") + path(one) + "/cable"); s.onopen = () => { joined++; s.send(JSON.stringify({ type: "subscribe", stream: `current-heat-${one}` })); }; s.onmessage = m => { const d = JSON.parse(m.data); if (d.type === "message") heard.push(d.data); }; s.onclose = () => { if (!closing) setTimeout(join, 100); }; s.onerror = () => { }; };
join(); await soon(() => heard.length); await heat(first, one, 21);
is("an open page is told", await soon(() => heard.some(d => />21</.test(d) || /\b21\b/.test(d))), true);

// It moves back and forth while it's used, and nobody's refused.
let on = true, n = 100; const looks = {}, sent = {}, slowest = { look: 0, form: 0 }; let wrong = 0;
const using = Promise.all([...Array(4)].map(async () => { while (on) { const s = Date.now(), r = (await at(first, one)).status; looks[r] = (looks[r] ?? 0) + 1; slowest.look = Math.max(slowest.look, Date.now() - s); await sleep(5); } }).concat((async () => { while (on) { const s = Date.now(), m = ++n, r = await heat(first, one, m); sent[r] = (sent[r] ?? 0) + 1; slowest.form = Math.max(slowest.form, Date.now() - s); if (!(await at(first, one)).text.includes(String(m))) wrong++; } })()));
const moved = []; for (const to of ["b", "a", "c", "b"]) { moved.push((await p.move(one, to)).split(" ")[0]); await sleep(300); }
on = false; await using;
console.log(`     looks ${JSON.stringify(looks)}, forms ${JSON.stringify(sent)}, slowest ${JSON.stringify(slowest)} ms`);
is("four moves, and every page came", `${moved} ${Object.keys(looks)}`, "0,0,0,0 200"); is("and every form was taken", Object.keys(sent).every(s => +s < 400) && Object.keys(sent).length, 1);
is("each was there for the next to see", wrong, 0); is("the last is on the last host", p.here("b", one), String(n));
is("the open page joined again, and is told", await (async () => { await soon(() => joined > 1); await sleep(300); const k = heard.length; await heat(first, one, 31); return await soon(() => heard.length > k && /\b31\b/.test(heard.at(-1))); })(), true);

// Too large to be kept for a second try: only told that it wasn't taken.
await at(first, two); await p.move(two, "b"); const big = await at(first, two, "/event/start_heat", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: "heat=5&x=" + "x".repeat(9 << 20) });
is("a large one is refused by a host that hasn't got it, and isn't lost quietly", `${big.status} ${/not saved/.test(big.text)}`, "503 true");
await at(first, two);

// The admin's machine is down: it goes on, and so does a copy of the front that has only just started.
await p.admin.stop("SIGTERM"); is("without the admin's machine it goes on", `${(await at(first, one)).status} ${await heat(first, one, 41) < 400} ${(await fetch(first.url + "/health")).status}`, "200 true 503");
await first.stop(); closing = true; const second = await run({ ...set }, p.dir + "/kept");
is("also one that starts then", `${(await at(second, one)).status} ${await heat(second, one, 42) < 400} ${p.here("b", one)}`, "200 true 42");
const none = await run(set, p.dir + "/nothing"); is("one that was never told says to wait", `${(await at(none, one)).status} ${(await at(none, one)).headers.get("retry-after")}`, "503 5"); await none.stop();
await p.start("admin"); is("and it's well again", await soon(async () => (await fetch(second.url + "/health")).status === 200), true);

// A host is gone, and its event is taken from it.
await p.b.stop("SIGKILL"); const lost = await at(second, one, "/event/start_heat", form(50));
is("a form to a host that's gone may not be saved, it says", `${lost.status} ${/may not have been saved/.test(lost.text)}`, "502 true");
is("a page says to wait, and comes back", (await at(second, one)).headers.get("retry-after"), "3");
// (The admin's machine has only just started, and moves nothing to a host that it hasn't heard from.)
is("it's taken from it by force", `${await soon(async () => (await p.ask("GET", "/events")).hosts.a.heard !== null, 15_000)} ${(await p.move(one, "a", "force")).split(" ")[0]}`, "true 0"); is("once it's forced, it's found", `${(await at(second, one)).status} ${await heat(second, one, 51) < 400} ${p.here("a", one)}`, "200 true 51");
// A host that takes a form and doesn't answer: it isn't sent again.
await p.a.stop("SIGTERM"); is("the list of events is had from the last one that's up", (await at(second, "/studios/", "")).status, 200); let took = 0; const deaf = createServer((q, r) => { q.resume(); q.on("end", () => { if (q.method === "POST") took++; q.socket.destroy(); }); }).listen(p.a.port, "127.0.0.1"); await sleep(50);
await at(second, one, "/event/start_heat", form(60)); is("a form that may have been taken is sent once", took, 1); deaf.close();
await second.stop(); await p.end(); console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
