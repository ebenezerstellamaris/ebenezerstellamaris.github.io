// Guarda só a "casca" do app para abrir rápido e funcionar com internet fraca.
// Dados (Supabase) sempre vêm da rede.
const CACHE = 'ebenezer-v221';
const SHELL = ['./', 'index.html', 'manifest.json', 'icon-192.png', 'icon-512.png', 'capa.svg', 'logo-completa.png', 'icon-maskable.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL))); self.skipWaiting(); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))); self.clients.claim(); });
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin) return;
  const chave = url.origin + url.pathname;   // uma cópia por arquivo (ignora ?v=...), só respostas boas
  e.respondWith(fetch(url.href, {cache:'no-cache'}).then(r => { if (r.ok && r.type === 'basic'){ const copy = r.clone(); caches.open(CACHE).then(c => c.put(chave, copy)); } return r; })
    .catch(() => caches.match(chave).then(r => r || caches.match('index.html'))));
});

// ---------- Notificações no celular ----------
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (_) { d = {body: e.data && e.data.text()}; }
  e.waitUntil(self.registration.showNotification(d.title || 'Igreja Ebenézer', {
    body: d.body || '', tag: d.tag, renotify: !!d.tag, icon: 'icon-192.png', badge: 'icon-192.png',
    data: {url: d.url || './'}
  }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const url = new URL((e.notification.data && e.notification.data.url) || './', self.registration.scope).href;
  e.waitUntil((async () => {
    // guarda o destino: se o app abrir "onde estava" (iPhone), ele mesmo lê isto e vai para a publicação
    try { const c = await caches.open('push-alvo'); await c.put('alvo', new Response(JSON.stringify({url, t: Date.now()}))); } catch (_) {}
    const cs = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    for (const c of cs) {
      try { c.postMessage({tipo: 'push-abrir', url}); } catch (_) {}
      try { await c.focus(); } catch (_) {}
      return;
    }
    return self.clients.openWindow(url);
  })());
});
