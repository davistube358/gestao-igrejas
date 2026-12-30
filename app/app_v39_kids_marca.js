/* 2Gather Kids · KIDS-APP-1: só aparência e entrada do Kids (design/kids.css). Não muda regra, permissão nem chamada de escrita.
   - Porta própria (/app/kids/): com sessão, abertura e direto no ministério de tipo "kids"; sem ministério Kids, tela "Ops!".
   - Em qualquer porta: marca #g2min e #modal com data-kids quando o ministério aberto é o Kids, e mostra a abertura rápida
     cada vez que a pessoa entra no Kids por dentro do 2Gather. O Início não é tocado. */
(function () {
  'use strict';
  if (window.G2_KIDS_MARCA) return;
  window.G2_KIDS_MARCA = { versao: 'KIDS-APP-5' };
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
  var dentro = false, aposMarcar = function () {};   // porta Kids: barra e tela inicial próprias (abaixo)
  function marca(el, sim) {
    if (!el || el.hasAttribute('data-kids') === sim) return;
    if (sim) el.setAttribute('data-kids', ''); else el.removeAttribute('data-kids');
  }
  function marcar() {
    var el = $('g2min'), sim = !!el && String(cfg().aba || '') === 'ministerios' && ministerioKids();
    marca(el, sim); marca($('modal'), sim);
    var M = window.G2_MIN;   // saiu do Kids (outra aba ou a lista de ministérios): a próxima entrada mostra a abertura de novo
    if (String(cfg().aba || '') !== 'ministerios' || !(M && M._s && M._s.atual)) dentro = false;
    aposMarcar(el, sim);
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

  /* ───────── KIDS-APP-4 · tela inicial e menu próprios (só nesta porta). Os botões levam às telas que já existem. ───────── */
  var P = {
    inicio: '<path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/>',
    agenda: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M8 3v4M16 3v4M3 10h18"/>',
    sala: '<rect x="5" y="4" width="14" height="17" rx="3"/><path d="M9 4h6M9 13l2 2 4-4"/>',
    com: '<path d="M21 12a8 8 0 0 1-8 8H4l2-3a8 8 0 1 1 15-5Z"/>',
    menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
    criancas: '<circle cx="12" cy="12" r="9"/><path d="M9 10h.01M15 10h.01M8.5 14.5a4.5 4.5 0 0 0 7 0"/>',
    equipe: '<circle cx="9" cy="8" r="3.5"/><path d="M3 20a6 6 0 0 1 12 0M16 5a3.5 3.5 0 0 1 0 6.5M18 14.5a6 6 0 0 1 3 5.5"/>',
    salas: '<path d="M4 21V5l9-2v18M13 6h7v15M3 21h18M10 12h.01"/>',
    avisos: '<path d="M6 16V10a6 6 0 0 1 12 0v6l2 2H4l2-2ZM10 21h4"/>',
    mais: '<circle cx="5" cy="12" r="1.5"/><circle cx="12" cy="12" r="1.5"/><circle cx="19" cy="12" r="1.5"/>',
    busca: '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>',
    conta: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>'
  };
  function ico(k) { return '<svg viewBox="0 0 24 24" aria-hidden="true">' + P[k] + '</svg>'; }
  function idKids() {
    var S = window.G2_MIN && G2_MIN._s;
    var l = ((S && S.lista) || []).filter(function (m) { return m.tipo === 'kids' && m.status !== 'closed'; });
    l.sort(function (a, b) { return ((b.status === 'active') * 2 + !!b.meuPapel) - ((a.status === 'active') * 2 + !!a.meuPapel); });
    return l.length ? l[0].id : null;
  }
  function irMin(aba) {   // usa a própria troca de aba da tela de Ministérios
    var M = window.G2_MIN, id = idKids(); if (!M || !id) return;
    var el = $('g2min');
    if (el && String(cfg().aba || '') === 'ministerios' && M._s.atual === id) {
      var b = document.createElement('button'); b.hidden = true; b.setAttribute('data-m', 'abaMin'); b.setAttribute('data-v', aba);
      el.appendChild(b); b.click(); if (b.parentNode) b.parentNode.removeChild(b);
    } else M.abrir(id, aba);
    window.scrollTo(0, 0);
  }
  function abaDoApp(ids) {
    var a = (G().abas ? G().abas() : []).filter(function (x) { return ids.indexOf(x.id) >= 0; })[0];
    return a ? a.id : ids[0];
  }
  function linha(k, ir, titulo, desc) {
    return '<button type="button" class="kids-lin" data-kn="' + ir + '">' + ico(k) + '<span><b>' + titulo + '</b>' + (desc ? '<small>' + desc + '</small>' : '') + '</span></button>';
  }
  function folha(titulo, corpo) {
    G().abrirModal('<h2 class="g-h2">' + titulo + '</h2><div class="kids-lista">' + corpo + '</div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    var m = $('modal'); if (m) m.setAttribute('data-kids', '');
  }
  function comunicacao() {
    var zap = (window.G2_ATEND && G2_ATEND.pode()) ? 'atendimento' : (window.G2_MSGS && G2_MSGS.pode()) ? 'mensagens' : '';
    folha('Comunicação',
      linha('com', 'sala', 'Mensagem aos pais', 'Em Check-in, na criança presente') +
      linha('avisos', 'inicio', 'Avisos do Kids', 'Recados e escalas do ministério') +
      linha('avisos', 'app:avisos', 'Minhas notificações', 'O que chegou para você') +
      (zap ? linha('com', 'app:' + zap, 'WhatsApp da igreja', 'Conversas e envios') : ''));
  }
  function menuKids() {
    folha('Menu',
      linha('inicio', 'inicio', 'Início') + linha('agenda', 'agenda', 'Agenda e escalas') + linha('sala', 'sala', 'Check-in') +
      linha('criancas', 'criancas', 'Crianças e responsáveis') + linha('com', 'com', 'Comunicação') + linha('equipe', 'equipe', 'Equipe') +
      linha('salas', 'salas', 'Salas') + linha('mais', 'mais', 'Mais do Kids', 'Funções, indisponibilidade, vaquinha e ajustes') +
      linha('conta', 'conta', 'Minha conta', 'Meus dados, senha, sincronizar e sair'));
  }
  function ir(v) {
    if (v === 'com') return comunicacao();
    if (v === 'menu') return menuKids();
    G().fechar && G().fechar();
    if (v === 'conta') { var u = $('g2-ubtn'); if (u) u.click(); return; }   // o menu das iniciais (sem "Configurações" do 2Gather)
    if (v.indexOf('app:') === 0) { var id = v.slice(4); if (G().irAba) G().irAba(id === 'avisos' ? abaDoApp(['avisos', 'alertas']) : id); return; }
    irMin(v);
  }
  document.addEventListener('click', function (e) {
    var b = e.target.closest && e.target.closest('[data-kn]'); if (!b) return;
    e.preventDefault(); ir(b.getAttribute('data-kn'));
  });
  var nav = document.createElement('nav'); nav.id = 'kids-nav'; nav.setAttribute('aria-label', 'Menu do Kids');
  nav.innerHTML = [['inicio', 'Início'], ['agenda', 'Agenda'], ['sala', 'Check-in'], ['com', 'Mensagens'], ['menu', 'Menu']].map(function (a) {
    return '<button type="button" data-kn="' + a[0] + '">' + ico(a[0]) + '<span>' + a[1] + '</span></button>'; }).join('');
  var app = $('s-app'); if (app) app.appendChild(nav);
  var foiKids = false;
  aposMarcar = function (el, sim) {
    if (sim) foiKids = true;
    // "Início" (voltar, logo) nesta porta é o Início do Kids, não o do 2Gather
    else if (foiKids && idKids() && G().inicio && String(cfg().aba || '') === G().inicio()) setTimeout(function () { if (String(cfg().aba || '') === G().inicio()) irMin('inicio'); }, 0);
    if (idKids()) H.setAttribute('data-kids-nav', ''); else H.removeAttribute('data-kids-nav');   // sem Kids, fica o menu do 2Gather
    if (sim) H.setAttribute('data-kids-tela', ''); else H.removeAttribute('data-kids-tela');
    var S = window.G2_MIN && G2_MIN._s, aba = sim && S ? S.aba : '';
    Array.prototype.forEach.call(nav.children, function (b) {
      var sel = b.getAttribute('data-kn') === aba; if (sel !== b.classList.contains('on')) b.classList.toggle('on', sel);
    });
    if (!sim || aba !== 'inicio' || el.querySelector('#kids-home')) return;
    var tabs = el.querySelector('.mn-tabs'); if (!tabs) return;
    tabs.insertAdjacentHTML('afterend', '<div id="kids-home">' +
      '<div class="kids-hero"><b>Check-in de hoje</b><span>Receber as crianças e entregar aos responsáveis</span><button type="button" class="g-btn" data-kn="sala">Fazer check-in</button></div>' +
      '<div class="kids-atalhos">' + [['agenda', 'Agenda'], ['com', 'Comunicação'], ['criancas', 'Crianças'], ['equipe', 'Equipe']].map(function (a) {
        return '<button type="button" data-kn="' + a[0] + '">' + ico(a[0]) + a[1] + '</button>'; }).join('') + '</div></div>');
  };
  marcar();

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
    if (!kids.length) { try { sessionStorage.setItem('g2SemKids', '1'); } catch (e) { /* ok */ } return concluir(ops); }   // LIC-MENU-1: sem volta automática para cá
    try { sessionStorage.removeItem('g2SemKids'); } catch (e) { /* ok */ }
    concluir(function () { M.abrir(kids[0].id, 'inicio'); });
  }
  if (H.hasAttribute('data-kids-sessao')) setTimeout(function () { if (!feito && !desde) fecharAbertura(); }, LIMITE_MS);
  setInterval(passo, 120);
  passo();
})();
