/* 2Gather v39 - AJUSTES-1: "Meus atalhos", escolhidos por cada usuario e guardados na conta (app.v39_my_shortcuts).
   ATALHOS-GRADE-1: a escolha comanda a propria grade do Inicio (sem linha repetida; saiu de Ajustes). So oferece o que o perfil ja abre:
   o atalho nao da permissao nova. Barra inferior, menu lateral e busca nao mudam. */
(function () {
  'use strict';
  var MAX = 7, dono = '', meus = null, buscando = false, caixa = null;
  function N() { return window.__gcNav || null; }
  function cfg() { return N() ? N().cfg() : {}; }
  function conta() { var u = cfg().usuario || {}; return cfg().token === 'supabase-v39' ? String(u.id || u.usuario || '') : ''; }
  function toast(m) { if (window.__gc) window.__gc.toast(m); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function rpc(a) {
    var V = window.G2_V39 || {};
    return Promise.resolve(!V.client && V.init ? V.init() : null).then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client.schema('app').rpc('v39_my_shortcuts', a); })
      .then(function (r) { if (r.error) throw r.error; return r.data; });
  }

  function icone(k) { var p = window.G2_NAV && (G2_NAV.desenho(k) || G2_NAV.icone(k)); return p || (window.G2_NAV && G2_NAV.desenho('mais')) || ''; }
  function opcoes() {
    var n = N(); if (!n) return [];
    var l = n.modulos().filter(function (m) { return !m.breve; }).map(function (m) {
      return { id: m.id, nome: m.nome, svg: (window.G2_NAV && G2_NAV.icone(m.id)) || m.ic, at: 'data-a="modulo" data-v="' + esc(m.id) + '"' };
    });
    var tem = {}; l.forEach(function (x) { tem[x.id] = 1; });
    var u = cfg().usuario || {}, papel = String(u.papel || '');
    function mais(ok, id, nome, ic, at) { if (ok && !tem[id]) l.push({ id: id, nome: nome, svg: icone(ic), at: at }); }
    mais(/master|pastor/i.test(papel) && window.G2_PUBLICO, 'palavra', 'Palavra', 'mensagens', 'data-pub-palavra');
    mais(/^(master|pastor)$/i.test(papel), 'publica', 'Página pública', 'mais', 'data-publico');
    mais(n.pode('config'), 'config', 'Configurações', 'ajustes', 'data-a="aba" data-v="config"');
    mais(window.G2_LOC && G2_LOC.podeGerir && G2_LOC.podeGerir(), 'locais', 'Locais', 'inicio', 'data-loc="tela"');
    return l;
  }
  function escolhidos() {
    var por = {};
    opcoes().forEach(function (o) { por[o.id] = o; });
    /* GAB-2: quem só tinha a agenda pastoral guardou o atalho "instituto"; sem o Instituto, ele leva ao Gabinete */
    return (meus || []).map(function (id) { return por[id] || (id === 'instituto' && meus.indexOf('gabinete') < 0 && por.gabinete ? { id: 'gabinete', nome: por.gabinete.nome, svg: por.gabinete.svg, at: 'data-a="modulo" data-v="gabinete" data-gab-agenda', agenda: true } : null); }).filter(Boolean).slice(0, MAX);
  }
  /** Grade do Inicio: so os escolhidos (pendencias aparecem no Menu e no sino). Sem escolha, null: a grade fica completa. */
  function lista(mods) {
    if (!conta()) return null;
    carregar();
    var esc0 = escolhidos();
    if (!esc0.length) return null;
    var mod = {};
    mods.forEach(function (m) { mod[m.id] = m; });
    return esc0.map(function (o) { return (!o.agenda && mod[o.id]) || { id: o.id, nome: o.id === 'config' ? 'Config.' : o.nome, svg: o.svg, at: o.at }; });
  }
  function cabecalho() {
    if (!conta()) return '';
    return '<div class="g2-meus__cab" data-atalhos><h2 class="g-section-title">Meus atalhos</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-atl="editar">Editar</button></div>';
  }
  function redesenhar() { if (window.__gc && document.querySelector('[data-atalhos]')) window.__gc.render(); }
  function carregar() {
    var c = conta(); if (!c) return;
    if (dono !== c) { dono = c; meus = null; buscando = false; try { meus = JSON.parse(localStorage.getItem('g2_atalhos_' + c)); } catch (e) { meus = null; } }
    else return;
    buscando = true;
    rpc({}).then(function (r) { if (dono !== c || JSON.stringify(r) === JSON.stringify(meus)) return; meus = r; guardar(); redesenhar(); }).catch(function () { /* sem conexao ou banco antigo: fica o que ja estava */ }).then(function () { buscando = false; });
  }
  function guardar() { try { localStorage.setItem('g2_atalhos_' + dono, JSON.stringify(meus)); } catch (e) { /* sem armazenamento */ } }
  function editar() {
    var atuais = {}; escolhidos().forEach(function (o) { atuais[o.id] = 1; });
    if (!caixa) { caixa = document.createElement('div'); caixa.className = 'g-overlay g-overlay--sheet'; caixa.style.zIndex = '1250'; }
    caixa.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Meus atalhos"><div class="g-modal__head"><h2 class="g-h2">Meus atalhos</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-atl="fechar" data-g2x="1">Fechar</button></div><div class="g-modal__body">' +
      '<p class="g-help">Escolha até ' + MAX + '. Só eles aparecem na grade do Início, em qualquer aparelho; o resto continua no Menu. Sem nenhum marcado, aparecem todos.</p>' +
      opcoes().map(function (o) { return '<label class="g-check g2-meus__op"><input type="checkbox" value="' + esc(o.id) + '"' + (atuais[o.id] ? ' checked' : '') + '> <span>' + esc(o.nome) + '</span></label>'; }).join('') +
      '<button type="button" class="g-btn g-btn--primary" data-atl="salvar" style="width:100%;margin-top:12px">Salvar atalhos</button></div></div>';
    document.body.appendChild(caixa);
  }
  document.addEventListener('change', function (e) {
    if (!caixa || !caixa.contains(e.target) || e.target.type !== 'checkbox') return;
    if (caixa.querySelectorAll('input:checked').length > MAX) { e.target.checked = false; toast('No máximo ' + MAX + ' atalhos.'); }
  });
  document.addEventListener('click', function (e) {
    var b = e.target.closest && e.target.closest('[data-atl]'); if (!b) return;
    var a = b.getAttribute('data-atl');
    if (a === 'editar') editar();
    else if (a === 'fechar') caixa.remove();
    else if (a === 'salvar') {
      var ids = [].map.call(caixa.querySelectorAll('input:checked'), function (x) { return x.value; });
      b.disabled = true;
      rpc({ p_ids: ids }).then(function (r) { meus = r || ids; guardar(); caixa.remove(); redesenhar(); toast('Atalhos salvos.'); })
        .catch(function () { b.disabled = false; toast('Não foi possível salvar os atalhos. Confira a conexão.'); });
    }
  });

  window.G2_ATALHOS = { lista: lista, cabecalho: cabecalho };
  /* a primeira tela pode ter sido desenhada antes deste modulo carregar */
  if (N() && cfg().token && window.__gc) window.__gc.render();
  console.log('[2Gather] atalhos ATALHOS-GRADE-1');
})();
