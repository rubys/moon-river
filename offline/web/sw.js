// The browser's shell: hands requests to the MoonBit app, keeps its state (the server's copy, what
// the judge changed, and what was sent without an answer), and uploads when it can.
import sqlite3Init from '/web/sqlite3.mjs';
import * as app from '/web/offline.js';

const FILES = ['/web/page.js', '/web/sqlite3.wasm'];
const net = self.fetch.bind(self);
// A worker's own fetches skip its fetch handler, so SQLite's comes from the cache here.
self.fetch = async (u, o) => (await caches.match(u)) ?? net(u, o);

const idb = new Promise((ok, no) => {
  const r = indexedDB.open('judge', 1);
  r.onupgradeneeded = () => r.result.createObjectStore('kv');
  r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error);
});
const kv = async (mode, f) => {
  const t = (await idb).transaction('kv', mode), r = f(t.objectStore('kv'));
  return new Promise((ok, no) => { t.oncomplete = () => ok(r.result); t.onerror = () => no(t.error); });
};
const get = k => kv('readonly', s => s.get(k));
const put = o => kv('readwrite', s => { let r; for (const k in o) r = s.put(o[k], k); return r; });

const must = e => { if (e) throw new Error(e); };

// A request that gives up after ten seconds, so a network that takes packets and never answers
// is the same as none.
const PATIENCE = 10_000;
const ask = async (url, options) => {
  const stop = new AbortController(), t = setTimeout(() => stop.abort(), PATIENCE);
  try {
    const r = await net(url, { ...options, signal: stop.signal });
    if (!r.ok) throw new Error(`${url}: ${r.status}`);
    return await r.text();
  } finally { clearTimeout(t); }
};

let ready;
const boot = () => ready ??= (async () => {
  globalThis.sqlite3 ??= await sqlite3Init({ print() {}, printErr() {} });
  must(app.start(await get('snapshot'), await get('changes') ?? '', await get('sent') ?? ''));
})().catch(e => { ready = undefined; throw e; });

// The judge's requests and changes of copy take turns, so nothing sees another's half-done work.
// Nothing in a turn waits for the network: a page is never slower than the browser itself.
let last = Promise.resolve();
const inTurn = f => (last = last.catch(() => {}).then(f));

// Uploads, then moves to a fresh copy with whatever the judge did meanwhile, and goes on until
// there's nothing left to send. What's sent is kept until an answer comes, and sent again as it was
// if none does: the server takes the same upload twice without harm.
const upload = async () => {
  for (;;) {
    const sent = await inTurn(async () => {
      await boot();
      const before = await get('sent');
      if (before) return before;
      const changes = app.changes();
      must(app.mark_sent());
      await put({ sent: changes });
      return changes;
    });
    if (sent) await ask('/judge/1/changes', { method: 'POST', body: sent });
    const snapshot = await ask('/judge/1/data');
    const more = await inTurn(async () => {
      must(app.refresh(snapshot));
      const changes = app.changes();
      await put({ snapshot, changes, sent: '' });
      return changes;
    });
    if (!more) return;
  }
};
let uploading;
const sync = () => uploading ??= upload().catch(() => {}).finally(() => { uploading = undefined; }); // no network: it all stays for next time

self.addEventListener('install', e => e.waitUntil((async () => {
  await (await caches.open('app')).addAll(FILES);
  if (await get('snapshot') === undefined) await put({ snapshot: await ask('/judge/1/data'), changes: '', sent: '' });
  await self.skipWaiting();
})()));
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (url.origin !== location.origin) return;
  if (FILES.includes(url.pathname)) { e.respondWith(self.fetch(url.pathname)); return; }
  if (!/^\/judge\/1(\/score)?$/.test(url.pathname)) return;
  e.respondWith(inTurn(async () => {
    await boot();
    const post = e.request.method === 'POST';
    const r = JSON.parse(app.handle(e.request.method, url.pathname, post ? await e.request.text() : ''));
    if (post) await put({ changes: app.changes() }); // saved before the judge sees it accepted
    if (r.location) return Response.redirect(r.location, r.status);
    return new Response(r.body, { status: r.status, headers: { 'Content-Type': r.kind } });
  }));
  // After the answer, so what the judge just did goes with it.
  e.waitUntil(last.catch(() => {}).then(sync));
});
self.addEventListener('message', e => { if (e.data === 'sync') e.waitUntil(sync().then(() => e.ports[0]?.postMessage('done'))); });
