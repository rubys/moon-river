// Beside the worker, in the page: sets it up, says how it's going, and nudges it to send what it has.
const worker = () => navigator.serviceWorker?.controller;
const tell = (what, to = worker()) => new Promise(ok => {
  if (!to) return ok(undefined);
  const c = new MessageChannel(); c.port1.onmessage = e => ok(e.data); to.postMessage(what, [c.port2]);
});

const things = n => n === 1 ? '1 change' : `${n} changes`;
const show = s => {
  const line = document.getElementById('offline-status');
  if (!line || !s || !('unsent' in s)) return;
  const say = (text, color, link) => {
    line.dataset.unsent = s.unsent;
    // Left alone if it's what's there: a link that's replaced while it's being clicked isn't followed.
    const now = [text, ...link || []].join(' ');
    if (line.dataset.says === now) return;
    line.dataset.says = now;
    line.textContent = text; line.style.color = color;
    if (link) { const a = Object.assign(document.createElement('a'), { href: link[1], textContent: link[0] }); a.style.textDecoration = 'underline'; a.dataset.turbo = 'false'; line.append(' ', a); }
  };
  const to = what => `${line.dataset.root}/offline/${location.pathname.match(/\/scores\/(\d+)\//)?.[1]}/${what}`;
  if (s.signIn) say(s.unsent ? `${things(s.unsent)} not sent.` : 'Not up to date.', '#b91c1c', ['Sign in again', to('sign-in')]);
  else if (s.refused) say(`${things(s.unsent)} not sent: ${s.refused}`, '#b91c1c');
  else if (!s.online) say(s.unsent ? `No network. ${things(s.unsent)} kept here, to send when it's back.` : 'No network. Scores will be kept here.', '#b91c1c');
  else if (s.unsent) say(`Sending ${things(s.unsent)}…`, '#6b7280');
  else say('All sent. Works without a network.', '#15803d', /heatlist\/?$/.test(location.pathname) && ['Stop', to('stop')]);
};

const sure = async () => {
  const on = document.getElementById('offline-setup');
  if (!on) return;
  const says = document.getElementById('offline-says'), { root, judge } = on.dataset;
  const scope = `${root}/scores/${judge}/`;
  try {
    if (!navigator.serviceWorker) throw new Error("this browser can't, or this page isn't secure (https)");
    const there = await navigator.serviceWorker.getRegistration(scope);
    if (location.pathname.endsWith('/stop')) {
      const s = there?.active && await tell('stop', there.active);
      const why = s?.unsent ? `${things(s.unsent)} still to be sent` : s?.signIn ? 'sign in first' : s?.refused || "the server can't be reached";
      says.textContent = !s || s.stopped ? 'This browser no longer scores without a network.' : `Not stopped: ${why}.`;
      on.dataset.state = !s || s.stopped ? 'stopped' : 'kept';
      return;
    }
    const r = await navigator.serviceWorker.register(`${root}/offline/worker.js?judge=${judge}`, { type: 'module', scope, updateViaCache: 'none' });
    await new Promise((ok, no) => {
      if (r.active) return ok();
      const w = r.installing ?? r.waiting;
      w.addEventListener('statechange', () => { if (w.state === 'activated') ok(); if (w.state === 'redundant') no(new Error('its files could not all be fetched')); });
    });
    await navigator.storage?.persist?.(); // asks the browser not to clear it when space is short
    if (there) await tell('sync', r.active); // signed in again, perhaps
    on.dataset.state = 'ready';
    says.textContent = 'This browser can now score without a network.';
    location.replace(scope + 'heatlist');
  } catch (e) {
    on.dataset.state = 'failed';
    says.textContent = `This browser isn't ready to score without a network: ${e.message}`;
  }
};

const page = () => { sure(); tell('state').then(show); };
navigator.serviceWorker?.addEventListener('message', e => show(e.data));
document.addEventListener('turbo:load', page);
addEventListener('online', () => tell('sync'));
document.addEventListener('visibilitychange', () => { if (!document.hidden) tell('sync'); });
// While there's something to send, often; and otherwise now and then, for heats that change.
let beat = 0;
setInterval(() => {
  const unsent = Number(document.getElementById('offline-status')?.dataset.unsent ?? 0);
  if (!document.hidden && (unsent || ++beat % 4 === 0)) tell('sync');
}, 15_000);
page();
