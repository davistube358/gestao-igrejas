/* 2Gather Kids: movimento da página. Sem JavaScript, todo o conteúdo continua visível. */
(function () {
  'use strict';
  var calmo = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var todos = function (s) { return Array.prototype.slice.call(document.querySelectorAll(s)); };
  var abas = todos('.k-aba'), telas = todos('.k-pilha img'), caixa = document.querySelector('.k-abas');
  var atual = 0, relogio = null, manual = false, visivel = false;

  function mostrar(i) {
    atual = i;
    abas.forEach(function (a, n) { a.classList.toggle('ativa', n === i); a.setAttribute('aria-pressed', n === i ? 'true' : 'false'); });
    telas.forEach(function (t, n) { t.classList.toggle('ativa', n === i); });
  }
  /* troca sozinha enquanto a seção está na tela; um toque passa o controle para a pessoa */
  function tocar() {
    clearInterval(relogio);
    /* no celular a tela abre dentro do cartão: sem troca automática, para a página não pular */
    var rodar = visivel && !manual && !calmo && window.innerWidth > 640;
    caixa.classList.toggle('k-rodando', rodar);
    if (rodar) relogio = setInterval(function () { mostrar((atual + 1) % abas.length); }, 6000);
  }
  telas.forEach(function (t) { t.loading = 'eager'; });
  abas.forEach(function (a, n) { a.addEventListener('click', function () { manual = true; mostrar(n); tocar(); if (window.innerWidth <= 640) setTimeout(function () { a.scrollIntoView({ block: 'start', behavior: 'auto' }); }, 450); }); });

  var barra = document.querySelector('.k-barra'), linha = document.querySelector('.k-progresso');
  function rolar() {
    var max = document.documentElement.scrollHeight - window.innerHeight;
    linha.style.transform = 'scaleX(' + (max > 0 ? window.scrollY / max : 0) + ')';
    barra.classList.toggle('on', window.scrollY > 600);
  }
  window.addEventListener('scroll', rolar, { passive: true });
  rolar();

  if (!('IntersectionObserver' in window)) return;
  new IntersectionObserver(function (e) { visivel = e[0].isIntersecting; tocar(); }, { threshold: 0.2 }).observe(caixa);
  if (calmo) return;
  var obs = new IntersectionObserver(function (itens) {
    itens.forEach(function (i) {
      if (i.isIntersecting) { i.target.classList.remove('k-espera'); obs.unobserve(i.target); }
    });
  }, { threshold: 0.15 });
  todos('.k-anima').forEach(function (el) {
    if (el.getBoundingClientRect().top > window.innerHeight) { el.classList.add('k-espera'); obs.observe(el); }
  });
})();

// contato: o formulário abre o WhatsApp ou o e-mail de quem escreve; nada é guardado no site
(function () {
  'use strict';
  var form = document.getElementById('contato');
  if (!form) return;
  var erro = form.querySelector('.k-erro');
  Array.prototype.forEach.call(document.querySelectorAll('[data-plano]'), function (a) {
    a.addEventListener('click', function () { form.plano.value = a.getAttribute('data-plano'); });
  });
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    var nome = form.elements.nome.value.trim(), igreja = form.elements.igreja.value.trim(), msg = form.elements.msg.value.trim();
    erro.hidden = !!(nome && igreja);
    if (!nome || !igreja) { form.elements[nome ? 'igreja' : 'nome'].focus(); return; }
    var texto = 'Olá! Quero saber mais sobre o 2Gather Kids.\nNome: ' + nome + '\nIgreja e cidade: ' + igreja +
      '\nPlano: ' + form.elements.plano.value + (msg ? '\nMensagem: ' + msg : '');
    if (e.submitter && e.submitter.value === 'email') {
      location.href = 'mailto:contato@2gather.app.br?subject=' + encodeURIComponent('Quero saber mais sobre o 2Gather Kids') + '&body=' + encodeURIComponent(texto);
    } else {
      window.open('https://wa.me/5516997347822?text=' + encodeURIComponent(texto), '_blank', 'noopener');
    }
  });
  var barra = document.querySelector('.k-barra');
  if (barra && window.IntersectionObserver) {
    new IntersectionObserver(function (v) { barra.classList.toggle('fora', v[0].isIntersecting); }).observe(form);
  }
}());
