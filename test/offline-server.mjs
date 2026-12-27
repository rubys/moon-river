// Stands in for a judge's browser, for bin/compare --browser: PORT SERVER_PORT. The JavaScript build
// answers the judges' pages from a copy it downloaded, and sends what they saved after each; the
// rest goes to the server.
import http from "node:http";
import init from "@sqlite.org/sqlite-wasm";
globalThis.sqlite3 = await init({ print() {}, printErr() {} });
globalThis.dealInOrder = true; // as the server does for bin/compare
const app = await import("../public/offline/offline.js");
const [port, server] = process.argv.slice(2).map(Number);
const must = e => { if (e) throw new Error(e); };

const pass = (meth, path, headers, body) => new Promise((ok, no) => {
  const r = http.request({ host: "127.0.0.1", port: server, method: meth, path, headers }, async res => {
    const parts = []; for await (const part of res) parts.push(part);
    ok({ status: res.statusCode, headers: res.headers, body: Buffer.concat(parts) });
  });
  r.on("error", no); r.end(body);
});
const text = async (path, meth = "GET", body = undefined, headers = {}) => {
  const r = await pass(meth, path, headers, body);
  if (r.status !== 200) throw new Error(`${path}: ${r.status} ${r.body}`);
  return r.body.toString();
};
let judge, setup;
const answer = async (q, body) => {
  const whose = q.url.match(/^\/(?:scores|people)\/([1-9]\d*)\/(?:heatlist|heat\/|post|update-rank|sort|show_assignments)/)?.[1];
  if (!whose) { judge = undefined; return pass(q.method, q.url, q.headers, body); }
  if (whose !== judge) {
    setup = await text(`/offline/${whose}/setup`);
    must(app.start(Number(whose), setup, await text(`/offline/${whose}/data`), "", ""));
    judge = whose;
  }
  const r = JSON.parse(app.handle(q.method, q.url.replace(/^\/people/, "/scores"), JSON.stringify({ ...q.headers }), body.toString()));
  const changes = app.changes();
  if (changes.startsWith("failed")) throw new Error(changes);
  if (changes) {
    must(app.mark_sent());
    await text(`/offline/${judge}/changes`, "POST", changes, { "content-type": "application/json", host: q.headers.host });
    must(app.refresh(setup, await text(`/offline/${judge}/data`)));
    if (app.changes()) throw new Error("something is still unsent: " + app.changes());
  }
  return r;
};
let last = Promise.resolve();
http.createServer((q, res) => {
  last = last.then(async () => {
    const parts = []; for await (const part of q) parts.push(part);
    const r = await answer(q, Buffer.concat(parts));
    const headers = Array.isArray(r.headers) ? r.headers.map(([k, v]) => [k, v]) : Object.entries(r.headers).filter(([k]) => k !== "transfer-encoding" && k !== "content-length");
    const body = Buffer.from(r.body);
    res.writeHead(r.status, [...headers.filter(([, v]) => v !== undefined).flat(), "Content-Length", body.length]); res.end(body);
  }).catch(e => { console.log(q.method, q.url, e.stack); res.writeHead(599); res.end(e.message); });
}).listen(port, "127.0.0.1");
