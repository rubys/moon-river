import { Controller } from "@hotwired/stimulus";

// Asks for a page's scores again when they've changed: takes the place of showcase's controller of this name. It asks
// once at a time, so that an earlier answer can't come after a later one and stay, and asks again if there was none.
export default class extends Controller {
  connect() {
    this.here = true;
    this.observer = new MutationObserver(this.reload);
    this.observer.observe(this.element, { attributes: true, childList: true, subtree: true });
    document.addEventListener("live:missed", this.reload);
  }

  disconnect() {
    this.here = false;
    this.observer.disconnect();
    document.removeEventListener("live:missed", this.reload);
    clearTimeout(this.timer);
  }

  reload = async () => {
    this.again = true;
    if (this.asking) return;
    this.asking = true;
    clearTimeout(this.timer);
    while (this.again && this.here) {
      this.again = false;
      const asked = performance.now();
      try {
        const response = await fetch(this.element.getAttribute("action"), {
          method: "POST",
          headers: window.inject_region({ "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content ?? "", "Content-Type": "application/json" }),
          credentials: "same-origin",
          body: "",
          signal: AbortSignal.timeout(30_000)
        });
        if (response.status >= 500) throw new Error(response.status);
        const html = await response.text();
        if (!response.ok || !this.here) break;
        Turbo.renderStreamMessage(html);
        for (const marker of document.querySelectorAll('[data-turbo-stream="true"]')) marker.dataset.asked = asked;
      } catch {
        if (this.here) this.timer = setTimeout(this.reload, 3000);
        break;
      }
    }
    this.asking = false;
  };
}
