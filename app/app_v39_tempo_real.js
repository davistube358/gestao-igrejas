/* 2Gather v39 · Mural e avisos em tempo real · RT-1
   Carregar DEPOIS do app.js, app_v39_mural.js e app_v39_escala.js. Requer sql/MURAL_RT_1_aplicar.sql.
   - Escuta app.rt_sinais pelo Supabase Realtime ("postgres changes"): uma linha por canal, sem dado pessoal.
       g2-igreja:<igreja>  -> recarrega o mural (window.G2_MURAL_ATUALIZAR)
       g2-conta:<conta>    -> recarrega o sino de avisos (G2_ESCALA.recarregar)
     Quem pode ouvir cada canal é decidido no banco (RLS); o app só recarrega pelas RPCs de sempre.
   - Vários sinais seguidos viram uma recarga só (espera 0,7 s).
   - Sem o SQL, o canal não recebe nada e o app segue com a busca a cada 2 minutos. Nunca mostra erro na tela. */
(function () {
  'use strict';
  var VERSAO = 'RT-1';
  if (window.G2_RT) return;
  window.G2_RT = VERSAO;
  console.info('[2Gather] tempo real ' + VERSAO);

  function G() { return window.__gc || null; }
  function cfg() { var g = G(); return (g && g.cfg()) || {}; }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function cliente() { var V = window.G2_V39 || {}; return V.client && typeof V.client.channel === 'function' ? V.client : null; }

  var canal = null, chave = '', tMural = null, tAvisos = null, entrando = false, falhas = 0, proxima = 0;
  function falhou() { chave = ''; falhas++; proxima = Date.now() + Math.min(60000, 5000 * falhas); }   // tenta de novo com espera crescente

  function desejado() {
    var c = cfg(), u = c.usuario || {};
    return c.token === 'supabase-v39' && uuid(u.igrejaId) ? u.igrejaId + '|' + (uuid(u.id) ? u.id : '') : '';
  }
  function sair() {
    var cl = cliente();
    if (canal) { try { if (cl) cl.removeChannel(canal); else canal.unsubscribe(); } catch (e) {} }
    canal = null;
  }
  function aoMural() {
    clearTimeout(tMural);
    tMural = setTimeout(function () { if (typeof window.G2_MURAL_ATUALIZAR === 'function') window.G2_MURAL_ATUALIZAR(); }, 700);
  }
  function aoAvisos() {
    clearTimeout(tAvisos);
    tAvisos = setTimeout(function () { var E = window.G2_ESCALA; if (E && typeof E.recarregar === 'function') E.recarregar(); }, 700);
  }
  function entrar(d) {
    var cl = cliente(); if (!cl || entrando) return;
    entrando = true;
    var p = d.split('|'), ig = 'g2-igreja:' + p[0], ct = p[1] ? 'g2-conta:' + p[1] : '';
    // o canal precisa do token da sessão para o banco saber quem está ouvindo (RLS)
    Promise.resolve(cl.auth && cl.auth.getSession ? cl.auth.getSession() : null).then(function (r) {
      var tk = r && r.data && r.data.session && r.data.session.access_token;
      if (!tk) throw new Error('sem sessão');
      if (cl.realtime && typeof cl.realtime.setAuth === 'function') cl.realtime.setAuth(tk);
      if (desejado() !== d) return;   // trocou de igreja/conta no meio do caminho
      sair();
      var ch = cl.channel('g2-rt-' + p[0]);
      ch.on('postgres_changes', { event: '*', schema: 'app', table: 'rt_sinais', filter: 'topico=eq.' + ig }, aoMural);
      if (ct) ch.on('postgres_changes', { event: '*', schema: 'app', table: 'rt_sinais', filter: 'topico=eq.' + ct }, aoAvisos);
      ch.subscribe(function (st, err) {
        if (st === 'SUBSCRIBED') {
          falhas = 0;
          console.info('[2Gather][rt] ouvindo o mural' + (ct ? ' e os avisos' : '') + ' em tempo real');
          aoMural(); if (ct) aoAvisos();   // pega o que mudou enquanto estava desconectado
        } else if (st === 'CHANNEL_ERROR' || st === 'TIMED_OUT') { console.warn('[2Gather][rt] ' + st + ' (segue a busca a cada 2 min)', err || ''); falhou(); }
      });
      canal = ch; chave = d;
    }).catch(function (e) { falhou(); console.warn('[2Gather][rt] não conectou agora', e && e.message); })
      .then(function () { entrando = false; });
  }

  // entra/sai/troca conforme o login e a igreja ativa
  setInterval(function () {
    var d = desejado();
    if (d === chave) return;
    if (!d) { sair(); chave = ''; falhas = 0; return; }
    if (Date.now() < proxima) return;
    entrar(d);
  }, 2000);
  // ao voltar ao app, se o canal caiu, conecta de novo e busca o que mudou enquanto estava fora
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) return;
    if (canal && canal.state !== 'joined') { chave = ''; proxima = 0; }
  });
})();
