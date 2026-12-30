import { Controller } from "@hotwired/stimulus";

// Live updates: takes the place of showcase's controller of this name (bin/assets puts it there). It says the same to
// the server, and differs in this: it keeps trying when the connection is lost, notices when it's lost without a word, and
// catches up with what was missed. docs/SHOWCASE.md says why.

// When the page that's shown was asked for: at first, when this began.
let asked = 0;
const asking = () => { asked = performance.now(); };
document.addEventListener("turbo:before-fetch-request", event => { if (event.target === document.documentElement) asking(); });
document.addEventListener("turbo:submit-start", asking);

const QUIET = 75_000; // The server says something every 30 s,
const ASK = 45_000; // or, if it sleeps while nothing happens, as it does on Cloudflare, it answers when it's asked.

export default class extends Controller {
  connect() {
    this.markers = [...document.querySelectorAll('[data-turbo-stream="true"]')];
    this.streams = new Set(this.markers.flatMap(m => (m.dataset.streams || "").split(",").map(s => s.trim()).filter(Boolean)));
    if (!this.streams.size) return;
    // Kept in the page, so that a copy Turbo goes back to still says how old it is.
    for (const marker of this.markers) marker.dataset.asked ??= asked;
    this.tries = 0;
    window.addEventListener("online", this.look);
    document.addEventListener("visibilitychange", this.look);
    this.open();
  }

  disconnect() {
    window.removeEventListener("online", this.look);
    document.removeEventListener("visibilitychange", this.look);
    this.drop();
  }

  drop() {
    clearTimeout(this.timer);
    clearTimeout(this.asker);
    const ws = this.ws;
    this.ws = null;
    ws?.close();
  }

  open() {
    this.drop();
    const url = document.querySelector('meta[name="action-cable-url"]')?.content || `${location.protocol === "https:" ? "wss:" : "ws:"}//${location.host}/cable`;
    const ws = this.ws = new WebSocket(url);
    this.heard(15_000);
    ws.onopen = () => {
      if (ws !== this.ws) return;
      this.heard();
      for (const stream of this.streams) ws.send(JSON.stringify({ type: "subscribe", stream }));
    };
    ws.onmessage = event => {
      if (ws !== this.ws) return;
      this.heard();
      const message = JSON.parse(event.data);
      if (message.type === "ping") ws.send(JSON.stringify({ type: "pong" }));
      else if (message.type === "subscribed") this.joined(message);
      else if (message.type === "message" && this.streams.has(message.stream)) this.show(message);
    };
    ws.onclose = () => { if (ws === this.ws) this.later(); };
  }

  // Gives up on this connection if there's nothing more from it.
  heard(wait = QUIET) {
    this.last = Date.now();
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.later(), wait);
    clearTimeout(this.asker);
    this.asker = setTimeout(() => { if (this.ws?.readyState === WebSocket.OPEN) this.ws.send('{"type":"ping"}'); }, ASK);
  }

  // Tries again, after longer each time, and not at the same moment as every other page.
  later() {
    this.drop();
    const wait = Math.min(1000 * 2 ** this.tries++, 10_000);
    this.timer = setTimeout(() => this.open(), wait * (0.5 + Math.random() / 2));
  }

  // The network is back, or someone is looking again: a phone that slept may not know that it lost the connection.
  look = () => {
    if (document.visibilityState === "visible" && (!this.ws || Date.now() - this.last > 40_000)) {
      this.tries = 0;
      this.open();
    }
  };

  joined({ stream, age }) {
    this.tries = 0;
    const again = this.before?.has(stream);
    (this.before ??= new Set()).add(stream);
    // Moon River says how long ago it changed. Navigator doesn't know.
    const since = performance.now() - Math.min(...this.markers.map(m => Number(m.dataset.asked)));
    if (age === undefined ? again : age <= since) {
      document.dispatchEvent(new CustomEvent("live:missed", { detail: { stream } }));
      if (age === undefined) this.reheat();
    }
  }

  // The heat that's on, from the page itself, if the server that holds the connection can't say.
  async reheat() {
    if (!document.getElementById("current-heat")) return;
    try {
      const page = new DOMParser().parseFromString(await (await fetch(location.href)).text(), "text/html");
      const now = page.getElementById("current-heat"), shown = document.getElementById("current-heat");
      if (now && shown && !shown.isEqualNode(now)) shown.replaceWith(document.adoptNode(now));
    } catch { /* It's as it was; the next heat will put it right. */ }
  }

  show({ stream, data, now }) {
    if (typeof data !== "string") {
      document.dispatchEvent(new CustomEvent("turbo:stream-message", { detail: { stream, data }, bubbles: true }));
      return;
    }
    const update = new DOMParser().parseFromString(data, "text/html").querySelector("turbo-stream");
    const target = update && document.getElementById(update.getAttribute("target"));
    if (!target) return;
    const content = update.querySelector("template")?.content;
    switch (update.getAttribute("action")) {
      case "replace": {
        const element = content?.firstElementChild;
        // What's so now may be what's shown: then there's nothing for the page to follow.
        if (element && !(now && target.isEqualNode(element))) target.replaceWith(document.importNode(element, true));
        break;
      }
      case "update": if (content) target.replaceChildren(document.importNode(content, true)); break;
      case "append": if (content) target.append(document.importNode(content, true)); break;
      case "prepend": if (content) target.prepend(document.importNode(content, true)); break;
      case "remove": target.remove(); break;
    }
  }
}
