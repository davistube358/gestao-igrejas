/* 2Gather v39 · DELEG-1/DELEG-3: o líder de GC e o líder de ministério liberam funções à própria equipe.
   Master: aba "Delegação" em Módulos e níveis (liga as funções e revisa o que os líderes liberaram).
   Líder: "Acesso da equipe" na aba Mais do GC e, para ministério, em Configurações. Quem decide é sempre o banco (DELEG_GC_1, DELEG_MIN_1). */
(function () {
  'use strict';
  var VERSAO = 'DELEG-3';

  function cfg() { try { return (window.__gcConvite && window.__gcConvite.cfg()) || {}; } catch (e) { return {}; } }
  function igrejaId() { var u = cfg().usuario; return u && u.igrejaId; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function lista(x) { return Array.isArray(x) ? x : []; }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pronto.then(function () {
      if (!V.client) throw new Error('Sem conexão com o servidor.');
      var b = V.client.schema('app');
      return (b.__rpcOriginal || b.rpc).call(b, nome, args || {});
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function erro(e) { return String((e && (e.message || e.details)) || e || 'Erro').replace(/^[A-Z_]{4,}:\s*/, ''); }
  function toast(msg, ms) { if (window.__gc && window.__gc.gMsg) return window.__gc.gMsg(msg, false, ms); var t = document.getElementById('toast'); if (!t) return; t.textContent = msg; t.style.display = 'block'; clearTimeout(toast._t); toast._t = setTimeout(function () { t.style.display = 'none'; }, ms || 4000); }
  function motivo(texto) {
    return window.gPedirTexto({ texto: texto + '\n\nMotivo (obrigatório):', valor: '', erro: 'Informe um motivo (mínimo 3 letras).' })
      .then(function (m) { return m === null || String(m).trim().length < 3 ? null : String(m).trim(); });
  }
  function dataBr(d) { var x = new Date(d); return isNaN(x) ? '' : x.toLocaleDateString('pt-BR'); }
  var PEQ = 'font-size:12px;color:var(--g-muted);line-height:1.45';
  var LINHA = 'display:flex;align-items:center;gap:10px;padding:9px 0;border-top:1px solid var(--g-line)';

  /* ── Master: ligar as funções e revisar as liberações ── */
  function painel(alvo, T) {
    var ch = igrejaId();
    alvo.innerHTML = '<div class="g-empty">Carregando...</div>';
    Promise.all([rpc(T.configGet, { p_church_id: ch }), rpc(T.lista, { p_church_id: ch })]).then(function (x) {
      var fs = lista(x[0]), ls = lista(x[1]), ligadas = fs.filter(function (f) { return f.ligado; }).length;
      var h = '<div style="' + PEQ + ';margin-bottom:8px">' + T.regra + ' ' +
        (ligadas ? '' : '<b>Nada está ligado: só o Master libera.</b>') + '</div>' +
        '<div class="g-card" style="padding:10px 14px;margin-bottom:12px"><b>' + T.titulo + '</b>' +
        fs.map(function (f) {
          return '<label style="' + LINHA + ';cursor:pointer"><span style="flex:1;min-width:0;font-size:13.5px">' + esc(f.nome) +
            (f.sensivel === 'financial' ? ' <span class="g-badge g-badge--warning">dados financeiros</span>' : '') + (f.modulo === 'kids' ? ' <span class="g-badge g-badge--neutral">só no Kids</span>' : '') +
            '<span style="display:block;' + PEQ + '">' + esc(f.descricao || '') + (f.code === 'ministries.schedules.manage' ? ' Inclui configurar as salas do Kids.' : '') + '</span></span>' +
            '<input type="checkbox" data-dl-fn="' + esc(f.code) + '" data-nome="' + esc(f.nome) + '"' + (f.ligado ? ' checked' : '') + '></label>';
        }).join('') + '</div>' +
        '<b style="font-size:14px">' + T.tituloLista + '</b>' +
        (ls.length ? ls.map(function (l) {
          var ativa = l.situacao === 'ativa';
          return '<div class="g-card" style="margin-top:8px;padding:10px 14px"><div style="display:flex;gap:10px;align-items:flex-start"><div style="flex:1;min-width:0">' +
            '<b style="font-size:13.5px">' + esc(l.pessoa) + ' · ' + esc(l.permissaoNome) + '</b>' +
            '<div style="' + PEQ + '">' + esc(T.onde(l)) + ' · por ' + esc(l.liberadoPor || '—') + ' em ' + dataBr(l.quando) + (l.valeAte ? ' · vale até ' + dataBr(l.valeAte) : '') + '</div>' +
            '<div style="' + PEQ + '">Motivo: ' + esc(l.motivo || '—') + (ativa ? '' : ' · ' + esc(l.situacao) + (l.motivoFim ? ' (' + esc(l.motivoFim) + ')' : '')) + '</div>' +
            (ativa && !l.quemLiberouAindaLidera ? '<span class="g-badge g-badge--warning">quem liberou não lidera mais: revise</span>' : '') + '</div>' +
            (ativa ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-dl-undo="' + esc(T.grupoId(l) + '|' + l.pessoaId + '|' + l.permissao) + '" data-nome="' + esc(l.pessoa + ' · ' + l.permissaoNome) + '">Desfazer</button>' : '') +
            '</div></div>';
        }).join('') : '<div class="g-empty">Nenhum líder liberou nada ainda.</div>');
      alvo.innerHTML = h;
      alvo.onchange = function (ev) {
        var c = ev.target.closest && ev.target.closest('[data-dl-fn]'); if (!c) return;
        var ligar = c.checked;
        motivo((ligar ? 'Permitir que os ' + T.quem + ' liberem "' : 'Tirar dos ' + T.quem + ' "') + c.getAttribute('data-nome') + '".').then(function (m) {
          if (!m) { c.checked = !ligar; return; }
          c.disabled = true;
          rpc(T.configSet, { p_church_id: ch, p_permission_code: c.getAttribute('data-dl-fn'), p_enabled: ligar, p_reason: m })
            .then(function () { toast('Delegação atualizada ✓'); painel(alvo, T); })
            .catch(function (e) { c.checked = !ligar; c.disabled = false; toast(erro(e), 5000); });
        });
      };
      alvo.onclick = function (ev) {
        var b = ev.target.closest && ev.target.closest('[data-dl-undo]'); if (!b) return;
        var p = b.getAttribute('data-dl-undo').split('|');
        motivo('Desfazer a liberação: ' + b.getAttribute('data-nome') + '.').then(function (m) {
          if (!m) return;
          b.disabled = true;
          T.desfazer(p, m)
            .then(function () { toast('Liberação desfeita ✓'); painel(alvo, T); })
            .catch(function (e) { b.disabled = false; toast(erro(e), 5000); });
        });
      };
    }).catch(function (e) { alvo.innerHTML = '<div class="g-empty">' + esc(erro(e)) + '</div>'; });
  }

  var GC = { titulo: 'O que o líder de GC pode liberar', tituloLista: 'Liberações feitas pelos líderes de GC', quem: 'líderes de GC',
    regra: 'O líder e o co-líder liberam só no próprio GC, só o que eles mesmos podem fazer, e não desfazem o que você fez.',
    configGet: 'v39_gc_delegation_config_get', configSet: 'v39_gc_delegation_config_set', lista: 'v39_gc_delegations_list',
    onde: function (l) { return (/^gc\b/i.test(l.gc || '') ? '' : 'GC ') + l.gc; }, grupoId: function (l) { return l.gcId; },
    desfazer: function (p, m) { return rpc('v39_gc_member_access_set', { p_growth_group_id: p[0], p_person_id: p[1], p_permission_code: p[2], p_mode: 'padrao', p_reason: m }); } };
  var MIN = { titulo: 'O que o líder de ministério pode liberar', tituloLista: 'Liberações feitas pelos líderes de ministério', quem: 'líderes de ministério',
    regra: 'O líder e o auxiliar liberam só para voluntários da própria equipe, só o que eles mesmos podem fazer, e não desfazem o que você fez. O coordenador não libera.',
    configGet: 'v39_min_delegation_config_get', configSet: 'v39_min_delegation_config_set', lista: 'v39_min_delegations_list',
    onde: function (l) { return 'Ministério ' + l.ministerio; }, grupoId: function (l) { return l.ministerioId; },
    desfazer: function (p, m) { return rpc('v39_min_member_access_set', { p_church_id: igrejaId(), p_ministry_id: p[0], p_person_id: p[1], p_permission_code: p[2], p_mode: 'padrao', p_reason: m }); } };
  function abaMaster(alvo) {
    alvo.innerHTML = '<h3 class="g-section-title">GC</h3><div></div><h3 class="g-section-title">Ministérios</h3><div></div>';
    var d = alvo.querySelectorAll(':scope > div');
    painel(d[0], GC); painel(d[1], MIN);
  }

  /* ── Líder: acesso da equipe (GC ou ministério) ── */
  function corpoEquipe(r, gcId, T) {
    var perms = lista(r.permissoes), ps = lista(r.pessoas);
    if (!ps.length) return '<div class="g-empty">' + T.vazio + '</div>';
    return ps.map(function (p) {
      var semGC = p.gcPeloNivel === false;
      return '<div class="g-card" style="margin-bottom:8px;padding:10px 14px"><b>' + esc(p.nome) + '</b>' +
        (!p.temAcesso ? '<div style="' + PEQ + '">Ainda não tem acesso ao app.</div>' : perms.map(function (f) {
          var ex = (p.excecoes || {})[f.code], travada = lista(p.travadas).indexOf(f.code) >= 0;
          var pode = !travada && (ex === 'allow' || (!!f.padrao && !semGC));
          var estado = travada ? 'bloqueado pelo Master' : ex === 'allow' ? 'liberado para esta pessoa' : pode ? 'pode · ' + T.padrao : 'não pode';
          var botao = travada || (pode && ex !== 'allow') ? '' :
            '<button type="button" class="g-btn g-btn--sm g-btn--outline" data-dl-modo="' + (ex === 'allow' ? 'padrao' : 'liberar') +
            '" data-dl-alvo="' + esc(gcId + '|' + p.pessoaId + '|' + f.code) + '" data-nome="' + esc(p.nome + ' · ' + f.nome) + '">' + (ex === 'allow' ? 'Tirar' : 'Liberar') + '</button>';
          return '<div style="' + LINHA + '"><span style="flex:1;min-width:0;font-size:13.5px">' + esc(f.nome) + '<span style="display:block;' + PEQ + '">' + estado + '</span></span>' + botao + '</div>';
        }).join('')) + '</div>';
    }).join('');
  }
  var EQ_GC = { vazio: 'Não há participantes para liberar.', padrao: 'padrão do GC', sub: 'Libere só o que a pessoa precisa neste GC. O Master vê e pode desfazer.',
    ler: function (id) { return rpc('v39_gc_member_access_get', { p_growth_group_id: id }); },
    gravar: function (p, modo, motivoTxt, ate) {
      var a = { p_growth_group_id: p[0], p_person_id: p[1], p_permission_code: p[2], p_mode: modo, p_reason: motivoTxt };
      if (ate) a.p_valid_until = ate;
      return rpc('v39_gc_member_access_set', a);
    } };
  var EQ_MIN = { vazio: 'Não há voluntários para liberar.', padrao: 'padrão da equipe', sub: 'Libere só o que a pessoa precisa nesta equipe. O Master vê e pode desfazer.',
    ler: function (id) {
      return rpc('v39_min_member_access_get', { p_church_id: igrejaId(), p_ministry_id: id }).then(function (r) {
        return { pessoas: lista(r && r.pessoas), permissoes: lista(r && r.funcoes).map(function (f) { return { code: f.code, nome: f.nome, padrao: f.voluntario }; }) };
      });
    },
    gravar: function (p, modo, motivoTxt, ate) {
      var a = { p_church_id: igrejaId(), p_ministry_id: p[0], p_person_id: p[1], p_permission_code: p[2], p_mode: modo, p_reason: motivoTxt };
      if (ate) a.p_valid_until = ate;
      return rpc('v39_min_member_access_set', a);
    } };
  function abrirEquipe(gcId, T, titulo) {
    T = T || EQ_GC;
    var antigo = document.getElementById('g2dl-ov'); if (antigo) antigo.remove();
    var o = document.createElement('div'); o.id = 'g2dl-ov'; o.className = 'g-overlay';
    o.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Acesso da equipe" style="max-height:88vh;overflow:auto;padding:20px">' +
      '<h2 class="g-h2" style="margin:0 0 4px">' + esc(titulo || 'Acesso da equipe') + '</h2><div style="' + PEQ + ';margin-bottom:8px">' + T.sub + '</div>' +
      '<label class="g-label" for="g2dl-ate">Vale até (opcional)</label><input class="g-input" type="date" id="g2dl-ate" style="width:100%;margin-bottom:10px">' +
      '<div id="g2dl-corpo"><div class="g-empty">Carregando...</div></div>' +
      '<button type="button" class="g-btn g-btn--outline" id="g2dl-fechar" style="width:100%;margin-top:8px">Fechar</button></div>';
    document.body.appendChild(o);
    var corpo = o.querySelector('#g2dl-corpo');
    function carregar() {
      return T.ler(gcId).then(function (r) { corpo.innerHTML = corpoEquipe(r || {}, gcId, T); })
        .catch(function (e) { corpo.innerHTML = '<div class="g-empty">' + esc(erro(e)) + '</div>'; });
    }
    o.addEventListener('click', function (ev) {
      if (ev.target === o || ev.target.id === 'g2dl-fechar') { o.remove(); return; }
      var b = ev.target.closest && ev.target.closest('[data-dl-modo]'); if (!b) return;
      var p = b.getAttribute('data-dl-alvo').split('|'), modo = b.getAttribute('data-dl-modo'), ate = o.querySelector('#g2dl-ate').value;
      motivo((modo === 'liberar' ? 'Liberar: ' : 'Tirar: ') + b.getAttribute('data-nome') + '.').then(function (m) {
        if (!m) return;
        b.disabled = true;
        T.gravar(p, modo, m, ate && modo === 'liberar' ? ate + 'T23:59:59' : null).then(function () { toast('Acesso atualizado ✓'); carregar(); })
          .catch(function (e) { b.disabled = false; toast(erro(e), 5000); });
      });
    });
    carregar();
  }

  /* O botão só aparece se o banco disser que esta pessoa pode delegar neste GC */
  var cache = {};
  function pintarBotao(el) {
    var gcId = el.getAttribute('data-gc'); if (el.getAttribute('data-ok') || !/^[0-9a-f-]{36}$/i.test(gcId || '')) return;
    el.setAttribute('data-ok', '1');
    var chave = (cfg().usuario || {}).id + '|' + gcId;
    if (!cache[chave] || Date.now() - cache[chave].em > 60000) {
      cache[chave] = { em: Date.now(), p: rpc('v39_gc_member_access_get', { p_growth_group_id: gcId })
        .then(function (r) { return !!r && r.papel === 'lider' && lista(r.permissoes).length > 0; }, function () { return false; }) };
    }
    cache[chave].p.then(function (pode) {
      if (!pode || !el.isConnected) return;
      el.innerHTML = '<div class="g-card"><b>Acesso da equipe</b><div style="' + PEQ + ';margin:2px 0 8px">Libere funções deste GC para quem ajuda você.</div>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm">Abrir</button></div>';
      el.querySelector('button').addEventListener('click', function () { abrirEquipe(gcId); });
    });
  }
  /* Ministério: o banco só devolve equipes se a igreja ligou alguma função e a pessoa é líder ou auxiliar */
  var cacheMin = {};
  function pintarMin(el) {
    var ch = igrejaId(); if (el.getAttribute('data-ok') || !ch) return;
    el.setAttribute('data-ok', '1');
    var chave = (cfg().usuario || {}).id + '|' + ch;
    if (!cacheMin[chave] || Date.now() - cacheMin[chave].em > 60000) {
      cacheMin[chave] = { em: Date.now(), p: rpc('v39_min_delegation_teams', { p_church_id: ch }).then(lista, function () { return []; }) };
    }
    cacheMin[chave].p.then(function (eqs) {
      if (!eqs.length || !el.isConnected) return;
      el.innerHTML = '<h2 class="g-section-title">Minhas equipes de ministério</h2><div class="g-card"><div style="' + PEQ + ';margin-bottom:4px">Libere funções para quem ajuda você.</div>' +
        eqs.map(function (m, i) {
          return '<div style="' + LINHA + '"><span style="flex:1;min-width:0;font-size:13.5px">' + esc(m.nome) + '</span>' +
            '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-dl-eq="' + i + '">Acesso da equipe</button></div>';
        }).join('') + '</div>';
      el.onclick = function (ev) {
        var b = ev.target.closest && ev.target.closest('[data-dl-eq]'); if (!b) return;
        var m = eqs[+b.getAttribute('data-dl-eq')]; if (m) abrirEquipe(m.id, EQ_MIN, 'Acesso da equipe · ' + m.nome);
      };
    });
  }
  new MutationObserver(function () {
    var el = document.getElementById('g2-deleg-gc'); if (el) pintarBotao(el);
    var em = document.getElementById('g2-deleg-min'); if (em) pintarMin(em);
  })
    .observe(document.documentElement, { childList: true, subtree: true });

  window.G2_DELEG = { abaMaster: abaMaster, abrirEquipe: abrirEquipe };
  console.log('[2Gather] delegação ' + VERSAO);
})();
