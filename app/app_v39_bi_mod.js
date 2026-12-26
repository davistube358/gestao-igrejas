/* BI-2: Relatórios > Módulos. Um resumo por módulo, só com as consultas de LEITURA que cada módulo já usa; o banco decide
   o que cada pessoa vê (módulo sem acesso some). Não grava nada. v39_fin_report fica de fora de propósito (gera registro de
   auditoria a cada chamada). Instituto: só totais, sem nomes. Carregar DEPOIS do app_v39_bi.js. */
(function () {
  'use strict';
  if (window.G2_BIMOD || !window.G2_BI) return;
  var M = window.G2_BIMOD = { versao: 'BI-2' };
  var S = { chave: '', t: 0, carregando: false, d: {}, erros: {} };
  var U = window.G2_BI.ui;

  function G() { return window.__gc || null; }
  var esc = U.esc, kpi = U.kpi, barraH = U.barraH, tabela = U.tabela, titulo = U.titulo, vazio = U.vazio, pc = U.pc, num = U.num;
  function brl(v) { return Number(v || 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }); }
  function dm(d) { var p = String(d || '').slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] : ''; }
  function iso(d) { return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function pode(p) { return !!(G().pode && G().pode(p)); }
  function media(l) { return l.length ? l.reduce(function (s, v) { return s + v; }, 0) / l.length : 0; }
  function um(v) { return Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 1 }); }
  function vivos(l) { return (l || []).filter(function (x) { return !x.deleted; }); }
  function caixa(inner) { return '<div class="g-card">' + inner + '</div>'; }
  function kpis(l) { return '<div class="bi-kpis">' + l.join('') + '</div>'; }
  function abrir(aba, rot) { return '<button type="button" class="g-btn g-btn--ghost" data-a="aba" data-v="' + aba + '">' + rot + '</button>'; }

  /* ── leitura ── */
  function rpc(nome, args) {
    var V = window.G2_V39 || {}, u = (G().cfg() || {}).usuario || {};
    var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pronto.then(function () {
      if (!V.client) throw new Error('Sem conexão com o servidor.');
      var b = V.client.schema('app'), a = args || {}; a.p_church_id = u.igrejaId;
      return (b.__rpcOriginal || b.rpc).call(b, nome, a);
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function semAcesso(e) { return /DENIED|permission|permiss/i.test(String((e && (e.message || e.code)) || '') + String((e && e.details) || '')); }
  /* cada leitura é independente: falha de uma não esconde as outras */
  function ler(chave, promessa, d, erros) {
    return promessa.then(function (r) { d[chave] = r; }, function (e) { if (!semAcesso(e)) erros[chave] = 1; });
  }

  function carregar(P) {
    var d = {}, erros = {}, ate = new Date();
    var fila = [], mes = String(P.ate).slice(0, 7), lista = function (v) { return Array.isArray(v) ? v : []; };
    if (window.G2_MIN) fila.push(ler('min', rpc('v39_min_list'), d, erros).then(function () {
      var ms = lista(d.min).filter(function (m) { return m.status !== 'inactive' && m.status !== 'closed' && !m.encerradoEm; }).slice(0, 15), sub = [];
      d.escalas = {}; d.vaq = {};
      ms.forEach(function (m) {
        var kids = m.tipo === 'kids';
        sub.push(ler(m.id, rpc(kids ? 'v39_kids_schedule_summary' : 'v39_min_schedule_summary', { p_ministry_id: m.id }), d.escalas, {}));
        if (m.meuPapel || pode('ministries.manage')) sub.push(ler(m.id, rpc('v39_vaq_painel', { p_ministry_id: m.id }), d.vaq, {}));
      });
      if (ms.some(function (m) { return m.tipo === 'kids'; })) sub.push(ler('kids', rpc('v39_kids_culto_counts', { p_culto_ids: null }), d, erros));
      return Promise.all(sub);
    }));
    if (pode('instituto') || pode('prontuario')) fila.push(ler('inst', rpc('v39_inst_dados', { p_de: P.de, p_ate: P.ate }), d, erros));
    if (pode('instMercado') || pode('institutoAdmin')) fila.push(ler('mercado', rpc('v39_est_dados', { p_tipo: 'mercado' }), d, erros));
    if (pode('instFarmacia') || pode('institutoAdmin')) fila.push(ler('farmacia', rpc('v39_est_dados', { p_tipo: 'farmacia' }), d, erros));
    if (pode('relFin') || pode('financeiro')) {
      fila.push(ler('fin', rpc('v39_fin_overview', { p_year: +mes.slice(0, 4), p_month: +mes.slice(5, 7) }), d, erros));
      fila.push(ler('camp', rpc('v39_fin_campaigns'), d, erros));
    }
    if (window.G2_ATEND && window.G2_ATEND.pode && window.G2_ATEND.pode()) {
      fila.push(ler('msgs', rpc('atend_broadcast_list'), d, erros));
      fila.push(ler('volume', rpc('atend_volume', { p_ignore: null }), d, erros));
    }
    if (window.G2_PLAN && window.G2_PLAN.pode && window.G2_PLAN.pode()) fila.push(ler('planos', rpc('v39_sp_plans'), d, erros).then(function () {
      var l = lista(d.planos), h = iso(ate);
      var atual = l.filter(function (p) { return p.inicio <= h && p.fim >= h; })[0] || l[0];
      if (!atual) return null;
      d.plano = atual;
      return ler('painelPlano', rpc('v39_sp_panel', { p_plan_id: atual.id, p_cycle_id: null }), d, erros);
    }));
    return Promise.all(fila).then(function () { return { d: d, erros: erros }; });
  }

  /* ── cultos (já estão no aparelho) ── */
  function secCultos(P) {
    if (!(pode('eventos') || pode('financeiro') || pode('recados') || pode('relFin') || pode('cultoValores') || pode('cultoValoresVer'))) return '';
    var todos = vivos(G().db().eventos).filter(function (e) { return e.data; });
    var conta = function (f) {
      var l = todos.filter(function (e) { return f(e.data) && e.data <= iso(new Date()); });
      var pres = l.map(function (e) { return +e.presentes || 0; }).filter(Boolean);
      var tot = function (k) { return l.reduce(function (s, e) { return s + (+e[k] || 0); }, 0); };
      return { l: l, pres: pres, med: media(pres), vis: tot('nVisitantes'), novos: tot('nVisNovos'), ret: tot('nVisRetornos') };
    };
    var a = conta(P.noPer), b = conta(P.noAnt), h = titulo('Cultos e eventos', esc(P.rot) + ' · comparado com ' + esc(P.antRot));
    if (!a.l.length) return h + vazio('Nenhum culto ou evento no período.');
    var tipos = {}; a.l.forEach(function (e) { var t = tipos[e.tipo || 'Culto'] = tipos[e.tipo || 'Culto'] || { n: 0, p: [], v: 0 }; t.n++; if (+e.presentes) t.p.push(+e.presentes); t.v += +e.nVisitantes || 0; });
    h += kpis([
      kpi(a.l.length, 'Realizados', b.l.length + ' no período anterior'),
      kpi(a.pres.length ? um(a.med) : '—', 'Presença média', b.pres.length && a.pres.length ? (a.med >= b.med ? '▲ ' : '▼ ') + um(Math.abs(a.med - b.med)) + ' vs. anterior' : 'sem base de comparação'),
      kpi(num(a.vis), 'Visitantes', num(a.novos) + ' novos · ' + num(a.ret) + ' retornos'),
      kpi(pc(a.pres.length, a.l.length) + '%', 'Com presença lançada', a.pres.length + ' de ' + a.l.length, a.pres.length < a.l.length ? 'bi-al' : '')]);
    return h + tabela(['Tipo', 'Quantidade', 'Presença média', 'Visitantes'], Object.keys(tipos).sort(function (x, y) { return tipos[y].n - tipos[x].n; }).map(function (k) {
      return [esc(k), tipos[k].n, tipos[k].p.length ? um(media(tipos[k].p)) : '—', tipos[k].v]; }));
  }

  /* ── ministérios e escalas ── */
  function secMin(d) {
    if (!d.min || !d.min.length) return '';
    var hj = iso(new Date()), lim = new Date(); lim.setDate(lim.getDate() + 30); lim = iso(lim);
    var datas = {}; vivos(G().db().eventos).forEach(function (e) { datas[e.id] = e.data; });
    var serve = {}, linhas = [], tc = 0, tt = 0, tr = 0, ts = 0, comEscala = 0;
    d.min.forEach(function (m) {
      var l = d.escalas && d.escalas[m.id];
      /* só o que ainda vai acontecer; evento que não está na agenda carregada (sem data) também conta */
      var prox = (Array.isArray(l) ? l : []).filter(function (x) { return !datas[x.eventoId] || datas[x.eventoId] >= hj; });
      var tot = 0, conf = 0, rec = 0, sem = 0;
      prox.forEach(function (x) {
        tot += +x.total || 0; conf += +x.confirmados || 0; rec += +x.recusados || 0; sem += +x.semResposta24h || 0;
        var dt = datas[x.eventoId];
        (x.escalados || []).forEach(function (p) {
          if (!p.pessoaId || (dt && dt > lim) || p.rascunho) return;
          var s = serve[p.pessoaId] = serve[p.pessoaId] || { nome: p.nome, n: 0, m: {} }; s.n++; s.m[m.nome] = 1;
        });
      });
      tc += conf; tt += tot; tr += rec; ts += sem; if (tot) comEscala++;
      linhas.push([esc(m.nome), m.membrosAtivos || 0, tot ? conf + ' de ' + tot : '<span class="g-badge g-badge--warning">sem escala</span>', rec, sem]);
    });
    var pessoas = Object.keys(serve).map(function (k) { return serve[k]; });
    var multi = pessoas.filter(function (p) { return Object.keys(p.m).length >= 2; });
    var muito = pessoas.filter(function (p) { return p.n >= 4; }).sort(function (a, b) { return b.n - a.n; });
    var membros = d.min.reduce(function (s, m) { return s + (+m.membrosAtivos || 0); }, 0);
    var h = titulo('Ministérios e escalas', 'Escalas dos próximos eventos.') + kpis([
      kpi(d.min.length, 'Ministérios', num(membros) + ' participações ativas'),
      kpi(tt ? pc(tc, tt) + '%' : '—', 'Escala confirmada', tc + ' de ' + tt),
      kpi(tr, 'Recusas'), kpi(ts, 'Sem resposta há 24h', '', ts ? 'bi-al' : ''),
      kpi(pessoas.length, 'Escalados em 30 dias', multi.length + ' em 2 ou mais ministérios'),
      kpi(muito.length, 'Risco de sobrecarga', '4 ou mais escalas em 30 dias', muito.length ? 'bi-al' : '')]);
    h += tabela(['Ministério', 'Pessoas', 'Confirmados', 'Recusas', 'Sem resposta'], linhas);
    if (muito.length) h += caixa('<b>Quem está servindo muito</b>' + muito.slice(0, 10).map(function (p) { return barraH(p.nome, p.n, muito[0].n, esc(Object.keys(p.m).join(', '))); }).join(''));
    return h + abrir('ministerios', 'Abrir Ministérios');
  }

  function secKids(d) {
    if (!d.kids) return '';
    var datas = {}; vivos(G().db().eventos).forEach(function (e) { datas[e.id] = e.data; });
    var l = Object.keys(d.kids).map(function (k) { var x = d.kids[k]; return { data: datas[k], k: +x.kids || 0, v: +x.visitantes || 0, f: +x.faltamRetirar || 0 }; })
      .filter(function (x) { return x.data && x.k; }).sort(function (a, b) { return a.data < b.data ? -1 : 1; }).slice(-8);
    var h = titulo('Kids', 'Últimos cultos com entrada registrada.');
    if (!l.length) return h + vazio('Nenhuma entrada de criança registrada.');
    var max = Math.max.apply(null, l.map(function (x) { return x.k; })), ult = l[l.length - 1];
    return h + kpis([kpi(um(media(l.map(function (x) { return x.k; }))), 'Crianças por culto', 'média de ' + l.length + ' culto(s)'),
      kpi(ult.k, 'No último (' + dm(ult.data) + ')', ult.v + ' visitante(s)'), kpi(l.reduce(function (s, x) { return s + x.v; }, 0), 'Visitantes no Kids'),
      kpi(ult.f, 'Faltam retirar', 'no último culto', ult.f ? 'bi-al' : '')]) + caixa(l.map(function (x) { return barraH(dm(x.data), x.k, max, x.v ? x.v + ' visit.' : ''); }).join(''));
  }

  function secVaquinha(d) {
    var l = [];
    Object.keys(d.vaq || {}).forEach(function (id) {
      var m = (d.min || []).filter(function (x) { return x.id === id; })[0] || {};
      ((d.vaq[id] || {}).vaquinhas || []).forEach(function (v) { l.push({ m: m.nome, t: v.titulo, meta: +v.meta || 0, rec: +v.recebido || 0, st: v.status }); });
    });
    if (!l.length) return '';
    return titulo('Vaquinhas') + tabela(['Vaquinha', 'Ministério', 'Recebido', 'Meta', 'Atingido'], l.map(function (v) {
      return [esc(v.t), esc(v.m), brl(v.rec), v.meta ? brl(v.meta) : '—', v.meta ? pc(v.rec, v.meta) + '%' : '—']; }));
  }

  function secTrein(P) {
    var db = G().db(), rs = vivos(db.reunioes), aulas = vivos(db.aulas);
    if (!rs.length) return '';
    var bloco = function (rot, filtro) {
      var l = rs.filter(filtro); if (!l.length) return '';
      var linhas = [], p = 0, t = 0, nA = 0, alunos = {};
      l.forEach(function (r) {
        var as = aulas.filter(function (a) { return a.reuniaoId === r.id && P.noPer(a.data); }), pr = 0, to = 0;
        as.forEach(function (a) { Object.keys(a.presencas || {}).forEach(function (k) { to++; if (a.presencas[k] === 'P') pr++; }); });
        (r.participantes || []).forEach(function (x) { alunos[x.chave] = 1; });
        p += pr; t += to; nA += as.length;
        linhas.push([esc(r.titulo), (r.participantes || []).length, as.length, to ? pc(pr, to) + '%' : '—']);
      });
      return titulo(rot, 'Aulas e presença em ' + esc(P.rot) + '.') + kpis([kpi(l.length, 'Turmas'), kpi(Object.keys(alunos).length, 'Pessoas inscritas'), kpi(nA, 'Aulas no período'), kpi(t ? pc(p, t) + '%' : '—', 'Presença')]) +
        tabela(['Turma', 'Inscritos', 'Aulas', 'Presença'], linhas);
    };
    return bloco('Treinamentos', function (r) { return !r.modulo; }) + bloco('Cursos do Instituto', function (r) { return r.modulo === 'inst'; });
  }

  function secInst(d, P) {
    if (!d.inst) return '';
    var ag = {}; (d.inst.agendas || []).forEach(function (a) { ag[a.id] = a; });
    var l = (d.inst.atendimentos || []).filter(function (a) { return a.status !== 'rescheduled' && P.noPer(a.data); });
    var st = function (s) { return l.filter(function (a) { return a.status === s; }).length; };
    var gente = {}, porArea = {};
    l.forEach(function (a) { if (a.pessoaId) gente[a.pessoaId] = 1; var g = ag[a.agendaId] || {}, k = g.especialidade || g.titulo || 'Outros'; porArea[k] = (porArea[k] || 0) + 1; });
    var h = titulo('Instituto', 'Atendimentos em ' + esc(P.rot) + '. Só totais, sem nomes.');
    if (!l.length) return h + vazio('Nenhum atendimento no período.');
    var ks = Object.keys(porArea).sort(function (a, b) { return porArea[b] - porArea[a]; });
    return h + kpis([kpi(l.length, 'Agendamentos'), kpi(st('completed'), 'Atendidos'), kpi(st('no_show'), 'Faltas', st('completed') + st('no_show') ? pc(st('no_show'), st('completed') + st('no_show')) + '% dos encerrados' : ''),
      kpi(st('cancelled'), 'Cancelados'), kpi(Object.keys(gente).length, 'Pessoas atendidas ou agendadas')]) + caixa(ks.map(function (k) { return barraH(k, porArea[k], porArea[ks[0]]); }).join(''));
  }

  function secEstoque(d, chave, rot, aba) {
    var x = d[chave]; if (!x || !x.resumo) return '';
    var r = x.resumo, baixos = (x.produtos || []).filter(function (p) { return p.ativa !== false && (+p.disponivel || 0) <= (+p.minimo || 0) && (+p.minimo || 0) > 0; }).slice(0, 10);
    return titulo(rot) + kpis([kpi(r.pessoasMes || 0, 'Pessoas no mês'), kpi(r.entregasHoje || 0, 'Entregas hoje'), kpi(r.abaixoMinimo || 0, 'Abaixo do mínimo', '', r.abaixoMinimo ? 'bi-al' : ''),
      kpi(r.zerados || 0, 'Zerados'), kpi(r.vencendo || 0, 'Vencendo'), kpi(r.vencidos || 0, 'Vencidos', '', r.vencidos ? 'bi-al' : '')]) +
      (baixos.length ? tabela(['Repor', 'Disponível', 'Mínimo'], baixos.map(function (p) { return [esc(p.nome), p.disponivel, p.minimo]; })) : '') + abrir(aba, 'Abrir ' + rot);
  }

  function secFin(d) {
    var h = '';
    if (d.fin) {
      var cs = d.fin.contas || [], saldo = cs.reduce(function (s, a) { return s + (+a.saldoAtual || 0); }, 0);
      h += titulo('Financeiro', 'Saldo atual das contas. Receitas, despesas e relatórios continuam no Financeiro.') +
        kpis([kpi(brl(saldo), 'Saldo atual', cs.length + ' conta(s)', saldo < 0 ? 'bi-al' : '')]) + (cs.length ? tabela(['Conta', 'Saldo'], cs.map(function (a) { return [esc(a.nome), brl(a.saldoAtual)]; })) : '') + abrir('financeiro', 'Abrir Financeiro');
    }
    var c = Array.isArray(d.camp) ? d.camp : [];
    if (c.length) h += titulo('Campanhas') + tabela(['Campanha', 'Meta', 'Acordado', 'Recebido', 'Atingido'], c.map(function (x) {
      return [esc(x.nome), x.meta ? brl(x.meta) : '—', brl(x.acordado), brl(x.recebido), x.meta ? pc(x.recebido, x.meta) + '%' : '—']; }));
    return h;
  }

  function secMsgs(d, P) {
    if (!d.msgs && !d.volume) return '';
    var l = (Array.isArray(d.msgs) ? d.msgs : []).filter(function (m) { return P.noPer(m.quando); });
    var tot = function (k) { return l.reduce(function (s, m) { return s + (+m[k] || 0); }, 0); };
    var env = tot('enviadas'), falhas = tot('falhas'), v = d.volume || {};
    return titulo('Mensagens', 'Comunicados de ' + esc(P.rot) + ' (entre os 100 mais recentes).') + kpis([kpi(l.length, 'Comunicados'), kpi(num(env), 'Enviadas'), kpi(num(tot('entregues')), 'Entregues'),
      kpi(num(falhas), 'Falhas', env + falhas ? pc(falhas, env + falhas) + '%' : '', falhas ? 'bi-al' : ''), v.limite ? kpi(v.usadas24h || 0, 'Usadas em 24h', 'limite de ' + v.limite) : '']) + abrir('atendimento', 'Abrir Mensagens');
  }

  function secPlano(d) {
    var p = d.painelPlano; if (!p) return '';
    var a = p.acoes || {}, metas = p.metas || [];
    var h = titulo('Planejamento', esc((d.plano || {}).tema || '')) + kpis([kpi((a.concluidas || 0) + ' de ' + (a.total || 0), 'Ações concluídas'), kpi(a.emAndamento || 0, 'Em andamento'),
      kpi(a.atrasadas || 0, 'Atrasadas', '', a.atrasadas ? 'bi-al' : ''), kpi(a.bloqueadas || 0, 'Bloqueadas', '', a.bloqueadas ? 'bi-al' : '')]);
    if (metas.length) h += tabela(['Meta', 'Objetivo', 'Alvo', 'Realizado', 'Atingimento'], metas.map(function (m) {
      return [esc(m.nome), esc(typeof m.objetivo === 'string' ? m.objetivo : ''), m.meta == null ? '—' : num(m.meta), m.realizado == null ? '—' : num(m.realizado), m.atingimento == null ? '—' : Math.round(m.atingimento) + '%']; }));
    return h + abrir('planejamento', 'Abrir Planejamento');
  }

  M.html = function () {
    var P = G().periodo(), ig = ((G().cfg() || {}).usuario || {}).igrejaId || '';
    var chave = ig + '|' + P.de + '|' + P.ate;
    if (chave !== S.chave) { S.chave = chave; S.t = 0; S.d = {}; S.erros = {}; S.carregando = false; }
    if (!S.carregando && Date.now() - S.t > 120000) {
      S.carregando = true;
      carregar(P).then(function (r) {
        if (S.chave !== chave) return;
        S.d = r.d; S.erros = r.erros; S.t = Date.now(); S.carregando = false; G().render();
      }, function () { if (S.chave === chave) { S.carregando = false; S.t = Date.now(); G().render(); } });
    }
    var d = S.d, h = secCultos(P) + secTrein(P);
    if (S.t) h += secMin(d) + secKids(d) + secVaquinha(d) + secInst(d, P) + secEstoque(d, 'mercado', 'Mercado solidário', 'instmercado') +
      secEstoque(d, 'farmacia', 'Farmácia solidária', 'instfarmacia') + secFin(d) + secMsgs(d, P) + secPlano(d);
    if (!S.t) h += vazio('Carregando os módulos…');
    else if (Object.keys(S.erros).length) h += '<div class="g-alert g-alert--warning"><span>Parte dos dados não carregou. Toque em <button type="button" class="g-btn g-btn--sm g-btn--outline" data-bimod="atualizar">Tentar de novo</button></span></div>';
    return h || vazio('Nenhum módulo com dados para o seu acesso.');
  };

  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-bimod]'); if (!t) return;
    S.t = 0; G().render();
  });
})();
