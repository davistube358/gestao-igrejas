/* 2Gather — MIN-INICIO-1: aba Início de cada ministério (um ministério não mistura com o outro).
   Cartão do ministério (os de música aparecem juntos), Retrospectiva, avisos, minhas escalas, aniversariantes e mais tocadas.
   Dados novos pela RPC v39_min_home e avisos por v39_min_notice_set (SQL MIN_INICIO_1); sem elas, só esses blocos somem. */
(function () {
  'use strict';
  var VERSAO = 'MIN-INICIO-1';
  var S = { home: {}, quando: {}, carregando: {}, aberto: {} };
  var MESES = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function sv(d, t) { return '<svg width="' + (t || 22) + '" height="' + (t || 22) + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + d + '</svg>'; }
  var I = {
    cal: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
    nota: '<path d="M9 18V5l10-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="16" cy="16" r="3"/>',
    gente: '<circle cx="9" cy="8" r="3.5"/><path d="M2.500 20c0-3.500 3-5.500 6.500-5.500s6.500 2 6.500 5.500M16 5a3.500 3.500 0 0 1 0 7M18 15c2.200.600 3.500 2.400 3.500 5"/>',
    mega: '<path d="M3 11v3h4l9 5V6l-9 5zM19 9a5 5 0 0 1 0 7"/>',
    bolo: '<path d="M4 21V12h16v9zM4 16c3 2 5-2 8 0s5-2 8 0M12 12V8M12 3v2"/>',
    sobe: '<path d="M3 17l6-6 4 4 8-8M15 7h6v6"/>',
    brilho: '<path d="M12 3l2 6 6 2-6 2-2 6-2-6-6-2 6-2z"/>'
  };
  var CSS = '.mi-sec{display:flex;justify-content:space-between;align-items:center;gap:8px;margin:18px 0 8px}.mi-sec h2{font:800 17px var(--g-font-display);margin:0;color:var(--g-ink)}.mi-sec em{font-style:normal;font-weight:500;color:var(--g-muted)}' +
    '.mi-link{min-height:44px;border:0;background:none;padding:0 4px;font:700 13px var(--g-font-ui);color:var(--g-coral-deep);cursor:pointer}' +
    '.mi-mcs{display:flex;flex-wrap:wrap;gap:10px}.mi-mc{display:flex;gap:12px;align-items:center;flex:1 1 260px;max-width:420px;padding:10px 12px;border-radius:var(--g-r-xl);border:2px solid transparent;background:var(--g-surface);box-shadow:var(--g-shadow);text-align:left;color:var(--g-ink);cursor:pointer}' +
    '.mi-mc.on{background:var(--g-lavender-soft);border-color:var(--g-lavender)}.mi-mc b{display:block;font:800 15px var(--g-font-display)}.mi-mc small{display:block;font-size:12px;color:var(--g-muted)}' +
    '.mi-st{display:flex;gap:10px;margin-top:3px;font:600 12.5px var(--g-font-ui);color:var(--g-muted)}.mi-st span{display:inline-flex;gap:3px;align-items:center}' +
    '#g2min .g-card.mi-lin{display:flex;gap:12px;align-items:center;width:100%;padding:14px;margin:0 0 10px;text-align:left;color:var(--g-ink)}button.mi-lin{cursor:pointer}' +
    '.mi-ic{width:44px;height:44px;flex:0 0 auto;display:grid;place-items:center;border-radius:var(--g-r-lg);background:var(--g-lavender-soft);color:var(--g-lavender-ink)}.mi-ic.coral{background:var(--g-coral-soft);color:var(--g-coral-deep)}' +
    '.mi-tx{flex:1;min-width:0;overflow-wrap:break-word}.mi-tx b{display:block;font:700 14.5px var(--g-font-display)}.mi-tx small{display:block;font-size:12.5px;color:var(--g-muted)}' +
    '#g2min .g-card.mi-grupo{padding:4px 14px;margin:0 0 10px}.mi-item{display:flex;gap:12px;align-items:center;padding:10px 0}.mi-item+.mi-item{border-top:1px solid var(--g-line)}' +
    '.mi-x{width:44px;height:44px;border:0;background:none;color:var(--g-muted);font-size:22px;cursor:pointer}' +
    '.mi-pc{display:none}@media(min-width:1101px){.mi-pc{display:block}.mi-cel{display:none}}.mi-duas{display:grid;column-gap:24px}@media(min-width:1101px){.mi-duas{grid-template-columns:minmax(0,1.4fr) minmax(0,1fr);align-items:start}}';
  function estilo() { if (document.getElementById('mi-css')) return; var s = document.createElement('style'); s.id = 'mi-css'; s.textContent = CSS; document.head.appendChild(s); }

  function carregar(mid) {
    if (S.carregando[mid] || (mid in S.home && Date.now() - S.quando[mid] < 60000)) return;
    S.carregando[mid] = true;
    U().rpc('v39_min_home', { p_ministry_id: mid }).then(function (r) { S.home[mid] = r || null; })
      .catch(function (e) { S.home[mid] = /PGRST202|find the function/i.test(String((e && (e.message || e.code)) || '')) ? null : { erro: U().traduz(e) }; })
      .then(function () { S.carregando[mid] = false; S.quando[mid] = Date.now(); U().pintar(); });
  }
  function sec(t, n, acao) { return '<div class="mi-sec"><h2>' + t + (n ? ' <em>' + n + '</em>' : '') + '</h2>' + (acao || '') + '</div>'; }
  function link(rotulo, attr) { return '<button type="button" class="mi-link" ' + attr + '>' + rotulo + '</button>'; }
  function linha(ic, titulo, sub, attr, cor) {
    var tag = attr ? 'button type="button" ' + attr : 'div';
    return '<' + tag + ' class="g-card mi-lin"><span class="mi-ic' + (cor ? ' ' + cor : '') + '">' + sv(I[ic]) + '</span><span class="mi-tx"><b>' + titulo + '</b>' + (sub ? '<small>' + sub + '</small>' : '') + '</span>' +
      (attr ? '<span class="mn-chev">' + (/aria-expanded="true"/.test(attr) ? '⌃' : '›') + '</span>' : '') + '</' + (attr ? 'button' : 'div') + '>';
  }
  function proximos(mid) {
    var l = U().eventos(mid); if (!Array.isArray(l)) return null;
    var hoje = new Date(); hoje.setHours(0, 0, 0, 0);
    return l.filter(function (e) { return e.status !== 'cancelled' && e.status !== 'completed' && new Date(e.inicio) >= hoje; })
      .sort(function (a, b) { return new Date(a.inicio) - new Date(b.inicio); });
  }
  function cartao(x, atual) {
    var u = U(), p = proximos(x.id), r = u.resumo(x.id), meus = p && r ? p.filter(function (e) { return r[e.id] && r[e.id].euEscalado; }).length : null;
    var st = (meus === null ? '' : '<span title="Você está em ' + meus + ' de ' + p.length + ' próximos eventos">' + sv(I.cal, 15) + meus + '/' + p.length + '</span>') +
      (x.usaRepertorio && x.musicas != null ? '<span title="Músicas na lista">' + sv(I.nota, 15) + x.musicas + '</span>' : '') +
      '<span title="Pessoas na equipe">' + sv(I.gente, 15) + (x.membrosAtivos || 0) + '</span>';
    return '<button type="button" class="mi-mc' + (atual ? ' on' : '') + '"' + (atual ? ' data-m="abaMin" data-v="equipe"' : ' data-m="abrirMin" data-v="' + esc(x.id) + '"') + '>' + u.logo(x, 52) +
      '<span class="mi-tx"><b>' + esc(x.nome) + '</b><small>' + (x.liderNome ? 'Líder: ' + esc(x.liderNome) : 'Sem líder definido') + '</small><span class="mi-st">' + st + '</span></span></button>';
  }
  function avisos(m, d) {
    var l = d.avisos || [], k = m.id + ':av', todos = S.aberto[k];
    var h = sec('Avisos', '', (d.podeAvisar ? link('+ Aviso', 'data-mi="avisar" data-v="' + esc(m.id) + '"') : '') + (l.length > 2 ? link(todos ? 'Ver menos' : 'Ver todos', 'data-mi="abrir" data-v="' + esc(k) + '"') : ''));
    if (!l.length) return h + linha('mega', 'Nenhum aviso em destaque.', '');
    return h + (todos ? l : l.slice(0, 2)).map(function (a) {
      var q = new Date(a.em).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
      return '<div class="g-card mi-lin"><span class="mi-ic">' + sv(I.mega) + '</span><span class="mi-tx"><b>' + esc(a.texto) + '</b><small>' + (a.autor ? esc(a.autor) + ' · ' : '') + q + '</small></span>' +
        (d.podeAvisar ? '<button type="button" class="mi-x" data-mi="tirar" data-v="' + esc(a.id) + '" data-min="' + esc(m.id) + '" aria-label="Remover aviso">×</button>' : '') + '</div>';
    }).join('');
  }
  function escalas(m, lid) {
    var u = U(), p = proximos(m.id), r = u.resumo(m.id), h;
    if (!p || r === undefined) return sec('Minhas escalas', '', '') + '<div class="g-card"><div class="g-empty">Carregando…</div></div>';
    var meus = p.filter(function (e) { return r && r[e.id] && r[e.id].euEscalado; });
    h = sec('Minhas escalas', meus.length || '', link('Ver todas', 'data-m="abaMin" data-v="agenda"'));
    if (!meus.length) return h + linha('cal', 'Nenhuma escala sua por enquanto.', '');
    return h + meus.slice(0, 2).map(function (e) { return '<div class="ini-sub">' + new Date(e.inicio).toLocaleDateString('pt-BR', { weekday: 'long', day: '2-digit', month: 'short' }) + '</div>' + u.cardResumo(m, lid, e); }).join('');
  }
  function aniversarios(m, d) {
    var l = d.aniversariantes || [], hoje = new Date(), k = m.id + ':an', todos = S.aberto[k];
    var h = sec('Aniversariantes', '', l.length > 3 ? link(todos ? 'Ver menos' : 'Ver todos', 'data-mi="abrir" data-v="' + esc(k) + '"') : '') + '<div class="ini-sub">' + MESES[hoje.getMonth()] + '</div>';
    if (!l.length) return h + linha('bolo', 'Ninguém faz aniversário este mês.', '');
    var ordem = l.filter(function (p) { return p.dia >= hoje.getDate(); }).concat(l.filter(function (p) { return p.dia < hoje.getDate(); }));
    return h + '<div class="g-card mi-grupo">' + (todos ? l : ordem.slice(0, 3)).map(function (p) {
      return '<div class="mi-item"><span class="mn-av">' + esc(p.nome.split(/\s+/).slice(0, 2).map(function (x) { return x.charAt(0).toUpperCase(); }).join('')) + '</span><span class="mi-tx"><b>' + esc(p.nome) + '</b><small>' +
        (p.dia === hoje.getDate() ? 'Hoje, ' : 'Dia ') + p.dia + '</small></span></div>';
    }).join('') + '</div>';
  }
  function tocadas(m, d) {
    var l = d.maisTocadas; if (!l) return '';
    var k = m.id + ':mt', ab = !!S.aberto[k];
    var h = linha('sobe', 'Mais tocadas', 'As músicas mais usadas nos últimos 6 meses', 'data-mi="abrir" data-v="' + esc(k) + '" aria-expanded="' + ab + '"');
    if (!ab) return h;
    return h + '<div class="g-card mi-grupo">' + (l.length ? l.map(function (s, i) {
      return '<div class="mi-item"><span class="mn-av">' + (i + 1) + '</span><span class="mi-tx"><b>' + esc(s.nome) + '</b><small>' + esc(s.artista) + ' · ' + s.vezes + (s.vezes === 1 ? ' vez' : ' vezes') + '</small></span></div>';
    }).join('') : '<div class="mi-item">Nenhuma música usada em escala nesse período.</div>') + '</div>';
  }
  function retro(m, d) {
    var r = d.retro; if (!r) return '';
    var k = m.id + ':re', ab = !!S.aberto[k];
    var h = linha('brilho', 'Retrospectiva ' + r.ano, r.musicas != null ? 'Suas escalas e músicas do ano' : 'Suas escalas do ano', 'data-mi="abrir" data-v="' + esc(k) + '" aria-expanded="' + ab + '"', 'coral');
    if (!ab) return h;
    return h + '<div class="g-card mi-grupo"><div class="mi-item"><span class="mi-tx"><b>' + r.escalas + (r.escalas === 1 ? ' escala' : ' escalas') + '</b><small>em que você serviu em ' + r.ano + '</small></span></div>' +
      (r.musicas != null ? '<div class="mi-item"><span class="mi-tx"><b>' + r.musicas + (r.musicas === 1 ? ' música diferente' : ' músicas diferentes') + '</b><small>nas suas escalas</small></span></div>' : '') + '</div>';
  }
  function tela(m, lid) {
    var u = U(); estilo(); carregar(m.id); u.carregarResumo(m); u.carregarExtras(m);
    var irmaos = m.usaRepertorio ? u.lista().filter(function (x) { return x.id !== m.id && x.usaRepertorio && x.status === 'active'; }) : [];
    irmaos.forEach(function (x) { u.carregarDetalhe(x.id); u.carregarResumo(x); });
    var h = sec(irmaos.length ? 'Meus ministérios de música' : 'Ministério', irmaos.length ? irmaos.length + 1 : '', u.admin() ? link('+ Adicionar', 'data-m="novoMin" data-v="' + esc(m.id) + '"') : '') +
      '<div class="mi-mcs">' + cartao(m, true) + irmaos.map(function (x) { return cartao(x, false); }).join('') + '</div>' +
      (irmaos.some(function (x) { return (x.repertorioDe || x.id) === (m.repertorioDe || m.id); }) ? '<div class="ini-sub">Cada um com seu líder, equipe e escala. A lista de músicas é a mesma.</div>' : '');
    var d = S.home[m.id];
    if (d && d.erro) { h += '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>'; d = null; }
    // Retrospectiva: no celular vem logo abaixo do cartão; no computador, na coluna da direita
    var re = d ? retro(m, d) : '', a = (re ? '<div class="mi-cel" style="margin-top:12px">' + re + '</div>' : '') + (d ? avisos(m, d) : '') + escalas(m, lid),
      b = d ? aniversarios(m, d) + '<div style="height:10px"></div>' + tocadas(m, d) + (re ? '<div class="mi-pc">' + re + '</div>' : '') : '';
    return h + '<div class="mi-duas"><div>' + a + '</div><div>' + b + '</div></div>';
  }
  function mandar(p, ok, mid) {
    U().rpc('v39_min_notice_set', { p: p }).then(function () { U().toast(ok); delete S.home[mid]; carregar(mid); })
      .catch(function (e) { U().toast(U().traduz(e), true); });
  }
  document.addEventListener('click', function (ev) {
    var el = ev.target.closest && ev.target.closest('[data-mi]'); if (!el || !U()) return;
    var a = el.getAttribute('data-mi'), v = el.getAttribute('data-v');
    if (a === 'abrir') { S.aberto[v] = !S.aberto[v]; U().pintar(); }
    else if (a === 'avisar') {
      window.gPedirTexto({ titulo: 'Aviso para a equipe (até 300 letras)', ok: 'Publicar' }).then(function (t) {
        if (t && String(t).trim()) mandar({ ministerioId: v, texto: String(t).trim() }, 'Aviso publicado.', v); });
    } else if (a === 'tirar') {
      var mid = el.getAttribute('data-min');
      window.gConfirmar('Remover aviso?', 'Ele deixa de aparecer para a equipe.', 'Remover', function () { mandar({ id: v }, 'Aviso removido.', mid); });
    }
  });
  window.G2_MINI = { versao: VERSAO, tela: tela };
  try { console.log('[2Gather] ministério início ' + VERSAO); } catch (e) {}
})();
