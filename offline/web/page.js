// Installs the service worker, which from then on answers this judge's pages itself.
await navigator.serviceWorker.register('/sw.js', { type: 'module' });
await navigator.serviceWorker.ready;
document.documentElement.dataset.offline = 'ready';
