'use strict';
// Predmemorija sadrži samo datoteke aplikacije iz ove mape.
const scope = self.registration.scope;
const prefix = 'mojdnevnik-web:' + scope + ':';
const cacheName = prefix + 'b61df2869e8284d1';
const local = file => new URL(file, scope).href;
const shell = local('index.html');
const resources = new Set([
  'manifest.webmanifest', 'md-app/icon-180.png', 'md-app/icon-192.png',
  'md-app/icon-512.png', 'md-app/maskable-512.png', 'md-app/instalacija.png',
  'md-app/ocr.js', 'md-app/ocr-core.js', 'md-app/ocr-worker.js', 'md-app/hrv.traineddata.gz',
  'md-app/pdf.js', 'md-app/pdf.worker.js'
].map(local));

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(cacheName);
    const files = [shell, ...resources].map(url =>
      new Request(url, {cache: 'reload', credentials: 'omit', redirect: 'error', referrerPolicy: 'no-referrer'})
    );
    await cache.addAll(files);
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const old = (await caches.keys()).filter(key => key.startsWith(prefix) && key !== cacheName);
    await Promise.all(old.map(key => caches.delete(key)));
    await self.clients.claim();
  })());
});

// Otvoreni dnevnik se ne osvježava automatski. Pri idućem otvaranju traži svježi HTML.
async function navigation() {
  const prior = await caches.open(cacheName).then(cache => cache.match(shell)).catch(() => null);
  const controller = new AbortController();
  const limit = prior && setTimeout(() => controller.abort(), 4000);
  try {
    const response = await fetch(shell, {
      cache: 'no-cache', credentials: 'omit', redirect: 'error',
      referrerPolicy: 'no-referrer', signal: controller.signal
    });
    if (!response.ok || !response.headers.get('content-type')?.includes('text/html')) {
      return prior || response;
    }
    try {
      const cache = await caches.open(cacheName);
      await cache.put(shell, response.clone());
    } catch {
      if (prior) return prior;
    }
    return response;
  } catch {
    return prior || Response.error();
  } finally {
    clearTimeout(limit);
  }
}

self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET' || !req.url.startsWith(scope) || req.headers.has('range')) return;
  const url = new URL(req.url);
  // Prijava, pozivi mrežnom dnevniku i sve ostale adrese zaobilaze predmemoriju.
  if (req.mode === 'navigate' && (url.origin + url.pathname === scope || url.origin + url.pathname === shell)
      && (!url.search || url.search === '?instaliraj' || url.search === '?podsjetnik=1')) {
    event.respondWith(navigation());
  } else if (resources.has(req.url)) {
    event.respondWith(caches.open(cacheName).then(cache => cache.match(req.url)).catch(() => null)
      .then(saved => saved || fetch(req)));
  }
});

self.addEventListener('notificationclick',event=>{
  if(!event.notification.data?.mojdnevnik)return;
  event.notification.close();
  event.waitUntil((async()=>{
    const tabs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    const tab=tabs.find(t=>t.url===scope||t.url===shell);
    if(tab){await tab.focus();tab.postMessage('md-reminders')}
    else if(self.clients.openWindow)await self.clients.openWindow(local('?podsjetnik=1'));
  })());
});
