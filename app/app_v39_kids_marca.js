/* 2Gather Kids · KIDS-APP-1: só aparência e entrada do Kids (design/kids.css). Não muda regra, permissão nem chamada de escrita.
   - Porta própria (/app/kids/): com sessão, abertura e direto no ministério de tipo "kids"; sem ministério Kids, tela "Ops!".
   - Em qualquer porta: marca #g2min e #modal com data-kids quando o ministério aberto é o Kids, e mostra a abertura rápida
     cada vez que a pessoa entra no Kids por dentro do 2Gather. O Início não é tocado. */
(function () {
  'use strict';
  if (window.G2_KIDS_MARCA) return;
  window.G2_KIDS_MARCA = { versao: 'KIDS-APP-3' };
  var H = document.documentElement, KIDS = H.getAttribute('data-produto') === 'kids';
  var MINIMO_MS = 1200, LIMITE_MS = 9000;
  function $(id) { return document.getElementById(id); }
  function G() { return window.__gc || {}; }
  function cfg() { try { return (G().cfg && G().cfg()) || {}; } catch (e) { return {}; } }
  function logado() { var c = cfg(); return !!(c.token && c.usuario); }
  function visivel(id) { var el = $(id); return !!el && !el.classList.contains('hide'); }

  /* ───────── abertura ───────── */
  function abertura() {
    var el = $('kids-abertura');
    if (!el) {
      el = document.createElement('div'); el.id = 'kids-abertura';
      el.setAttribute('role', 'img'); el.setAttribute('aria-label', '2Gather Kids — Aprender e brincar juntos');
      document.body.appendChild(el);
    }
    return el;
  }
  function abrirAbertura() { abertura().classList.add('on'); }
  function fecharAbertura() { H.removeAttribute('data-kids-sessao'); var el = $('kids-abertura'); if (el) el.classList.remove('on'); }

  /* ───────── login: alterna coral e lavanda a cada 6 s, como as fotos do login do 2Gather ───────── */
  if (H.getAttribute('data-produto') === 'kids') {
    var parado = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;
    var tinta = function () {   // barra do navegador na mesma cor da tela
      var m = document.querySelector('meta[name="theme-color"]');
      var c = getComputedStyle(H).getPropertyValue(H.getAttribute('data-kids-cor') === 'lavanda' ? '--g-kids-lavanda' : '--g-kids-coral').trim();
      if (m && c) m.setAttribute('content', c);
    };
    tinta();
    if (!parado) setInterval(function () {
      if (document.hidden || !visivel('s-login')) return;
      if (H.getAttribute('data-kids-cor') === 'lavanda') H.removeAttribute('data-kids-cor'); else H.setAttribute('data-kids-cor', 'lavanda');
      tinta();
    }, 6000);
  }

  /* ───────── marca no ministério Kids e nos modais dele ───────── */
  function ministerioKids() {
    var M = window.G2_MIN, S = M && M._s;
    if (!S || !S.atual) return false;
    return (S.lista || []).some(function (m) { return m.id === S.atual && m.tipo === 'kids'; });
  }
  var dentro = false;
  function marca(el, sim) {
    if (!el || el.hasAttribute('data-kids') === sim) return;
    if (sim) el.setAttribute('data-kids', ''); else el.removeAttribute('data-kids');
  }
  function marcar() {
    var el = $('g2min'), sim = !!el && String(cfg().aba || '') === 'ministerios' && ministerioKids();
    marca(el, sim); marca($('modal'), sim);
    var M = window.G2_MIN;   // saiu do Kids (outra aba ou a lista de ministérios): a próxima entrada mostra a abertura de novo
    if (String(cfg().aba || '') !== 'ministerios' || !(M && M._s && M._s.atual)) dentro = false;
    if (!sim) return;
    if (!el.querySelector('.kids-marca')) el.insertAdjacentHTML('afterbegin', '<div class="kids-marca"><img src="kids/img/logo-horizontal.webp" alt="2Gather Kids"></div>');
    if (KIDS) return;
    if (dentro) return;   // já está no Kids: redesenho ou troca de aba não repete a abertura
    dentro = true; abrirAbertura(); setTimeout(fecharAbertura, MINIMO_MS);
  }
  var main = $('main'), modal = $('modal');
  if (main) new MutationObserver(marcar).observe(main, { childList: true, subtree: true });
  if (modal) new MutationObserver(marcar).observe(modal, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
  marcar();

  if (!KIDS) return;

  /* ───────── porta própria: /app/kids/ ───────── */

  /* <base href="../">: um link "#" apontaria para /app/ e sairia do Kids. O clique segue para quem o trata, sem navegar. */
  document.addEventListener('click', function (e) {
    var a = e.target.closest && e.target.closest('a[href^="#"]');
    if (a) e.preventDefault();
  }, true);
  /* Pop-up de instalar: o que se instala aqui é o Kids. */
  var inst = $('lg-inst');
  if (inst) new MutationObserver(function () {
    var h = inst.querySelector('h2');
    if (h && h.textContent === 'Instalar o 2Gather') h.textContent = 'Instalar o 2Gather Kids';
    var ico = inst.querySelector('.lg-inst__ico');
    if (ico && !ico.querySelector('img')) ico.innerHTML = '<img src="kids/icons/icon-192.png" alt="">';
  }).observe(inst, { childList: true, subtree: true });

  function fecharOps() { var o = $('kids-ops'); if (o) o.remove(); }
  function ops() {
    if ($('kids-ops')) return;
    var o = document.createElement('div'); o.id = 'kids-ops'; o.setAttribute('role', 'dialog'); o.setAttribute('aria-modal', 'true'); o.setAttribute('aria-labelledby', 'kids-ops-t');
    o.innerHTML = '<div class="kids-ops__c"><img src="kids/img/logo-vertical.webp" alt="2Gather Kids">' +
      '<h1 id="kids-ops-t">Ops!</h1><p>Não encontramos o Kids para o seu acesso nesta igreja. Fale com a liderança ou continue no 2Gather.</p>' +
      '<button type="button" class="g-btn g-btn--primary g-btn--lg" id="kids-ops-ir">Abrir o 2Gather</button></div>';
    document.body.appendChild(o);
    $('kids-ops-ir').addEventListener('click', function () {
      var m = cfg().modo;
      try { G().irAba(m === 'lv' ? 'inicio' : m === 'ger' ? 'bi' : 'painel'); } catch (e) { /* abre assim mesmo */ }
      location.href = new URL('./', document.baseURI).href;
    });
  }

  var feito = false, desde = 0, navegou = false, ultimo = 0;
  function concluir(depois) {
    feito = true;
    setTimeout(function () { if (depois) depois(); setTimeout(fecharAbertura, depois ? 120 : 0); }, Math.max(0, MINIMO_MS - performance.now()));
  }
  function passo() {
    if (!logado()) {   // tela de login (ou saiu): nada por cima; a próxima entrada abre o Kids de novo
      if (visivel('s-login') || visivel('s-cadastro')) { fecharAbertura(); fecharOps(); feito = false; desde = 0; navegou = false; }
      return;
    }
    if (feito || !visivel('s-app')) return;
    try { sessionStorage.removeItem('g2KidsVolta'); } catch (e) { /* ok */ }
    var agora = Date.now();
    if (!desde) { desde = agora; if (!H.hasAttribute('data-kids-sessao')) abrirAbertura(); }
    if (cfg().token !== 'supabase-v39' || agora - desde > LIMITE_MS) return concluir();
    var M = window.G2_MIN; if (!M || !M._s || !G().irAba) return;
    if (!navegou) { navegou = true; G().irAba('ministerios'); }
    var S = M._s;
    if (S.lista === null) { if (agora - ultimo > 600) { ultimo = agora; M.montar(); } return; }
    if (S.erro || S.semServidor) return concluir();   // sem conexão ou falha: a tela de Ministérios mostra o aviso
    var kids = S.lista.filter(function (m) { return m.tipo === 'kids' && m.status !== 'closed'; });
    kids.sort(function (a, b) { return ((b.status === 'active') * 2 + !!b.meuPapel) - ((a.status === 'active') * 2 + !!a.meuPapel); });
    if (!kids.length) return concluir(ops);
    concluir(function () { M.abrir(kids[0].id, 'inicio'); });
  }
  if (H.hasAttribute('data-kids-sessao')) setTimeout(function () { if (!feito && !desde) fecharAbertura(); }, LIMITE_MS);
  setInterval(passo, 120);
  passo();
})();
