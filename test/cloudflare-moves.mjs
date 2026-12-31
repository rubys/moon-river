// Moving events to and from Cloudflare, in its own runtime on this machine: the admin's machine, two hosts that are programs, and
// the front before all of them. The cloud is made up (bucket.mjs). See moves.mjs for the same between programs.
//   node cloudflare-moves.mjs DATABASE      after bin/build-object; works on copies
import { execFileSync } from "node:child_process"; import { rmSync, writeFileSync } from "node:fs"; import { gunzipSync } from "node:zlib";
process.env.PORTS ??= "5850";
const hosts = await import("./place.mjs"), { KEY, event, is, one, path, place, repo, sleep, soon, sql, two } = hosts;
const { differences } = await import("../object/event.mjs"), { run: worker, KEY: MINE } = await import("../object/run.mjs"), { run: front } = await import("../front/run.mjs");
const key = (...what) => execFileSync(repo + "bin/key", what, { env: { ...process.env, ADMIN_KEY: KEY }, encoding: "utf8" }).trim();
const line = `host:${execFileSync("openssl", ["passwd", "-apr1", "-stdin"], { input: "right\n", encoding: "utf8" }).trim()}`, who = "Basic " + btoa("host:right");
const begin = async (label, { cloud = {}, ...env } = {}) => {
  const p = await place(label, env, ports => `INSERT INTO users VALUES (1, 'host', '${line}', 'index'), (2, 'other', '${line.replace("host", "other")}', 'Elsewhere'); INSERT INTO hosts VALUES (5, 'cloudflare', 'Cloudflare', 'cloudflare', 'moon-river', 'http://127.0.0.1:${ports.cloudflare}/');`);
  const admin = `http://127.0.0.1:${p.ports.admin}`;
  p.cf = async (more = {}) => { const w = p.worker = await worker({ ADMIN_URL: admin, HOST_KEY: key("host", "cloudflare"), BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: p.cloud.url, SEND_AFTER: "60000", LOG_AFTER: "200", RETRY_AFTER: "100", ...cloud, ...more }, p.ports.cloudflare, p.dir + "/cf"); return w; };
  const ask = at => (name, page = "/public/counter", more = {}) => fetch(at() + path(name) + page, { redirect: "manual", signal: AbortSignal.timeout(20_000), ...more, headers: { Authorization: who, ...more.headers } }).then(async r => ({ status: r.status, text: await r.text(), here: !r.headers.has("x-event-not-here") }), e => ({ status: 0, text: e.message }));
  const heat = look => (name, n) => look(name, "/event/start_heat", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: `heat=${n}` }).then(r => r.status);
  p.there = ask(() => `http://127.0.0.1:${p.ports.cloudflare}`); p.there.heat = heat(p.there); p.look = ask(() => p.front.url); p.heat = heat(p.look);
  p.events = async () => (await (await fetch(`http://127.0.0.1:${p.ports.cloudflare}/_moon/events`, { headers: { Authorization: `Bearer ${MINE}` } })).json()).map(e => e.name).join();
  p.health = async (...what) => { const r = await fetch(`http://127.0.0.1:${p.ports.cloudflare}/health`), said = await r.json(); return [r.status, ...what.map(w => said[w])].join(" "); };
  p.copies = (name, turn) => p.cloud.copies(name).filter(k => k.split("/")[2].endsWith(turn));
  p.logs = () => [...p.cloud.files.keys()].filter(k => k.startsWith("logs/cloudflare/")).flatMap(k => gunzipSync(p.cloud.files.get(k).body).toString().split("\n").filter(Boolean).map(l => JSON.parse(l)));
  p.finish = async () => { await p.front?.stop(); await p.worker?.stop(); await p.end(); };
  await p.start("admin"); await p.cf(); await p.worker.minute(); await Promise.all(["a", "b"].map(h => p.start(h))); await soon(async () => (await p.a.look(one)).status === 200); p.front = await front({ ADMIN_URL: admin, FRONT_KEY: key("front") }, p.dir + "/kept", p.ports.cloudflare);
  return p;
};
const shows = (text, n) => new RegExp(`\\b${n}\\b`).test(text.replace(/<head[\s\S]*?<\/head>|<script[\s\S]*?<\/script>/g, "").replace(/<[^>]+>/g, " "));

const usual = async () => {
  const p = await begin("cf-usual"), heard = []; let closing = false, joined = 0;
  const join = () => { const s = new WebSocket(p.front.url.replace("http", "ws") + path(one) + "/cable"); s.onopen = () => { joined++; s.send(JSON.stringify({ type: "subscribe", stream: `current-heat-${one}` })); }; s.onmessage = m => { const d = JSON.parse(m.data); if (d.type === "message") heard.push(d.data); }; s.onclose = () => { if (!closing) setTimeout(join, 100); }; s.onerror = () => { }; };
  await p.heat(one, 41); join(); await soon(() => heard.length); const before = p.dir + "/before.sqlite3", now = p.dir + "/now.sqlite3";
  is("an event that isn't there", (({ status, here }) => `${status} ${here}`)(await p.there(one)), "503 false"); is("it's moved to Cloudflare", (await p.move(one, "cloudflare")).split(" ")[0], "0");
  is("and is there", `${await p.owner(one)} ${await p.events()} ${shows((await p.there(one)).text, 41)} ${shows((await p.look(one)).text, 41)}`, `cloudflare ${one} true true`);
  const last = p.cloud.copies(one).at(-1); writeFileSync(before, p.cloud.files.get(last).body); execFileSync(repo + "bin/cloudflare", ["download", one, now], { env: { ...process.env, MOON_RIVER_URL: `http://127.0.0.1:${p.ports.cloudflare}`, MOON_RIVER_KEY: MINE } });
  is("as it was", differences(before, now).join(), ""); is("only for those who may sign in to it", `${(await p.look(one, "/people")).status} ${(await p.look(one, "/people", { headers: { Authorization: "Basic " + btoa("host:wrong") } })).status} ${(await p.look(one, "/people", { headers: { Authorization: "Basic " + btoa("other:right") } })).status}`, "200 401 401");
  is("the open page joined it there, and is told", await (async () => { await soon(() => joined > 1); await sleep(300); const k = heard.length; await p.heat(one, 42); return await soon(() => heard.length > k && shows(heard.at(-1), 42)); })(), true);
  is("a change there is listed", await soon(async () => await p.health("ok", "events", "unsent") === "200 true 1 1"), true);
  const erase = await fetch(`http://127.0.0.1:${p.ports.cloudflare}/_moon/events/${one}`, { method: "DELETE", headers: { Authorization: `Bearer ${MINE}` } }); is("nobody erases it by hand", erase.status, 409);
  is("it's moved on, with that", `${(await p.move(one, "b")).split(" ")[0]} ${p.here("b", one)} ${shows((await p.look(one)).text, 42)} ${p.copies(one, "-cloudflare").length}`, "0 42 true 1");
  is("and isn't there any more, nor who could sign in", `${await soon(async () => await p.events() === "")} ${(await p.there(one)).here} ${await p.health("events", "unsent")}`, "true false 200 0 0");
  await soon(() => joined > 2); await sleep(300); const k = heard.length; await p.heat(one, 43); is("the page joined it here", await soon(() => heard.length > k && shows(heard.at(-1), 43)), true); closing = true;
  // In use all the while.
  let on = true, n = 100, wrong = 0; const looks = {}, forms = {};
  const using = Promise.all([...Array(3)].map(async () => { while (on) { const s = (await p.look(one)).status; looks[s] = (looks[s] ?? 0) + 1; await sleep(5); } }).concat((async () => { while (on) { const m = ++n, s = await p.heat(one, m); forms[s] = (forms[s] ?? 0) + 1; if (!shows((await p.look(one)).text, m)) wrong++; } })()));
  const moved = []; for (const to of ["cloudflare", "a", "cloudflare", "b", "cloudflare"]) { moved.push((await p.move(one, to)).split(" ")[0]); await sleep(200); } on = false; await using;
  console.log(`     looks ${JSON.stringify(looks)}, forms ${JSON.stringify(forms)}`); is("moved while it's used, nobody's refused, and each change is there for the next to see", `${moved} ${Object.keys(looks)} ${Object.keys(forms)} ${wrong}`, "0,0,0,0,0 200 204 0"); is("the last is there", shows((await p.there(one)).text, n), true);
  await p.heat(one, 77); const lines = p.logs;
  is("the log has each change that was made there, once", await soon(() => lines().some(l => l.sent === "heat=77")) && new Set(lines().filter(l => l.sent).map(l => l.order)).size === lines().filter(l => l.sent).length, true);
  is("a second event beside it", `${(await p.move(two, "cloudflare")).split(" ")[0]} ${await p.events()} ${await p.heat(two, 9)} ${shows((await p.look(two)).text, 9)}`, `0 ${one},${two} 204 true`);
  is("no copy was put in the place of another", p.cloud.log.some(l => l.startsWith("REPLACED")), false); await p.finish();
};
const wrong = async () => {
  const p = await begin("cf-wrong", { cloud: { LOG_AFTER: "60000" } }); await p.heat(one, 5);
  p.cloud.faults = ["refuse", "drop", "refuse"]; is("the cloud fails on the way there", `${(await p.move(one, "cloudflare")).split(" ")[0]} ${shows((await p.look(one)).text, 5)}`, "0 true");
  await p.heat(one, 6); p.cloud.faults = ["refuse", "lose", "refuse"]; is("and on the way back", `${(await p.move(one, "a")).split(" ")[0]} ${p.here("a", one)}`, "0 6");
  is("the end of its log is in the cloud before it's gone", await soon(async () => await p.events() === "") && p.logs().some(l => l.sent === "heat=6"), true);
  // It isn't told that there's news, and finds out by itself. (Its minute comes when it's said here.)
  await p.worker.stop(); const moving = p.move(one, "cloudflare"); await sleep(1500); is("if Cloudflare can't be told, it's waited for", await p.owner(one), "a to cloudflare"); await p.cf(); await p.worker.minute(); is("until its next minute", `${(await moving).split(" ")[0]} ${shows((await p.look(one)).text, 6)}`, "0 true");
  // It ends in the middle. (Cloudflare keeps alarms, and what runs here doesn't, so it's its minute that has it go on.)
  await p.heat(one, 7); p.cloud.faults = Array(60).fill("refuse"); const back = p.move(one, "b"); let had = 7; await soon(async () => { if (await p.there.heat(one, 8) === 503) return true; had = 8; }); is("what's being moved away takes no change, and can be looked at", `${await p.there.heat(one, 8)} ${(await p.there(one)).status}`, "503 200");
  await p.worker.stop(); p.cloud.faults = []; await p.cf(); await p.worker.minute(); is("if it ends meanwhile, it goes on by itself", `${(await back).split(" ")[0]} ${p.here("b", one)}`, `0 ${had}`);
  // Cancelled.
  await p.move(one, "cloudflare"); p.cloud.faults = Array(60).fill("refuse"); await p.heat(one, 9); const never = p.move(one, "a"); await soon(async () => (await p.there.heat(one, 10)) === 503); await p.move(one, "cancel"); p.cloud.faults = []; await never;
  is("if it's cancelled it takes changes again", `${await soon(async () => (await p.there.heat(one, 11)) === 204)} ${await p.owner(one)}`, "true cloudflare");
  // Taken by force, while Cloudflare has something that nobody else has.
  await p.worker.stop(); await p.move(one, "a", "force"); await p.look(one); is("taken from Cloudflare by force", `${await p.owner(one)} ${await p.heat(one, 12)} ${p.here("a", one)}`, "a 204 12"); await p.cf(); await p.worker.minute();
  is("what it had is sent, told of, and not in the way", `${await soon(() => p.copies(one, "-cloudflare").some(k => p.kept(k) === "11"))} ${await soon(async () => (await p.ask("GET", `/events/${one}`)).late.length === 1)} ${await soon(async () => await p.events() === "")} ${p.here("a", one)}`, "true true true 12");
  // The other way.
  await p.heat(one, 13); await sleep(100); await p.a.stop("SIGTERM"); is("from a host that's gone, by force", `${(await p.move(one, "cloudflare", "force")).split(" ")[0]} ${shows((await p.look(one)).text, 13)}`, "0 true");
  // It's gone and comes back before Cloudflare hears of either.
  await p.start("a"); await p.heat(one, 14); await p.worker.stop(); await p.move(one, "a", "force"); await p.look(one); await p.heat(one, 15); await p.a.stop("SIGTERM"); const both = p.move(one, "cloudflare", "force"); await sleep(300); await p.cf(); await p.worker.minute();
  is("taken away and given back while it was off, it has what's new", `${(await both).split(" ")[0]} ${shows((await p.look(one)).text, 15)} ${await soon(() => p.copies(one, "-cloudflare").some(k => p.kept(k) === "14"))}`, "0 true true");
  // One that was put there by hand is no copy of the event, and isn't lost.
  await fetch(`http://127.0.0.1:${p.ports.cloudflare}/_moon/events`); const dir = p.dir + "/hand"; execFileSync("sh", ["-c", `mkdir "${dir}" && cp "${event}" "${dir}/${two}.sqlite3" && cp "${p.dir}/index.sqlite3" "${dir}/"`]); const tool = (...a) => execFileSync(repo + "bin/cloudflare", a, { env: { ...process.env, MOON_RIVER_URL: `http://127.0.0.1:${p.ports.cloudflare}`, MOON_RIVER_KEY: MINE }, encoding: "utf8" });
  tool("load", "2027/beta/spring", dir); await p.there.heat(two, 55); await p.start("a"); const on = p.move(two, "cloudflare"); await sleep(1500); is("one that was put there by hand isn't written over", `${await p.owner(two)} ${shows((await p.there(two)).text, 55)}`, "a to cloudflare true");
  rmSync(dir + "/x.sqlite3", { force: true }); tool("download", two, dir + "/x.sqlite3"); tool("erase", two, dir + "/x.sqlite3"); is("once that's erased, the event comes", `${(await on).split(" ")[0]} ${shows((await p.look(two)).text, 1)}`, "0 true");
  is("no copy was put in the place of another", p.cloud.log.some(l => l.startsWith("REPLACED")), false); await p.finish();
};
const chaos = async seed => {
  const label = "cf-chaos" + seed, p = await begin(label, { SEND_AFTER: 60, RETRY_AFTER: 30, cloud: { SEND_AFTER: "60", RETRY_AFTER: "30" } }), random = () => (seed = seed * 48271 % 2147483647) / 2147483647, pick = list => list[Math.floor(random() * list.length)]; let n = 200, last = 1, moves = 0, ends = 0; const running = [];
  for (let i = 0; i < 60; i++) {
    const what = random();
    if (what < 0.5) { const m = ++n; if (await p.heat(one, m) === 204) last = m; }
    else if (what < 0.68) p.cloud.faults.push(pick(["refuse", "lose", "drop"]));
    else if (what < 0.85) { moves++; await p.ask("POST", `/events/${one}/move?to=${pick(["a", "b", "cloudflare", "cloudflare"])}&forced=0`); }
    else if (what < 0.9) { ends++; await p.worker.stop(); await p.cf(); p.worker.minute().catch(() => { }); }
    else if (what < 0.93) await p.ask("POST", `/events/${one}/cancel`);
    else await sleep(random() * 200);
  }
  p.cloud.faults = []; await p.worker.minute(); const ended = await soon(async () => (await p.said(one)).to === "", 15_000), at = await p.owner(one), m = ++n; const s = await p.heat(one, m);
  const text = (await p.look(one)).text; is(`${n - 200} changes, ${moves} moves asked for and ${ends} ends: it ends somewhere (${at}) and goes on`, `${ended} ${s} ${shows(text, m)}`, "true 204 true"); await sleep(400);
  const turn = p.cloud.copies(one).filter(k => +k.split("/")[2].split("-")[0] === Math.max(...p.cloud.copies(one).map(k => +k.split("/")[2].split("-")[0]))).at(-1);
  is("only one has it, none was replaced or is late, and the last copy is right", `${await soon(async () => (await p.events() === one) === (at === "cloudflare"))} ${p.cloud.log.some(l => l.startsWith("REPLACED"))} ${(await p.ask("GET", `/events/${one}`)).late.length} ${await soon(() => p.kept(p.cloud.copies(one).filter(k => k.split("/")[2] === turn.split("/")[2]).at(-1)) === String(m))}`, "true false 0 true"); await p.finish();
};
await Promise.all([usual(), wrong()]); await Promise.all([1, 2, 3].map(chaos));
console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
