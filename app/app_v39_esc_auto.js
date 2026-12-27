/* 2Gather v39 - ESC-AUTO-1: escala automatica (gerar, revisar, trocar, publicar) e restricoes por membro.
   O banco calcula a proposta (v39_min_sched_generate); nada e gravado nem avisado antes de "Publicar".
   Requer sql/ESC_AUTO_1_aplicar.sql. Carregar depois de app_v39_ministerios.js. */
(function () {
  'use strict';
  if (window.G2_ESCAUTO) return;
  var X = window.G2_ESCAUTO = { versao: 'ESC-AUTO-4' };
  console.info('[2Gather] escala automatica ' + X.versao);
  function U() { return window.G2_MIN && G2_MIN._u; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function $(id) { return document.getElementById(id); }
  function erro(e) { var t = String((e && e.message) || e); U().toast(/v39_min_sched|PGRST202|schema cache/.test(t) ? 'A escala automática ainda não foi ativada no banco.' : (U().traduz ? U().traduz(e) : t), true); }
  var S = { min: null, kids: false, cfg: null, prop: null, qtd: 4, troca: null, regra: null, publicando: false };
  var DIAS = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'], PER = [['manha', 'Manhã'], ['tarde', 'Tarde'], ['noite', 'Noite']];

  (function () {
    var st = document.createElement('style');
    st.textContent = '.ea-chips{display:flex;flex-wrap:wrap;gap:8px}.ea-chip{min-height:44px;padding:0 16px;border-radius:var(--g-r-full);border:1px solid var(--g-line);background:var(--g-surface);color:var(--g-muted);font:600 14px var(--g-font-ui);cursor:pointer}.ea-chip.on{background:var(--g-ink);border-color:var(--g-ink);color:var(--g-surface)}' +
      '.ea-row{display:flex;gap:12px;align-items:center;min-height:56px;border-bottom:1px solid var(--g-line);padding:8px 0}.ea-row .info{flex:1;min-width:0}.ea-num{display:flex;align-items:center;gap:10px;font:800 18px var(--g-font-display);color:var(--g-ink)}.ea-num button{width:44px;height:44px;border:0;border-radius:var(--g-r-md);background:var(--g-cloud);color:var(--g-ink);font-size:22px;cursor:pointer}' +
      '.ea-ev{margin:16px 0 2px;font:700 15px var(--g-font-display);color:var(--g-ink)}.ea-bar{height:8px;border-radius:var(--g-r-full);background:var(--g-cloud);margin-top:4px}.ea-bar i{display:block;height:100%;border-radius:var(--g-r-full);background:var(--g-ink)}';
    (document.head || document.documentElement).appendChild(st);
  })();

  X.botao = function (m, lid) {
    return lid && m.status === 'active' ? '<button class="g-btn g-btn--primary g-btn--lg" data-ea="abrir" data-v="' + esc(m.id) + '" style="width:100%">Gerar escala automática</button><div class="gap"></div>' : '';
  };
  /* ESC-EVENTO-1: no culto já criado (inclusive os que vêm da agenda da igreja) o líder gera sugestões só para ele ou exclui a escala */
  X.noEvento = function (m, e) {
    if (!m || !e || !e.id || e.travado || e.status === 'completed' || e.status === 'cancelled') return '';
    EV = e;
    var louvor = !!(window.G2_REP && window.G2_LOUVOR && window.G2_LOUVOR(m));
    return '<div style="display:flex;flex-direction:column;gap:8px;margin:0 0 10px"><button type="button" class="g-btn g-btn--primary" data-ea="evento">Gerar sugestões automaticamente</button>' +
      (louvor ? '<button type="button" class="g-btn g-btn--outline" data-ea="musicas">Sugerir músicas</button>' : '') +
      (!louvor && m.tipo !== 'kids' ? '<button type="button" class="g-btn g-btn--outline" data-ea="locais">Sugerir locais</button>' : '') +
      '<button type="button" class="g-btn g-btn--outline" data-ea="excluir" style="color:var(--g-danger-ink)">Excluir escala</button></div>';
  };
  var EV = null;
  function doEvento() {
    var m = U().minAtual(); if (!m || !EV) return;
    abrir(m.id, EV);
  }
  function musicas() { var m = U().minAtual(); if (m && EV && window.G2_REP && G2_REP.gerarPara) G2_REP.gerarPara(m, EV); }
  function excluir() {
    var m = U().minAtual(), e = EV; if (!m || !e) return;
    if (!window.__gc.gPerguntar('Excluir a escala?', 'Excluir a escala deste culto? Ela é apagada de vez, em rascunho ou publicada, e não dá para recuperar. Quem já tinha sido avisado recebe um aviso. O culto continua na agenda.', 'Excluir', function () { excluir(); })) return;
    var feito = function () { U().fecharModal(); U().toast('Escala excluída.'); G2_MIN.recarregar(); };
    var p = U().rpc('v39_min_event_schedule_delete', { p: { ministerioId: m.id, eventoId: e.id } });
    p.then(feito).catch(erro);
  }
  X.botaoRestricoes = function (m, p) {
    return p && m.status === 'active' ? '<div class="gap"></div><button class="g-btn g-btn--outline" data-ea="regra" data-v="' + esc(p.pessoaId) + '">Restrições para escala</button>' : '';
  };

  /* quantidades e restrições à vista em Funções, Salas e Equipe (só leitura; quem não pode gerar não vê nada) */
  var C = {};
  X.info = function (m, tipo, id) {
    var c = C[m.id];
    if (!c) {
      c = C[m.id] = { carregando: true };
      U().rpc('v39_min_sched_config', { p_ministry_id: m.id }).then(function (r) { C[m.id] = r || {}; U().pintar(); }).catch(function () { C[m.id] = {}; });
    }
    var it = ((tipo === 'regras' ? c.regras : c[tipo]) || []).filter(function (x) { return (tipo === 'regras' ? x.pessoaId : x.id) === id; })[0];
    if (!it) return '';
    var t = [];
    if (tipo === 'funcoes') t.push(it.lideranca ? 'não entra no sorteio' : it.porEvento ? it.porEvento + ' por evento' : '');
    else if (tipo === 'salas') t.push(it.professores + ' professor(es)' + (it.auxiliares ? ' + ' + it.auxiliares + ' auxiliar(es)' : '') + ' por culto');
    else {
      if (it.maxMes != null) t.push('até ' + it.maxMes + ' por mês');
      if (it.dias) t.push('só ' + it.dias.map(function (d) { return DIAS[d]; }).join(', '));
      if (it.periodos) t.push(PER.filter(function (p) { return it.periodos.indexOf(p[0]) >= 0; }).map(function (p) { return p[1].toLowerCase(); }).join(' e '));
      if (it.semanasSeguidas === false) t.push('sem semanas seguidas');
      if ((it.nuncaCom || []).length) t.push('tem "nunca junto com"');
    }
    t = t.filter(Boolean).join(' · ');
    return t ? '<div class="sb">' + esc(t) + '</div>' : '';
  };
  function abrir(minId, evento) {
    var m = U().minAtual(); if (!m || m.id !== minId) return;
    S.min = minId; S.kids = m.tipo === 'kids'; S.prop = null; S.ev = evento && evento.id ? evento : null;
    U().modal('<h2 class="g-h2">Gerar escala</h2><div class="sb">Carregando…</div>');
    U().rpc('v39_min_sched_config', { p_ministry_id: minId }).then(function (c) { S.cfg = c; pintarPergunta(); }).catch(function (e) { U().fecharModal(); erro(e); });
  }
  function contador(tipo, id, campo, valor, rotulo, sub) {
    return '<div class="ea-row"><div class="info"><div class="nm">' + esc(rotulo) + '</div><div class="sb">' + esc(sub) + '</div></div><div class="ea-num"><button data-ea="menos" data-t="' + tipo + '" data-v="' + esc(id) + '" data-c="' + campo + '" aria-label="Menos">−</button><span>' + valor + '</span><button data-ea="mais" data-t="' + tipo + '" data-v="' + esc(id) + '" data-c="' + campo + '" aria-label="Mais">+</button></div></div>';
  }
  /* ESC-AUTO-4: antes de gerar, diz o que falta (quantidade por função ou salas, e função marcada nas pessoas) */
  function total() {
    var c = S.cfg;
    return S.kids ? (c.salas || []).reduce(function (n, s) { return n + Number(s.professores || 0) + Number(s.auxiliares || 0); }, 0)
      : (c.funcoes || []).reduce(function (n, f) { return n + (f.lideranca ? 0 : Number(f.porEvento || 0)); }, 0);
  }
  function faltas() {
    var lista = (S.kids ? S.cfg.salas : (S.cfg.funcoes || []).filter(function (f) { return !f.lideranca; })) || [];
    if (!lista.length) return '';   // sem salas ou funções: o aviso de cadastro já aparece na lista
    var t = [], mb = U().membros(S.min);
    if (!total()) t.push('Toque em + para dizer quantas pessoas são precisas. Com tudo em zero, nada é gerado.');
    if (Array.isArray(mb)) {
      var aptos = mb.filter(function (p) { return (!p.status || p.status === 'active') && p.temLogin; });
      if (!aptos.length) t.push('Ninguém da equipe tem acesso ao app. Só quem tem acesso entra na escala.');
      else if (!S.kids) {
        var sem = lista.filter(function (f) { return !aptos.some(function (p) { return (p.funcoes || []).some(function (x) { return x.id === f.id; }); }); });
        var pedidas = sem.filter(function (f) { return f.porEvento > 0; });
        if (sem.length === lista.length) t.push('Ninguém com acesso ao app tem função marcada. Marque as funções de cada pessoa na aba Equipe.');
        else if (pedidas.length) t.push('Ninguém pode assumir: ' + pedidas.map(function (f) { return f.nome; }).join(', ') + '. Marque essas funções nas pessoas, na aba Equipe.');
      }
    }
    return t.length ? '<div class="g-alert g-alert--warning">' + t.map(esc).join('<br>') + '</div>' : '';
  }
  function pintarPergunta() {
    var c = S.cfg, linhas = '';
    if (S.kids) linhas = (c.salas || []).map(function (s) { return contador('salas', s.id, 'professores', s.professores, s.nome, 'professores por culto') + contador('salas', s.id, 'auxiliares', s.auxiliares, s.nome, 'auxiliares por culto'); }).join('');
    else linhas = (c.funcoes || []).filter(function (f) { return !f.lideranca; }).map(function (f) { return contador('funcoes', f.id, 'porEvento', f.porEvento, f.nome, 'pessoas por evento'); }).join('');
    U().modal('<h2 class="g-h2">Gerar escala</h2>' + (S.ev ? '<div class="sb">Só para ' + esc(S.ev.nome) + ' · ' + esc(quando(S.ev.inicio)) + '. Quem já está na escala continua.</div>' : '<label for="ea-qtd">Para quantos cultos?</label><select id="ea-qtd">' +
      [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(function (n) { return '<option value="' + n + '"' + ((S.qtd || 4) === n ? ' selected' : '') + '>' + (n === 1 ? 'Só o próximo culto' : 'Os próximos ' + n + ' cultos') + '</option>'; }).join('') + '</select>') + '<label>Quantos são precisos?</label>' + (linhas || '<div class="g-alert g-alert--warning">' + (S.kids ? 'Cadastre as salas do Kids antes.' : 'Cadastre as funções do ministério antes.') + '</div>') + '<div id="ea-falta">' + faltas() + '</div>' +
      '<div class="sb" style="margin-top:10px">Considera funções de cada pessoa, dias indisponíveis, restrições e quem serviu menos no ano. Ninguém é avisado antes de você publicar.</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--lg" data-ea="gerar">Gerar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function mudarQtd(t, delta) {
    var lista = S.cfg[t.getAttribute('data-t')] || [], it = lista.filter(function (x) { return x.id === t.getAttribute('data-v'); })[0], campo = t.getAttribute('data-c');
    if (!it) return; it[campo] = Math.max(0, Math.min(20, Number(it[campo] || 0) + delta)); t.parentNode.querySelector('span').textContent = it[campo];
    var av = $('ea-falta'); if (av) av.innerHTML = faltas();
  }
  function iso(d) { return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function gerar(bt) {
    if (!total()) return U().toast((S.cfg[S.kids ? 'salas' : 'funcoes'] || []).length ? 'Diga quantas pessoas são precisas, no botão +.' : (S.kids ? 'Cadastre as salas do Kids antes.' : 'Cadastre as funções do ministério antes.'), true);
    if (bt) bt.disabled = true;
    var p = { ministerioId: S.min }; p[S.kids ? 'salas' : 'funcoes'] = S.cfg[S.kids ? 'salas' : 'funcoes'];
    S.qtd = Number(($('ea-qtd') || {}).value) || S.qtd || 4;
    var de = S.ev ? new Date(S.ev.inicio) : new Date(), ate = S.ev ? new Date(S.ev.inicio) : new Date(Date.now() + 100 * 864e5);
    U().rpc('v39_min_sched_need_save', { p: p }).then(function () { C = {}; var a = { p_ministry_id: S.min, p_de: iso(de), p_ate: iso(ate) }; if (!S.ev) a.p_limite = S.qtd; return U().rpc('v39_min_sched_generate', a); })
      .then(function (r) { if (S.ev && r) r.eventos = (r.eventos || []).filter(function (x) { return x.eventoId === S.ev.id; }); S.prop = r; pintarRascunho(); }).catch(function (e) { if (bt) bt.disabled = false; erro(e); });
  }
  function quando(i) { var d = new Date(i); return d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }) + ' · ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function papel(v) { return (v.sala ? v.sala + ' · ' : '') + v.papel; }
  function pintarRascunho() {
    var evs = S.prop.eventos || [], vazias = 0, novas = 0;
    var corpo = evs.map(function (e, i) {
      return '<div class="ea-ev">' + esc(e.nome) + ' · ' + esc(quando(e.inicio)) + '</div>' +
        (e.fixos || []).map(function (f) { return '<div class="ea-row"><div class="info"><div class="nm">' + esc(f.nome) + '</div><div class="sb">' + esc(papel(f)) + ' · ' + ({ confirmed: 'já confirmou', declined: 'não pode', pending: 'já avisado, sem resposta' }[f.resposta] || '') + '</div></div></div>'; }).join('') +
        (e.vagas || []).map(function (v, j) {
          if (v.pessoaId) novas++; else vazias++;
          return '<div class="ea-row"><div class="info"><div class="nm"' + (v.pessoaId ? '' : ' style="color:var(--g-danger-ink)"') + '>' + esc(v.pessoaId ? v.nome : 'Falta 1 pessoa') + '</div><div class="sb">' + esc(papel(v)) + '</div></div><button class="g-btn g-btn--outline g-btn--sm" data-ea="trocar" data-v="' + i + ':' + j + '">' + (v.pessoaId ? 'Trocar' : 'Escolher') + '</button></div>';
        }).join('') + (!(e.vagas || []).length && !(e.fixos || []).length ? '<div class="sb">Nenhuma vaga neste evento (confira as quantidades).</div>' : '');
    }).join('');
    U().modal('<h2 class="g-h2">Rascunho</h2>' + (evs.length ? '' : '<div class="g-alert g-alert--warning">Não há eventos deste ministério no período. Crie em Escala, "+ Evento do ministério".</div>') +
      (vazias ? '<div class="g-alert g-alert--warning">' + vazias + ' vaga(s) sem ninguém disponível.</div>' : '') + (novas ? '<div class="sb">Ninguém foi avisado ainda. Ao publicar, cada pessoa recebe o pedido de confirmação.</div>' : '') + corpo +
      '<div class="gap"></div>' + (novas ? '<button class="g-btn g-btn--primary g-btn--lg" data-ea="publicar">Publicar e avisar (' + novas + ')</button><div class="gap"></div>' : '') +
      (novas && S.ev && !S.kids ? '<button class="g-btn g-btn--outline" data-ea="rascunho">Salvar rascunho (sem avisar)</button><div class="gap"></div>' : '') +
      (evs.length ? '<button class="g-btn g-btn--outline" data-ea="ano">Participação no ano</button><div class="gap"></div>' : '') + '<button class="g-btn g-btn--outline" data-a="fechar">' + (novas ? 'Descartar rascunho' : 'Fechar') + '</button>');
  }
  function podeFuncao(p, v) { return S.kids ? !!p[v.papel] : (p.funcoes || []).indexOf(v.funcaoId) >= 0; }
  function vezes(pid) { var x = (S.prop.participacao || []).filter(function (p) { return p.pessoaId === pid; })[0]; return x ? x.ano : 0; }
  function trocar(chave) {
    var k = chave.split(':'), e = S.prop.eventos[k[0]], v = e.vagas[k[1]]; S.troca = { e: +k[0], v: +k[1] };
    var usados = {}; (e.fixos || []).concat(e.vagas).forEach(function (x) { if (x.pessoaId) usados[x.pessoaId] = true; });
    var l = (e.pessoas || []).filter(function (p) { return !usados[p.pessoaId] && podeFuncao(p, v); }).sort(function (a, b) { return vezes(a.pessoaId) - vezes(b.pessoaId); });
    function linha(p, forte) { return '<div class="ea-row"><div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + esc(forte && p.motivo ? p.motivo : 'serviu ' + vezes(p.pessoaId) + ' vez(es) no ano') + '</div></div><button class="g-btn g-btn--sm ' + (forte ? 'g-btn--outline' : 'g-btn--primary') + '" data-ea="escolher" data-v="' + esc(p.pessoaId) + '">' + (forte ? 'Assim mesmo' : 'Escolher') + '</button></div>'; }
    var ok = l.filter(function (p) { return !p.motivo; }), nao = l.filter(function (p) { return p.motivo; });
    U().modal('<h2 class="g-h2">Quem entra?</h2><div class="sb">' + esc(papel(v)) + ' · ' + esc(quando(e.inicio)) + '</div>' +
      (ok.length ? '<label>Podem</label>' + ok.map(function (p) { return linha(p, false); }).join('') : '<div class="g-empty">Ninguém livre para esta função.</div>') +
      (nao.length ? '<label>Com restrição</label>' + nao.map(function (p) { return linha(p, true); }).join('') : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-ea="escolher" data-v="">Deixar a vaga vazia</button><div class="gap"></div><button class="g-btn g-btn--outline" data-ea="voltar">Voltar</button>');
  }
  function escolher(pid) {
    var e = S.prop.eventos[S.troca.e], v = e.vagas[S.troca.v], part = S.prop.participacao || [];
    function soma(id, n) { part.forEach(function (p) { if (p.pessoaId === id) { p.ano += n; p.propostas += n; } }); }
    if (v.pessoaId) soma(v.pessoaId, -1);
    var p = (e.pessoas || []).filter(function (x) { return x.pessoaId === pid; })[0];
    v.pessoaId = p ? p.pessoaId : null; v.nome = p ? p.nome : null;
    if (p) soma(pid, 1);
    pintarRascunho();
  }
  function participacao() {
    var l = (S.prop.participacao || []).slice().sort(function (a, b) { return b.ano - a.ano; }), max = Math.max(1, l.length ? l[0].ano : 1);
    U().modal('<h2 class="g-h2">Participação no ano</h2><div class="sb">Já contando o rascunho.</div>' + l.map(function (p) {
      return '<div class="ea-row"><div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + p.ano + ' vez(es) no ano · ' + p.propostas + ' neste rascunho</div><div class="ea-bar"><i style="width:' + Math.round(p.ano / max * 100) + '%"></i></div></div></div>';
    }).join('') + '<div class="gap"></div><button class="g-btn g-btn--outline" data-ea="voltar">Voltar ao rascunho</button>');
  }
  /* publica pelas mesmas RPCs da escala manual (permissão, aviso e auditoria continuam no banco) */
  function publicar(bt, rascunho) {
    if (S.publicando) return; S.publicando = true; if (bt) { bt.disabled = true; bt.textContent = 'Publicando…'; }
    var chamadas = [];
    (S.prop.eventos || []).forEach(function (e) {
      var novas = (e.vagas || []).filter(function (v) { return v.pessoaId; }); if (!novas.length) return;
      if (S.kids) {
        var salas = {}; novas.forEach(function (v) { salas[v.salaId] = true; });
        Object.keys(salas).forEach(function (sala) {
          var l = (e.fixos || []).concat(novas).filter(function (x) { return x.salaId === sala; }).map(function (x) { return { pessoaId: x.pessoaId, funcao: x.papel }; });
          chamadas.push(['v39_kids_event_room_staff_set', { p: { ministerioId: S.min, salaId: sala, professores: l } }]);
        });
      } else {
        var eq = (e.fixos || []).concat(novas).map(function (x) { return { pessoaId: x.pessoaId, funcaoId: x.funcaoId || null, funcao: x.funcaoId ? null : x.papel }; });
        chamadas.push(['v39_min_event_staff_set', { p: { ministerioId: S.min, eventoId: e.eventoId, equipe: eq, publicar: !rascunho } }]);
      }
    });
    var feitas = 0;
    chamadas.reduce(function (pr, c) { return pr.then(function () { return U().rpc(c[0], c[1]).then(function () { feitas++; }); }); }, Promise.resolve())
      .then(function () { S.publicando = false; U().fecharModal(); U().toast(rascunho ? 'Rascunho salvo. Ninguém foi avisado.' : 'Escala publicada. A equipe foi avisada para confirmar.'); G2_MIN.recarregar(); })
      .catch(function (e) { S.publicando = false; erro(e); U().toast('Publicado em parte (' + feitas + ' de ' + chamadas.length + '). Gere de novo para completar.', true); U().fecharModal(); G2_MIN.recarregar(); });
  }

  /* restrições do membro */
  function regra(pid) {
    C = {};
    var m = U().minAtual(); if (!m) return;
    S.min = m.id;
    var mb = (U().membros(m.id) || []).filter(function (p) { return p.status !== 'ended'; });
    var eu = mb.filter(function (p) { return p.pessoaId === pid; })[0]; if (!eu) return;
    U().modal('<h2 class="g-h2">' + esc(eu.nome) + '</h2><div class="sb">Carregando…</div>');
    U().rpc('v39_min_sched_config', { p_ministry_id: m.id }).then(function (c) {
      var r = (c.regras || []).filter(function (x) { return x.pessoaId === pid; })[0] || {};
      S.regra = { pid: pid, nome: eu.nome, maxMes: r.maxMes == null ? 0 : r.maxMes, semLimite: r.maxMes == null, dias: r.dias || [0, 1, 2, 3, 4, 5, 6], periodos: r.periodos || ['manha', 'tarde', 'noite'],
        seguidas: r.semanasSeguidas !== false, nunca: r.nuncaCom || [], com: r.preferirCom || '', obs: r.obs || '', outros: mb.filter(function (p) { return p.pessoaId !== pid; }) };
      pintarRegra();
    }).catch(function (e) { U().fecharModal(); erro(e); });
  }
  function chips(campo, ops, sel) { return '<div class="ea-chips">' + ops.map(function (o) { return '<button class="ea-chip' + (sel.indexOf(o[0]) >= 0 ? ' on' : '') + '" data-ea="chip" data-c="' + campo + '" data-v="' + o[0] + '" aria-pressed="' + (sel.indexOf(o[0]) >= 0) + '">' + esc(o[1]) + '</button>'; }).join('') + '</div>'; }
  function pintarRegra() {
    var r = S.regra;
    U().modal('<h2 class="g-h2">' + esc(r.nome) + '</h2><div class="sb">Restrições para a escala automática.</div>' +
      '<label>No máximo por mês</label><div class="ea-num"><button data-ea="max" data-v="-1" aria-label="Menos">−</button><span>' + (r.semLimite ? 'sem limite' : r.maxMes) + '</span><button data-ea="max" data-v="1" aria-label="Mais">+</button></div>' +
      '<label>Dias que pode</label>' + chips('dias', DIAS.map(function (d, i) { return [i, d]; }), r.dias) +
      '<label>Horários que pode</label>' + chips('periodos', PER, r.periodos) +
      '<label>Semanas seguidas</label>' + chips('seguidas', [['sim', 'Pode'], ['nao', 'Não pode']], [r.seguidas ? 'sim' : 'nao']) +
      (r.outros.length ? '<label>Nunca junto com</label>' + chips('nunca', r.outros.map(function (p) { return [p.pessoaId, p.nome]; }), r.nunca) +
        '<label>De preferência junto com</label><select id="ea-com"><option value="">Ninguém</option>' + r.outros.map(function (p) { return '<option value="' + esc(p.pessoaId) + '"' + (r.com === p.pessoaId ? ' selected' : '') + '>' + esc(p.nome) + '</option>'; }).join('') + '</select>' : '') +
      '<label>Observação do líder</label><input id="ea-obs" maxlength="300" value="' + esc(r.obs) + '">' +
      '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--lg" data-ea="salvarRegra">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function guardarTexto() { var r = S.regra; if ($('ea-obs')) r.obs = $('ea-obs').value; if ($('ea-com')) r.com = $('ea-com').value; }
  function chip(t) {
    var r = S.regra, c = t.getAttribute('data-c'), v = t.getAttribute('data-v'); guardarTexto();
    if (c === 'seguidas') r.seguidas = v === 'sim';
    else { var x = c === 'dias' ? Number(v) : v, i = r[c].indexOf(x); if (i >= 0) r[c].splice(i, 1); else r[c].push(x); }
    pintarRegra();
  }
  function salvarRegra(bt) {
    var r = S.regra; guardarTexto();
    if (!r.dias.length || !r.periodos.length) return U().toast('Deixe pelo menos um dia e um horário.', true);
    if (bt) bt.disabled = true;
    U().rpc('v39_min_sched_rule_save', { p: { ministerioId: S.min, pessoaId: r.pid, maxMes: r.semLimite ? null : r.maxMes, dias: r.dias.length === 7 ? null : r.dias, periodos: r.periodos.length === 3 ? null : r.periodos,
      semanasSeguidas: r.seguidas, nuncaCom: r.nunca, preferirCom: r.com || null, obs: r.obs } })
      .then(function () { C = {}; U().fecharModal(); U().toast('Restrições salvas.'); U().pintar(); }).catch(function (e) { if (bt) bt.disabled = false; erro(e); });
  }

  var ACOES = {
    abrir: function (v) { abrir(v); }, menos: function (v, t) { mudarQtd(t, -1); }, mais: function (v, t) { mudarQtd(t, 1); },
    gerar: function (v, t) { gerar(t); }, trocar: trocar, escolher: escolher, voltar: pintarRascunho, ano: participacao, publicar: function (v, t) { publicar(t); }, rascunho: function (v, t) { publicar(t, true); },
    evento: doEvento, musicas: musicas, locais: function () { if (window.G2_MINESC) G2_MINESC.sugerirLocais(); }, excluir: excluir,
    regra: regra, chip: function (v, t) { chip(t); }, salvarRegra: function (v, t) { salvarRegra(t); },
    max: function (v) { var r = S.regra; guardarTexto(); if (r.semLimite) { if (+v > 0) { r.semLimite = false; r.maxMes = 1; } } else if (r.maxMes + (+v) < 0) r.semLimite = true; else r.maxMes = Math.min(31, r.maxMes + (+v)); pintarRegra(); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest('[data-ea]'); if (!t || !U()) return;
    if (!t.closest('#g2min') && !t.closest('#modal')) return;
    var a = t.getAttribute('data-ea'); if (!ACOES[a]) return;
    ev.preventDefault(); ev.stopPropagation();
    ACOES[a](t.getAttribute('data-v'), t);
  });
})();
