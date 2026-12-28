/* 2Gather v39 · links que chegam por e-mail (SENHA-2 / EMAIL-1)
   - "Definir nova senha" (recuperação) e "Confirmar e-mail" (cadastro).
   - Aceita os três formatos de link do Supabase Auth:
       ?token_hash=...&type=recovery|signup|email   (modelo de e-mail recomendado; funciona em qualquer aparelho)
       #access_token=...&refresh_token=...&type=...  (link padrão do Supabase, fluxo implícito)
       ?code=...                                     (fluxo PKCE)
   - SENHA-2: antes o link caía na tela de login sem o campo de senha. O endereço era lido só no DOMContentLoaded,
     e o cliente do Supabase (detectSessionInUrl) já podia ter consumido e apagado o #access_token. Agora o endereço é
     lido assim que este arquivo carrega (antes do app.js), os tokens saem da barra de endereço na hora, e o evento
     PASSWORD_RECOVERY do Supabase também abre a tela. */
(function () {
  'use strict';
  var V = window.G2_V39 = window.G2_V39 || {};
  var H0 = new URLSearchParams((location.hash || '').replace(/^#/, ''));
  var Q0 = new URLSearchParams(location.search || '');
  var P = {
    type: H0.get('type') || Q0.get('type') || '',
    access_token: H0.get('access_token') || '',
    refresh_token: H0.get('refresh_token') || '',
    token_hash: Q0.get('token_hash') || H0.get('token_hash') || '',
    code: Q0.get('code') || '',
    error: H0.get('error_description') || H0.get('error') || Q0.get('error_description') || Q0.get('error') || ''
  };
  var TEM = !!(P.error || P.access_token || P.token_hash || P.code);
  var aberto = false, K_LINK = 'g2_link_email', K_PRE = 'g2_login_prefill';
  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  // SENHA-3: depois de trocar a senha, o campo de usuário do login já vem preenchido (vale 10 min, uma vez só)
  (function preencher() {
    var g = null;
    try { g = JSON.parse(sessionStorage.getItem(K_PRE) || 'null'); } catch (e) { /* ok */ }
    if (!g || !g.u || Date.now() - (+g.em || 0) > 10 * 60 * 1000) { try { sessionStorage.removeItem(K_PRE); } catch (e) { /* ok */ } return; }
    var n = 0, t = setInterval(function () {
      var i = document.getElementById('l-usuario'); n++;
      if (i) {
        clearInterval(t);
        if (!i.value) i.value = g.u;
        try { sessionStorage.removeItem(K_PRE); } catch (e) { /* ok */ }
        var s = document.getElementById('l-senha') || document.querySelector('#l-usuario ~ input[type=password], input[type=password]');
        if (s) { try { s.focus(); } catch (e) { /* ok */ } }
      } else if (n > 60) clearInterval(t);
    }, 250);
  })();
  // LOGIN-GOOGLE-1: volta do "Entrar com Google" (marca gravada pelo app_v39_google.js antes de ir ao Google, vale 10 min).
  //   Não é link de e-mail: o código/tokens vão para window.G2_GOOGLE_RETORNO e o app_v39_google.js conclui o login.
  try {
    var gm = JSON.parse(localStorage.getItem('g2_google_ida') || 'null');
    if (gm && Date.now() - (+gm.em || 0) < 10 * 60 * 1000 && !P.token_hash && P.type !== 'recovery' && (P.code || P.access_token || P.error)) {
      window.G2_GOOGLE_RETORNO = P; TEM = false;
      var q0 = new URLSearchParams(location.search || '');
      ['code', 'error', 'error_code', 'error_description', 'state'].forEach(function (k) { q0.delete(k); });
      var qs0 = q0.toString();
      try { history.replaceState(null, document.title, location.pathname + (qs0 ? '?' + qs0 : '')); } catch (e) { /* sem history */ }
    }
  } catch (e) { /* sem localStorage: segue como link de e-mail */ }
  // O link fica guardado na sessão até ser usado: no 1º acesso (ou numa atualização) o service worker assume a página e o
  // app recarrega; sem isso o token, já tirado da barra de endereço, se perderia.
  try {
    if (TEM) sessionStorage.setItem(K_LINK, JSON.stringify({ p: P, em: Date.now() }));
    else {
      var g = JSON.parse(sessionStorage.getItem(K_LINK) || 'null');
      if (g && g.p && Date.now() - (+g.em || 0) < 10 * 60 * 1000) { P = g.p; TEM = true; } else sessionStorage.removeItem(K_LINK);
    }
  } catch (e) { /* sem sessionStorage: segue só com o endereço */ }
  if (TEM) window.G2_LINK_EMAIL_ATIVO = true;   // app.js não recarrega a página (troca do service worker) enquanto isso
  function consumir() { try { sessionStorage.removeItem(K_LINK); } catch (e) { /* ok */ } }

  // tira tokens e códigos da barra de endereço e do histórico (o resto da query, ex.: ?igreja=, fica)
  if (TEM) {
    var q = new URLSearchParams(location.search || '');
    ['token_hash', 'type', 'code', 'error', 'error_code', 'error_description'].forEach(function (k) { q.delete(k); });
    var qs = q.toString();
    try { history.replaceState(null, document.title, location.pathname + (qs ? '?' + qs : '')); } catch (e) { /* sem history */ }
  }

  var CSS_OV = 'position:fixed;inset:0;z-index:99999;background:var(--g-cloud);display:flex;align-items:center;justify-content:center;padding:20px;font-family:var(--g-font-ui)';
  var CSS_BOX = 'width:min(460px,100%);background:var(--g-surface);border-radius:24px;padding:28px;box-shadow:var(--g-shadow-lg)';
  var CSS_IN = 'box-sizing:border-box;width:100%;padding:14px;border:1px solid var(--g-line);border-radius:12px;margin-bottom:16px;font-size:16px';
  var CSS_BTN = 'width:100%;padding:14px;border:0;border-radius:12px;background:var(--pri);color:var(--g-on-ink);font-weight:800;cursor:pointer;font-size:15px';

  function overlay(html) {
    var o = document.getElementById('v39-recovery-overlay');
    if (!o) { o = document.createElement('div'); o.id = 'v39-recovery-overlay'; o.style.cssText = CSS_OV; document.body.appendChild(o); }
    o.innerHTML = '<div style="' + CSS_BOX + '">' + html + '</div>';
    return o;
  }
  function fechar() { var o = document.getElementById('v39-recovery-overlay'); if (o) o.remove(); window.G2_LINK_EMAIL_ATIVO = false; }
  function aviso(titulo, texto, cor) {
    var o = overlay('<h2 style="margin:0 0 10px">' + titulo + '</h2><p style="margin:0 0 22px;color:' + (cor || 'var(--g-muted)') + ';line-height:1.5">' + texto + '</p>' +
      '<button type="button" id="v39-rec-login" style="' + CSS_BTN + '">Ir para o login</button>');
    o.querySelector('#v39-rec-login').addEventListener('click', function () { fechar(); location.replace(location.pathname + location.search); });
  }
  async function cliente() {
    if (!V.init) throw new Error('Inicialização do Supabase indisponível.');
    if (!V.ready || !V.client) { var r = await V.init(); if (r && r.error) throw r.error; }
    return V.client;
  }
  async function sair(client) { try { await client.auth.signOut({ scope: 'local' }); } catch (e) { /* já sem sessão */ } }

  function formSenha(client) {
    if (aberto) return; aberto = true;
    var o = overlay('<form id="v39-recovery-form"><h2 style="margin:0 0 8px">Definir nova senha</h2>' +
      '<p style="margin:0 0 22px;color:var(--g-muted)">O link foi validado. Digite e confirme a nova senha.</p>' +
      '<label style="display:block;font-weight:700;margin-bottom:6px" for="v39-new-password">Nova senha</label>' +
      '<input id="v39-new-password" type="password" autocomplete="new-password" required minlength="8" style="' + CSS_IN + '">' +
      '<label style="display:block;font-weight:700;margin-bottom:6px" for="v39-confirm-password">Confirmar nova senha</label>' +
      '<input id="v39-confirm-password" type="password" autocomplete="new-password" required minlength="8" style="' + CSS_IN + '">' +
      '<div id="v39-recovery-msg" role="status" style="min-height:22px;color:var(--g-danger);margin-bottom:10px"></div>' +
      '<button id="v39-recovery-submit" type="submit" style="' + CSS_BTN + '">Salvar nova senha</button></form>');
    var form = o.querySelector('form'), msg = o.querySelector('#v39-recovery-msg'), btn = o.querySelector('#v39-recovery-submit');
    setTimeout(function () { var i = o.querySelector('#v39-new-password'); if (i) i.focus(); }, 50);
    form.addEventListener('submit', async function (e) {
      e.preventDefault(); msg.textContent = '';
      var a = o.querySelector('#v39-new-password').value, b = o.querySelector('#v39-confirm-password').value;
      if (a.length < 8) { msg.textContent = 'Use pelo menos 8 caracteres.'; return; }
      if (a !== b) { msg.textContent = 'As senhas não coincidem.'; return; }
      btn.disabled = true; btn.textContent = 'Salvando...';
      try {
        var ur = await client.auth.updateUser({ password: a });
        if (ur.error) throw ur.error;
        // SENHA-3: guarda o e-mail para preencher o campo do login depois do logout (o login aceita usuário ou e-mail)
        var em = (ur.data && ur.data.user && ur.data.user.email) || '';
        try { if (em) sessionStorage.setItem(K_PRE, JSON.stringify({ u: em, em: Date.now() })); } catch (e2) { /* sem sessionStorage */ }
        await sair(client);
        // LOGIN-AVISO-4: senha nova libera o acesso no servidor; some também o contador guardado neste aparelho
        try { if (window.g2LimparAvisosLogin) window.g2LimparAvisosLogin(); else localStorage.removeItem('g2_login_bloqueio'); } catch (e3) { /* ok */ }
        aviso('Senha alterada ✓', 'Pronto, a sua senha nova foi salva. Por segurança você saiu da conta: toque em “Ir para o login” e entre com ' +
          (em ? 'o e-mail <b>' + esc(em) + '</b> (ou o seu usuário)' : 'o seu usuário') + ' e a senha nova.', 'var(--g-success)');
      } catch (err) {
        console.error('[2Gather][senha]', err);
        var t = String((err && err.message) || '');
        msg.textContent = /same|different|igual/i.test(t) ? 'A senha nova precisa ser diferente da anterior.' :
          /weak|short|fraca/i.test(t) ? 'Senha fraca: use letras e números.' : 'Não foi possível salvar. Peça outro link em "Esqueci a senha".';
        btn.disabled = false; btn.textContent = 'Salvar nova senha';
      }
    });
  }
  async function confirmado(client) {
    await sair(client);
    aviso('E-mail confirmado ✓', 'Obrigado! Agora a liderança da igreja vai analisar o seu cadastro. Quando o acesso for liberado, você recebe um e-mail e já pode entrar com o usuário e a senha que criou.', 'var(--g-success)');
  }

  async function iniciar() {
    // fallback: o próprio Supabase avisa quando a sessão veio de um link de recuperação
    try {
      var cl0 = await cliente();
      cl0.auth.onAuthStateChange(function (ev) { if (ev === 'PASSWORD_RECOVERY') formSenha(cl0); });
    } catch (e) { /* sem cliente: segue */ }
    if (!TEM) return;
    consumir();   // daqui em diante o token é usado uma vez só
    if (P.error) {
      aviso('Link inválido ou expirado', 'Este link não vale mais. Na tela de login, toque em "Esqueci a senha ou o usuário" para receber outro, ou entre normalmente se já confirmou.', 'var(--g-danger)');
      return;
    }
    var tipo = P.type;
    try {
      var client = await cliente();
      if (P.token_hash) {
        var t = (tipo === 'recovery' || tipo === 'signup' || tipo === 'email' || tipo === 'invite' || tipo === 'email_change') ? tipo : 'email';
        var vr = await client.auth.verifyOtp({ token_hash: P.token_hash, type: t });
        if (vr.error) throw vr.error;
      } else if (P.access_token && P.refresh_token) {
        var sr = await client.auth.setSession({ access_token: P.access_token, refresh_token: P.refresh_token });
        if (sr.error) throw sr.error;
      } else if (P.code) {
        var xr = await client.auth.exchangeCodeForSession(P.code);
        if (xr.error) throw xr.error;
      }
      if (tipo === 'recovery') return formSenha(client);
      if (tipo === 'signup' || tipo === 'email' || tipo === 'invite') return confirmado(client);
      // ?code= sem tipo: se o Supabase marcou como recuperação, o evento já abriu o formulário
      setTimeout(function () { if (!aberto) confirmado(client); }, 400);
    } catch (err) {
      console.error('[2Gather][link do e-mail]', err);
      aviso('Link inválido ou expirado', 'Este link não vale mais ou já foi usado. Na tela de login, toque em "Esqueci a senha ou o usuário" para receber outro. Se era a confirmação do cadastro, tente entrar: o app oferece reenviar o e-mail.', 'var(--g-danger)');
    }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', iniciar, { once: true }); else iniciar();
})();
