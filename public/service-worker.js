// Requests always go straight to the network: an earlier version answered page loads and
// downloads itself, which Safari can turn into broken downloads. Pages no longer register
// this file; it stays so browsers that installed that version update to it and drop its cache.
self.addEventListener("install", () => self.skipWaiting());

self.addEventListener("activate", (event) => {
  event.waitUntil(caches.keys().then((keys) => Promise.all(keys.map((key) => caches.delete(key)))).then(() => self.clients.claim()));
});
