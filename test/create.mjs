// A studio's owner makes an event: through the front, and is on its page at once. It's in the index, its host has it, and it starts
// empty. Nobody else can, nothing that's there is written over, and if anything ends in the middle it goes on from there.
//   node create.mjs DATABASE      after bin/build-object and bin/assets; works on copies
import { execFileSync } from "node:child_process"; import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
process.env.PORTS ??= "6010"; const hosts = await import("./place.mjs"), { KEY, is, one, path, place, repo, sleep, soon, sql, two } = hosts, { run: front } = await import("../front/run.mjs"), { run: worker } = await import("../object/run.mjs");
const key = (...what) => execFileSync(repo + "bin/key", what, { env: { ...process.env, ADMIN_KEY: KEY }, encoding: "utf8" }).trim(), line = name => execFileSync("htpasswd", ["-nbm", name, "right"], { encoding: "utf8" }).trim();
const users = [["owner", "Alpha,Beta"], ["listed", "Alpha"], ["boss", "index"], ["sister", "Gamma"]], year = new Date().getUTCFullYear() + 1;
const p = await place("create", {}, ports => `ALTER TABLE users ADD COLUMN updated_at varchar; ALTER TABLE showcases ADD COLUMN created_at varchar; ALTER TABLE showcases ADD COLUMN updated_at varchar; CREATE TABLE new_showcases (id INTEGER PRIMARY KEY AUTOINCREMENT, year integer, key varchar, name varchar, location_id integer, "order" integer, date varchar, host_id integer, created_at varchar, updated_at varchar); INSERT INTO new_showcases SELECT * FROM showcases; DROP TABLE showcases; ALTER TABLE new_showcases RENAME TO showcases;
  INSERT INTO users (id, userid, password, sites) VALUES ${users.map(([name, sites], i) => `(${i + 1}, '${name}', '${line(name)}', '${sites}')`).join()}; UPDATE locations SET user_id = 1; INSERT INTO locations (id, key, name, user_id, sisters, trust_level) VALUES (3, 'gamma', 'Gamma', 4, 'Beta', 0);
  INSERT INTO hosts VALUES (5, 'cloudflare', 'Cloudflare', 'cloudflare', 'moon-river', 'http://127.0.0.1:${ports.cloudflare}/');`);
const admin = `http://127.0.0.1:${p.ports.admin}`, NEW = { NEW_EVENTS_ON: "b" }, LOGIN = { LOGIN: "1" }; await p.start("admin", NEW); await Promise.all(["a", "b"].map(h => p.start(h, { ...LOGIN, LOG: "" })));
const cf = await worker({ ADMIN_URL: admin, HOST_KEY: key("host", "cloudflare"), BUCKET_NAME: "events", AWS_ACCESS_KEY_ID: "me", AWS_SECRET_ACCESS_KEY: "secret", AWS_ENDPOINT_URL_S3: p.cloud.url, RETRY_AFTER: "100" }, p.ports.cloudflare, p.dir + "/cf"); await cf.minute();
const set = { ADMIN_URL: admin, FRONT_KEY: key("front") }; let f = await front(set, p.dir + "/kept", p.ports.cloudflare), other = await front(set, p.dir + "/kept-other", p.ports.cloudflare);
const auth = name => ({ Authorization: "Basic " + btoa(`${name}:right`) });
const at = (page, who = "owner", more = {}, from = f.url) => fetch(from + page, { redirect: "manual", signal: AbortSignal.timeout(30_000), ...more, headers: { "CF-Connecting-IP": "192.0.2.7", ...(who ? auth(who) : {}), ...more.headers } }).then(async r => ({ status: r.status, text: await r.text(), to: r.headers.get("location"), headers: r.headers }));
const make = (studio, name, start_date = `${year}-05-01`, end_date = "", who = "owner", more = {}) => at(`/studios/${studio}/request`, who, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded", ...more }, body: String(new URLSearchParams({ name, start_date, end_date })) });
const wrong = r => `${r.status} ${/class="wrong"[^>]*>([^<]*)</.exec(r.text)?.[1] ?? ""}`, index = query => { const file = p.dir + "/seen.sqlite3"; writeFileSync(file, p.cloud.files.get("db/index.sqlite3").body); return sql(file, query); };
const count = () => index("SELECT count(*) FROM showcases"); await soon(async () => (await p.a.look(one, "/public/counter")).status === 200); await at("/studios/alpha/"); await at("/studios/", "owner", {}, other.url);

// Who may.
is("the studio's page leads to it", /href="\/studios\/alpha\/request"/.test((await at("/studios/alpha/", null)).text), true);
const stopped = await at("/studios/alpha/request", null); is("it asks who it is, and says where to go if that's forgotten", `${stopped.status} ${/^Basic/.test(stopped.headers.get("www-authenticate"))} ${/password\/reset/.test(stopped.text)}`, "401 true true");
const may = async (who, studio = "alpha") => (await at(`/studios/${studio}/request`, who)).status; is("the owner may, one with every right, and a sister studio's", `${await may("owner")} ${await may("boss")} ${await may("sister", "beta")}`, "200 200 200");
is("and nobody else", `${await may("listed")} ${await may("sister")} ${(await make("alpha", "Mine", undefined, "", "listed")).status} ${await may("owner", "nowhere")} ${(await at("/studios/alpha/request", null, { headers: { Authorization: "Basic " + btoa("owner:wrong") } })).status}`, "403 403 403 404 401");
is("nor another site's page", (await make("alpha", "Theirs", undefined, "", "owner", { Origin: "https://elsewhere.example" })).status, 403);

// What may be.
is("what can't be is said", [await make("alpha", " "), await make("alpha", "X", "soon"), await make("alpha", "X", `${year}-02-30`), await make("alpha", "X", `${year}-05-02`, `${year}-05-01`), await make("alpha", "X", "1927-05-02"), await make("alpha", "X".repeat(101))].map(wrong).join("; "),
  "422 Name can&#39;t be blank.; 422 Start date has to be a day.; 422 Start date has to be a day.; 422 End date is before start date.; 422 Is 1927 the right year?; 422 That name is too long, or has something odd in it.");
is("and nothing came of it", `${count()} ${[...p.cloud.files.keys()].filter(k => k.startsWith("db/")).length}`, "3 4");

// It's made.
const from = Date.now(), made = await make("alpha", "Spring <Fling>, a ball", `${year}-05-01`, `${year}-05-02`), fling = `/${year}/alpha/spring-fling`, name = `${year}-alpha-spring-fling`; const took = Date.now() - from;
is("its maker is taken to it", `${made.status} ${made.to}`, `303 ${fling}/`); const first = await at(fling + "/"); is("and it's there at once", `${first.status} ${/Spring &lt;Fling&gt;, a ball/.test(first.text)}`, "200 true"); console.log(`     made in ${took} ms, and seen ${Date.now() - from} ms after it was asked for`);
is("through another copy of the front too", (await at(fling + "/", "owner", {}, other.url)).status, 200); is("only for who may see it", `${(await at(fling + "/people", null)).status} ${(await at(fling + "/people", "sister")).status} ${(await at(fling + "/people", "listed")).status}`, "401 403 200");
is("the index has it", index(`SELECT year, key, name, location_id, date, host_id, "order" FROM showcases WHERE id > 3`), `${year}|spring-fling|Spring <Fling>, a ball|1|${year}-05-01 - ${year}-05-02|2|4`); is("it's the host's that new ones start on", await p.owner(name), "b");
const begun = p.dir + "/begun.sqlite3"; writeFileSync(begun, p.cloud.files.get(`db/${name}.sqlite3`).body); is("it's empty, with its name and day", sql(begun, "SELECT (SELECT count(*) FROM people WHERE id > 0), (SELECT count(*) FROM heats), (SELECT count(*) > 10 FROM dances), name, date FROM events"), `0|0|1|Spring <Fling>, a ball|${year}-05-01 - ${year}-05-02`);
is("it's on the lists", await soon(async () => (await Promise.all([at("/studios/alpha/"), at(`/${year}/`), at("/events/")])).every(r => r.text.includes(`${fling}/`)), 3000), true);
is("it can be changed", `${(await at(fling + "/event/start_heat", "owner", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: "heat=3" })).status < 400} ${await soon(() => p.here("b", name) === "3")}`, "true true");
is("sent again, it's the same one", `${(await make("alpha", "Spring <Fling>, a ball", `${year}-05-01`, `${year}-05-02`)).to} ${count()}`, `${fling}/ 4`);
is("another by that name isn't made", `${wrong(await make("alpha", "spring fling", `${year}-09-01`))} ${count()}`, `422 There&#39;s an event in ${year} by that name, or one that&#39;s nearly the same, already. 4`);
const twice = await Promise.all([make("alpha", "Autumn", `${year}-10-01`), make("alpha", "Autumn", `${year}-10-02`)]); is("nor two at once", `${twice.map(r => r.status).sort()} ${count()}`, "303,422 5");
is("a studio's only one called Showcase has the short address", (await make("gamma", "Showcase", `${year}-03-01`, "", "sister")).to, `/${year}/gamma/`); is("and isn't moved by a second", wrong(await make("gamma", "Second", `${year}-04-01`, "", "sister")).includes("would change its address"), true);
await sleep(1100); const short = await at(`/${year}/gamma/`, "sister", {}, other.url); is("another copy of the front doesn't take that for a list", `${short.status} ${/<\/span> Events<\/h1>/.test(short.text)}`, "200 false");
is("one in letters that an address can't have", (await make("beta", "春", `${year}-03-01`)).to, `/${year}/beta/event/`);

// What the cloud has by that name isn't written over.
const old = Buffer.from("something else"); p.cloud.put(`db/${year}-beta-old.sqlite3`, old); is("a database that's there is left", `${wrong(await make("beta", "Old", `${year}-06-01`)).includes("something by that name")} ${p.cloud.files.get(`db/${year}-beta-old.sqlite3`).body.equals(old)}`, "true true");
p.cloud.put(`history/${year}-beta-past/1-b/000001.sqlite3`, old); is("and so is an old event's copy", (await make("beta", "Past", `${year}-06-01`)).status, 422);

// It moves as any other does.
is("it's moved, and is there", `${(await p.move(name, "a")).split(" ")[0]} ${(await at(fling + "/")).status} ${p.here("a", name)}`, "0 200 3"); is("to Cloudflare as well", `${(await p.move(name, "cloudflare")).split(" ")[0]} ${(await at(fling + "/")).status} ${/>\s*3\s*</.test((await at(fling + "/public/counter")).text)}`, "0 200 true");

// Its host hears nothing for a while: whoever goes to the new event waits, and isn't told that there's none.
p.off("b"); const quiet = await make("beta", "Quiet", `${year}-07-04`), waits = at(quiet.to); await sleep(600); p.cut.delete("b"); is("until its host has heard of it, it's waited for", `${quiet.status} ${(await waits).status}`, "303 200");
// Someone else's been added to the index by something else, as showcase would.
{ const now = p.dir + "/now.sqlite3"; writeFileSync(now, p.cloud.files.get("db/index.sqlite3").body); sql(now, `INSERT INTO users (id, userid, password, sites) VALUES (9, 'newcomer', '${line("newcomer")}', 'Beta')`); p.cloud.put("db/index.sqlite3", readFileSync(now)); }
const beside = await make("beta", "Beside", `${year}-07-05`); is("what's changed elsewhere is kept, and hosts hear of that too", `${index("SELECT count(*) FROM users WHERE id = 9")} ${await soon(async () => (await at(beside.to + "people", "newcomer")).status === 200, 3000)}`, "1 true");
// What's replaced may be seen as it was before for a while, from elsewhere.
{ const now = p.dir + "/now.sqlite3"; writeFileSync(now, p.cloud.files.get("db/index.sqlite3").body); sql(now, `INSERT INTO users (id, userid, password, sites) VALUES (10, 'latecomer', '${line("latecomer")}', 'Beta')`); p.cloud.put("db/index.sqlite3", readFileSync(now)); }
p.cloud.late = 6; const behind = await make("beta", "Behind", `${year}-07-06`); is("a host that's given the index from before asks again", `${behind.status} ${await soon(async () => (await at(behind.to + "people", "latecomer")).status === 200, 5000)} ${p.cloud.behind}`, "303 true 0"); p.cloud.late = 0;

// A password that's changed while an index without it is sent, and that can't be sent itself for a while.
const word = who => ({ headers: { Authorization: "Basic " + btoa(`${who}:new one`) } }); p.cloud.faults = [undefined, "slow", ...Array(6).fill("refuse")]; const meanwhile = make("beta", "Meanwhile", `${year}-07-01`); await soon(() => p.cloud.faults.length < 7); await sleep(100);
for (const userid of ["newcomer", "sister"]) await fetch(admin + "/passwords", { method: "POST", headers: { Authorization: `Bearer ${KEY}` }, body: JSON.stringify({ userid, password: "new one" }) });
const there = (await meanwhile).to; is("a new index doesn't undo a password on its host", `${await soon(async () => (await at(there + "people", null, word("newcomer"))).status === 200, 3000)} ${await sleep(300)} ${(await at(there + "people", null, word("newcomer"))).status}`, "true undefined 200"); is("nor on the admin's machine", `${(await at("/studios/beta/request", null, word("sister"))).status} ${p.cloud.faults.length > 0}`, "200 true"); p.cloud.faults = [];
await p.admin.stop("SIGTERM"); await p.start("admin", { ...NEW, AWS_ENDPOINT_URL_S3: p.cloud.url }); await sleep(100);
p.cloud.faults = Array(3).fill("refuse"); const late = make("beta", "Late", `${year}-08-01`); await soon(() => p.cloud.faults.length < 2); const kept = sql(`${p.dir}/admin/moving.sqlite3`, "SELECT count(*) FROM created WHERE sent = 0"); await p.admin.stop("SIGKILL"); await late; p.cloud.faults = []; await p.start("admin", NEW);
is("one that was asked for is made after the admin's machine ended", `${kept} ${await soon(async () => (await at(`/${year}/beta/late/`)).status === 200, 10_000)}`, "1 true");
await p.b.stop("SIGTERM"); await p.start("b", LOGIN); is("a host that starts again has them", await soon(async () => (await at(`/${year}/beta/late/`)).status === 200, 5000), true);
await p.admin.stop("SIGTERM"); is("without the admin's machine it says that it can't", `${(await make("beta", "None", `${year}-08-02`)).status} ${(await at("/studios/beta/request")).status} ${(await at(`/${year}/beta/late/`)).status}`, "502 503 200");
await p.start("admin"); is("without a host for them there's no such page", `${(await at("/studios/beta/request")).status} ${/request"/.test((await at("/studios/beta/", null)).text)}`, "404 false");
is("the log has no password", /right|new one/.test(p.admin.said), false);
await f.stop(); await other.stop(); await cf.stop(); await p.end(); console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
