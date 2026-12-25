/* 2Gather v39 · Entrar com Face ID / digital (passkey) · PASSKEY-1 (Diogo 17/12/2026)
   - Login: botão que chama signInWithPasskey (Supabase Auth / WebAuthn). A biometria fica no aparelho; o servidor só
     recebe a chave pública. Depois a Edge "auth" (ação passkeyEntrar) aplica as mesmas travas do login com senha.
   - Depois de entrar com senha ou Google, uma janela pergunta UMA vez por conta (marca em user_metadata) se quer ativar.
   - Meus dados → "Formas de entrar": liga/desliga do Face ID (neste aparelho) e do Google; outros aparelhos num link.
   - Só aparece quando o navegador suporta WebAuthn E o passkey está ligado no projeto (/auth/v1/settings).
   Carregar DEPOIS do app.js e do app_v39_google.js. */
(function () {
  'use strict';
  var V = window.G2_V39 = window.G2_V39 || {};
  var ligado = false, ocupado = false, pronto;
  var TEXTO = 'Entre sem digitar a senha, com o rosto, a digital ou o PIN do aparelho (passkey). A biometria não sai do aparelho e a sua senha continua valendo.';
  function $(id) { return document.getElementById(id); }
  function cfgSb() { var C = window.V39_CONFIG || window.APP_CONFIG || {}; return { url: String(C.supabaseUrl || '').replace(/\/$/, ''), key: C.supabaseAnonKey || '' }; }
  function suporta() { return !!(window.PublicKeyCredential && navigator.credentials && window.isSecureContext); }
  function erroLogin(msg) { var el = $('l-erro'); if (!el) return; el.textContent = msg || ''; el.classList.toggle('hide', !msg); }
  function load(on, txt) { if (typeof window.g2Carregando === 'function') window.g2Carregando(on, txt); }
  function toast(t, ms) { var gc = window.__gc; if (gc && gc.toast) gc.toast(t, ms || 5000); else alert(t); }
  function escH(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }

  async function cliente() {
    if (!V.ready || !V.client) { if (typeof V.init !== 'function') throw new Error('Supabase indisponível.'); var r = await V.init(); if (r && r.error) throw r.error; }
    return V.client;
  }
  async function sairLocal() { try { var cl = await cliente(); await cl.auth.signOut({ scope: 'local' }); } catch (e) { /* já sem sessão */ } }
  function msgErro(e, fazendo) {
    var t = String((e && (e.code || '')) + ' ' + (e && (e.name || '')) + ' ' + (e && (e.message || '')));
    if (/NotAllowedError|ERROR_CEREMONY_ABORTED|AbortError|cancel|timed out/i.test(t)) return '';   // a pessoa fechou a janela do aparelho
    if (/webauthn_credential_exists|previously registered|InvalidStateError/i.test(t)) return 'Este aparelho já está ativado.';
    if (/webauthn_credential_not_found/i.test(t)) return 'Essa chave não vale mais. Entre com a senha e ative de novo.';
    if (/too_many_passkeys/i.test(t)) return 'Você atingiu o limite de aparelhos. Remova um para ativar outro.';
    if (/email_not_confirmed/i.test(t)) return 'Confirme o seu e-mail antes de usar o Face ID / digital.';
    return 'Não foi possível ' + fazendo + ' agora. Entre com a senha e tente de novo.';
  }

  async function entrar(btn) {
    if (ocupado) return;
    ocupado = true; btn.disabled = true; erroLogin('');
    window.G2_LINK_EMAIL_ATIVO = true;   // a troca do service worker não recarrega no meio
    var temSessao = false;
    try {
      var cl = await cliente();
      var sr = await cl.auth.signInWithPasskey();
      if (sr && sr.error) throw sr.error;
      temSessao = true;
      await marcar();   // já usa: não oferecer
      load(true, 'Entrando...');
      var ses = (await cl.auth.getSession()).data.session;
      if (!ses || !ses.access_token) throw new Error('sem sessão');
      var s = cfgSb();
      var res = await fetch(s.url + '/functions/v1/auth', {
        method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
        headers: { 'Content-Type': 'application/json', apikey: s.key, Authorization: 'Bearer ' + ses.access_token },
        body: JSON.stringify({ acao: 'passkeyEntrar' })
      });
      var j = {}; try { j = await res.json(); } catch (x) { /* ok */ }
      if (!res.ok || !j.ok || !j.usuario || typeof window.g2EntrarComAuth !== 'function') {
        throw Object.assign(new Error('recusado'), { aviso: j.erro || '' });
      }
      if (V.runtime && V.runtime.state) { V.runtime.state.started = true; V.runtime.state.authenticated = true; }
      var ctx = typeof V.sessionContext === 'function' ? await V.sessionContext() : null;
      V.context = ctx;
      // a partir daqui a pessoa já entrou: erro da sincronização é tratado pelo próprio app
      Promise.resolve(window.g2EntrarComAuth(j.usuario, { data: { must_change_password: !!j.must_change_password, usuario: { username: j.usuario } }, session: ses, context: ctx }))
        .catch(function (x) { console.warn('[2Gather][passkey] sincronização', x && x.message); });
    } catch (e) {
      console.warn('[2Gather][passkey] entrar', e && e.message);
      if (temSessao) await sairLocal();
      erroLogin((e && e.aviso) || msgErro(e, 'entrar com o Face ID / digital'));
    } finally {
      load(false); ocupado = false; btn.disabled = false; window.G2_LINK_EMAIL_ATIVO = false;
    }
  }

  /* o id do passkey criado NESTE aparelho (o Supabase não diz qual da lista é deste aparelho) */
  var K_ID = 'g2_passkey_id:';
  function idLocal(uid) { try { return localStorage.getItem(K_ID + uid) || ''; } catch (e) { return ''; } }
  function guardarId(uid, id) { try { if (id) localStorage.setItem(K_ID + uid, id); else localStorage.removeItem(K_ID + uid); } catch (e) { /* ok */ } }
  async function usuarioSessao() { var s = (await (await cliente()).auth.getSession()).data.session; return (s && s.user) || null; }
  async function ativar(btn) {
    btn.disabled = true;
    try {
      var u = await usuarioSessao();
      var r = await (await cliente()).auth.registerPasskey();
      if (r && r.error) throw r.error;
      if (u) guardarId(u.id, r && r.data && r.data.id);
      toast('Aparelho ativado ✓ Na próxima vez, toque em “Entrar com Face ID / digital”.', 7000);
      return true;
    } catch (e) {
      console.warn('[2Gather][passkey] ativar', e && e.message);
      var m = msgErro(e, 'ativar'); if (m) toast(m, 6000);
      return false;
    } finally { btn.disabled = false; }
  }
  async function remover(id) {
    var r = await (await cliente()).auth.passkey.delete({ passkeyId: id });
    if (r && r.error) throw r.error;
  }

  /* oferta depois do login: uma única vez por conta, em qualquer aparelho */
  async function marcar() { try { var r = await (await cliente()).auth.updateUser({ data: { passkey_oferta: 1 } }); if (r && r.error) throw r.error; } catch (e) { console.warn('[2Gather][passkey] marcar', e && e.message); } }
  function ocupadaATela() {
    var m = $('modal'), c = $('carregando'), u = window.__gc && window.__gc.cfg().usuario;
    return !u || u.trocarSenha || u.consent === false || (m && m.classList.contains('on')) || (c && c.classList.contains('on'));
  }
  async function oferecer() {
    await pronto;
    var gc = window.__gc;
    if (!ligado || !gc || !gc.abrirModal) return;
    try { if (!(await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable())) return; } catch (e) { return; }
    var u = await usuarioSessao();
    if (!u || (u.user_metadata && u.user_metadata.passkey_oferta) || idLocal(u.id)) return;
    // espera a troca de senha, o aceite da política ou outra janela terminar (no máximo 5 min)
    for (var i = 0; ocupadaATela(); i++) {
      if (i >= 100 || !gc.cfg().token) return;
      await new Promise(function (ok) { setTimeout(ok, 3000); });
    }
    await marcar();   // perguntou: não pergunta de novo, qualquer que seja a resposta
    gc.abrirModal('<h2 class="g-h2">Entrar com Face ID / digital?</h2>' +
      '<p class="g-muted" style="line-height:1.5;margin:10px 0 16px">' + TEXTO + '</p>' +
      '<button type="button" class="g-btn g-btn--primary g-btn--lg" style="width:100%" id="g2-pk-sim">Quero usar</button>' +
      '<div style="height:10px"></div><button type="button" class="g-btn g-btn--secondary" style="width:100%" id="g2-pk-nao">Agora não</button>' +
      '<p class="g-muted g-sm" style="margin:10px 0 0;text-align:center">Pergunta única. Depois, ative em <b>Meus dados</b>.</p>');
    $('g2-pk-sim').addEventListener('click', async function () { if (await ativar(this) && gc.fechar) gc.fechar(); });
    $('g2-pk-nao').addEventListener('click', function () { if (gc.fechar) gc.fechar(); });
  }

  /* Meus dados → Formas de entrar */
  var IC_FACE = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M9 9v1M15 9v1M12 9v4h-1M9 16c2 1.5 4 1.5 6 0"/></svg>';
  function quando(d) { var t = d ? new Date(d) : null; return t && !isNaN(t) ? t.toLocaleDateString('pt-BR') : ''; }
  function estilo() {
    if ($('g2-pk-css')) return;
    var c = document.createElement('style'); c.id = 'g2-pk-css';
    c.textContent = '.g2-forma{display:flex;align-items:center;gap:10px;min-height:48px;border-bottom:1px solid var(--g-line)}' +
      '.g2-forma__tx{display:flex;flex-direction:column;flex:1;min-width:0;overflow-wrap:anywhere}' +
      '.g2-liga{width:44px;height:26px;flex:0 0 44px;border:0;padding:0;border-radius:13px;background:var(--g-line);position:relative;cursor:pointer}' +
      '.g2-liga::after{content:"";position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%;background:var(--g-surface)}' +
      '.g2-liga[aria-checked="true"]{background:var(--g-ink)}.g2-liga[aria-checked="true"]::after{left:21px}.g2-liga:disabled{opacity:.5;cursor:default}';
    document.head.appendChild(c);
  }
  function linha(icone, nome, sub, ligada, travada) {
    var d = document.createElement('div'); d.className = 'g2-forma';
    d.innerHTML = icone + '<div class="g2-forma__tx"><b>' + escH(nome) + '</b>' + (sub ? '<span class="g-muted g-sm">' + escH(sub) + '</span>' : '') + '</div>' +
      '<button type="button" class="g2-liga" role="switch" aria-checked="' + (ligada ? 'true' : 'false') + '" aria-label="' + escH(nome) + '"' + (travada ? ' disabled' : '') + '></button>';
    return d;
  }
  async function formas(alvo) {
    if (!alvo) return;
    await pronto;
    var u = null, lista = null, google = null;
    try { u = await usuarioSessao(); } catch (e) { return; }
    if (!u) return;
    if (ligado) {
      try { var r = await (await cliente()).auth.passkey.list(); if (r && r.error) throw r.error; lista = (r && r.data) || []; }
      catch (e) { console.warn('[2Gather][passkey] listar', e && e.message); }
    }
    if (window.G2_GOOGLE && G2_GOOGLE.estado) { try { google = await G2_GOOGLE.estado(); } catch (e) { console.warn('[2Gather][google] estado', e && e.message); } }
    if (!lista && !google) return;
    estilo();
    var caixa = document.createElement('div');
    caixa.innerHTML = '<h3 class="g-h3" style="margin:18px 0 4px">Formas de entrar</h3>';

    if (lista) {
      var meu = idLocal(u.id), aqui = lista.some(function (p) { return p.id === meu; });
      var outros = lista.filter(function (p) { return p.id !== meu; });
      var lf = linha(IC_FACE, 'Face ID / digital', aqui ? 'Neste aparelho' : '', aqui, false);
      caixa.appendChild(lf);
      lf.querySelector('.g2-liga').addEventListener('click', async function () {
        if (!aqui) { if (await ativar(this)) formas(alvo); return; }
        if (!(await window.__gc.gPergunta('Desligar o Face ID?', 'Desligar o Face ID / digital neste aparelho? Você continua entrando com a sua senha.', 'Desligar'))) return;
        this.disabled = true;
        try { await remover(meu); guardarId(u.id, ''); toast('Face ID / digital desligado.'); formas(alvo); }
        catch (e) { console.warn('[2Gather][passkey] remover', e && e.message); this.disabled = false; toast('Não foi possível desligar agora. Tente de novo.'); }
      });
      if (outros.length) {
        var a = document.createElement('button'); a.type = 'button'; a.className = 'g-btn g-btn--ghost g-btn--sm';
        a.textContent = (aqui ? 'Outros aparelhos' : 'Aparelhos ativados') + ' (' + outros.length + ')';
        var det = document.createElement('div'); det.className = 'hide';
        outros.forEach(function (p) {
          var d = document.createElement('div'); d.className = 'g2-forma';
          d.innerHTML = '<div class="g2-forma__tx"><span>' + escH(p.friendly_name || 'Aparelho') + '</span><span class="g-muted g-sm">ativado em ' + quando(p.created_at) + '</span></div>' +
            '<button type="button" class="g-btn g-btn--outline g-btn--sm">Remover</button>';
          d.querySelector('button').addEventListener('click', async function () {
            if (!(await window.__gc.gPergunta('Remover aparelho?', 'Remover este aparelho? Ele deixará de entrar sem senha.', 'Remover'))) return;
            this.disabled = true;
            try { await remover(p.id); toast('Aparelho removido.'); formas(alvo); }
            catch (e) { this.disabled = false; toast('Não foi possível remover agora. Tente de novo.'); }
          });
          det.appendChild(d);
        });
        a.addEventListener('click', function () { det.classList.toggle('hide'); });
        caixa.appendChild(a); caixa.appendChild(det);
      }
    }

    if (google) {
      var lg = linha(G2_GOOGLE.icone, 'Google', google.ident ? (google.email + (google.unica ? ' · única forma de entrar' : '')) : '', !!google.ident, google.unica);
      caixa.appendChild(lg);
      lg.querySelector('.g2-liga').addEventListener('click', async function () {
        if (!google.ident) { G2_GOOGLE.vincular(this); return; }
        if (await G2_GOOGLE.desvincular(google.ident, this)) formas(alvo);
      });
    }
    alvo.innerHTML = ''; alvo.appendChild(caixa);
  }

  /* botão do login: logo abaixo do Entrar */
  function instalar() {
    var be = $('b-entrar');
    var linha = $('lg-face'), bf = $('b-passkey-login');
    if (linha && bf) {   // LOGIN-IOS-1: na tela nova o Face ID é uma linha discreta da etapa do e-mail (com interruptor)
      if (!ligado || bf._pk) return;
      bf._pk = true; bf.addEventListener('click', function () { entrar(bf); }); linha.classList.remove('hide');
      return;
    }
    if (!ligado || !be || bf) return;
    var b = document.createElement('button');
    b.type = 'button'; b.id = 'b-passkey-login'; b.className = 'g-btn g-btn--outline g-btn--lg';
    b.style.cssText = 'width:100%;margin-top:10px;display:flex;align-items:center;justify-content:center;gap:10px';
    b.innerHTML = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M9 9v1M15 9v1M12 9v4h-1M9 16c2 1.5 4 1.5 6 0"/></svg><span>Entrar com Face ID / digital</span>';
    b.addEventListener('click', function () { entrar(b); });
    be.parentNode.insertBefore(b, be.nextSibling);
  }

  async function iniciar() {
    var s = cfgSb();
    if (!suporta() || !s.url || !s.key) return;
    try {
      var r = await fetch(s.url + '/auth/v1/settings', { headers: { apikey: s.key }, cache: 'no-store' });
      ligado = !!(await r.json()).passkeys_enabled;
    } catch (e) { return; }   // sem rede: fica só o login com senha
    if (!ligado) return;
    instalar();
  }
  pronto = iniciar();
  window.g2FormasDeEntrar = function (alvo) { formas(alvo).catch(function (e) { console.warn('[2Gather][passkey] formas de entrar', e && e.message); }); };
  window.g2PasskeyOferecer = function () { oferecer().catch(function (e) { console.warn('[2Gather][passkey] oferta', e && e.message); }); };
  console.info('[2Gather] passkey PASSKEY-1');
})();
