/* 2Gather - PUBLICO-2: porta de entrada de /app/. Roda antes do app.
   Sem login e vindo do link/QR da igreja (?igreja=<slug>), mostra a pagina publica (publico.html).
   Qualquer outro parametro ou # (convite, instalar, recuperacao de senha, Google, entrar=1) segue para o app como sempre. */
(function () {
  try {
    var q = new URLSearchParams(location.search), outro = false;
    q.forEach(function (v, k) { if (k !== 'igreja' && !/^(utm_|fbclid$|igshid$)/.test(k)) outro = true; });
    if (outro || location.hash.length > 1) return;
    var c = null;
    try { c = JSON.parse(localStorage.getItem('gcbv5_cfg') || 'null'); } catch (e) { c = null; }
    if (c && c.token && c.usuario) { localStorage.removeItem('g2.visitante'); return; }
    var slug = q.has('igreja') ? String(q.get('igreja')).trim().toLowerCase() : (localStorage.getItem('g2.visitante') || '');
    if (!/^[a-z0-9][a-z0-9-]{1,79}$/.test(slug)) return;
    window.stop();
    location.replace('publico.html?igreja=' + encodeURIComponent(slug));
  } catch (e) { /* sem armazenamento: segue para o app */ }
})();
