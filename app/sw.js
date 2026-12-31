/* 2Gather v39 · Service Worker · SYNC-V39-7
   Troque VERSAO a cada publicação: os aparelhos descartam o cache antigo sozinhos.
   - Arquivos do app (HTML/JS/CSS/config) sempre buscados na internet primeiro, sem cache HTTP.
   - Sem internet: usa a última cópia guardada.
   - Pré-cache tolerante: um arquivo ausente não impede a instalação da versão nova. */
var VERSAO = '2gather-v39-cultofecha1';   // CULTO-FECHA-1 (fechamento do culto no cartão e no Início). Antes: kidsart6 · KIDS-APP-6 (splash e topo do login do Kids com as artes novas). Antes: finp2d · FIN-P2D (diferença da fatura com saldo anterior e créditos, valor 1,234.56, percentual acima de 100%, duplo clique).
var PRECACHE = ['./', './index.html', './manifest.webmanifest', './kids/', './kids/index.html', './manifest-kids.webmanifest', './kids/porta.js', './kids/img/carregando.webp', './app_v39_kids_marca.js', './app_v39_kids_primeiro.js', './app_v39_licenca.js', '../design/kids.css', './config.js', './app.js', './icons/icon-192.png', './icons/favicon.svg', '../design/tokens.css', '../design/legacy.css', '../design/tema.css', '../design/nav.css', '../design/inicio.css'];

self.addEventListener('install', function (e) {
  e.waitUntil(caches.open(VERSAO).then(function (c) {
    return Promise.all(PRECACHE.map(function (u) {
      return fetch(u, { cache: 'no-store' }).then(function (r) { if (r && r.ok) return c.put(u, r); }).catch(function () {});
    }));
  }).then(function () { return self.skipWaiting(); }));
});

self.addEventListener('activate', function (e) {
  e.waitUntil(caches.keys().then(function (k) {
    return Promise.all(k.filter(function (x) { return x !== VERSAO; }).map(function (x) { return caches.delete(x); }));
  }).then(function () { return self.clients.claim(); }));
});

self.addEventListener('message', function (e) {
  if (e.data === 'SKIP_WAITING' || (e.data && e.data.tipo === 'SKIP_WAITING')) self.skipWaiting();
});

self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (req.method !== 'GET') return;
  var u = new URL(req.url);
  if (u.origin !== location.origin) return;                     // Supabase, mapas, CDNs: direto, sem interferência
  var codigo = req.mode === 'navigate' || /\.(html|js|css|json|webmanifest)$/i.test(u.pathname) || u.pathname.endsWith('/');
  var busca = codigo ? fetch(req, { cache: 'no-cache' }) : fetch(req);
  e.respondWith(busca.then(function (r) {
    if (r && r.ok && r.type === 'basic') { var c2 = r.clone(); caches.open(VERSAO).then(function (c) { c.put(req, c2); }); }
    return r;
  }).catch(function () {
    return caches.match(req).then(function (m) {
      return m || caches.match(req, { ignoreSearch: true }).then(function (m2) {
        return m2 || (req.mode === 'navigate' ? caches.match(/\/kids\//.test(u.pathname) ? './kids/index.html' : './index.html') : undefined);   // KIDS-APP-1
      });
    });
  }));
});

/* PUSH-1: aviso enviado pelo servidor, chega com o app fechado */
self.addEventListener('push', function (e) {
  var d = {};
  try { d = e.data.json(); } catch (x) {}
  e.waitUntil(self.registration.showNotification(d.titulo || '2Gather', {
    body: d.corpo || 'Você tem um novo aviso.', icon: 'icons/icon-192.png', badge: 'icons/icon-192.png',
    tag: d.id || 'g2-push', data: { aba: 'avisos', id: d.id || '' }
  }));
});

/* Toque na notificação: abre o app e leva aos avisos */
self.addEventListener('notificationclick', function (e) {
  e.notification.close();
  var id = String((e.notification.data || {}).id || '');   // GAB-3: só o identificador do aviso, nada do conteúdo
  if (!/^[0-9a-f]{8}-[0-9a-f-]{27}$/i.test(id)) id = '';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (l) {
    for (var i = 0; i < l.length; i++) { l[i].postMessage({ tipo: 'ABRIR', aviso: id }); if ('focus' in l[i]) return l[i].focus(); }
    return self.clients.openWindow(id ? './?aviso=' + id : './');
  }));
});
