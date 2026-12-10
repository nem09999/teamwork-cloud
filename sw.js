// Cloud TeamWork always reads the live application. No session, network
// response or personal data is cached by this service worker.
self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.mode === 'navigate' && req.method === 'GET' && new URL(req.url).origin === self.location.origin) {
    event.respondWith(fetch(req));
  }
});
