// The front: the one address that people know, wherever an event is. It asks the admin's machine who has which event
// (server/decide.mbt, /where), and passes each request on to that host. docs/DEVELOPING.md, "The front".
//
// What it knows may be old, and that does no harm: a host that hasn't got the event says so, having done nothing with the
// request. Then it's asked again where the event is, and the request goes there. So someone who asks while an event is
// being moved only waits. If the admin's machine can't be reached it goes on with what it was last told.
// What's the same for everyone it answers by itself. Files are uploaded with it (front/wrangler.jsonc). Pages about all the events, and
// the documentation, it keeps as the admin's machine last made them (server/pages.mbt), and goes on with those if nothing else can be reached.
const NOT_HERE = 'x-event-not-here', PATIENCE = 15_000, MOST = 8 << 20;
let known = null; // { version, pages, hosts, events, at }: in this copy of the Worker, of which there are many.
let ask_after = 0; // When an event that isn't known may be asked about: soon after an answer, and later if there was none.

const page = (status, title, text, more = {}) => new Response(`<!DOCTYPE html><meta name="viewport" content="width=device-width">${more['Retry-After'] ? `<meta http-equiv="refresh" content="${more['Retry-After']}">` : ''}<title>${title}</title><p>${text}`, { status, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', ...more } });
const fresh = env => +(env.FRESH_FOR ?? 30_000), sleep = ms => new Promise(done => setTimeout(done, ms));

/** Asks the admin's machine for what's new. What it said last is also kept for copies of this that start while it's away. */
async function ask(env, ctx) {
  ask_after = Date.now() + 1000;
  try {
    const r = await fetch(`${env.ADMIN_URL}/where?after=${known?.version ?? -1}`, { headers: { Authorization: `Bearer ${env.FRONT_KEY}` }, redirect: 'manual', signal: AbortSignal.timeout(4000) });
    if (r.status !== 200) throw new Error(`it answered ${r.status}`);
    const said = await r.json(), before = known;
    if (said.events) {
      known = { ...said, at: Date.now() };
      if (said.version !== before?.version || said.pages !== before?.pages) ctx.waitUntil(env.KEPT.put('where', JSON.stringify(said)).catch(e => console.log(`not kept: ${e.message}`)));
    } else if (known) {
      const news = said.pages !== known.pages; known = { ...known, pages: said.pages, at: Date.now() };
      if (news) { const { at, ...all } = known; ctx.waitUntil(env.KEPT.put('where', JSON.stringify(all)).catch(e => console.log(`not kept: ${e.message}`))); }
    }
    return true;
  } catch (e) {
    ask_after = Date.now() + 30_000;
    console.log(`the admin's machine can't be asked: ${e.message}`);
    // Not again by the next request, if this one waited for nothing.
    if (known) known = { ...known, at: Date.now() - fresh(env) + 5000 };
    return false;
  }
}

/** The pages that are the same for everyone, and only change when the index does. (One of a studio's year may be an event, which a host has.) */
const SHARED = /^\/(studios|events|docs|\d{4})\/?$|^\/(studios|\d{4})\/[^/]+\/?$|^\/docs\/.+/;

/** One of those: as it's kept, if that's still right, or else as the admin's machine makes it. Nothing if it's neither kept nor to be had. */
async function shared(request, url, env, ctx) {
  const name = `page ${url.host} ${url.pathname}`, send = (body, type) => new Response(body, { headers: { 'Content-Type': type, 'Cache-Control': 'no-cache' } });
  const kept = await env.KEPT.getWithMetadata(name, 'arrayBuffer').catch(e => console.log(`${name}: ${e.message}`)), had = kept?.value && kept.metadata;
  if (had && had.pages === known?.pages) return send(kept.value, had.type);
  try {
    const sent = headers(request, url); sent.set('X-Front-Key', env.FRONT_KEY); sent.delete('Authorization'); sent.delete('Cookie');
    const answer = await fetch(env.ADMIN_URL.replace(/\/$/, '') + url.pathname, { headers: sent, redirect: 'manual', signal: AbortSignal.timeout(4000) });
    if (answer.status >= 500 || answer.status === 401) throw new Error(`it answered ${answer.status}`);
    if (answer.status !== 200) { if (had && answer.status === 404) ctx.waitUntil(env.KEPT.delete(name).catch(() => { })); return answer; }
    const body = await answer.arrayBuffer(), type = answer.headers.get('content-type');
    ctx.waitUntil(env.KEPT.put(name, body, { metadata: { pages: answer.headers.get('x-pages'), type } }).catch(e => console.log(`${name} isn't kept: ${e.message}`)));
    return send(body, type);
  } catch (e) {
    console.log(`the admin's machine can't be asked for ${url.pathname}: ${e.message}`);
    return had ? send(kept.value, had.type) : null;
  }
}

/** What's the admin's machine's to answer, and not a host's. Everything else there is only for whoever runs this. */
const ITS_OWN = /^\/password\/(reset|verify)$|^\/studios\/[^/]+\/(request|auth)$/;

/** Has it answer. Its key says that this is the front: a link in an email has the address that people came to, and only this says what that is. */
async function of_admin(request, url, env, ctx) {
  const look = request.method === 'GET' || request.method === 'HEAD', sent = headers(request, url); sent.set('X-Front-Key', env.FRONT_KEY);
  if (+(request.headers.get('content-length') ?? 0) > 16_384) return page(413, 'Too long', 'That was too long, and was <b>not saved</b>.');
  try {
    const answer = await fetch(env.ADMIN_URL.replace(/\/$/, '') + url.pathname + url.search, { method: request.method, headers: sent, body: look ? undefined : await request.arrayBuffer(), redirect: 'manual', signal: AbortSignal.timeout(PATIENCE) });
    // (What was sent may have made an event, and its maker goes there next.)
    if (!look && answer.status < 400) await ask(env, ctx);
    if (answer.status < 500) return look ? forgot(answer, url) : answer;
    throw new Error(`it answered ${answer.status}`);
  } catch (e) {
    console.log(`the admin's machine can't be asked for ${url.pathname}: ${e.message}`);
    return look ? page(503, 'Not now', "This page can't be reached now. Events go on without it. Please try again later.")
      : page(502, 'It may not be saved', "The answer to what you sent didn't come, so it <b>may not have been saved</b>. Please try again later.");
  }
}

/** A host asks for a name and password. Whoever gives up, as they've forgotten it, sees this. */
function forgot(answer, url) {
  if (answer.status !== 401 || !answer.headers.has('www-authenticate')) return answer;
  const to = new Headers(answer.headers); to.set('Content-Type', 'text/html; charset=utf-8'); to.delete('Content-Length');
  answer.body?.cancel();
  return new Response(`<!DOCTYPE html><meta name="viewport" content="width=device-width"><title>Please sign in</title><p>Please sign in: reload the page, and give your user id and password.<p><a href="/password/reset?link=${encodeURIComponent(url.pathname)}">Forgot your password?</a>`, { status: 401, headers: to });
}

/** Whose event an address is of, as server/events.mbt has it (path_of). */
function owner(path) {
  const parts = path.split('/').slice(1);
  for (const n of [2, 3]) { const at = parts.slice(0, n).join('/'); if (parts.length >= n && Object.hasOwn(known.events, at)) return known.events[at]; }
}

function headers(request, url) {
  const to = new Headers(request.headers);
  // Only this says who's asking and for what, not who's asking.
  for (const name of [...to.keys()]) if (/^(x-forwarded-|x-real-ip$|forwarded$|fly-|x-front-key$|x-event$)/.test(name)) to.delete(name);
  to.set('X-Forwarded-For', request.headers.get('cf-connecting-ip') ?? '');
  to.set('X-Forwarded-Host', url.host); to.set('X-Forwarded-Proto', url.protocol.slice(0, -1));
  return to;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url), look = request.method === 'GET' || request.method === 'HEAD';
    if (url.pathname === '/health') { const now = await ask(env, ctx); return Response.json({ ok: now, version: known?.version ?? null }, { status: now ? 200 : 503 }); }
    if (ITS_OWN.test(url.pathname)) return of_admin(request, url, env, ctx);
    // A copy that has only just started goes on with what another was told, and asks meanwhile: the admin's machine may be far away.
    if (!known) { const kept = await env.KEPT.get('where', 'json').catch(() => null); if (kept && !known) known = { ...kept, at: 0 }; }
    if (!known) await ask(env, ctx); else if (Date.now() - known.at > fresh(env)) ctx.waitUntil(ask(env, ctx));
    if (look && url.pathname === '/') return new Response(null, { status: 302, headers: { Location: '/studios/' } });
    // An event that's new may not have been heard of here.
    if (known && /^\/\d{4}\/[^/]/.test(url.pathname) && !owner(url.pathname) && Date.now() > ask_after) await ask(env, ctx);
    if (look && SHARED.test(url.pathname) && !(known && owner(url.pathname))) { const answer = await shared(request, url, env, ctx); if (answer) return answer; }
    if (!known) return page(503, 'Just a moment', "This can't be reached now. The page comes back by itself.", { 'Retry-After': '5' });
    const sent = headers(request, url), end = Date.now() + PATIENCE;
    // What's sent is kept until it's been taken, to be able to send it again. A large file isn't, and can only be sent once.
    const size = +(request.headers.get('content-length') ?? NaN), again = look || size <= MOST, body = look ? undefined : again ? await request.arrayBuffer() : request.body;
    // One Worker can't ask another by its address, so that has a way of its own. It's asked as if the browser did.
    const send = host => host === 'cloudflare' && env.OBJECT ? env.OBJECT.fetch(url.href, { method: request.method, headers: sent, body, redirect: 'manual' })
      : fetch(known.hosts[host].replace(/\/$/, '') + url.pathname + url.search, { method: request.method, headers: sent, body, redirect: 'manual' });
    // (Cloudflare has only events.)
    const hosts = Object.keys(known.hosts).filter(h => known.hosts[h] && h !== 'cloudflare');
    if (!owner(url.pathname)) {
      // The demo, and a file that this hasn't got, as hosts may have another version: one may be down, or not have it either. And
      // the pages above, if the admin's machine couldn't be asked.
      let last;
      for (const host of hosts) {
        try { last = await send(host); } catch (e) { console.log(`${host}: ${e.message}`); if (look) continue; }
        // (It's an event, then, that this hasn't heard of yet.)
        if (last?.headers.has(NOT_HERE) && again && await ask(env, ctx) && owner(url.pathname)) break;
        if (!look || (last && last.status < 500 && last.status !== 404)) break;
      }
      if (!owner(url.pathname)) return last ? (look ? forgot(last, url) : last) : page(502, 'Just a moment', "This can't be reached now. The page comes back by itself.", { 'Retry-After': '5' });
    }
    // Its host may not have heard of it either: then it says that it hasn't got it, and not that there's no such thing.
    sent.set('X-Event', '1');
    let wait = 50, failed = 0;
    for (;;) {
      const host = owner(url.pathname); let answer, why;
      if (host && known.hosts[host]) {
        try { answer = await send(host); } catch (e) { why = e.message; }
        // (Cloudflare's own way of saying that it couldn't reach it, or lost it.)
        if (answer?.status >= 520 && answer.status <= 530) { why = `${answer.status}`; answer = null; }
        if (answer && !answer.headers.has(NOT_HERE)) return look ? forgot(answer, url) : answer;
        if (!answer) {
          console.log(`${host}: ${why}`); failed++;
          // It may have been taken, and only the answer lost: sending it twice could enter it twice.
          if (!look) { await ask(env, ctx); return page(502, 'It may not be saved', "The answer to what you sent didn't come, so it <b>may not have been saved</b>. Go back, reload the page, and look."); }
        }
      }
      if (answer && !again) return answer;
      if (Date.now() + wait > end || failed > 2) {
        await ask(env, ctx);
        return look ? page(503, 'Just a moment', "This event can't be reached now. The page comes back by itself.", { 'Retry-After': '3' })
          : page(503, 'Not saved', "This event can't be reached now, so what you sent was <b>not saved</b>. Go back in a few seconds, and send it again.");
      }
      await answer?.body?.cancel();
      if (!await ask(env, ctx) || owner(url.pathname) === host) { await sleep(wait); wait = Math.min(wait * 2, 500); }
    }
  },
};
