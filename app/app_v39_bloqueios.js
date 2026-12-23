/* 2Gather v39 · Bloqueio de agenda (recesso e outros) · BLOQUEIO-3
   Criado em Cultos e eventos (quem cria eventos: qualquer abrangência) ou na agenda do GC / do ministério (o líder: só o próprio).
   Nada é apagado: eventos já marcados continuam; o bloqueio é cancelado com motivo. Banco: sql/BLOQUEIO_1_aplicar.sql.
   API: G2_BLOQ.motivo(data, {gc} | {min} | {}) · .diasGC(gc, de, ate) · .noCalendario(data, ctx) · .pintaDia(data, ctx) · .selo(data, alvo) · .botao() */
(function () {
  'use strict';
  if (window.G2_BLOQ) return;
  var B = window.G2_BLOQ = { versao: 'BLOQUEIO-3' };
  console.info('[2Gather] bloqueios ' + B.versao);

  var S = { igreja: null, itens: [], podeGerir: false, meusGcs: [], meusMins: [], em: 0, lendo: false, off: false, ed: null };
  function U() { return window.G2_MIN && window.G2_MIN._u; }
  function G() { return window.__gc || {}; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function br(d) { return d.slice(8, 10) + '/' + d.slice(5, 7) + '/' + d.slice(0, 4); }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function igreja() {
    var V = window.G2_V39 || {}, id = null, c;
    try { id = V.churchContext && V.churchContext.ensure(); } catch (e) { id = null; }
    if (!uuid(id)) { try { c = G().cfg && G().cfg(); id = c && c.usuario && c.usuario.igrejaId; } catch (e) { id = null; } }
    return uuid(id) ? id : null;
  }

  function redesenhar() {
    var C = window.G2_CAL;
    if (C) Object.keys(C._ctx || {}).forEach(function (k) { C.repintar(k); });
    var a = document.activeElement;
    if (a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName)) return;   // não apaga o que a pessoa está digitando
    if (G().render) G().render();
  }
  function carregar(forcar) {
    var id = igreja();
    if (!id || !U() || S.off || S.lendo) return;
    if (!forcar && S.igreja === id && Date.now() - S.em < 3e5) return;
    if (S.igreja !== id) { S.itens = []; S.podeGerir = false; S.meusGcs = []; S.meusMins = []; }
    S.igreja = id; S.lendo = true;
    U().rpc('v39_block_list', { p_church_id: id }).then(function (r) {
      var antes = JSON.stringify([S.itens, S.podeGerir, S.meusGcs, S.meusMins]);
      S.itens = (r && r.itens) || []; S.podeGerir = !!(r && r.podeGerir); S.meusGcs = (r && r.meusGcs) || []; S.meusMins = (r && r.meusMins) || [];
      S.lendo = false; S.em = Date.now();
      if (JSON.stringify([S.itens, S.podeGerir, S.meusGcs, S.meusMins]) !== antes) redesenhar();
    }).catch(function (e) {
      S.lendo = false; S.em = Date.now();
      if (e && (e.code === 'PGRST202' || /Could not find the function/i.test(e.message || ''))) S.off = true;   // banco sem BLOQUEIO_1
      else console.warn('[2Gather][bloqueios]', e && e.message);
    });
  }

  function vigentes(data) {
    carregar();
    data = String(data || '').slice(0, 10);
    return S.itens.filter(function (b) { return data >= b.inicio && data <= b.fim; });
  }
  function atinge(b, alvo) {
    if (alvo && alvo.gc) return b.gcEscopo === 'all' || (b.gcEscopo === 'selected' && (b.gcIds || []).indexOf(alvo.gc) >= 0);
    if (alvo && alvo.min) return b.minEscopo === 'all' || (b.minEscopo === 'selected' && (b.minIds || []).indexOf(alvo.min) >= 0);
    return !!b.cultos;
  }
  function alcance(b) {
    if (b.cultos && b.gcEscopo === 'all' && b.minEscopo === 'all') return 'igreja toda';
    var l = [];
    if (b.cultos) l.push('cultos');
    if (b.gcEscopo === 'all') l.push('todos os GCs'); else if (b.gcEscopo === 'selected') l.push(b.gcIds.length + ' GC(s)');
    if (b.minEscopo === 'all') l.push('todos os ministérios'); else if (b.minEscopo === 'selected') l.push(b.minIds.length + ' ministério(s)');
    return l.join(', ');
  }
  B.motivo = function (data, alvo) { var b = vigentes(data).filter(function (x) { return atinge(x, alvo); })[0]; return b ? b.motivo : ''; };
  B.diasGC = function (gc, de, ate) {
    var n = 0, d = new Date(de + 'T12:00:00'), f = new Date(ate + 'T12:00:00');
    for (var i = 0; d <= f && i < 800; i++, d.setDate(d.getDate() + 1)) {
      if (B.motivo(d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2), { gc: gc })) n++;
    }
    return n;
  };
  /* rótulos do dia em um calendário: o geral (e o de envios) mostra todos com o alcance; GC e ministério, só os seus */
  function alvoCtx(ctx) {
    if (ctx === 'gcag') { try { return { gc: window.gcA() }; } catch (e) { return null; } }
    return /^min-/.test(ctx || '') ? { min: ctx.slice(4) } : null;
  }
  /* no geral, sem os cultos bloqueados, o texto diz quem para (GCs / ministérios) */
  function rotuloGeral(b) {
    if (b.cultos) return 'Sem atividade: ' + b.motivo + ' (' + alcance(b) + ')';
    var l = [];
    if (b.gcEscopo === 'all') l.push('GCs sem encontro'); else if (b.gcEscopo === 'selected') l.push(b.gcIds.length + ' GC(s) sem encontro');
    if (b.minEscopo === 'all') l.push('ministérios sem atividade'); else if (b.minEscopo === 'selected') l.push(b.minIds.length + ' ministério(s) sem atividade');
    var t = l.join(', ');
    return t.charAt(0).toUpperCase() + t.slice(1) + ': ' + b.motivo;
  }
  B.noCalendario = function (data, ctx) {
    var alvo = alvoCtx(ctx);
    return vigentes(data).filter(function (b) { return !alvo || atinge(b, alvo); })
      .map(function (b) { return alvo ? 'Sem atividade: ' + b.motivo : rotuloGeral(b); }).join(' · ');
  };
  /* pinta o dia só quando quem é dono do calendário para: no geral, os cultos */
  B.pintaDia = function (data, ctx) {
    var alvo = alvoCtx(ctx);
    return vigentes(data).some(function (b) { return atinge(b, alvo); });
  };
  B.selo = function (data, alvo) {
    var m = B.motivo(data, alvo);
    if (!m) return '';
    estilo();
    return '<span class="blq-selo">Sem atividade: ' + esc(m) + '</span>';
  };
  B.botao = function () {
    carregar();
    return S.podeGerir ? '<button type="button" class="g-btn g-btn--outline" data-bq="abrir">Bloquear agenda</button>' : '';
  };

  /* agenda do GC ({gc}) ou do ministério ({min}): o líder (ou quem gere tudo) bloqueia ali mesmo */
  B.botaoDe = function (alvo) {
    carregar();
    var id = alvo.gc || alvo.min, meu = (alvo.gc ? S.meusGcs : S.meusMins).indexOf(id) >= 0;
    if (!S.podeGerir && !meu) return '';
    return '<button type="button" class="g-btn g-btn--outline g-btn--sm" style="margin-bottom:8px" data-bq="abrir" data-' + (alvo.gc ? 'gc' : 'min') + '="' + esc(id) + '">Bloquear agenda</button>';
  };

  /* ───────── janela ───────── */
  function gcs() { try { return window.GCS().map(function (g) { return { id: g.id, nome: g.nome }; }); } catch (e) { return []; } }
  function escopo(id, rotulo, atual, plural) {
    return '<label>' + rotulo + '</label><select id="' + id + '" data-bq="escopo">' + [['none', 'Não bloquear'], ['all', 'Todos'], ['selected', 'Escolher ' + plural]].filter(function (o) { return S.podeGerir || o[0] !== 'all'; }).map(function (o) {
      return '<option value="' + o[0] + '"' + (atual === o[0] ? ' selected' : '') + '>' + o[1] + '</option>'; }).join('') + '</select>';
  }
  function marcas(id, lista, marcados, visivel) {
    return '<div id="' + id + '" style="max-height:160px;overflow:auto;margin:6px 0' + (visivel ? '' : ';display:none') + '">' + lista.map(function (x) {
      return '<label style="display:flex;gap:8px;align-items:center;font-weight:500"><input type="checkbox" style="width:auto" value="' + esc(x.id) + '"' + (marcados.indexOf(x.id) >= 0 ? ' checked' : '') + '> ' + esc(x.nome) + '</label>';
    }).join('') + '</div>';
  }
  /* quem não gere tudo só escolhe entre os próprios */
  function permitidos(lista, meus) { return S.podeGerir ? lista : lista.filter(function (x) { return meus.indexOf(x.id) >= 0; }); }
  function janela() {
    var e = S.ed, b = e.b, hj = new Date().toISOString().slice(0, 10);
    var lista = S.itens.filter(function (x) { return x.fim >= hj; });
    var h = '<h2>Bloquear agenda</h2><div class="sb" style="margin-bottom:8px">Recesso e outras pausas. Os dias bloqueados não contam como falta nem como encontro não realizado.</div>' +
      '<div class="row2"><div><label>De</label><input type="date" id="bq-de" value="' + esc(b.inicio || '') + '"></div><div><label>Até</label><input type="date" id="bq-ate" value="' + esc(b.fim || '') + '"></div></div>' +
      '<label>Motivo</label><input id="bq-motivo" maxlength="120" placeholder="Ex.: Recesso de fim de ano" value="' + esc(b.motivo || '') + '">' +
      (S.podeGerir ? '<label style="display:flex;gap:8px;align-items:center;margin-top:10px"><input type="checkbox" style="width:auto" id="bq-cultos"' + (b.cultos ? ' checked' : '') + '> Sem cultos e eventos da igreja</label>' : '') +
      escopo('bq-gce', 'GCs', b.gcEscopo || 'none', 'quais GCs') + marcas('bq-gcs', permitidos(gcs(), S.meusGcs), b.gcIds || [], b.gcEscopo === 'selected') +
      escopo('bq-mine', 'Ministérios', b.minEscopo || 'none', 'quais ministérios') + marcas('bq-mins', permitidos(e.mins, S.meusMins), b.minIds || [], b.minEscopo === 'selected') +
      '<div id="bq-erro" class="g-alert g-alert--danger" style="display:none;margin-top:8px"></div>' +
      '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px"><button type="button" class="g-btn g-btn--primary" data-bq="salvar">' + (b.id ? 'Salvar alteração' : 'Bloquear') + '</button>' +
      (S.podeGerir ? '<button type="button" class="g-btn g-btn--outline" data-bq="todos">Igreja toda</button>' : '') + (b.id ? '<button type="button" class="g-btn g-btn--outline" data-bq="abrir">Novo bloqueio</button>' : '') + '</div>';
    h += '<h3 class="g-h3" style="margin-top:16px">Bloqueios atuais e futuros</h3>' + (lista.length ? lista.map(function (x) {
      return '<div class="row" style="padding:8px 0"><div class="info"><div class="nm">' + esc(x.motivo) + '</div><div class="sb">' + br(x.inicio) + ' a ' + br(x.fim) + ' · ' + esc(alcance(x)) + '</div></div>' +
        (x.podeEditar === false ? '' : '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-bq="editar" data-v="' + esc(x.id) + '">Editar</button>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-bq="cancelar" data-v="' + esc(x.id) + '">Cancelar</button>') + '</div>';
    }).join('') : '<div class="g-empty">Nenhum.</div>');
    U().modal(h);
  }
  function abrir(id, pre) {
    var b = id ? S.itens.filter(function (x) { return x.id === id; })[0] : null;
    S.ed = { b: b ? JSON.parse(JSON.stringify(b)) : JSON.parse(JSON.stringify(pre || {})), mins: (S.ed && S.ed.mins) || [] };
    janela();
    U().rpc('v39_min_list', { p_church_id: S.igreja }).then(function (r) {
      var mins = (Array.isArray(r) ? r : []).filter(function (m) { return m.status === 'active'; }).map(function (m) { return { id: m.id, nome: m.name || m.nome }; });
      var box = document.getElementById('bq-mins');
      S.ed.mins = mins;
      if (box) { var d = document.createElement('div'); d.innerHTML = marcas('bq-mins', permitidos(mins, S.meusMins), S.ed.b.minIds || [], box.style.display !== 'none'); box.replaceWith(d.firstChild); }
    }).catch(function (e) { console.warn('[2Gather][bloqueios]', e && e.message); });
  }
  function el(id) { return document.getElementById(id); }
  function escolhidos(id) { return [].slice.call(document.querySelectorAll('#' + id + ' input:checked')).map(function (i) { return i.value; }); }
  function erro(t) { var x = el('bq-erro'); if (x) { x.textContent = t; x.style.display = ''; } else U().toast(t, 'erro'); }
  function texto(e) { return String((e && (e.message || e.code)) || e || '').replace(/^[A-Z_]+:\s*/, ''); }
  function salvar(btn) {
    var p = { id: S.ed.b.id || '', inicio: el('bq-de').value, fim: el('bq-ate').value || el('bq-de').value, motivo: el('bq-motivo').value.trim(), cultos: !!(el('bq-cultos') && el('bq-cultos').checked),
      gcEscopo: el('bq-gce').value, gcIds: escolhidos('bq-gcs'), minEscopo: el('bq-mine').value, minIds: escolhidos('bq-mins') };
    if (!p.inicio) return erro('Informe a data de início.');
    if (p.fim < p.inicio) return erro('A data final é anterior à inicial.');
    if (!p.motivo) return erro('Informe o motivo.');
    if (!p.cultos && p.gcEscopo === 'none' && p.minEscopo === 'none') return erro('Escolha o que fica sem atividade.');
    btn.disabled = true;
    U().rpc('v39_block_save', { p_church_id: S.igreja, p: p }).then(function (r) {
      var ev = (r && r.eventos) || [];
      U().fecharModal(); U().toast('Agenda bloqueada.'); carregar(true);
      if (ev.length) U().modal('<h2>Já havia atividades marcadas</h2><div class="sb">Elas continuam na agenda. Cancele as que não vão acontecer:</div><ul>' +
        ev.map(function (x) { return '<li>' + br(x.data) + ' · ' + esc(x.nome) + '</li>'; }).join('') + '</ul>');
    }).catch(function (e) { btn.disabled = false; erro(texto(e)); });
  }
  function cancelar(id) {
    var pede = window.gPedirTexto ? window.gPedirTexto({ titulo: 'Cancelar bloqueio', texto: 'Informe o motivo do cancelamento.' }) : Promise.resolve(window.prompt('Motivo do cancelamento do bloqueio'));
    Promise.resolve(pede).then(function (m) {
      if (!m || !String(m).trim()) return;
      return U().rpc('v39_block_cancel', { p_church_id: S.igreja, p_id: id, p_motivo: String(m).trim() }).then(function () { U().fecharModal(); U().toast('Bloqueio cancelado.'); carregar(true); });
    }).catch(function (e) { U().toast(texto(e), 'erro'); });
  }
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('button[data-bq]');
    if (!t) return;
    var a = t.getAttribute('data-bq'), v = t.getAttribute('data-v');
    var gc = t.getAttribute('data-gc'), min = t.getAttribute('data-min');
    if (a === 'abrir') abrir(null, gc ? { gcEscopo: 'selected', gcIds: [gc] } : min ? { minEscopo: 'selected', minIds: [min] } : null);
    else if (a === 'editar') abrir(v);
    else if (a === 'salvar') salvar(t);
    else if (a === 'cancelar') cancelar(v);
    else if (a === 'todos') { el('bq-cultos').checked = true; ['bq-gce', 'bq-mine'].forEach(function (i) { el(i).value = 'all'; }); el('bq-gcs').style.display = el('bq-mins').style.display = 'none'; }
  });
  document.addEventListener('change', function (ev) {
    var t = ev.target;
    if (!t || !t.getAttribute || t.getAttribute('data-bq') !== 'escopo') return;
    var box = el(t.id === 'bq-gce' ? 'bq-gcs' : 'bq-mins'); if (box) box.style.display = t.value === 'selected' ? '' : 'none';
  });

  function estilo() {
    if (document.getElementById('css-bloqueios')) return;
    var s = document.createElement('style'); s.id = 'css-bloqueios';
    s.textContent = '.blq-selo{display:inline-block;background:var(--g-lavender-soft);color:var(--g-lavender-ink,var(--g-graphite));border:1px solid var(--g-lavender);border-radius:6px;padding:1px 7px;font-size:11px;font-weight:700;line-height:1.5;white-space:normal;text-transform:none;letter-spacing:0;vertical-align:middle}';
    document.head.appendChild(s);
  }
  estilo();
})();
