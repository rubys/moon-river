// Stands in for where events are sent: the bucket, rubix's webhook, and the admin's machine. They follow the same rules:
// the bucket refuses what isn't signed for or isn't for the version it has, and the webhook copies only the databases
// that an inventory lists, and only over older ones. Nothing here is real.
import { createHash } from "node:crypto"; import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, utimesSync, writeFileSync } from "node:fs"; import { createServer } from "node:http";
const second = stamp => Math.floor(Date.parse(stamp.replace(/^(\S+) (\S+?)(\.\d+)? UTC$/, "$1T$2Z")) / 1000);
/** `admin`: the folder on the admin's machine. */
export async function bucket(admin, port = 0) {
  mkdirSync(admin, { recursive: true });
  const files = new Map(), log = [];
  const it = {
    files, log, told: 0, port,
    /** What goes wrong next: a list of "refuse" (503), "lose" (keep it, and never answer), "drop" (cut off before it's kept), or "hang" (never answered). */
    faults: [], deaf: 0,
    put(key, body, meta = {}) { const etag = `"${createHash("md5").update(body).update(String(log.length)).digest("hex")}"`; files.set(key, { body, etag, meta }); return etag; },
    /** What s3-fetch.rb and rsync --update do. */
    copy() {
      const all = {};
      for (const [key, { body }] of files) if (/^inventory\/[^/]+\.json$/.test(key)) for (const [file, about] of Object.entries(JSON.parse(body))) if (!all[file] || all[file].last_modified < about.last_modified) all[file] = about;
      for (const [file, { last_modified }] of Object.entries(all)) {
        const to = `${admin}/${file}`, at = second(last_modified);
        if (existsSync(to) && Math.floor(statSync(to).mtimeMs / 1000) >= at) continue;
        writeFileSync(to, files.get(`db/${file}`).body); utimesSync(to, at, at);
      }
    },
  };
  const server = createServer((q, r) => {
    const u = new URL(q.url, "http://x"), parts = []; q.on("data", d => parts.push(d)); q.on("error", () => { });
    q.on("end", () => {
      const body = Buffer.concat(parts), end = (code, headers = {}, said = "") => r.writeHead(code, headers).end(said);
      if (u.pathname === "/webhook") { if (it.deaf > 0) { it.deaf--; log.push("webhook 500"); return end(500); } it.told++; it.copy(); log.push("webhook"); return end(200); }
      const key = decodeURIComponent(u.pathname.replace(/^\/[^/]+\//, "")), signed = (u.searchParams.get("X-Amz-SignedHeaders") ?? "").split(";"), had = files.get(key);
      if (!u.searchParams.get("X-Amz-Signature") || !signed.includes("host") || Object.keys(q.headers).some(h => h.startsWith("x-amz-") && !signed.includes(h))) { log.push(`${q.method} ${key} unsigned`); return end(403); }
      if (q.method === "GET") {
        log.push(`GET ${key}`);
        if (!had) return end(404);
        const headers = { ETag: had.etag, ...had.meta }, part = q.headers.range === "bytes=0-0";
        return end(part ? 206 : 200, headers, part ? had.body.subarray(0, 1) : had.body);
      }
      if (q.method !== "PUT") return end(405);
      // S3 wants to know how much is coming, and nothing in place of it.
      if (q.headers["content-length"] === undefined) { log.push(`PUT ${key} 411`); return end(411); }
      const fault = it.faults.shift();
      if (fault === "refuse") { log.push(`PUT ${key} 503`); return end(503); }
      if (fault === "hang") return log.push(`PUT ${key} hangs`);
      if (fault === "drop") { log.push(`PUT ${key} dropped`); return r.destroy(); }
      if ((q.headers["if-match"] && q.headers["if-match"] !== had?.etag) || (q.headers["if-none-match"] === "*" && had)) { log.push(`PUT ${key} 412`); return end(412); }
      const etag = it.put(key, body, Object.fromEntries(Object.entries(q.headers).filter(([h]) => h.startsWith("x-amz-meta-"))));
      log.push(`PUT ${key} ${fault === "lose" ? "lost" : 200}`);
      if (fault === "lose") return r.destroy();
      end(200, { ETag: etag });
    });
  });
  await new Promise(done => server.listen(port, "127.0.0.1", done));
  it.port = server.address().port; it.url = `http://127.0.0.1:${it.port}`;
  it.close = () => new Promise(done => { server.close(done); server.closeAllConnections(); });
  return it;
}
export const names = dir => readdirSync(dir).filter(f => f.endsWith(".sqlite3")).sort();
export const same = (a, b) => readFileSync(a).equals(readFileSync(b));
