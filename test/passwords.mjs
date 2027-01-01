// A changed password: the admin's machine keeps it, hosts that run have it at once, and those that start later too.
//   node passwords.mjs DATABASE      works on copies
import { execFileSync } from "node:child_process"; import { writeFileSync } from "node:fs";
process.env.PORTS ||= "5950"; const hosts = await import("./place.mjs"), { is, one, place, soon, sql } = hosts, line = (name, word) => execFileSync("htpasswd", ["-nbm", name, word], { encoding: "utf8" }).trim();
const p = await place("passwords", {}, () => `ALTER TABLE users ADD COLUMN updated_at varchar; INSERT INTO users (id, userid, password, sites) VALUES (1, 'some one', '${line("some one", "first")}', 'Alpha'), (2, 'other', '${line("other", "theirs")}', 'index')`);
const basic = (name, word) => ({ headers: { Authorization: "Basic " + Buffer.from(`${name}:${word}`).toString("base64") } }), LOGIN = { LOGIN: "1" };
const may = async (h, word, name = "some one") => (await p[h].look(h === "a" ? one : "2027-beta-spring", "/people", basic(name, word))).status;
const set = async (userid, password, key = hosts.KEY) => { const r = await fetch(`http://127.0.0.1:${p.ports.admin}/passwords`, { method: "POST", headers: { Authorization: `Bearer ${key}` }, body: JSON.stringify({ userid, password }) }); return r.status; };
const index = () => { const f = p.dir + "/seen.sqlite3"; writeFileSync(f, p.cloud.files.get("db/index.sqlite3").body); return f; }, kept = () => sql(index(), "SELECT password FROM users WHERE id = 1");
await p.start("admin"); await p.start("a", LOGIN); await soon(async () => await may("a", "first") === 200);
is("someone signs in", `${await may("a", "first")} ${await may("a", "second")}`, "200 401"); const before = kept();
is("their password is changed", await set("some one", "second"), 200);
is("it counts on a host that runs", await soon(async () => await may("a", "second") === 200, 3000), true);
is("the old one doesn't, and nobody else's has changed", `${await may("a", "first")} ${await may("a", "theirs", "other")}`, "401 200");
is("the index has it", await soon(() => kept() !== before), true); is("as htpasswd writes it", /^some one:\$apr1\$[^$]{8}\$.{22}$/.test(kept()), true);
p.off("a"); await set("some one", "third"); is("a host that hears nothing goes on with the old one", `${await may("a", "second")} ${await may("a", "third")}`, "200 401");
p.cut.delete("a"); is("and has the new one when it hears again", await soon(async () => await may("a", "third") === 200, 6000), true);
// The admin's machine ends before the index has it: the cloud can't be reached.
await soon(() => p.admin.said.split("the index has").length >= 3); await p.admin.stop("SIGKILL"); await p.start("admin", { AWS_ENDPOINT_URL_S3: p.cloud.url }); const was = kept();
await set("some one", "fourth"); await p.admin.stop("SIGKILL"); await p.start("admin");
is("one that was just taken isn't lost when the admin's machine ends", `${await soon(async () => await may("a", "fourth") === 200, 6000)} ${await soon(() => kept() !== was)}`, "true true");
await p.a.stop("SIGTERM"); await p.start("a", LOGIN); is("a host that starts later has it", await soon(async () => await may("a", "fourth") === 200), true);
// Something else changes the index, as showcase would.
await p.admin.stop("SIGTERM"); await p.a.stop("SIGTERM"); const f = index(); sql(f, `UPDATE users SET password = '${line("some one", "elsewhere")}' WHERE id = 1`); p.cloud.put("db/index.sqlite3", (await import("node:fs")).readFileSync(f));
await p.start("admin"); await p.start("a", LOGIN); await hosts.sleep(500); is("what's changed elsewhere isn't undone by an older one", `${await may("a", "elsewhere")} ${await may("a", "fourth")}`, "200 401");
const derived = what => execFileSync("bash", ["-c", `bin/key ${what} | cat`], { cwd: hosts.repo, env: { ...process.env, ADMIN_KEY: hosts.KEY }, encoding: "utf8" }).trim();
is("only the admin's own key may, and only for who there is", [await set("some one", "x", derived("front")), await set("some one", "x", derived("host a")), await set("some one", "x", "no"), await set("nobody", "x"), await set("some one", ""), await set("some one", "a\nb")].join(), "403,403,401,404,422,422");
is("no password is in what's said", /second|third|fourth/.test(p.admin.said + p.a.said), false);
await p.end(); console.log(hosts.bad ? `${hosts.bad} failed` : "all passed"); process.exit(hosts.bad ? 1 : 0);
