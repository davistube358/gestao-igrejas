/* 2Gather - PUBLICO-2: porta de entrada de /app/. Roda antes do app.
   Sem login e vindo do link/QR da igreja (?igreja=<slug>), mostra a pagina publica (publico.html).
   Qualquer outro parametro ou # (convite, instalar, recuperacao de senha, Google, entrar=1) segue para o app como sempre. */
(function () {
  try {
    if (document.documentElement.getAttribute('data-produto') === 'kids') return;   // KIDS-APP-1: o Kids tem a própria entrada
    var volta = Number(sessionStorage.getItem('g2KidsVolta') || 0);   // KIDS-APP-1: volta do Google para quem entrou pelo Kids
    if (volta && Date.now() - volta < 6e5 && /[?#&](code|access_token|error_description)=/.test(location.search + location.hash)) {
      sessionStorage.removeItem('g2KidsVolta'); window.stop(); location.replace('kids/' + location.search + location.hash); return;
    }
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
