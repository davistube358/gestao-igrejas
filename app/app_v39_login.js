/* 2Gather v39 · Tela de entrada em duas etapas, com fotos · LOGIN-IOS-1 (Diogo 18/12/2026)
   - Etapa 1: Continuar com o Google / Continuar com e-mail / Criar conta. Etapa 2 (e-mail): usuário, senha, Entrar,
     Esqueci a senha ou o usuário e, só quando o aparelho aceita, a linha do Face ID com interruptor.
   - Não muda regra nenhuma: os ids e os botões do login (b-entrar, l-usuario, l-senha, l-erro, b-esqueci, b-ir-cadastro,
     b-politica) são os mesmos e continuam ligados pelo app.js. Google e Face ID são montados pelos módulos próprios.
   - As 3 fotos de fundo se alternam a cada 6 s (parado com prefers-reduced-motion ou #estatico na URL).
   Carregar DEPOIS do app.js, app_v39_google.js e app_v39_passkey.js. */
(function () {
  'use strict';
  var sec = document.getElementById('s-login');
  if (!sec || !sec.classList.contains('lg-ios')) return;
  function $(id) { return document.getElementById(id); }
  var K_FACE = 'g2_faceid_pref', K_ULT = 'g2_ultimo';
  var inicio = $('lg-inicio'), email = $('lg-email');
  if (!inicio || !email || !$('b-lg-email') || !$('b-entrar')) return;   // tela trocada pela mensagem "Abra pelo endereço oficial" (app.js)
  function lsGet(k) { try { return localStorage.getItem(k) || ''; } catch (e) { return ''; } }
  function lsSet(k, v) { try { localStorage.setItem(k, v); } catch (e) { /* ok */ } }

  /* ── etapas ── */
  function passo(qual, foco) {
    var mail = qual === 'email';
    sec.setAttribute('data-passo', mail ? 'email' : 'inicio');
    inicio.classList.toggle('hide', mail);
    email.classList.toggle('hide', !mail);
    if (mail && foco !== false) {
      var u = $('l-usuario'); if (u && !u.value) { try { u.focus({ preventScroll: true }); } catch (e) { /* ok */ } }
      var f = $('lg-face'), b = $('b-passkey-login');
      if (f && !f.classList.contains('hide') && lsGet(K_FACE) === '1' && b && !b.disabled) b.click();   // interruptor ligado: pede o Face ID ao abrir
    }
    espelharErro();
  }
  $('b-lg-email').addEventListener('click', function () { passo('email'); });
  $('b-lg-volta').addEventListener('click', function () { var e = $('l-erro'); if (e) { e.textContent = ''; e.classList.add('hide'); } passo('inicio'); });
  $('b-entrar').addEventListener('click', function () { sec._tentouSenha = true; }, true);

  /* erro do login (Google, Face ID, senha): aparece também na etapa 1, para ninguém ficar sem resposta */
  function espelharErro() {
    var er = $('l-erro'), ini = $('lg-erro-ini');
    var msg = er && !er.classList.contains('hide') ? (er.textContent || '').trim() : '';
    var naInicio = sec.getAttribute('data-passo') !== 'email';
    if (msg && naInicio) {
      if (!ini) {
        ini = document.createElement('div'); ini.id = 'lg-erro-ini'; ini.className = 'lg-erro'; ini.setAttribute('role', 'alert');
        var slot = $('lg-google-slot'); slot.parentNode.insertBefore(ini, slot);
      }
      ini.textContent = msg; ini.classList.remove('hide');
    } else if (ini) ini.classList.add('hide');
  }
  if (window.MutationObserver) {
    new MutationObserver(espelharErro).observe($('l-erro'), { attributes: true, attributeFilter: ['class'], childList: true, characterData: true, subtree: true });
    /* a tela volta sempre pela etapa 1; se a pessoa acabou de entrar com a senha, guarda como último acesso */
    new MutationObserver(function () {
      var aberta = !sec.classList.contains('hide');
      if (aberta) { if (sec._viu !== true) { sec._viu = true; passo('inicio', false); fotos(true); } }
      else { if (sec._viu === true) { sec._viu = false; fotos(false); } if (sec._tentouSenha) { sec._tentouSenha = false; lsSet(K_ULT, 'email'); } }
    }).observe(sec, { attributes: true, attributeFilter: ['class'] });
  }
  if (!sec.classList.contains('hide')) { sec._viu = true; }

  /* ── Face ID: o interruptor guarda se este aparelho já abre pedindo o Face ID ── */
  var sw = $('lg-face-sw');
  function pintarSw() { sw.setAttribute('aria-checked', lsGet(K_FACE) === '1' ? 'true' : 'false'); }
  sw.addEventListener('click', function () { lsSet(K_FACE, lsGet(K_FACE) === '1' ? '0' : '1'); pintarSw(); });
  pintarSw();

  /* ── fotos de fundo ── */
  var fs = sec.querySelectorAll('.lg-f'), at = 0, tm = null, parado = /estatico/.test(location.hash) || (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);
  var carregou = false;
  function carregar() {   // as fotos 2 a 5 só descem depois que a 1ª já está na tela
    if (carregou) return; carregou = true;
    for (var i = 1; i < fs.length; i++) fs[i].style.backgroundImage = 'url(img/login-' + (i + 1) + '.jpg?v=F2)';
  }
  function trocar() { fs[at].classList.remove('on'); at = (at + 1) % fs.length; fs[at].classList.add('on'); }
  function fotos(liga) {
    if (tm) { clearInterval(tm); tm = null; }
    if (!liga || parado) return;
    carregar(); tm = setInterval(trocar, 6000);
  }
  if (!sec.classList.contains('hide')) setTimeout(function () { fotos(true); }, 1200);
  document.addEventListener('visibilitychange', function () { if (document.hidden) fotos(false); else if (!sec.classList.contains('hide')) fotos(true); });
  console.info('[2Gather] login LOGIN-IOS-1');
})();
