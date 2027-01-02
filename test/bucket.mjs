// Stands in for the cloud that copies of events are sent to, and follows S3's rules: it refuses what isn't signed for, what
// doesn't say how long it is, and a file in the place of one that isn't to be replaced. Nothing here is real.
import { createHash } from "node:crypto"; import { createServer } from "node:http";
export async function bucket(port = 0) {
  const files = new Map(), log = [];
  const it = {
    files, log, port,
    /** How many are listed at once. */
    most: 1000,
    /** What goes wrong next with a file that's sent: a list of "refuse" (503), "lose" (keep it, and never answer), "drop" (cut off before it's kept), "hang" (never answered), or "slow" (kept, and answered a little later). */
    faults: [],
    /** The same, for the log's files only. */
    log_faults: [],
    /** A promise: what's listed is as it was when it was asked for, and answered only then. `held` counts those. */
    hold: null, held: 0,
    /** How many times a file that's been replaced is then given as it was before, as happens for a while when that was done far away. `behind`: how many are left. */
    late: 0, behind: 0,
    put(key, body, meta = {}) { const etag = `"${createHash("md5").update(body).digest("hex")}"`; files.set(key, { body, etag, meta, before: files.has(key) ? { ...files.get(key), before: undefined } : undefined }); return etag; },
    /** An event's copies, in order. */
    copies: name => [...files.keys()].filter(k => k.startsWith(`history/${name}/`)).sort(),
    puts: () => log.filter(l => l.startsWith("PUT") && !l.startsWith("PUT logs/")),
  };
  const server = createServer((q, r) => {
    // Versity's gateway says that a name is taken as soon as it knows, and hangs up on whoever is still sending. S3 may do that too.
    const taken = decodeURIComponent(new URL(q.url, "http://x").pathname.replace(/^\/[^/]+\//, ""));
    if (q.method === "PUT" && q.headers["if-none-match"] === "*" && files.has(taken) && !it.faults.length && q.headers["content-length"] > 300_000) { log.push(`PUT ${taken} 412`); q.on("error", () => { }); r.writeHead(412).end(() => q.socket.resetAndDestroy()); return; }
    const u = new URL(q.url, "http://x"), parts = []; q.on("data", d => parts.push(d)); q.on("error", () => { });
    q.on("end", () => {
      const body = Buffer.concat(parts), end = (code, headers = {}, said = "") => r.writeHead(code, headers).end(said), v = n => u.searchParams.get(n);
      const key = decodeURIComponent(u.pathname.replace(/^\/[^/]+\//, "")), signed = (v("X-Amz-SignedHeaders") ?? "").split(";"), had = files.get(key);
      if (!v("X-Amz-Signature") || !signed.includes("host") || Object.keys(q.headers).some(h => h.startsWith("x-amz-") && !signed.includes(h))) { log.push(`${q.method} ${key} unsigned`); return end(403); }
      // Nothing of ours may leave this out: `strictly`, server/cloud.mbt. (A real one would answer, and might be behind.)
      if (q.headers["x-tigris-consistent"] !== "true") { log.push(`${q.method} ${key} not strict`); return end(400); }
      if (q.method === "GET" && !key) {
        if (v("list-type") !== "2") return end(400);
        log.push(`LIST ${v("prefix")}`);
        const all = [...files.keys()].filter(k => k.startsWith(v("prefix") ?? "") && k > (v("start-after") ?? "")).sort(), some = all.slice(0, it.most);
        const list = `<?xml version="1.0" encoding="UTF-8"?>\n<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Name>events</Name><Prefix>${v("prefix")}</Prefix><KeyCount>${some.length}</KeyCount><IsTruncated>${some.length < all.length}</IsTruncated>${some.map(k => `<Contents><Key>${k}</Key><Size>${files.get(k).body.length}</Size></Contents>`).join("")}</ListBucketResult>`;
        if (it.hold) { it.held++; return it.hold.then(() => end(200, { "Content-Type": "application/xml" }, list)); }
        return end(200, { "Content-Type": "application/xml" }, list);
      }
      if (q.method === "GET") {
        log.push(`GET ${key}`);
        if (!had) return end(404);
        if (had.before && it.behind > 0) { it.behind--; return end(200, { ETag: had.before.etag, ...had.before.meta }, had.before.body); }
        const headers = { ETag: had.etag, ...had.meta }, part = q.headers.range === "bytes=0-0";
        return end(part ? 206 : 200, headers, part ? had.body.subarray(0, 1) : had.body);
      }
      if (q.method === "DELETE") { log.push(`DELETE ${key}`); files.delete(key); return end(204); }
      if (q.method !== "PUT") return end(405);
      // S3 wants to know how much is coming, and nothing in place of it.
      if (q.headers["content-length"] === undefined) { log.push(`PUT ${key} 411`); return end(411); }
      const fault = (key.startsWith("logs/") && it.log_faults.length ? it.log_faults : it.faults).shift();
      if (fault === "refuse") { log.push(`PUT ${key} 503`); return end(503); }
      if (fault === "hang") return log.push(`PUT ${key} hangs`);
      if (fault === "drop") { log.push(`PUT ${key} dropped`); return r.destroy(); }
      if (q.headers["if-none-match"] === "*" && had) { log.push(`PUT ${key} 412`); return end(412); }
      if (had) { log.push(`REPLACED ${key}`); it.behind = it.late; }
      const etag = it.put(key, body, Object.fromEntries(Object.entries(q.headers).filter(([h]) => h.startsWith("x-amz-meta-"))));
      log.push(`PUT ${key} ${fault === "lose" ? "lost" : 200}`);
      if (fault === "lose") return r.destroy();
      if (fault === "slow") return setTimeout(() => end(200, { ETag: etag }), 400);
      end(200, { ETag: etag });
    });
  });
  await new Promise(done => server.listen(port, "127.0.0.1", done));
  it.port = server.address().port; it.url = `http://127.0.0.1:${it.port}`;
  it.close = () => new Promise(done => { server.close(done); server.closeAllConnections(); });
  return it;
}
