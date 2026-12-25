/* 2Gather v39 · PUSH-1 · registra este aparelho para receber os avisos com o app fechado.
   Só age com a permissão de notificações já concedida (o pedido continua no botão "Ativar" dos Avisos).
   Sair = remove o registro de todos os aparelhos; a saída por inatividade mantém o aviso chegando. */
(function () {
  'use strict';
  var feito = '', ocupado = false, falhouEm = 0;
  function ponte() { return window.__gcLV; }
  function suportado() { return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window; }
  function bytes(b64) {
    var s = atob((b64 + '==='.slice((b64.length + 3) % 4)).replace(/-/g, '+').replace(/_/g, '/')), a = new Uint8Array(s.length), i;
    for (i = 0; i < s.length; i++) a[i] = s.charCodeAt(i);
    return a;
  }
  function mesma(sub, chave) {
    var k = sub.options && sub.options.applicationServerKey;
    if (!k) return true;
    var a = new Uint8Array(k), b = bytes(chave);
    return a.length === b.length && a.every(function (v, i) { return v === b[i]; });
  }
  function registrar() {
    var p = ponte();
    if (ocupado || Date.now() - falhouEm < 60000 || !p || !suportado() || Notification.permission !== 'granted') return;
    var cfg = p.cfg();
    if (!cfg || cfg.token !== 'supabase-v39') { feito = ''; return; }
    var quem = JSON.stringify(cfg.usuario || {});
    if (feito === quem) return;
    ocupado = true;
    var chave;
    p.v39RpcApp('v39_push_public_key', {}).then(function (k) {
      chave = k;
      if (!chave) return null;                       // servidor ainda sem chave: tenta de novo depois
      return navigator.serviceWorker.ready.then(function (reg) {
        return reg.pushManager.getSubscription().then(function (s) {
          if (s && !mesma(s, chave)) return s.unsubscribe().then(function () { return null; });
          return s;
        }).then(function (s) { return s || reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(chave) }); });
      });
    }).then(function (s) {
      if (!s) return;
      var j = s.toJSON();
      return p.v39RpcApp('v39_push_register', { p_endpoint: j.endpoint, p_p256dh: j.keys.p256dh, p_auth: j.keys.auth, p_user_agent: navigator.userAgent })
        .then(function () { feito = quem; });
    }).catch(function (e) { falhouEm = Date.now(); console.warn('[2Gather] push', (e && e.message) || e); })
      .then(function () { ocupado = false; });
  }
  /* Convite a cada abertura do app (e ao voltar depois de 10 min), até a pessoa ativar. */
  var dispensado = false, ultimo = 0, saiuEm = 0;   // PUSH-2: só o toque num botão dispensa; janela fechada por outra tela volta em 1 min
  function convidar() {
    var p = ponte();
    if (dispensado || !p || Date.now() - ultimo < 60000) return;
    var cfg = p.cfg();
    if (!cfg || cfg.token !== 'supabase-v39') return;
    if ('Notification' in window && Notification.permission === 'granted') return;
    var m = document.getElementById('modal');
    if (!m || m.classList.contains('on') || document.visibilityState !== 'visible') return;   // não cobre outra janela
    var ua = navigator.userAgent, ios = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
    var instalado = window.navigator.standalone === true || (window.matchMedia && matchMedia('(display-mode: standalone)').matches);
    var texto, botao = false;
    if (ios && !instalado) texto = 'No iPhone, os avisos só chegam com o app na tela de início: no Safari, toque em <b>Compartilhar</b> e em <b>Adicionar à Tela de Início</b>. Depois abra o 2Gather pelo novo ícone e ative.';
    else if (!suportado()) texto = 'Este navegador não recebe avisos. Abra o 2Gather pelo <b>Chrome</b> (Android) ou pelo ícone instalado (iPhone).';
    else if (Notification.permission === 'denied') texto = 'As notificações do 2Gather estão <b>bloqueadas</b> neste aparelho. Abra as configurações do navegador (ou do app), entre em <b>Notificações</b> e permita o 2Gather.';
    else { texto = 'Ative para receber escalas, Lar de Vida e comunicados mesmo com o app fechado.'; botao = true; }
    ultimo = Date.now();
    p.abrirModal('<h2>Ativar notificações</h2><p style="margin:8px 0 18px">' + texto + '</p>' +
      (botao ? '<button type="button" class="g-btn g-btn--primary" id="push-sim">Ativar notificações</button> ' : '') +
      '<button type="button" class="g-btn g-btn--secondary" id="push-nao">' + (botao ? 'Agora não' : 'Entendi') + '</button>');
    var nao = document.getElementById('push-nao'), sim = document.getElementById('push-sim');
    if (nao) nao.addEventListener('click', function () { dispensado = true; p.fechar(); });
    if (sim) sim.addEventListener('click', function () {
      dispensado = true;
      Notification.requestPermission().then(function (r) {
        p.fechar();
        if (r === 'granted') { feito = ''; registrar(); p.toast('Notificações ativadas ✓'); }
        p.render();
      });
    });
  }
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState !== 'visible') { saiuEm = Date.now(); return; }
    if (saiuEm && Date.now() - saiuEm > 600000) { dispensado = false; ultimo = 0; }
    registrar();
  });
  setInterval(convidar, 4000);

  window.g2Push = {
    ativo: function () { return !!feito; },
    registrar: function () { feito = ''; registrar(); },
    sair: function () {
      var p = ponte();
      feito = ''; dispensado = false; ultimo = 0;
      if (!p) return Promise.resolve();
      return Promise.resolve(p.v39RpcApp('v39_push_remove', { p_endpoint: null, p_motivo: 'saiu do app' })).catch(function () {});
    }
  };
  setInterval(registrar, 3000);   // PUSH-4: registra logo após o login (sair cedo deixava o aparelho sem registro)
  console.log('[2Gather] push PUSH-4');
})();
