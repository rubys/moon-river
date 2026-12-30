// The browser's shell: answers one judge's pages with the MoonBit app, keeps its state (the
// server's copy, what the judge changed, and what was sent without an answer), and uploads when it
// can. The judge is in this file's address: worker.js?judge=3.
import sqlite3Init from './sqlite3.mjs';
import * as app from './offline.js';

const judge = Number(new URL(self.location).searchParams.get('judge'));
const scope = new URL(self.registration.scope).pathname; // /showcase/2025/boston/scores/3/
const root = scope.slice(0, scope.lastIndexOf('/scores/'));
const server = path => `${root}/offline/${path}`;
const CACHE = 'moon-river ' + scope;
const OWN = [server('page.js'), server('sqlite3.wasm')];
// What this answers itself. Anything else is the server's.
const JUDGING = { GET: /^(heatlist|heatlist\/qrcode|heat\/[\d.]+(\/\d+)?|heats)\/?$/, POST: /^(post|post-feedback|update-rank|sort|show_assignments)$/ };
const SOON = 15_000, OLD = 300_000; // how old a copy may be before a page view asks again, and before it waits

const net = self.fetch.bind(self);
// A worker's own fetches skip its fetch handler, so SQLite's comes from the cache here.
self.fetch = async (u, o) => (await cached(u)) ?? net(u, o);
const cached = async u => (await caches.open(CACHE)).match(u);

let idb;
const open = () => idb ??= new Promise((ok, no) => {
  const r = indexedDB.open(CACHE, 1);
  r.onupgradeneeded = () => r.result.createObjectStore('kv');
  r.onsuccess = () => { r.result.onversionchange = () => { r.result.close(); idb = undefined; }; ok(r.result); }; // another wants it gone
  r.onerror = () => { idb = undefined; no(r.error); };
});
const kv = async (mode, f) => {
  const t = (await open()).transaction('kv', mode, { durability: 'strict' }), r = f(t.objectStore('kv'));
  return new Promise((ok, no) => { t.oncomplete = () => ok(r?.result); t.onerror = t.onabort = () => no(t.error); });
};
const get = k => kv('readonly', s => s.get(k));
const put = o => kv('readwrite', s => { let r; for (const k in o) r = s.put(o[k], k); return r; });

const must = e => { if (e) throw new Error(e); };
const changes = () => { const c = app.changes(); if (c.startsWith('failed')) throw new Error(c); return c; };

// A request that gives up after ten seconds, so a network that takes packets and never answers
// is the same as none.
const PATIENCE = 10_000;
class Unanswered extends Error {}
const ask = async (url, options) => {
  const stop = new AbortController(), t = setTimeout(() => stop.abort(), PATIENCE);
  try {
    const r = await net(url, { ...options, signal: stop.signal });
    if (!r.ok && r.status !== 304) {
      const why = r.status === 422 ? (await r.text()) : `${r.status}`;
      throw r.status < 500 ? Object.assign(new Error(why), { status: r.status }) : new Unanswered(why);
    }
    return { status: r.status, text: await r.text(), version: r.headers.get('etag'), setup: r.headers.get('x-setup') };
  } finally { clearTimeout(t); }
};

// Everything the pages' <head> names, and the logo. Those there already are kept: their names
// change when they do.
const keepFiles = async setup => {
  const { head, logo } = JSON.parse(setup);
  const files = new Set([...head.matchAll(/"(\/[^"\s]+\.(?:m?js|css|png|svg|ico|woff2?))"/g)].map(m => m[1]).concat('/' + logo));
  for (const path of head.matchAll(/'(\/[^'\s]+\.(?:png|svg|ico))'/g)) files.add(path[1]);
  const cache = await caches.open(CACHE), waiting = [];
  for (const f of files) if (!await cache.match(f)) waiting.push(f);
  await Promise.all(Array.from({ length: 6 }, async () => {
    for (let f; (f = waiting.pop());) {
      const r = await net(f);
      if (r.ok) await cache.put(f, r);
      else if (/js$|css$/.test(f)) throw new Error(`${f}: ${r.status}`); // a picture can be missing
    }
  }));
  return files;
};

let ready;
const boot = () => ready ??= (async () => {
  globalThis.sqlite3 ??= await sqlite3Init({ print() {}, printErr() {} });
  must(app.start(judge, await get('setup'), await get('snapshot'), await get('changes') ?? '', await get('sent') ?? ''));
})().catch(e => { ready = undefined; throw e; });

// The judge's requests and changes of copy take turns, so nothing sees another's half-done work.
// Nothing in a turn waits for the network: a page is never slower than the browser itself.
let last = Promise.resolve();
const inTurn = f => (last = last.catch(() => {}).then(f));

// How it's going, for the pages to show. `online`: whether the server last answered.
const state = { unsent: 0, online: true, refused: '', signIn: false };
let at = 0; // when this copy was last known to be the server's
const tell = async () => { for (const c of await self.clients.matchAll({ includeUncontrolled: true })) if (c.url.startsWith(self.registration.scope)) c.postMessage(state); };

// Uploads, then moves to a fresh copy with whatever the judge did meanwhile, and goes on until
// there's nothing left to send. What's sent is kept until an answer comes, and sent again as it was
// if none does: the server takes the same upload twice without harm.
const upload = async () => {
  for (;;) {
    const sent = await inTurn(async () => {
      await boot();
      const before = await get('sent');
      if (before) return before;
      const now = changes();
      must(app.mark_sent());
      await put({ sent: now });
      return now;
    });
    if (sent) await ask(server(`${judge}/changes`), { method: 'POST', body: sent, headers: { 'Content-Type': 'application/json' } });
    const version = await get('version');
    const data = await ask(server(`${judge}/data`), version ? { headers: { 'If-None-Match': version } } : {});
    // A proxy may leave this off when there's nothing new.
    data.setup ??= await get('setup-name');
    let setup = await get('setup');
    if (data.setup !== await get('setup-name')) {
      setup = (await ask(server(`${judge}/setup`))).text;
      await keepFiles(setup);
    }
    const more = await inTurn(async () => {
      const same = data.status === 304;
      // Nothing sent, nothing new: this copy is still the server's.
      if (same && !sent && !changes() && data.setup === await get('setup-name')) return '';
      const snapshot = same ? await get('snapshot') : data.text;
      must(app.refresh(setup, snapshot));
      const now = changes();
      await put({ setup, 'setup-name': data.setup, version: data.version, snapshot, changes: now, sent: '' });
      state.unsent = app.unsent();
      return now;
    });
    if (!more) return;
  }
};
let uploading;
// Once it has stopped, pages that are still open may go on asking. There's nothing here for them any more.
let stopping, stopped = false;
// Without a network it all stays for next time.
const sync = async () => stopped ? undefined : uploading ??= upload().then(
  () => { at = Date.now(); Object.assign(state, { online: true, refused: '', signIn: false }); },
  e => {
    // A failed or abandoned fetch, or a proxy with nothing behind it.
    const away = e instanceof TypeError || e.name === 'AbortError' || e instanceof Unanswered;
    if (!away) console.warn(e.message);
    Object.assign(state, { online: !away, signIn: e.status === 401, refused: away || e.status === 401 ? '' : e.message });
  }).finally(() => { uploading = undefined; return tell(); });

self.addEventListener('install', e => e.waitUntil((async () => {
  // A new version of this file starts from what the last one kept.
  if (await get('snapshot') === undefined) {
    const data = await ask(server(`${judge}/data`)), setup = (await ask(server(`${judge}/setup`))).text;
    await put({ setup, 'setup-name': data.setup, version: data.version, snapshot: data.text, changes: '', sent: '' });
  }
  await keepFiles(await get('setup'));
  await (await caches.open(CACHE)).addAll(OWN.map(f => new Request(f, { cache: 'reload' })));
  await self.skipWaiting();
})()));
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

const answer = async (request, url) => {
  const post = request.method === 'POST';
  if (!post && url.pathname === scope + 'heats') return Response.redirect(url.origin + scope + 'heatlist' + url.search, 302);
  const body = post ? await request.text() : '';
  // An old copy, such as yesterday's, is worth a short wait. One that's just failed isn't.
  if (!post && state.online && Date.now() - at > OLD) await Promise.race([sync(), new Promise(r => setTimeout(r, 2000))]);
  return inTurn(async () => {
    await boot();
    const headers = { host: url.host, 'x-forwarded-proto': url.protocol.slice(0, -1), 'content-type': request.headers.get('content-type') ?? '', 'sec-fetch-site': 'same-origin' };
    const r = JSON.parse(app.handle(request.method, url.pathname + url.search, JSON.stringify(headers), body));
    // Saved before the judge sees it accepted. (Opening a final saves the ranks it deals out.)
    const unsent = app.unsent();
    if (post || unsent !== state.unsent) await put({ changes: changes() });
    state.unsent = unsent;
    const to = r.headers.find(([name]) => name === 'Location');
    if (to) return Response.redirect(url.origin + to[1], r.status);
    return new Response(r.body, { status: r.status, headers: r.headers.filter(([name]) => name !== 'Set-Cookie') });
  });
};

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url), { method } = e.request;
  if (url.origin !== location.origin || stopped) return;
  const mine = url.pathname.startsWith(scope) && JUDGING[method]?.test(url.pathname.slice(scope.length));
  if (!mine) {
    // The pages post their errors to be logged. Without a network that fails, which is an error, which
    // they post, and so on for as long as the page is open: here it's let go.
    if (url.pathname.endsWith('/events/console')) { e.respondWith((state.online ? net(e.request) : Promise.reject()).catch(() => new Response(null, { status: 204 }))); return; }
    // The pages' own files, which may be all there is.
    if (method === 'GET' && e.request.mode !== 'navigate') e.respondWith(cached(e.request).then(r => r ?? net(e.request)));
    return;
  }
  // Its body can only be read once, so what can't be answered here isn't tried on the server.
  const answered = answer(e.request, url).catch(error => {
    console.error(error);
    return new Response("This browser couldn't answer: " + error.message, { status: 500, headers: { 'Content-Type': 'text/plain' } });
  });
  e.respondWith(answered);
  // After the answer, so what the judge just did goes with it.
  e.waitUntil(answered.then(() => (state.unsent || Date.now() - at > SOON) ? sync() : tell()));
});

const said = {
  state: async () => { if (!stopped) await inTurn(boot).then(() => { state.unsent = app.unsent(); }); return state; },
  sync: async () => { await sync(); return state; },
  // Leaves nothing behind, unless there's something the server doesn't have. A page may ask twice: it's done once.
  stop: () => stopping ??= (async () => {
    await sync();
    if (state.unsent || !state.online || state.signIn || state.refused) return state;
    await inTurn(async () => {
      // Something may have been entered since.
      await boot();
      if (state.unsent = app.unsent()) return;
      stopped = true;
      (await open()).close();
      await new Promise((ok, no) => { const r = indexedDB.deleteDatabase(CACHE); r.onsuccess = ok; r.onerror = () => no(r.error); });
      await caches.delete(CACHE);
      await self.registration.unregister();
    });
    return stopped ? { stopped } : state;
  })().finally(() => { if (!stopped) stopping = undefined; }),
};
self.addEventListener('message', e => {
  const act = said[e.data];
  if (act) e.waitUntil(act().catch(error => ({ ...state, refused: error.message })).then(r => e.ports[0]?.postMessage(r)));
});
