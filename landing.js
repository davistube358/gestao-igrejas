/* 2Gather · página de apresentação (LANDING-1)
   - CONTATO: preencha para mostrar os botões "Quero conhecer" e "Contato". Vazio = botões escondidos.
     whatsapp: só números com DDI e DDD (ex.: '5516999999999'). email: endereço completo.
     Se os dois estiverem preenchidos, o WhatsApp tem preferência.
   - Limpeza: até 01/12/2026 o app ficou na raiz do site, com service worker de escopo "/". Ele ficaria
     controlando esta página e o /app/. Aqui ele é removido; o service worker do app (escopo /app/) não é tocado. */
(function () {
  'use strict';
  var CONTATO = { whatsapp: '', email: 'contato@2gather.app.br' };   // canal de contato comercial do 2Gather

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
    Array.prototype.forEach.call(document.querySelectorAll('.js-contato-rodape'), function (el) { el.classList.remove('esconder'); });
    Array.prototype.forEach.call(document.querySelectorAll('.js-sem-contato'), function (el) { el.classList.add('esconder'); });
  }

  if ('serviceWorker' in navigator && navigator.serviceWorker.getRegistrations) {
    var raiz = location.origin + '/';
    navigator.serviceWorker.getRegistrations().then(function (regs) {
      regs.forEach(function (r) { if (r.scope === raiz) r.unregister(); });
    }).catch(function () {});
  }
})();
