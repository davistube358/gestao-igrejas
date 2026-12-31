/* 2Gather · página de apresentação (LANDING-1)
   - CONTATO: preencha para mostrar os botões "Quero conhecer" e "Contato". Vazio = botões escondidos.
     whatsapp: só números com DDI e DDD (ex.: '5516999999999'). email: endereço completo.
     Se os dois estiverem preenchidos, o WhatsApp tem preferência.
   - Limpeza: até 01/12/2026 o app ficou na raiz do site, com service worker de escopo "/". Ele ficaria
     controlando esta página e o /app/. Aqui ele é removido; o service worker do app (escopo /app/) não é tocado. */
(function () {
  'use strict';
  var CONTATO = { whatsapp: '5516997347822', email: 'contato@2gather.app.br' };   // canal de contato comercial do 2Gather

  var ano = document.getElementById('ano');
  if (ano) ano.textContent = String(new Date().getFullYear());

  // no celular em pé entra a versão vertical do vídeo (textos maiores); nada é baixado antes do play
  var video = document.getElementById('s-video-app');
  if (video && window.matchMedia && window.matchMedia('(max-width:767px) and (orientation:portrait)').matches) {
    video.classList.add('s-em-pe');
    video.width = 1080;
    video.height = 1920;
    video.poster = 'video/capa-vertical.jpg';
    video.src = 'video/2gather-vertical.mp4';
  }


  var link = '';
  if (/^\d{12,13}$/.test(CONTATO.whatsapp)) {
    link = 'https://wa.me/' + CONTATO.whatsapp + '?text=' + encodeURIComponent('Olá! Quero conhecer o 2Gather para a minha igreja.');
  } else if (/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(CONTATO.email)) {
    link = 'mailto:' + CONTATO.email + '?subject=' + encodeURIComponent('Quero conhecer o 2Gather');
  }
  if (link) {
    Array.prototype.forEach.call(document.querySelectorAll('.js-contato'), function (a) {
      a.href = link;
      if (/^https:/.test(link)) { a.target = '_blank'; a.rel = 'noopener'; }
      a.classList.remove('esconder');
    });
    Array.prototype.forEach.call(document.querySelectorAll('.js-sem-contato'), function (el) { el.classList.add('esconder'); });
  }

  var calmo = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  var cada = function (lista, fn) { Array.prototype.forEach.call(lista, fn); };

  // vitrine em leque: a tela do meio avança, as outras recuam. Setas, toque na tela de trás, arrastar e pausa
  var vit = document.getElementById('s-vitrine');
  if (vit) {
    var cards = vit.querySelectorAll('.s-card'), n = cards.length, at = 0, parado = calmo, visivel = true, relogio = 0;
    var legT = document.getElementById('s-leg-t'), legD = document.getElementById('s-leg-d'), pausa = document.getElementById('s-pausa');
    var mostrar = function (k) {
      at = (k + n) % n;
      var meio = Math.floor(n / 2);
      cada(cards, function (c, i) {
        var p = ((i - at + n + meio) % n) - meio, d = Math.abs(p);
        c.style.setProperty('--p', p);
        c.style.setProperty('--a', d);
        c.style.zIndex = String(4 - d);
        c.classList.toggle('s-ativo', d === 0);
        c.classList.toggle('s-perto', d > 0 && d <= 2);
      });
      legT.textContent = cards[at].getAttribute('data-t');
      legD.textContent = cards[at].getAttribute('data-d');
    };
    var andar = function () {
      clearInterval(relogio);
      relogio = setInterval(function () { if (!parado && visivel && !document.hidden) mostrar(at + 1); }, 3200);
    };
    var ir = function (k) { mostrar(k); andar(); };
    cada(cards, function (c, i) { c.addEventListener('click', function () { if (i !== at) ir(i); }); });
    document.getElementById('s-ant').addEventListener('click', function () { ir(at - 1); });
    document.getElementById('s-prox').addEventListener('click', function () { ir(at + 1); });
    pausa.addEventListener('click', function () {
      parado = !parado;
      pausa.setAttribute('aria-label', parado ? 'Voltar a passar as telas' : 'Pausar as telas');
      pausa.firstElementChild.innerHTML = parado ? '<path d="M8 5l11 7-11 7z"/>' : '<path d="M9 6v12M15 6v12"/>';
    });
    var x0 = null;
    vit.addEventListener('touchstart', function (e) { x0 = e.touches[0].clientX; }, { passive: true });
    vit.addEventListener('touchend', function (e) {
      if (x0 === null) return;
      var dx = e.changedTouches[0].clientX - x0; x0 = null;
      if (Math.abs(dx) > 40) ir(at + (dx < 0 ? 1 : -1));
    }, { passive: true });
    document.getElementById('s-ant').hidden = false;
    document.getElementById('s-prox').hidden = false;
    pausa.hidden = calmo;
    if ('IntersectionObserver' in window) new IntersectionObserver(function (i) { visivel = i[0].isIntersecting; }).observe(vit);
    mostrar(0); andar();
  }

  // ecossistema em abas: a barra enche e passa para a próxima; ao escolher uma aba, para de passar sozinho
  var eco = document.getElementById('s-eco');
  if (eco) {
    var abas = eco.querySelectorAll('.s-aba'), paineis = eco.querySelectorAll('.s-painel'), lista = eco.querySelector('.s-abas');
    var abrir = function (k) {
      cada(abas, function (a, i) { a.setAttribute('aria-selected', i === k ? 'true' : 'false'); a.tabIndex = i === k ? 0 : -1; });
      cada(paineis, function (p, i) { p.classList.toggle('s-ativo', i === k); });
      if (lista.scrollWidth > lista.clientWidth) lista.scrollLeft = abas[k].offsetLeft - abas[0].offsetLeft - 8;
    };
    var escolher = function (k) { eco.classList.remove('s-auto'); abrir(k); };
    cada(abas, function (a, i) {
      a.addEventListener('click', function () { escolher(i); });
      a.addEventListener('keydown', function (e) {
        var passo = (e.key === 'ArrowDown' || e.key === 'ArrowRight') ? 1 : (e.key === 'ArrowUp' || e.key === 'ArrowLeft') ? -1 : 0;
        if (!passo) return;
        e.preventDefault();
        var k = (i + passo + abas.length) % abas.length; escolher(k); abas[k].focus();
      });
    });
    eco.addEventListener('animationend', function (e) {
      if (e.animationName !== 's-prog') return;
      var k = 0; cada(abas, function (a, i) { if (a.getAttribute('aria-selected') === 'true') k = i; });
      abrir((k + 1) % abas.length);
    });
    var sobre = false, naTela = false;
    var espera = function () { eco.classList.toggle('s-espera', sobre || !naTela); };
    eco.addEventListener('mouseenter', function () { sobre = true; espera(); });
    eco.addEventListener('mouseleave', function () { sobre = false; espera(); });
    if (!calmo && 'IntersectionObserver' in window) {
      new IntersectionObserver(function (i) { naTela = i[0].isIntersecting; espera(); }, { threshold: 0.2 }).observe(eco);
      espera(); eco.classList.add('s-auto');
    }
  }

  // entrada suave dos cartões ao rolar e barra de contato no celular (depois do topo)
  if ('IntersectionObserver' in window) {
    var ver = new IntersectionObserver(function (itens) {
      itens.forEach(function (i) { if (i.isIntersecting) { i.target.classList.add('s-visto'); ver.unobserve(i.target); } });
    }, { threshold: 0.1 });
    Array.prototype.forEach.call(document.querySelectorAll('.s-dif, .s-dores .g-card, .s-kids-telas figure, .s-porta, .s-passos .g-card'), function (el) {
      el.classList.add('s-anima'); ver.observe(el);
    });
    var barra = document.getElementById('s-barra');
    var topo = document.querySelector('.s-hero .s-acoes');
    if (barra && topo) {
      new IntersectionObserver(function (i) { barra.classList.toggle('s-visto', !i[0].isIntersecting && i[0].boundingClientRect.top < 0); }).observe(topo);
    }
  }

  if ('serviceWorker' in navigator && navigator.serviceWorker.getRegistrations) {
    var raiz = location.origin + '/';
    navigator.serviceWorker.getRegistrations().then(function (regs) {
      regs.forEach(function (r) { if (r.scope === raiz) r.unregister(); });
    }).catch(function () {});
  }
})();
