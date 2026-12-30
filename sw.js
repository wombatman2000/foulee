// Foulée — service worker: works offline, picks up new versions when online.
const VERSION = 'foulee-v12'; // changer aussi « boucle.js?v= » dans index.html
const FONTS = 'foulee-fonts';
const SHELL = ['./', 'index.html', 'manifest.webmanifest', 'icon-180.png', 'icon-192.png', 'icon-512.png',
  'boucle.js?v=12', 'boucle.brf?v=12', 'leaflet/leaflet.js', 'leaflet/leaflet.css'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL.map(u => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k !== VERSION && k !== FONTS).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin === location.origin && url.pathname.includes('/montre/')) return; // page Sillage : toujours en direct
  if (url.origin === location.origin) {
    if (req.mode === 'navigate') {
      // network first so updates arrive, cached copy when offline
      // no-cache: GitHub Pages tells browsers to keep pages for 10 minutes, so always revalidate
      e.respondWith(fetch(req.url, { cache: 'no-cache', credentials: 'same-origin' }).then(res => {
        if (!res.ok) return res;
        const copy = res.clone(); caches.open(VERSION).then(c => c.put('index.html', copy)); return res;
      }).catch(() => caches.match('index.html')));
      return;
    }
    e.respondWith(caches.match(req).then(hit => hit || fetch(req).then(res => {
      const copy = res.clone(); caches.open(VERSION).then(c => c.put(req, copy)); return res;
    })));
  } else if (url.hostname === 'fonts.googleapis.com' || url.hostname === 'fonts.gstatic.com') {
    e.respondWith(caches.open(FONTS).then(async c => {
      const hit = await c.match(req);
      const net = fetch(req).then(res => { c.put(req, res.clone()); return res; }).catch(() => hit);
      return hit || net;
    }));
  }
});
