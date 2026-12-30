import { Controller } from "@hotwired/stimulus";

// Tells the server what goes wrong in this browser, so that it's in the log: takes the place of showcase's controller of
// this name. It says what a failed promise failed with, and one that can't be sent is dropped, not told of in turn.
export default class extends Controller { }

let left = 20; // A page that's broken says so often enough.

function text(value) {
  if (value instanceof Error) return value.stack?.includes(value.message) ? value.stack : `${value.name}: ${value.message}\n${value.stack ?? ""}`;
  if (typeof value === "string") return value;
  try { return JSON.stringify(value) ?? String(value); } catch { return String(value); }
}

function tell(type, ...values) {
  if (left-- <= 0) return;
  fetch("/showcase/events/console", {
    method: "POST",
    keepalive: true,
    body: JSON.stringify({ type, value: values.map(text).join(" ").slice(0, 2000), location: location.href })
  }).catch(() => { });
}

window.addEventListener("error", event => tell("exception", event.error ?? `${event.message} (${event.filename}:${event.lineno})`));
window.addEventListener("unhandledrejection", event => tell("promiseRejection", event.reason));

for (const type of ["error", "warn"]) {
  const original = console[type].bind(console);
  console[type] = (...values) => { original(...values); tell(type, ...values); };
}
