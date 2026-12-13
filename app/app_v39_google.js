/* 2Gather v39 · Entrar com Google · LOGIN-GOOGLE-1 (Diogo 12/12/2026)
   - Botão "Entrar com Google" no login e no Solicitar acesso. Vai ao Google pelo Supabase Auth (signInWithOAuth) e volta ao app.
   - Na volta, a Edge "auth" (ação googleEntrar, com o JWT da sessão do Google) diz a situação da conta:
       ativo  → entra como no login com senha (window.g2EntrarComAuth, exposto pelo app.js);
       novo   → abre direto o Solicitar acesso em modo Google (G2_ACESSO.abrirGoogle): sem senha e sem confirmar e-mail;
                o pedido vai para a aprovação da liderança (ação cadastroGoogle);
       pendente / recusado / bloqueado / travado → mensagem no login e a sessão do Google é encerrada.
   - O app_v39_password_recovery.js separa a volta do Google (marca g2_google_ida) dos links de e-mail e deixa o código em
     window.G2_GOOGLE_RETORNO. Carregar DEPOIS do app.js e do app_v39_cadastro_acesso.js.
   - Vincular (pedido do Diogo 12/12/2026): quem já entra com usuário e senha liga a conta Google em menu do usuário → "Conta Google"
     (Supabase linkIdentity: a identidade Google entra no MESMO usuário Auth, mesmo com e-mail diferente; precisa do
     "Manual linking" ligado no Supabase). Depois entra pelo botão ou pela senha, como quiser. Desvincular (unlinkIdentity) só
     quando sobra outra forma de entrar. A conta Google já ligada a outro usuário é recusada pelo próprio Supabase.
   - GOOGLE-VINCULAR-1: conta Google sem cadastro pergunta "Já tenho usuário e senha" x "Primeira vez" (ver escolher()). */
(function () {
  'use strict';
  var K = 'g2_google_ida';
  var V = window.G2_V39 = window.G2_V39 || {};
  function $(id) { return document.getElementById(id); }
  function cfgSb() { var C = window.V39_CONFIG || window.APP_CONFIG || {}; return { url: String(C.supabaseUrl || '').replace(/\/$/, ''), key: C.supabaseAnonKey || '' }; }
  function erroLogin(msg) { var el = $('l-erro'); if (!el) return; el.textContent = msg || ''; el.classList.toggle('hide', !msg); }
  function load(on, txt) { if (typeof window.g2Carregando === 'function') window.g2Carregando(on, txt); }
  function telaLogin() { ['s-login', 's-cadastro', 's-app'].forEach(function (x) { var el = $(x); if (el) el.classList.toggle('hide', x !== 's-login'); }); }

  async function cliente() {
    if (!V.ready || !V.client) { if (typeof V.init !== 'function') throw new Error('Supabase indisponível.'); var r = await V.init(); if (r && r.error) throw r.error; }
    return V.client;
  }
  function edge(acao, jwt, extra) {
    var s = cfgSb();
    return fetch(s.url + '/functions/v1/auth', {
      method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', apikey: s.key, Authorization: 'Bearer ' + jwt },
      body: JSON.stringify(Object.assign({}, extra || {}, { acao: acao }))
    }).then(function (r) {
      return r.text().then(function (t) {
        var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (e) { /* ok */ }
        if (!r.ok || j.ok === false) throw Object.assign(new Error(j.erro || ('Não foi possível entrar com o Google (erro ' + r.status + ').')), { codigo: j.codigo || '' });
        return j;
      });
    }, function () { throw new Error('Sem conexão com o servidor. Verifique a internet.'); });
  }

  /* ida ao Google */
  async function irGoogle(btn) {
    erroLogin('');
    if (btn) btn.disabled = true;
    try {
      localStorage.setItem(K, JSON.stringify({ em: Date.now() }));
      var cl = await cliente();
      var r = await cl.auth.signInWithOAuth({
        provider: 'google',
        options: { redirectTo: location.origin + location.pathname + (location.search || ''), queryParams: { prompt: 'select_account' } }
      });
      if (r && r.error) throw r.error;
      load(true, 'Abrindo o Google...');
    } catch (e) {
      try { localStorage.removeItem(K); } catch (x) { /* ok */ }
      console.error('[2Gather][google]', e);
      if (btn) btn.disabled = false;
      var msg = /provider is not enabled|Unsupported provider/i.test(String(e && e.message)) ? 'O login com Google ainda não está ligado para esta igreja.' : 'Não foi possível abrir o Google agora. Tente de novo.';
      if ($('s-cadastro') && !$('s-cadastro').classList.contains('hide')) { var ce = $('c-erro'); if (ce) { ce.textContent = msg; ce.classList.remove('hide'); } } else erroLogin(msg);
    }
  }

  /* volta do Google */
  async function sairLocal() { try { var cl = await cliente(); await cl.auth.signOut({ scope: 'local' }); } catch (e) { /* já sem sessão */ } }
  function toast(t, ms) { var gc = window.__gc; if (gc && gc.toast) gc.toast(t, ms || 5000); else alert(t); }
  function msgVinculo(t) {
    t = String(t || '');
    if (/already linked|already been linked|identity_already_exists|already exists/i.test(t)) return 'Esta conta Google já está vinculada a outro usuário do 2Gather. Use outra conta Google.';
    if (/manual linking|manual_linking/i.test(t)) return 'O vínculo com o Google ainda não está ligado no servidor. Fale com a liderança.';
    if (/provider is not enabled|Unsupported provider/i.test(t)) return 'O login com Google ainda não está ligado para esta igreja.';
    return 'Não foi possível vincular a conta Google. Tente de novo.';
  }
  async function voltarVinculo(P, ida) {
    window.G2_LINK_EMAIL_ATIVO = true;
    try {
      if (P.error) { toast(msgVinculo(P.error), 7000); return; }
      var cl = await cliente();
      var sr = P.code ? await cl.auth.exchangeCodeForSession(P.code)
        : await cl.auth.setSession({ access_token: P.access_token, refresh_token: P.refresh_token });
      if (sr && sr.error) throw sr.error;
      var u = (await cl.auth.getUser()).data.user;
      if (!u || (ida.uid && u.id !== ida.uid)) throw new Error('A sessão mudou durante o vínculo. Entre de novo.');
      var g = (u.identities || []).filter(function (x) { return x.provider === 'google'; })[0];
      toast(g ? 'Conta Google vinculada ✓' + (g.identity_data && g.identity_data.email ? ' (' + g.identity_data.email + ')' : '') + '. Agora você também pode entrar com o botão do Google.' : 'A conta Google não foi vinculada. Tente de novo.', 7000);
    } catch (e) {
      console.error('[2Gather][google] vínculo', e && e.message);
      toast(msgVinculo(e && e.message), 7000);
    } finally { window.G2_LINK_EMAIL_ATIVO = false; }
  }
  async function voltar(P) {
    var ida = null; try { ida = JSON.parse(localStorage.getItem(K) || 'null'); } catch (e) { /* ok */ }
    try { localStorage.removeItem(K); } catch (e) { /* ok */ }
    var gc = window.__gc;
    if (gc && gc.cfg && gc.cfg().token && gc.cfg().usuario) {   // já tem alguém logado neste aparelho: não troca a conta
      if (ida && ida.modo === 'vincular') return voltarVinculo(P, ida);
      return;
    }
    if (P.error) {
      if (ida && ida.modo === 'vincularEntrar') {   // GOOGLE-VINCULAR-1: a conta real já está certa; só o Google não ligou
        await sairLocal(); telaLogin(); erroLogin(msgVinculo(P.error) + ' Entre com usuário e senha; depois use o menu “Conta Google”.'); return;
      }
      telaLogin(); erroLogin('O Google não concluiu o login. Tente de novo.'); return;
    }
    window.G2_LINK_EMAIL_ATIVO = true;   // o código é de uso único: a troca do service worker não recarrega no meio
    load(true, 'Entrando com o Google...');
    try {
      var cl = await cliente();
      var sr = P.code ? await cl.auth.exchangeCodeForSession(P.code)
        : await cl.auth.setSession({ access_token: P.access_token, refresh_token: P.refresh_token });
      if (sr && sr.error) throw sr.error;
      var ses = (await cl.auth.getSession()).data.session;
      if (!ses || !ses.access_token) throw new Error('O Google não devolveu uma sessão válida. Tente de novo.');
      var r = await edge('googleEntrar', ses.access_token);
      if (r.estado === 'novo') {
        load(false);
        if (ida && ida.modo === 'vincularEntrar') {   // GOOGLE-VINCULAR-1: voltou do vínculo sem a conta Google ligada
          await sairLocal(); telaLogin(); erroLogin('A conta Google não foi vinculada. Entre com usuário e senha e use o menu “Conta Google”.'); return;
        }
        escolher(r, ses.access_token);
        return;
      }
      if (r.estado !== 'ativo' || typeof window.g2EntrarComAuth !== 'function') throw new Error('Não foi possível entrar com o Google.');
      if (V.runtime && V.runtime.state) { V.runtime.state.started = true; V.runtime.state.authenticated = true; }
      var ctx = typeof V.sessionContext === 'function' ? await V.sessionContext() : null;
      V.context = ctx;
      // a partir daqui a pessoa já entrou: erro da sincronização é tratado pelo próprio app (não derruba a sessão)
      Promise.resolve(window.g2EntrarComAuth(r.usuario, { data: { must_change_password: false, usuario: { username: r.usuario } }, session: ses, context: ctx }))
        .catch(function (x) { console.warn('[2Gather][google] sincronização', x && x.message); });
      if (ida && ida.modo === 'vincularEntrar') setTimeout(function () { toast('Conta Google vinculada ✓. Seus dados, GC e ministérios continuam os mesmos. Da próxima vez, é só tocar em “Entrar com Google”.', 8000); }, 1500);
    } catch (e) {
      console.error('[2Gather][google]', e && e.message);
      await sairLocal();
      telaLogin(); erroLogin((e && e.message) || 'Não foi possível entrar com o Google.');
    } finally {
      load(false); window.G2_LINK_EMAIL_ATIVO = false;
    }
  }

  /* GOOGLE-VINCULAR-1 (Diogo 13/12/2026): conta Google sem cadastro → "Primeira vez?" ou "Já tenho usuário e senha".
     A segunda opção pede usuário e senha da conta que já existe; a Edge (googleVincular) confere, solta a conta Google
     do usuário vazio que o Google criou e devolve a sessão da conta real. Aqui o Google é ligado nela (linkIdentity) e,
     na volta, a pessoa entra normalmente: pessoa, perfis, GC e ministérios são os da conta real, sem nada manual. */
  function fecharEscolha() { var o = $('g2-google-esc'); if (o) o.remove(); }
  function escolher(r, jwt) {
    fecharEscolha();
    var o = document.createElement('div');
    o.id = 'g2-google-esc';
    o.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(15,23,42,.55);display:flex;align-items:center;justify-content:center;padding:16px';
    o.innerHTML = '<div class="g-card" role="dialog" aria-modal="true" aria-labelledby="g2-esc-t" style="background:var(--g-surface,#fff);max-width:420px;width:100%;padding:20px;border-radius:16px;max-height:92vh;overflow:auto">' +
      '<h2 class="g-h2" id="g2-esc-t" style="margin:0 0 6px">Esta conta Google ainda não está no 2Gather</h2>' +
      '<p class="g-muted" style="margin:0 0 14px;line-height:1.5">' + (r.email ? '<b>' + escH(r.email) + '</b><br>' : '') + 'Você já usa o 2Gather?</p>' +
      '<div id="g2-esc-op">' +
        '<button type="button" class="g-btn g-btn--primary g-btn--lg" style="width:100%" id="g2-esc-tenho">Já tenho usuário e senha</button>' +
        '<p class="g-muted" style="font-size:12.5px;margin:6px 2px 14px;line-height:1.45">Liga esta conta Google ao seu usuário. Seus dados, GC, ministérios e acessos continuam os mesmos.</p>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--lg" style="width:100%" id="g2-esc-novo">É minha primeira vez: solicitar acesso</button>' +
      '</div>' +
      '<form id="g2-esc-form" class="hide" autocomplete="on" novalidate>' +
        '<label class="g-label" for="g2-esc-u">Seu usuário do 2Gather</label>' +
        '<input class="g-input" id="g2-esc-u" autocomplete="username" autocapitalize="none" autocorrect="off" spellcheck="false" placeholder="seu.usuario">' +
        '<div style="height:10px"></div><label class="g-label" for="g2-esc-s">Senha</label>' +
        '<input class="g-input" id="g2-esc-s" type="password" autocomplete="current-password" placeholder="••••••">' +
        '<div id="g2-esc-erro" class="g-alert g-alert--danger hide" role="alert" style="margin-top:10px"></div>' +
        '<div style="height:12px"></div><button type="submit" class="g-btn g-btn--primary g-btn--lg" style="width:100%" id="g2-esc-ok">Vincular e entrar</button>' +
        '<p style="margin:10px 0 0;text-align:center;font-size:13px"><a href="#" id="g2-esc-esq">Esqueci a senha ou o usuário</a></p>' +
      '</form>' +
      '<div style="height:10px"></div><button type="button" class="g-btn g-btn--secondary" style="width:100%" id="g2-esc-sair">Cancelar</button>' +
      '</div>';
    document.body.appendChild(o);
    var form = $('g2-esc-form');
    $('g2-esc-novo').addEventListener('click', async function () {
      fecharEscolha();
      if (window.G2_ACESSO && typeof G2_ACESSO.abrirGoogle === 'function') G2_ACESSO.abrirGoogle({ email: r.email, nome: r.nome });
      else { await sairLocal(); telaLogin(); erroLogin('Não foi possível abrir o cadastro. Atualize a página e tente de novo.'); }
    });
    $('g2-esc-tenho').addEventListener('click', function () { $('g2-esc-op').classList.add('hide'); form.classList.remove('hide'); $('g2-esc-u').focus(); });
    $('g2-esc-sair').addEventListener('click', async function () { fecharEscolha(); await sairLocal(); telaLogin(); });
    $('g2-esc-esq').addEventListener('click', async function (ev) {
      ev.preventDefault(); fecharEscolha(); await sairLocal(); telaLogin();
      var be = $('b-esqueci'); if (be) be.click();
    });
    form.addEventListener('submit', function (ev) { ev.preventDefault(); vincularConta(jwt); });
  }
  async function vincularConta(jwt) {
    var eu = $('g2-esc-u'), es = $('g2-esc-s'), err = $('g2-esc-erro'), ok = $('g2-esc-ok');
    var usuario = String(eu.value || '').trim().toLowerCase(), senha = String(es.value || '');
    function erro(t) { err.textContent = t || ''; err.classList.toggle('hide', !t); }
    if (!usuario || !senha) { erro('Informe usuário e senha.'); return; }
    erro(''); ok.disabled = true; ok.textContent = 'Conferindo...';
    var r;
    try { r = await edge('googleVincular', jwt, { usuario: usuario, senha: senha }); }
    catch (e) {
      ok.disabled = false; ok.textContent = 'Vincular e entrar';
      if (e && e.codigo === 'JA_CADASTRADO') { fecharEscolha(); await sairLocal(); telaLogin(); erroLogin(e.message); return; }
      erro((e && e.message) || 'Não foi possível vincular agora.'); es.value = ''; es.focus(); return;
    }
    // a conta Google já está solta e a sessão agora é a da conta real: liga o Google nela e volta para entrar
    try {
      var cl = await cliente();
      var sr = await cl.auth.setSession({ access_token: r.session.access_token, refresh_token: r.session.refresh_token });
      if (sr && sr.error) throw sr.error;
      var u = (await cl.auth.getUser()).data.user;
      if (!u) throw new Error('sem usuário');
      localStorage.setItem(K, JSON.stringify({ em: Date.now(), modo: 'vincularEntrar', uid: u.id }));
      ok.textContent = 'Abrindo o Google...';
      var lk = await cl.auth.linkIdentity({ provider: 'google', options: { redirectTo: location.origin + location.pathname + (location.search || ''), queryParams: { prompt: 'select_account', login_hint: r.emailGoogle || '' } } });
      if (lk && lk.error) throw lk.error;
      load(true, 'Abrindo o Google...');
    } catch (e) {
      try { localStorage.removeItem(K); } catch (x) { /* ok */ }
      console.error('[2Gather][google] vincular conta', e && e.message);
      fecharEscolha(); await sairLocal(); telaLogin();
      erroLogin('Usuário e senha conferidos, mas o Google não foi ligado: ' + msgVinculo(e && e.message) + ' Entre com usuário e senha e use o menu “Conta Google”.');
    }
  }

  /* Conta Google (menu do usuário): vincular / desvincular */
  async function irVincular(btn) {
    if (btn) btn.disabled = true;
    try {
      var cl = await cliente();
      var u = (await cl.auth.getUser()).data.user;
      if (!u) throw new Error('Sessão expirada. Entre de novo.');
      localStorage.setItem(K, JSON.stringify({ em: Date.now(), modo: 'vincular', uid: u.id }));
      var r = await cl.auth.linkIdentity({ provider: 'google', options: { redirectTo: location.origin + location.pathname + (location.search || ''), queryParams: { prompt: 'select_account' } } });
      if (r && r.error) throw r.error;
      load(true, 'Abrindo o Google...');
    } catch (e) {
      try { localStorage.removeItem(K); } catch (x) { /* ok */ }
      console.error('[2Gather][google] vincular', e && e.message);
      if (btn) btn.disabled = false;
      toast(/Sessão expirada/.test(String(e && e.message)) ? e.message : msgVinculo(e && e.message), 7000);
    }
  }
  async function desvincular(ident, btn) {
    if (!confirm('Desvincular a conta Google? Você continua entrando com o seu usuário e senha.')) return;
    if (btn) btn.disabled = true;
    try {
      var cl = await cliente();
      var r = await cl.auth.unlinkIdentity(ident);
      if (r && r.error) throw r.error;
      toast('Conta Google desvinculada.', 4000);
      var gc = window.__gc; if (gc && gc.fechar) gc.fechar();
    } catch (e) {
      console.error('[2Gather][google] desvincular', e && e.message);
      if (btn) btn.disabled = false;
      toast('Não foi possível desvincular agora. Tente de novo.', 5000);
    }
  }
  function escH(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  async function abrirConta() {
    var gc = window.__gc; if (!gc || !gc.abrirModal) return;
    var ids = [];
    try { var cl = await cliente(); var r = await cl.auth.getUserIdentities(); if (r && r.error) throw r.error; ids = (r && r.data && r.data.identities) || []; }
    catch (e) { toast('Não foi possível ler a sua conta agora. Tente de novo.', 5000); return; }
    var g = ids.filter(function (x) { return x.provider === 'google'; })[0];
    var mail = g && g.identity_data ? g.identity_data.email : '';
    gc.abrirModal('<h2 class="g-h2">Conta Google</h2>' + (g
      ? '<div class="g-alert g-alert--success" style="margin:10px 0">Vinculada' + (mail ? ': <b>' + escH(mail) + '</b>' : '') + '.</div>' +
        '<p class="g-muted" style="line-height:1.5;margin:0 0 14px">Na tela de login, toque em <b>Entrar com Google</b> com esta conta. O seu usuário e senha continuam valendo.</p>' +
        (ids.length > 1 ? '<button type="button" class="g-btn g-btn--outline" style="width:100%" id="g2-google-desv">Desvincular a conta Google</button>'
          : '<p class="g-muted" style="font-size:12.5px">O Google é a única forma de entrar nesta conta, por isso não pode ser desvinculado.</p>')
      : '<p class="g-muted" style="line-height:1.5;margin:10px 0 14px">Vincule uma conta Google para entrar com um toque, sem digitar a senha. O seu usuário e senha continuam valendo. A conta Google pode ter outro e-mail.</p>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--lg" style="width:100%;display:flex;align-items:center;justify-content:center;gap:10px" id="g2-google-vinc">' + G_SVG + '<span>Vincular conta Google</span></button>') +
      '<div style="height:10px"></div><button type="button" class="g-btn g-btn--secondary" style="width:100%" id="g2-google-fechar">Fechar</button>');
    var bv = $('g2-google-vinc'), bd = $('g2-google-desv'), bf = $('g2-google-fechar');
    if (bv) bv.addEventListener('click', function () { irVincular(bv); });
    if (bd) bd.addEventListener('click', function () { desvincular(g, bd); });
    if (bf) bf.addEventListener('click', function () { if (gc.fechar) gc.fechar(); });
  }

  /* botões */
  var G_SVG = '<svg width="18" height="18" viewBox="0 0 48 48" aria-hidden="true" style="flex:0 0 18px"><path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34.1 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z"/><path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34.1 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z"/><path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-8l-6.5 5C9.5 39.6 16.2 44 24 44z"/><path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z"/></svg>';
  function botao(id, texto) {
    var b = document.createElement('button');
    b.type = 'button'; b.id = id; b.className = 'g-btn g-btn--outline g-btn--lg';
    b.style.cssText = 'width:100%;display:flex;align-items:center;justify-content:center;gap:10px';
    b.innerHTML = G_SVG + '<span>' + texto + '</span>';
    b.addEventListener('click', function () { irGoogle(b); });
    return b;
  }
  function separador() {
    var d = document.createElement('div');
    d.style.cssText = 'display:flex;align-items:center;gap:10px;margin:14px 0;color:var(--g-muted);font-size:12.5px';
    d.innerHTML = '<span style="flex:1;height:1px;background:var(--g-line)"></span>ou<span style="flex:1;height:1px;background:var(--g-line)"></span>';
    return d;
  }
  function instalar() {
    var be = $('b-entrar');
    if (be && !$('b-google-login')) {   // login: depois do Entrar (e do aviso de erro)
      var ref = $('l-erro') || be, wrap = document.createElement('div');
      wrap.appendChild(separador()); wrap.appendChild(botao('b-google-login', 'Entrar com Google'));
      ref.parentNode.insertBefore(wrap, ref.nextSibling);
    }
    var form = $('cad-form');
    if (form && !$('b-google-cad')) {   // Solicitar acesso: no topo, para quem prefere não criar senha
      var h = form.querySelector('.lema') || form.querySelector('h1'), w2 = document.createElement('div');
      w2.id = 'c-google-box';
      w2.appendChild(botao('b-google-cad', 'Cadastrar com Google')); w2.appendChild(separador());
      h.parentNode.insertBefore(w2, h.nextSibling);
    }
    // no modo Google o botão do cadastro some (a pessoa já está conectada)
    var box = $('c-google-box');
    if (box) box.style.display = window.G2_ACESSO && G2_ACESSO.modoGoogle && G2_ACESSO.modoGoogle() ? 'none' : '';
  }
  instalar();
  document.addEventListener('click', function () { setTimeout(instalar, 0); }, true);

  if (window.G2_GOOGLE_RETORNO) { var P = window.G2_GOOGLE_RETORNO; window.G2_GOOGLE_RETORNO = null; setTimeout(function () { voltar(P); }, 0); }
  window.G2_GOOGLE = { versao: 'LOGIN-GOOGLE-3', entrar: irGoogle, abrirConta: abrirConta, _escolher: escolher };
  console.info('[2Gather] google LOGIN-GOOGLE-3');
})();
