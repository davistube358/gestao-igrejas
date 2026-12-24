/* PLAN-5: Planejamento Estratégico (sql/PLAN_1 a PLAN_5; objetivo no plano > estratégia no ciclo > meta, ações da liderança e ações dos GCs; contratos em docs/PLANEJAMENTO.md).
   Tela própria (aba "planejamento"); os compromissos entram como camada nos calendários da igreja, do ministério e do GC.
   Quem vê e quem edita é decidido pelo banco (app.v39_sp_*). Carregar DEPOIS do app.js e do app_v39_calendario.js. */
(function () {
  'use strict';
  if (window.G2_PLAN) return;
  var P = window.G2_PLAN = { versao: 'PLAN-5' };
  var S = { igreja: null, acesso: null, planos: null, planoId: null, d: null, painel: null, cicloPainel: '', aba: '', filtro: {}, abertos: {}, legenda: window.innerWidth > 760, guia: false, opc: null, carregando: false, erro: '', form: null, cal: {}, calItens: {}, c: null, cicloId: null, g: null, enc: null, passo: 0, obs: {} };

  function G() { return window.__gc || null; }
  function cfg() { var g = G(); return g ? g.cfg() : {}; }
  function uuid(v) { return /^[0-9a-f]{8}-[0-9a-f-]{27}$/i.test(String(v || '')); }
  function igrejaId() { var u = cfg().usuario || {}; return cfg().token === 'supabase-v39' && uuid(u.igrejaId) ? u.igrejaId : null; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function toast(m, erro) { var g = G(); if (g && g.toast) g.toast(m, erro ? 6000 : 2800); }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () {
      if (!V.client) throw new Error('Sem conexão com o servidor.');
      var b = V.client.schema('app'); args = args || {}; args.p_church_id = igrejaId();
      return (b.__rpcOriginal || b.rpc).call(b, nome, args);
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function msg(e) {
    var d = e && e.details; if (d) { try { var j = JSON.parse(d); if (j && j.message) return j.message; } catch (x) { /* texto puro */ } }
    return (e && e.message) || 'Não foi possível concluir.';
  }
  function br(d) { if (!d) return ''; var p = String(d).slice(0, 10).split('-'); return p[2] + '/' + p[1] + '/' + p[0]; }
  function num(v) { return v == null ? '—' : Number(v).toLocaleString('pt-BR'); }

  var TIPO = { meeting: 'Reunião', event: 'Evento', preparation: 'Preparação', milestone: 'Marco', deadline: 'Prazo', review: 'Avaliação' };
  var SIT_PLANO = { draft: 'Rascunho', published: 'Publicado', closed: 'Encerrado', cancelled: 'Cancelado' };
  var SIT_ACAO = { pending: 'Pendente', in_progress: 'Em andamento', blocked: 'Bloqueada', done: 'Concluída', cancelled: 'Excluída' };
  var SIT_DEV = { submitted: 'Aguardando avaliação', approved: 'Aprovada', adjust: 'Ajustes solicitados' };
  var FONTE = { manual: 'Lançamento manual', active_members: 'Membros ativos', net_growth: 'Crescimento líquido', unique_visitors: 'Visitantes únicos',
    culto_attendance: 'Presenças nos cultos', gc_attendance: 'Presenças nos GCs', gc_participation: 'Participação nos GCs', leaders_formed: 'Novos líderes de GC', ministry_volunteers: 'Voluntários no ministério' };
  var FONTE_MIN = ['manual', 'ministry_volunteers', 'culto_attendance', 'unique_visitors'];   // as que sabem recortar por ministério
  var PERIODO = { monthly: 'Mensal', cycle: 'Do ciclo', annual: 'Do plano' };
  var LEMBRETE = [['0', 'Na hora'], ['60', '1 hora antes'], ['1440', '1 dia antes'], ['10080', '1 semana antes']];   // as mesmas opções da Agenda
  var PART = { required: 'Obrigatória', optional: 'Opcional', info: 'Informativa' };

  /* ───── acesso e carga ───── */
  function acesso() {
    var id = igrejaId(); if (!id) return false;
    if (S.igreja !== id) {
      S = { igreja: id, acesso: null, planos: null, planoId: null, d: null, painel: null, cicloPainel: '', aba: '', filtro: {}, abertos: {}, legenda: window.innerWidth > 760, guia: false, opc: null, carregando: false, erro: '', form: null, cal: {}, calItens: {}, c: null, cicloId: null, g: null, enc: null, passo: 0, obs: {} };
      rpc('v39_sp_access').then(function (a) { S.acesso = a; if (a && a.usa) repintar(); }).catch(function (e) { S.acesso = { usa: false }; console.warn('[PLAN] acesso', e); });
    }
    return !!(S.acesso && S.acesso.usa);
  }
  P.pode = acesso;
  function repintar() { var g = G(); try { if (g && g.render) g.render(); } catch (e) { console.warn(e); } }

  function carregar() {
    if (S.carregando) return Promise.resolve();
    S.carregando = true; S.erro = '';
    return rpc('v39_sp_plans').then(function (l) {
      S.planos = l || [];
      if (!S.planos.some(function (p) { return p.id === S.planoId; })) S.planoId = S.planos.length ? S.planos[0].id : null;
      return S.planoId ? rpc('v39_sp_plan', { p_plan_id: S.planoId }) : null;
    }).then(function (d) {
      S.d = d;
      return d ? carregarCiclo() : (S.c = null);
    }).then(function () {
      var d = S.d;
      if (d && S.aba === 'rev' && S.acesso.vePlano) return rpc('v39_sp_checkins', { p_plan_id: S.planoId }).then(function (l) { S.revs = l || []; });
      if (d && S.aba === 'result' && S.acesso.vePlano) return rpc('v39_sp_panel', { p_plan_id: S.planoId, p_cycle_id: S.cicloPainel || null }).then(function (p) { S.painel = p; });
    }).catch(function (e) { S.erro = msg(e); if (!S.planos) S.planos = []; })
      .then(function () { S.carregando = false; pintar(); });
  }

  function carregarCiclo() {
    var pede = function (id) { return rpc('v39_sp_ciclo', { p_plan_id: S.planoId, p_cycle_id: id }); };
    return pede(S.cicloId).catch(function (e) { if (!S.cicloId) throw e; S.cicloId = null; return pede(null); })
      .then(function (c) { S.c = c; S.cicloId = c.cicloId; });
  }

  /* ───── tela (mockup aprovado pelo Diogo em 21/12/2026) ───── */
  P.html = function () { return '<div id="plan-raiz">' + corpo() + '</div>'; };
  P.montar = function () { if (acesso() && S.planos === null) carregar(); };
  function pintar() { var el = document.getElementById('plan-raiz'); if (el) el.innerHTML = corpo(); }

  function bt(acao, v, txt, cls) { return '<button type="button" class="g-btn g-btn--sm ' + (cls || 'g-btn--outline') + '" data-plan="' + esc(acao + '|' + (v || '')) + '">' + txt + '</button>'; }
  function pri(acao, v, txt) { return bt(acao, v, txt, 'g-btn--primary'); }
  function selo(txt, tom) { return '<span class="g-badge g-badge--' + (tom || 'neutral') + '">' + esc(txt) + '</span>'; }
  function linha(h) { return '<div style="display:flex;flex-wrap:wrap;gap:var(--g-s2);align-items:center">' + h + '</div>'; }
  function botoes(h) { return h ? '<div style="margin-top:var(--g-s3)">' + linha(h) + '</div>' : ''; }
  function cartao(h) { return '<section class="g-card">' + h + '</section>'; }
  function topo(t, direita) { return '<div style="display:flex;flex-wrap:wrap;justify-content:space-between;gap:var(--g-s2);align-items:center"><h2 class="g-card__title" style="margin:0">' + t + '</h2>' + (direita ? linha(direita) : '') + '</div>'; }
  function sep(h) { return '<div style="border-top:var(--g-border);padding-top:var(--g-s3);margin-top:var(--g-s3)">' + h + '</div>'; }
  function mudo(h) { return '<p class="g-muted" style="margin:var(--g-s1) 0 0">' + h + '</p>'; }
  function p(rot, v) { return v ? '<p style="margin:var(--g-s2) 0 0"><b>' + rot + ':</b> ' + esc(v).replace(/\n/g, '<br>') + '</p>' : ''; }
  function vazio(t) { return '<div class="g-empty">' + t + '</div>'; }
  function aviso(h, tom) { return '<div class="g-alert g-alert--' + (tom || 'warning') + '">' + h + '</div>'; }
  function kpi(v, rot) { return '<div class="g-card g-kpi"><div class="g-kpi__value">' + v + '</div><div class="g-kpi__label">' + rot + '</div></div>'; }
  function kpis(h) { return '<div class="g-grid g-grid--kpis g-grid--4">' + h + '</div>'; }
  function tabela(cab, linhas) { return '<div class="g-table-wrap" style="margin-top:var(--g-s3);overflow-x:auto"><table class="g-table"><tr>' + cab.map(function (c) { return '<th>' + c + '</th>'; }).join('') + '</tr>' + linhas.map(function (l) { return '<tr>' + l.map(function (c) { return '<td>' + c + '</td>'; }).join('') + '</tr>'; }).join('') + '</table></div>'; }
  function areasTxt(a) { return (a || []).map(function (x) { return x.nome; }).join(', '); }
  function dm(d) { return d ? br(d).slice(0, 5) : ''; }
  function barra(pct) {
    if (pct == null) return '';
    var w = Math.max(0, Math.min(100, pct));
    return '<div style="height:8px;background:var(--g-cloud);border-radius:var(--g-r-sm);overflow:hidden;margin-top:var(--g-s2)" role="img" aria-label="' + pct + '% da meta"><div style="height:8px;width:' + w + '%;background:var(--g-success)"></div></div>';
  }
  function hoje() { var d = new Date(); return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function aberto(d) { return d.plano.situacao === 'draft' || d.plano.situacao === 'published'; }
  function comEstr(o, s) { var x = {}; Object.keys(o).forEach(function (k) { x[k] = o[k]; }); x.estr = s; return x; }
  function objetivos() { var l = []; (S.d ? S.d.estrategias : []).forEach(function (s) { s.objetivos.forEach(function (o) { l.push(comEstr(o, s)); }); }); return l; }
  function todasEstr() { return S.d ? S.d.estrategias : []; }
  function todasAcoes() { var l = []; objetivos().forEach(function (o) { o.acoes.forEach(function (a) { var x = {}; Object.keys(a).forEach(function (k) { x[k] = a[k]; }); x.obj = o; x.estr = o.estr; l.push(x); }); }); return l; }
  function aAvaliar(a) { return a.devolutivas.some(function (r) { return r.situacao === 'submitted' && r.podeAvaliar; }); }

  /* ───── níveis, situação e sinais ───── */
  var NIVEL = { e: 'Estratégia', o: 'Objetivo', m: 'Meta', a: 'Ação' };
  function tg(k) { return '<span class="plan-tg plan-tg--' + k + '">' + NIVEL[k] + '</span>'; }
  function nome(acao, v, txt) { return '<button type="button" class="plan-nm" data-plan="' + esc(acao + '|' + v) + '">' + esc(txt) + '</button>'; }
  function legenda() {
    var b = '<button type="button" class="plan-nm g-muted" data-plan="legenda|">' + (S.legenda ? 'Esconder a explicação' : 'O que é estratégia, objetivo, meta e ação?') + '</button>';
    if (!S.legenda) return b;
    return b + '<div class="plan-leg">' + [['o', 'Onde queremos chegar no ano', 'Fazer discípulos'], ['e', 'O caminho escolhido neste ciclo', 'Discipulado um a um'], ['m', 'O número que mostra se chegamos', '160 pessoas em GCs'], ['a', 'Quem faz o quê, até quando', 'Treinar anfitriões até março']].map(function (x) {
      return '<div class="g-card">' + tg(x[0]) + '<b>' + x[1] + '</b><span class="g-muted">Ex.: ' + x[2] + '</span></div>'; }).join('<span class="plan-seta" aria-hidden="true">→</span>') + '</div>';
  }
  /* resultado: compara o avanço desde a linha de base com o tempo que já passou; meta mensal ou em % compara direto */
  function ritmo(m, o) {
    var d = S.d, h = hoje();
    if (m.atingimento == null) return ['neutral', 'Sem número'];
    var v = Number(m.atingimento);
    if (v >= 100) return ['success', 'Meta atingida'];
    if (d.plano.situacao === 'closed') return ['neutral', num(m.atingimento) + '% da meta'];
    if (m.periodo === 'monthly' || m.unidade === '%') return ['warning', 'Abaixo do alvo'];
    var c = m.periodo === 'cycle' ? d.ciclos.filter(function (x) { return x.id === o.cicloId; })[0] : null;
    var ini = c ? c.inicio : d.plano.inicio, fim = c ? c.fim : d.plano.fim;
    if (h < ini) return ['neutral', 'Ainda não começou'];
    var dia = function (x) { return new Date(x + 'T12:00:00').getTime(); };
    var esperado = Math.min(1, (dia(h) - dia(ini)) / Math.max(1, dia(fim) - dia(ini))) * 100;
    return v >= 0.9 * esperado ? ['success', 'No ritmo'] : ['warning', 'Abaixo do ritmo'];
  }
  function pior(o) {
    var peso = { warning: 0, neutral: 1, success: 2 };
    return o.metas.slice().sort(function (a, b) { return peso[ritmo(a, o)[0]] - peso[ritmo(b, o)[0]]; })[0] || null;
  }
  function vivas(l) { return l.filter(function (a) { return a.situacao !== 'cancelled'; }); }
  function trabalho(o) {
    var l = vivas(o.acoes), n = function (f) { return l.filter(f).length; }, x;
    if (!l.length) return ['danger', 'Sem nenhuma ação'];
    if ((x = n(function (a) { return a.atrasada; }))) return ['danger', x + ' atrasada(s)'];
    if ((x = n(function (a) { return a.situacao === 'blocked'; }))) return ['danger', x + ' bloqueada(s)'];
    if ((x = n(aAvaliar))) return ['warning', x + ' para avaliar'];
    return n(function (a) { return a.situacao === 'done'; }) === l.length ? ['success', 'Concluído'] : ['success', 'Em dia'];
  }
  function sinais(o) {
    if (!S.acesso.vePlano || S.d.plano.situacao === 'draft') return '';
    var m = pior(o), r = m ? ritmo(m, o) : ['neutral', 'Sem meta'], t = trabalho(o);
    return selo('Resultado: ' + r[1], r[0]) + selo('Trabalho: ' + t[1], t[0]);
  }
  function seloAcao(a) { return selo(a.atrasada ? 'Atrasada' : SIT_ACAO[a.situacao], a.atrasada ? 'danger' : a.situacao === 'done' ? 'success' : a.situacao === 'blocked' ? 'warning' : 'neutral'); }
  function linhaAcao(a) {
    return '<button type="button" class="plan-ac" data-plan="abrir|' + a.id + '"><span><b>' + esc(a.titulo) + '</b></span><span class="g-muted">' + esc(a.responsavel || 'Sem responsável') + '</span><span class="g-muted">' + (a.prazo ? br(a.prazo) : 'Sem prazo') + '</span><span>' + seloAcao(a) + (aAvaliar(a) ? selo('A avaliar', 'warning') : '') + '</span></button>';
  }
  function cicloDe(o) { var c = S.d.ciclos.filter(function (x) { return x.id === o.cicloId; })[0]; return c ? c.tema : 'Plano todo'; }

  var ABAS = [['plano', 'Plano'], ['ciclo', 'Ciclo'], ['grupos', 'Grupos'], ['reuniao', 'Reunião'], ['acoes', 'Ações'], ['ano', 'Ano'], ['comp', 'Calendário'], ['rev', 'Revisões'], ['result', 'Resultados']];
  var ABAS_GC = [['semana', 'Esta semana'], ['meu', 'Nosso plano'], ['estudar', 'Estudar'], ['reuniao', 'Reunião'], ['acoes', 'Ações'], ['ano', 'Ano'], ['comp', 'Calendário']];
  function corpo() {
    if (!igrejaId() || !S.acesso || S.planos === null) return vazio('Carregando planejamento…');
    var ger = S.acesso.gerencia, d = S.d, h = '';
    if (S.erro) h += aviso(esc(S.erro) + ' ' + bt('recarregar', '', 'Tentar de novo'));
    if (!S.planos.length) {
      return h + (ger ? cartao('<h2 class="g-h3">Comece o planejamento do ano</h2><ol><li>O plano: tema, período e propósito</li><li>Os objetivos do ano</li><li>O primeiro ciclo</li><li>Estratégias, metas e ações do ciclo</li><li>Revisar e publicar</li></ol>' + pri('form', 'plano', 'Criar planejamento'))
        : vazio('Nenhum planejamento publicado ainda.'));
    }
    h += linha('<select class="g-select g-select--compact" data-plan-sel="plano" aria-label="Planejamento">' + S.planos.map(function (x) {
      return '<option value="' + x.id + '"' + (x.id === S.planoId ? ' selected' : '') + '>' + esc(x.tema) + ' · ' + SIT_PLANO[x.situacao] + '</option>'; }).join('') + '</select>' +
      (ger ? bt('form', 'plano', 'Novo plano') : ''));
    if (!d || !S.c) return h + vazio('Carregando…');
    var abas = S.acesso.vePlano ? ABAS : ABAS_GC;
    if (!abas.some(function (a) { return a[0] === S.aba; })) S.aba = S.acesso.vePlano ? 'ciclo' : 'semana';
    h += '<div class="g-tabs" style="margin:var(--g-s4) 0;overflow-x:auto">' + abas.map(function (a) {
      return '<button type="button" class="g-tab' + (S.aba === a[0] ? ' is-active' : '') + '" data-plan="aba|' + a[0] + '">' + a[1] + '</button>'; }).join('') + '</div>';
    var tela = { plano: telaPlanoAno, ciclo: telaCiclo, grupos: telaGrupos, reuniao: telaReuniao, semana: telaSemana, meu: telaMeu, estudar: telaEstudar, acoes: telaAcoes, ano: telaAno, comp: telaComp, rev: telaRev, result: telaResult }[S.aba];
    return h + '<div style="display:flex;flex-direction:column;gap:var(--g-s3)">' + (S.aba === 'acoes' || S.aba === 'ano' ? '<div>' + legenda() + '</div>' : '') + tela(d, ger) + '</div>';
  }

  /* visão geral */
  function cartaoPlano(d, ger) {
    var x = d.plano, ed = ger && aberto(d);
    var acoes = (x.situacao === 'published' ? selo('Publicado', 'success') : selo(SIT_PLANO[x.situacao])) + (ed ? bt('form', 'plano|' + x.id, 'Editar plano') : '') +
      (ed && x.situacao === 'draft' ? pri('previa', '', 'Revisar e publicar') : '') + (ger ? bt('historico', '', 'Histórico', 'g-btn--ghost') : '');
    return cartao(topo(esc(x.tema), acoes) + mudo(br(x.inicio) + ' a ' + br(x.fim)) + p('Propósito', x.proposito) + p('Direcionamento pastoral', x.direcionamento) +
      p('Resumo do encerramento', x.resumo) + p('Aprendizados', x.aprendizados) +
      (ed ? botoes(x.situacao === 'draft' ? bt('cancelar', 'plano|' + x.id, 'Cancelar plano', 'g-btn--ghost') : bt('encerrar', 'plano|' + x.id, 'Encerrar plano', 'g-btn--ghost')) : ''));
  }
  function cartaoCiclo(d) {
    var l = []; d.ciclos.forEach(function (c) { if (c.situacao === 'active') c.materiais.forEach(function (m) { if (m.obrigatorio && !m.lidoEm) l.push(m); }); });
    return l.length && d.plano.situacao !== 'draft' ? aviso('Você tem ' + l.length + ' leitura(s) obrigatória(s). ' + bt('abrirMat', l[0].id, 'Ler agora')) : '';
  }
  function proximos(d) {
    var h = hoje(), l = d.compromissos.filter(function (e) { return e.situacao === 'planned' && e.data >= h; }).sort(function (a, b) { return (a.data + (a.inicio || '')) < (b.data + (b.inicio || '')) ? -1 : 1; }).slice(0, 3);
    return cartao(topo('Próximos compromissos', bt('aba', 'comp', 'Ver todos')) + (l.length ? l.map(function (e) { return sep('<b>' + dm(e.data) + (e.inicio ? ' · ' + e.inicio : '') + '</b> ' + esc(e.titulo)); }).join('') : mudo('Nenhum compromisso à frente.')));
  }
  function telaLider(d) {
    var minhas = vivas(todasAcoes()).filter(function (a) { return a.podeDevolver; }).sort(function (a, b) { return (a.situacao === 'done') - (b.situacao === 'done') || String(a.prazo || '9').localeCompare(String(b.prazo || '9')); });
    var podeNova = aberto(d) && d.estrategias.some(function (s) { return s.podeAcao && s.objetivos.length; });
    var apoio = objetivos().filter(function (o) { return o.metas.length && (o.estr.podeAcao || o.acoes.some(function (a) { return a.podeDevolver; })); });
    return cartaoCiclo(d) +
      cartao(topo('Minhas ações', podeNova ? bt('form', 'acao', 'Nova ação') : '') + (minhas.length ? minhas.map(function (a) {
        return sep(topo(tg('a') + ' ' + nome('abrir', a.id, a.titulo), seloAcao(a)) + mudo(a.prazo ? 'Até ' + br(a.prazo) : 'Sem prazo') + p('Entregar', a.esperado) +
          '<p class="g-muted" style="margin:var(--g-s2) 0 0">' + tg('e') + ' ' + esc(a.estr.titulo) + ' › ' + tg('o') + ' ' + esc(a.obj.titulo) + '</p>' +
          botoes(a.situacao !== 'done' ? pri('form', 'devolutiva|' + a.id, 'Contar como está') + bt('acao', a.id + '|done', 'Concluí') + bt('acao', a.id + '|blocked', 'Travou') : ''));
      }).join('') : mudo('Nenhuma ação com você.'))) +
      apoio.map(function (o) { return cartao(topo(tg('o') + ' ' + nome('verObj', o.id, o.titulo)) + o.metas.map(function (m) { return metaHtml(m, false); }).join('')); }).join('') +
      proximos(d);
  }

  /* ano: todos os ciclos lado a lado; a ação entra no ciclo pelo prazo */
  function telaAno(d, ger) {
    var ed = ger && aberto(d), novo = ed ? linha(bt('form', 'ciclo', 'Novo ciclo')) : '', cic = d.ciclos;
    if (!cic.length) return vazio('Nenhum ciclo ainda. Crie os ciclos para ver o ano por períodos.') + novo;
    var objs = objetivos(), h = hoje();
    var doCiclo = function (o, c) { return vivas(o.acoes).filter(function (a) { return a.prazo && a.prazo >= c.inicio && a.prazo <= c.fim; }); };
    var fora = function (o) { return vivas(o.acoes).filter(function (a) { return !a.prazo || !cic.some(function (c) { return a.prazo >= c.inicio && a.prazo <= c.fim; }); }); };
    var temFora = objs.some(function (o) { return fora(o).length; });
    var cols = cic.map(function (c) { return { c: c, f: function (o) { return doCiclo(o, c); } }; });
    if (temFora) cols.push({ c: null, f: fora });
    var chip = function (a) { return '<button type="button" class="plan-chip plan-chip--' + (a.atrasada ? 'ru' : a.situacao === 'done' ? 'ok' : a.situacao === 'blocked' ? 'at' : 'ne') + '" data-plan="abrir|' + a.id + '">' + esc(a.titulo) + '<small>' + (a.atrasada ? 'Atrasada' : SIT_ACAO[a.situacao]) + (a.prazo ? ' · ' + dm(a.prazo) : '') + '</small></button>'; };
    var out = '<p class="g-muted" style="margin:0">Cada linha é um objetivo; cada quadro colorido é uma ação, no ciclo do seu prazo.</p><div class="plan-ano" style="--n:' + cols.length + '"><div class="plan-canto"></div>';
    out += cols.map(function (x, i) {
      var c = x.c, l = []; objs.forEach(function (o) { l = l.concat(x.f(o)); });
      var cont = l.length ? l.filter(function (a) { return a.situacao === 'done'; }).length + ' de ' + l.length + ' ações concluídas' : 'Nenhuma ação';
      if (!c) return '<div class="plan-head" style="--o:' + i * 1000 + '"><b>Sem prazo ou fora dos ciclos</b><span class="g-muted">' + cont + '</span></div>';
      var agora = c.inicio <= h && c.fim >= h;
      return '<button type="button" class="plan-head' + (agora ? ' plan-head--agora' : '') + '" style="--o:' + i * 1000 + '" data-plan="ciclo|' + c.id + '"><b>' + esc(c.tema) + '</b>' + selo(c.situacao === 'closed' ? 'Encerrado' : agora ? 'Agora' : c.inicio > h ? 'Por vir' : 'Período terminado', agora ? 'success' : 'neutral') +
        '<span class="g-muted">' + dm(c.inicio) + ' a ' + dm(c.fim) + '</span><span class="g-muted">' + cont + '</span></button>';
    }).join('');
    var ult = null, n = 0;
    objs.forEach(function (o) {
      if (o.estr.id !== ult) { ult = o.estr.id; out += '<p class="plan-grupo">' + tg('e') + ' ' + nome('verEstr', o.estr.id, o.estr.titulo) + '</p>'; }
      n++;
      out += '<div class="plan-olin">' + tg('o') + nome('verObj', o.id, o.titulo) + (o.metas[0] ? '<span class="g-muted">' + num(o.metas[0].realizado) + ' de ' + num(o.metas[0].meta) + ' · ' + esc(o.metas[0].nome) + '</span>' : '') + '</div>';
      cols.forEach(function (x, i) {
        var l = x.f(o);
        out += '<div class="plan-cela" style="--o:' + (i * 1000 + n) + '"><span class="plan-nome">' + esc(o.estr.titulo + ' › ' + o.titulo) + '</span>' + (l.map(chip).join('') ||
          (x.c && ed && x.c.situacao === 'active' ? '<button type="button" class="plan-chip plan-chip--vaga" data-plan="form|acao||' + o.estr.id + '">Nada planejado<small>+ ação</small></button>' : '<span class="g-muted">Nada planejado</span>')) + '</div>';
      });
    });
    return out + '</div>' + (objs.length ? '' : mudo('Nenhum objetivo ainda.')) + novo;
  }
  /* objetivos, metas e o plano */
  function metaHtml(m, ed) {
    return sep(topo(tg('m') + ' ' + esc(m.nome), selo(FONTE[m.fonte], 'lavender')) +
      '<p style="margin:var(--g-s1) 0 0">' + num(m.realizado) + ' de ' + num(m.meta) + ' ' + esc(m.unidade || '') + (m.atingimento != null ? ' · <b>' + num(m.atingimento) + '%</b>' : '') + '</p>' + barra(m.atingimento) +
      mudo(PERIODO[m.periodo] + (m.linhaBase != null ? ' · base ' + num(m.linhaBase) : '') + (m.desvio != null ? ' · desvio ' + num(m.desvio) : '') + (m.formula ? ' · ' + esc(m.formula) : '')) +
      (ed ? botoes((m.fonte === 'manual' ? pri('form', 'valor|' + m.id, 'Lançar realizado') : '') + bt('form', 'meta|' + m.id, 'Editar') + bt('cancelar', 'meta|' + m.id, 'Excluir', 'g-btn--ghost')) : ''));
  }
  function filtroSel(k, rot, todos, lista) {
    return '<select class="g-select g-select--compact" data-plan-sel="f-' + k + '" aria-label="' + rot + '"><option value="">' + todos + '</option>' + lista.map(function (o) {
      return '<option value="' + esc(o[0]) + '"' + (S.filtro[k] === o[0] ? ' selected' : '') + '>' + esc(o[1]) + '</option>'; }).join('') + '</select>';
  }
  function botoesObj(o, d, ger) {
    var ed = ger && aberto(d);
    return (o.estr.podeAcao && aberto(d) ? bt('form', 'acao||' + o.estr.id, '+ Ação') : '') +
      (ed ? bt('form', 'meta||' + o.estr.id, '+ Meta') + bt('form', 'objetivo|' + o.id, 'Editar objetivo') + bt('cancelar', 'objetivo|' + o.id, 'Excluir objetivo', 'g-btn--ghost') : '');
  }
  function telaAcoes(d, ger) {
    var ed = ger && aberto(d);
    if (!d.estrategias.length) return vazio('Nenhuma estratégia.' + (ed ? '<br>Comece pelas abas Plano (objetivos) e Ciclo (estratégias).' : ''));
    var areas = {}, resps = {};
    todasAcoes().forEach(function (x) { x.areas.forEach(function (y) { areas[chaveArea(y)] = y.nome; }); if (x.responsavelId) resps[x.responsavelId] = x.responsavel; });
    var f = S.filtro, filtrando = !!(f.area || f.sit || f.resp), achou = 0;
    var h = linha(filtroSel('area', 'Área', 'Todas as áreas', opcoes(areas)) + filtroSel('sit', 'Situação', 'Todas as situações', [['atrasada', 'Atrasadas']].concat(opcoes(SIT_ACAO))) + filtroSel('resp', 'Responsável', 'Todos os responsáveis', opcoes(resps)));
    d.estrategias.forEach(function (s) {
      var objs = s.objetivos.map(function (o) {
        var l = o.acoes.filter(function (x) {
          return (!f.area || x.areas.some(function (y) { return chaveArea(y) === f.area; })) && (!f.sit ? x.situacao !== 'cancelled' : f.sit === 'atrasada' ? x.atrasada : x.situacao === f.sit) && (!f.resp || x.responsavelId === f.resp);
        });
        if (filtrando && !l.length) return '';
        achou++;
        var ab = filtrando || S.abertos[o.id] !== false, oo = comEstr(o, s);
        return '<section class="g-card"><div class="plan-ot"><span><button type="button" class="plan-nm plan-seta2" aria-expanded="' + ab + '" aria-label="Abrir ou fechar" data-plan="abre|' + o.id + '">' + (ab ? '▾' : '▸') + '</button> ' + tg('o') + ' ' + nome('verObj', o.id, o.titulo) + ' <span class="g-muted">' + esc(cicloDe(o)) + '</span></span><span>' + sinais(o) + '</span></div>' +
          (ab ? (o.metas.length ? o.metas.map(function (m) { return metaHtml(m, ed); }).join('') : sep('<span class="g-muted">Nenhuma meta.</span>')) +
            sep(tg('a') + (l.length ? l.map(function (x) { return linhaAcao(x) + (x.podeEditar && aberto(d) ? linha(x.situacao === 'cancelled' ? bt('acao', x.id + '|pending', 'Restaurar') : bt('form', 'acao|' + x.id, 'Editar ação') + bt('acao', x.id + '|cancelled', 'Excluir ação', 'g-btn--ghost')) : ''); }).join('') : mudo('Nenhuma ação.'))) + botoes(botoesObj(oo, d, ger)) : '') + '</section>';
      }).join('');
      if (filtrando && !objs) return;
      h += '<div class="plan-estr"><p style="margin:0">' + tg('e') + ' ' + nome('verEstr', s.id, s.titulo) + ' <span class="g-muted">' + esc(areasTxt(s.areas) || 'Sem área definida') + '</span></p>' +
        (ed ? linha(bt('form', 'estrategia|' + s.id, 'Editar estratégia') + bt('cancelar', 'estrategia|' + s.id, 'Excluir estratégia', 'g-btn--ghost')) : '') +
        (objs || mudo('Estratégia sem objetivo. Toque em “Editar estratégia” para escolher.')) + botoes((s.podeAcao && aberto(d) ? bt('form', 'compromisso||' + s.id, '+ Compromisso') : '')) + '</div>';
    });
    return h + (filtrando && !achou ? vazio('Nenhuma ação com esses filtros.') : '');
  }

  /* detalhes (abrem com um toque no nome, em qualquer aba) */
  function janela(h) { G().abrirModal(h + botoes('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">Fechar</button>')); }
  function estrHtml(s, d, ger) {
    var ed = ger && aberto(d), o = s.objetivos[0], c = cicloDoPlano(s.cicloId);
    return tg('e') + '<h2 class="g-h2">' + esc(s.titulo) + '</h2>' + mudo(esc(c ? c.tema : 'Sem ciclo') + ' · ' + esc(areasTxt(s.areas) || 'vale para todos os GCs')) + p('Como', s.descricao) + p('Pedido aos grupos', s.pedido) +
      (o ? sep(tg('o') + ' ' + nome('verObj', o.id, o.titulo) + ' ' + sinais(comEstr(o, s))) + (o.metas.length ? o.metas.map(function (m) { return metaHtml(m, ed); }).join('') : sep('<span class="g-muted">Nenhuma meta.</span>')) +
        sep(tg('a') + (vivas(o.acoes).length ? vivas(o.acoes).map(linhaAcao).join('') : mudo('Nenhuma ação.'))) : sep('<span class="g-muted">Sem objetivo.</span>')) +
      botoes((ed ? pri('form', 'estrategia|' + s.id, 'Editar estratégia') + (o ? bt('form', 'meta||' + s.id, '+ Meta') : '') + bt('cancelar', 'estrategia|' + s.id, 'Excluir estratégia', 'g-btn--ghost') : '') +
        (o && s.podeAcao && aberto(d) ? bt('form', 'acao||' + s.id, '+ Ação') : '') + (s.podeAcao && aberto(d) ? bt('form', 'compromisso||' + s.id, '+ Compromisso') : ''));
  }
  function objHtml(o, d, ger) {
    var ed = ger && aberto(d), es = d.estrategias.filter(function (s) { return s.objetivoId === o.id; });
    return tg('o') + '<h2 class="g-h2">' + esc(o.titulo) + '</h2>' + p('Descrição', o.descricao) + sep('<b>Estratégias deste objetivo</b>' + (es.length ? es.map(function (s) {
      var c = cicloDoPlano(s.cicloId); return sep(tg('e') + ' ' + nome('verEstr', s.id, s.titulo) + ' <span class="g-muted">' + esc(c ? c.tema : 'sem ciclo') + '</span> ' + (s.objetivos[0] ? sinais(comEstr(s.objetivos[0], s)) : ''));
    }).join('') : mudo('Nenhuma estratégia.'))) + botoes(ed ? pri('form', 'objetivo|' + o.id, 'Editar objetivo') + bt('form', 'estrategia||' + o.id, '+ Estratégia') + bt('cancelar', 'objetivo|' + o.id, 'Excluir objetivo', 'g-btn--ghost') : '');
  }
  function acaoHtml(a) {
    var dep = todasAcoes().filter(function (x) { return (a.dependeDe || []).indexOf(x.id) >= 0; }).map(function (x) { return x.titulo + ' (' + SIT_ACAO[x.situacao].toLowerCase() + ')'; }).join(', ');
    var b = '';
    if (a.podeDevolver && a.situacao !== 'cancelled') {
      if (a.situacao !== 'done') b += (a.situacao !== 'in_progress' ? bt('acao', a.id + '|in_progress', 'Iniciar') : '') + pri('acao', a.id + '|done', 'Concluir') + bt('acao', a.id + '|blocked', 'Bloquear');
      else b += bt('acao', a.id + '|in_progress', 'Reabrir');
    }
    if (a.podeEditar && a.situacao !== 'cancelled') b += bt('form', 'acao|' + a.id, 'Editar ação') + bt('acao', a.id + '|cancelled', 'Excluir ação', 'g-btn--ghost');
    if (a.podeEditar && a.situacao === 'cancelled' && aberto(S.d)) b += bt('acao', a.id + '|pending', 'Restaurar');
    return '<p style="margin:0">' + tg('e') + ' ' + nome('verEstr', a.estr.id, a.estr.titulo) + ' › ' + tg('o') + ' ' + nome('verObj', a.obj.id, a.obj.titulo) + '</p>' + tg('a') + '<h2 class="g-h2">' + esc(a.titulo) + '</h2>' +
      linha(seloAcao(a) + (a.prioridade === 'high' ? selo('Prioridade alta', 'coral') : '')) +
      mudo(esc(a.responsavel || 'Sem responsável') + (a.prazo ? ' · até ' + br(a.prazo) : '') + (a.areas.length ? ' · ' + esc(areasTxt(a.areas)) : '')) +
      p('Descrição', a.descricao) + p('Esperado', a.esperado) + p('Resultado realizado', a.realizado) + p('Depende de', dep) + p('Motivo', a.motivo) + botoes(b) +
      sep(topo('Devolutivas', a.podeDevolver && a.situacao !== 'cancelled' ? pri('form', 'devolutiva|' + a.id, 'Enviar devolutiva') : '') +
        (a.devolutivas.length ? a.devolutivas.map(function (r) {
          return sep(topo(esc(r.autor || '') + ' · ' + br(r.quando), selo(SIT_DEV[r.situacao], r.situacao === 'approved' ? 'success' : 'warning')) +
            (r.progresso != null ? mudo('Andamento ' + r.progresso + '%') : '') + p('Resultados', r.resultados) + p('Dificuldades', r.dificuldades) + p('Evidência', r.evidencia) + p('Retorno', r.retorno) +
            (r.podeAvaliar && r.situacao === 'submitted' ? botoes(pri('aprovar', r.id, 'Aprovar') + bt('ajustar', r.id, 'Pedir ajustes')) : ''));
        }).join('') : mudo('Nenhuma devolutiva.')));
  }

  var CSS = '.plan-tg{display:inline-block;font:700 10px var(--g-font-ui);letter-spacing:.04em;text-transform:uppercase;border-radius:var(--g-r-sm);padding:2px 6px;border:2px solid transparent;white-space:nowrap;vertical-align:middle;align-self:flex-start}' +
    '.plan-tg--e{border-color:var(--g-ink);color:var(--g-ink)}.plan-tg--o{background:var(--g-ink);color:var(--g-on-ink)}.plan-tg--m{background:var(--g-lavender);color:var(--g-ink)}.plan-tg--a{background:var(--g-coral);color:var(--g-on-coral)}' +
    '.plan-nm{border:0;background:transparent;padding:0;font:inherit;color:inherit;cursor:pointer;text-align:left;text-decoration:underline;text-underline-offset:3px}.plan-seta2{text-decoration:none;font-size:18px;padding:0 var(--g-s1)}' +
    '.plan-leg{display:flex;gap:var(--g-s2);align-items:stretch;margin-top:var(--g-s2)}.plan-leg>div{flex:1;display:flex;flex-direction:column;gap:var(--g-s1)}.plan-seta{align-self:center}' +
    '.plan-cards{display:grid;gap:var(--g-s3);grid-template-columns:repeat(auto-fit,minmax(260px,1fr))}.plan-estr{display:flex;flex-direction:column;gap:var(--g-s3);border-left:4px solid var(--g-coral);padding-left:var(--g-s3)}' +
    '.plan-ot{display:flex;flex-wrap:wrap;gap:var(--g-s2);justify-content:space-between;align-items:center}' +
    '.plan-ac{display:grid;grid-template-columns:1fr 160px 100px 170px;gap:var(--g-s2);align-items:center;width:100%;border:0;border-top:var(--g-border);background:transparent;padding:var(--g-s2) 0;text-align:left;cursor:pointer;color:var(--g-ink);font:400 13px var(--g-font-ui)}' +
    '.g-modal .plan-ac{grid-template-columns:1fr auto}.g-modal .plan-ac>span:first-child{grid-column:1/-1}' +
    '.plan-ano{display:grid;grid-template-columns:170px repeat(var(--n),minmax(160px,1fr));gap:var(--g-s2);overflow-x:auto}.plan-grupo{grid-column:1/-1;margin:var(--g-s2) 0 0}' +
    '.plan-head,.plan-olin,.plan-cela{display:flex;flex-direction:column;gap:var(--g-s1);border:var(--g-border);border-radius:var(--g-r-md);background:var(--g-surface);padding:var(--g-s2);text-align:left;color:var(--g-ink);font:400 13px var(--g-font-ui)}' +
    'button.plan-head{cursor:pointer}.plan-head--agora{background:var(--g-lavender-soft)}.plan-nome{display:none}' +
    '.plan-chip{border:0;border-radius:var(--g-r-sm);padding:var(--g-s2);text-align:left;cursor:pointer;font:600 12px var(--g-font-ui)}.plan-chip small{display:block;font-weight:400}' +
    '.plan-chip--ok{background:var(--g-success-soft);color:var(--g-success-ink)}.plan-chip--ru{background:var(--g-danger-soft);color:var(--g-danger-ink)}.plan-chip--at{background:var(--g-warning-soft);color:var(--g-warning-ink)}.plan-chip--ne{background:var(--g-neutral-soft);color:var(--g-ink)}.plan-chip--vaga{background:transparent;border:2px dashed var(--g-line);color:var(--g-muted)}' +
    '.plan-hero{background:var(--g-ink);color:var(--g-on-ink);border-radius:var(--g-r-md);padding:var(--g-s4)}.plan-hero h2{color:var(--g-on-ink);margin:var(--g-s1) 0}' +
    '.plan-item{display:flex;gap:var(--g-s3);align-items:flex-start;border-top:var(--g-border);padding:var(--g-s2) 0;margin-top:var(--g-s2)}.plan-feito{opacity:.6}' +
    '.plan-ck{flex:none;width:32px;height:32px;border-radius:50%;border:2px solid var(--g-line);background:transparent;color:transparent;cursor:pointer}.plan-ck--ok{background:var(--g-success);border-color:var(--g-success);color:var(--g-surface)}.plan-ck[disabled]{cursor:default}' +
    '.plan-ciclos{display:flex;gap:var(--g-s2);overflow-x:auto}.plan-ciclo{flex:0 0 200px;display:flex;flex-direction:column;align-items:flex-start;gap:var(--g-s1);border:var(--g-border);border-radius:var(--g-r-md);background:var(--g-surface);padding:var(--g-s3);text-align:left;cursor:pointer;color:var(--g-ink);font:400 13px var(--g-font-ui)}.plan-ciclo--on{border-color:var(--g-ink);background:var(--g-lavender-soft)}' +
    '@media(max-width:760px){.plan-leg{flex-direction:column}.plan-seta{transform:rotate(90deg)}.plan-ac{grid-template-columns:1fr auto}.plan-ano{display:flex;flex-direction:column}.plan-ano>*{order:var(--o)}.plan-canto,.plan-olin,.plan-grupo{display:none}.plan-nome{display:block;font-weight:600}}';
  if (!document.getElementById('plan-css')) { var st = document.createElement('style'); st.id = 'plan-css'; st.textContent = CSS; document.head.appendChild(st); }

  /* compromissos */
  var MES = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
  function veTxt(e) {
    var v = []; if (e.veIgreja) v.push('toda a igreja'); if (e.veAreas) v.push('integrantes das áreas'); if (e.veLideres) v.push('lideranças'); if ((e.pessoas || []).length) v.push('pessoas escolhidas');
    return v.join(' + ') || 'restrito';
  }
  function compHtml(e) {
    var lem = (e.lembretes || []).map(function (m) { var o = LEMBRETE.filter(function (x) { return x[0] === String(m); })[0]; return o ? o[1].toLowerCase() : ''; }).filter(Boolean).join(', ');
    return cartao(topo(esc(e.titulo), selo(TIPO[e.tipo], 'lavender') + (e.situacao === 'cancelled' ? selo('Cancelado', 'danger') : '')) +
      mudo(br(e.data) + (e.inicio ? ' ' + e.inicio : '') + (e.fim ? '–' + e.fim : '') + (e.local ? ' · ' + esc(e.local) : '') + (e.areas.length ? ' · ' + esc(areasTxt(e.areas)) : '')) +
      mudo('Quem vê: ' + veTxt(e) + ' · participação ' + PART[e.participacao].toLowerCase() + (lem ? ' · lembrete ' + lem : '')) + p('Observações', e.obs) + p('Ata', e.ata) +
      botoes(e.podeEditar && e.situacao === 'planned' ? bt('form', 'compromisso|' + e.id, 'Editar e ata') + bt('cancelar', 'compromisso|' + e.id, 'Cancelar', 'g-btn--ghost') : ''));
  }
  function telaComp(d) {
    var pode = aberto(d) && (S.acesso.gerencia || todasEstr().some(function (s) { return s.podeAcao; }));
    var h = pode ? linha(pri('form', 'compromisso', 'Novo compromisso')) : '', mes = '';
    h += '<p class="g-muted" style="margin:0">Os compromissos publicados aparecem na Agenda, no calendário “Planejamento Estratégico”.</p>';
    if (!d.compromissos.length) return h + vazio('Nenhum compromisso.');
    d.compromissos.slice().sort(function (a, b) { return (a.data + (a.inicio || '')) < (b.data + (b.inicio || '')) ? -1 : 1; }).forEach(function (e) {
      var m = String(e.data).slice(0, 7);
      if (m !== mes) { mes = m; h += '<h3 class="g-section-title" style="margin:var(--g-s2) 0 0">' + MES[Number(m.slice(5)) - 1] + ' de ' + m.slice(0, 4) + '</h3>'; }
      h += compHtml(e);
    });
    return h;
  }

  /* revisões mensais: o que aconteceu, o que foi decidido e as ações corretivas */
  function mesBR(m) { return m ? m.slice(5, 7) + '/' + m.slice(0, 4) : ''; }
  function mesAnterior() { var d = new Date(), m = new Date(d.getFullYear(), d.getMonth() - 1, 1); return m.getFullYear() + '-' + ('0' + (m.getMonth() + 1)).slice(-2); }
  function telaRev(d, ger) {
    var l = S.revs; if (!l) return vazio('Carregando revisões…');
    var pode = ger && d.plano.situacao === 'published', h = '', ant = mesAnterior();
    if (d.plano.situacao === 'draft') h += aviso('As revisões começam depois que o plano é publicado.', 'info');
    if (pode) {
      if (ant >= d.plano.inicio.slice(0, 7) && ant <= d.plano.fim.slice(0, 7) && !l.some(function (r) { return r.mes === ant; })) h += aviso('Falta a revisão de ' + mesBR(ant) + '.');
      h += '<div>' + pri('revisao', '', '+ Revisar um mês') + '</div>';
    }
    if (!l.length) return h + vazio('Nenhuma revisão registrada.');
    return h + l.map(function (r) {
      var x = r.retrato || {}, a = x.acoes || {};
      return cartao(topo('Revisão de ' + mesBR(r.mes), mudo(esc(r.autor || ''))) + p('O que aconteceu', r.resumo) + p('Dificuldades', r.dificuldades) + p('Decisões', r.decisoes) +
        sep('<b>Como estava quando foi registrada</b>' + mudo((a.concluidas || 0) + '/' + (a.total || 0) + ' ações concluídas · ' + (a.atrasadas || 0) + ' atrasada(s)') +
          (x.metas || []).map(function (m) { return mudo(esc(m.nome) + ': ' + num(m.realizado) + ' de ' + num(m.meta)); }).join('')) +
        sep('<b>Ações corretivas</b>' + (r.acoes.length ? r.acoes.map(function (k) {
          return '<p style="margin:var(--g-s2) 0 0">' + nome('abrir', k.id, k.titulo) + ' ' + selo(SIT_ACAO[k.situacao], k.situacao === 'done' ? 'success' : 'neutral') +
            ' <span class="g-muted">' + esc(k.responsavel || 'sem responsável') + (k.prazo ? ' · ' + br(k.prazo) : '') + '</span></p>'; }).join('') : mudo('Nenhuma.'))) +
        (pode ? botoes(pri('corretiva', r.id, '+ Ação corretiva') + bt('revisao', r.id, 'Editar') + bt('excluirRev', r.id, 'Excluir', 'g-btn--ghost')) : ''));
    }).join('');
  }
  var TIPO_HIST = { sp_plans: 'Plano', sp_cycles: 'Ciclo', sp_materials: 'Material', sp_strategies: 'Estratégia', sp_objectives: 'Objetivo', sp_goals: 'Meta', sp_actions: 'Ação', sp_events: 'Compromisso', sp_checkins: 'Revisão' };
  var CAMPO_HIST = { title: 'título', name: 'indicador', description: 'descrição', guidance: 'orientações', purpose: 'propósito', direction: 'direcionamento', starts_on: 'início', ends_on: 'fim',
    status: 'situação', status_reason: 'motivo', target: 'meta', baseline: 'linha de base', source: 'fonte', period: 'período', unit: 'unidade', formula: 'fórmula', area_type: 'recorte', area_id: 'área do recorte',
    due_date: 'prazo', priority: 'prioridade', responsible_person_id: 'responsável', participant_ids: 'participantes', depends_on: 'dependências', expected_result: 'resultado esperado',
    actual_result: 'resultado realizado', done_at: 'concluída em', day: 'data', offset_days: 'dias', starts_time: 'hora inicial', ends_time: 'hora final', minutes: 'ata', notes: 'observações',
    summary: 'o que aconteceu', difficulties: 'dificuldades', decisions: 'decisões', checkin_id: 'revisão', cycle_id: 'ciclo', strategy_id: 'estratégia', objective_id: 'objetivo', published_at: 'publicado em', closed_at: 'encerrado em' };
  var VALOR_HIST = { draft: 'rascunho', published: 'publicado', closed: 'encerrado', cancelled: 'excluído', active: 'ativo', planned: 'marcado', pending: 'pendente', in_progress: 'em andamento', blocked: 'bloqueada', done: 'concluída' };
  function valorHist(c, v) {
    if (v == null || v === '') return '(vazio)';
    if (c === 'status') return VALOR_HIST[v] || v;
    if (c === 'source') return FONTE[v] || v;
    if (c === 'period') return PERIODO[v] || v;
    if (/^\d{4}-\d{2}-\d{2}/.test(v)) return br(v);
    return String(v).length > 120 ? String(v).slice(0, 120) + '…' : String(v);
  }
  function histHtml(l) {
    if (!l.length) return '<h2 class="g-h2">Histórico de alterações</h2>' + mudo('Nada foi alterado ainda.');
    return '<h2 class="g-h2">Histórico de alterações</h2>' + mudo('As 200 mais recentes.') + l.map(function (h) {
      var q = new Date(h.quando);
      return sep(selo(TIPO_HIST[h.tipo] || h.tipo, 'lavender') + ' <b>' + esc(h.nome) + '</b>' + mudo(q.toLocaleDateString('pt-BR') + ' ' + q.toLocaleTimeString('pt-BR').slice(0, 5) + ' · ' + esc(h.quem || 'sistema') + (h.motivo ? ' · motivo: ' + esc(h.motivo) : '')) +
        h.campos.map(function (c) {
          var rot = CAMPO_HIST[c.campo] || c.campo;
          if (/_ids?$|^depends_on$/.test(c.campo)) return mudo(rot + ': alterado');
          return mudo(rot + ': ' + esc(valorHist(c.campo, c.de)) + ' → ' + esc(valorHist(c.campo, c.para)));
        }).join(''));
    }).join('');
  }

  /* resultados e retrato */
  function telaResult(d) {
    var x = S.painel; if (!x) return vazio('Carregando resultados…');
    var h = linha('<select class="g-select g-select--compact" data-plan-sel="ciclo" aria-label="Ciclo"><option value="">Plano todo</option>' + d.ciclos.map(function (c) {
      return '<option value="' + c.id + '"' + (S.cicloPainel === c.id ? ' selected' : '') + '>' + esc(c.tema) + '</option>'; }).join('') + '</select>');
    var a = x.acoes;
    if (x.retratoDe) {
      var alvo = S.cicloPainel ? d.ciclos.filter(function (c) { return c.id === S.cicloPainel; })[0] : d.plano;
      h += aviso('Retrato do encerramento em ' + br(x.retratoDe) + '. Os números não mudam mais.', 'info');
      if (alvo) h += cartao(topo(esc(alvo.tema), selo('Encerrado')) + p('Resumo', alvo.resumo) + p('Aprendizados', alvo.aprendizados));
    }
    h += kpis(kpi(a.concluidas + '/' + a.total, 'Ações concluídas') + kpi(a.emAndamento, 'Em andamento') + kpi(a.atrasadas, 'Atrasadas') + kpi(a.bloqueadas, 'Bloqueadas'));
    h += x.metas.length ? x.metas.map(function (m) {
      return cartao(topo(esc(m.objetivo)) + metaHtml(m, false) + (m.meses && m.meses.length ? tabela(m.meses.map(function (k) { return k.mes.slice(5) + '/' + k.mes.slice(2, 4); }), [m.meses.map(function (k) { return num(k.valor); })]) : ''));
    }).join('') : vazio('Nenhuma meta.');
    h += cartao(topo('Por GC, ministério e setor') + (x.porArea.length ? tabela(['Área', 'Concluídas', 'Atrasadas', 'No GC'], x.porArea.map(function (k) { return [esc(k.nome), k.concluidas + '/' + k.total, k.atrasadas, num(k.participantes)]; })) : mudo('Nenhuma ação por área.')));
    h += cartao(topo('Pendências') + (x.pendencias.length ? x.pendencias.map(function (k) {
      return sep(selo({ atrasada: 'Atrasada', bloqueada: 'Bloqueada', devolutiva: 'Devolutiva a avaliar' }[k.tipo], 'warning') + ' ' + esc(k.titulo) + ' <span class="g-muted">· ' + esc(k.responsavel || '') + (k.prazo ? ' · ' + br(k.prazo) : '') + '</span>');
    }).join('') : mudo('Nada pendente.')));
    return h;
  }

  /* ───── PLAN-5: telas do ciclo (mockup 7 aprovado em 22/12/2026) ───── */
  var TIPO_MAT = { book: 'Livro do ciclo', material: 'Material', message: 'Recado da liderança' };
  var PASSOS = ['Relembrar o combinado', 'O que já foi feito?', 'Como o grupo está?', 'O que faremos agora?'];
  function dia(x) { return new Date(x + 'T12:00:00').getTime(); }
  function cicloSel() { return (S.c ? S.c.ciclos : []).filter(function (c) { return c.id === S.c.cicloId; })[0] || null; }
  function cicloDoPlano(id) { return S.d.ciclos.filter(function (c) { return c.id === id; })[0] || null; }
  function semana(c) {
    if (!c) return null;
    var total = Math.max(1, Math.ceil((dia(c.fim) - dia(c.inicio) + 864e5) / 6048e5)), n = Math.floor((dia(hoje()) - dia(c.inicio)) / 6048e5) + 1;
    return { n: Math.max(0, Math.min(n, total)), total: total };
  }
  function seletorCiclo() {
    var l = S.c.ciclos; if (l.length < 2) return '';
    return '<select class="g-select g-select--compact" data-plan-sel="cic" aria-label="Ciclo">' + l.map(function (c) {
      return '<option value="' + c.id + '"' + (c.id === S.c.cicloId ? ' selected' : '') + '>' + esc(c.titulo) + (c.situacao === 'draft' ? ' · rascunho' : c.situacao === 'closed' ? ' · encerrado' : '') + '</option>'; }).join('') + '</select>';
  }
  function cabecalhoCiclo(sub) {
    var c = cicloSel(), w = semana(c);
    return topo(esc(c ? c.titulo : 'Ciclo'), seletorCiclo() + (c && c.situacao === 'draft' ? selo('Rascunho', 'warning') : c && c.situacao === 'closed' ? selo('Encerrado') : '')) +
      mudo((c ? br(c.inicio) + ' a ' + br(c.fim) + (w.n ? ' · semana ' + w.n + ' de ' + w.total : ' · ainda não começou') : '') + (sub ? ' · ' + sub : '')) + (w ? barra(Math.round(100 * w.n / w.total)) : '');
  }
  function semCiclo() {
    var ed = S.acesso.gerencia && aberto(S.d);
    return vazio('Nenhum ciclo ainda.' + (ed ? '<br>O ciclo é o período em que as estratégias acontecem.' : '')) + (ed ? linha(pri('form', 'ciclo', 'Criar o primeiro ciclo')) : '');
  }
  function encontros() { return S.c.encontros || []; }
  function proximoEncontro() { var h = hoje(); return encontros().filter(function (e) { return e.data >= h; })[0] || null; }
  function hero(sobre, titulo, sub, botao) {
    return '<section class="plan-hero"><div>' + sobre + '</div><h2 class="g-h2">' + titulo + '</h2><div>' + sub + '</div>' + botoes(botao) + '</section>';
  }
  function podeMarcar(a, g) { return S.acesso.gerencia || (g && g.lidero) || a.responsavelId === S.c.euPessoaId; }
  function marca(a, pode) {
    var ok = a.situacao === 'done';
    return '<button type="button" class="plan-ck' + (ok ? ' plan-ck--ok' : '') + '" aria-pressed="' + ok + '" aria-label="' + (ok ? 'Reabrir' : 'Concluir') + '"' + (pode ? ' data-plan="marca|' + a.id + '|' + (ok ? 'pending' : 'done') + '"' : ' disabled') + '>✓</button>';
  }
  function itemAcao(a, pode, extra) {
    return '<div class="plan-item">' + marca(a, pode) + '<div><span class="' + (a.situacao === 'done' ? 'plan-feito' : '') + '">' + nome('abrir', a.id, a.titulo) + '</span><p class="g-muted" style="margin:0">' +
      esc(a.responsavel || 'Sem responsável') + (a.semanal ? ' · toda semana' : a.prazo ? ' · até ' + br(a.prazo) : '') + (extra || '') + '</p></div></div>';
  }
  function situacaoGrupo(g) {
    if (!g.combinado) return ['neutral', 'Sem combinado'];
    var falta = g.estrategias.filter(function (id) { return !g.acoes.some(function (a) { return a.estrategiaId === id; }); }).length;
    return falta ? ['warning', 'Falta ação em ' + falta] : ['success', 'Completo'];
  }
  function meuGrupo() {
    var l = S.c.grupos, g = l.filter(function (x) { return x.id === S.g; })[0];
    if (!g) { g = l.filter(function (x) { return x.lidero; })[0] || l[0] || null; S.g = g ? g.id : null; }
    return g;
  }
  function chipsGrupo() {
    if (S.c.grupos.length < 2) return '';
    return linha(S.c.grupos.map(function (g) { return bt('grupo', g.id, esc(g.nome), g.id === S.g ? 'g-btn--secondary' : 'g-btn--outline'); }).join(''));
  }

  /* Plano: objetivos do ano e os ciclos */
  function telaPlanoAno(d, ger) {
    var ed = ger && aberto(d), objs = d.objetivos || [];
    var cards = objs.map(function (o) {
      var es = d.estrategias.filter(function (s) { return s.objetivoId === o.id; });
      return cartao('<h3 class="g-card__title">' + nome('verObj', o.id, o.titulo) + '</h3>' + (es.length ? es.map(function (s) {
        var m = s.objetivos[0] ? pior(s.objetivos[0]) : null, c = cicloDoPlano(s.cicloId);
        return sep('<p class="g-muted" style="margin:0">' + esc(c ? c.tema : 'Sem ciclo') + '</p>' + nome('verEstr', s.id, s.titulo) + (m ? barra(m.atingimento) + mudo(num(m.realizado) + ' de ' + num(m.meta) + ' · ' + esc(m.nome)) : ''));
      }).join('') : mudo('Nenhuma estratégia ainda.')) + (ed ? botoes(bt('form', 'estrategia||' + o.id, '+ Estratégia')) : ''));
    }).join('');
    var ciclos = S.c.ciclos.map(function (c) {
      return '<button type="button" class="plan-ciclo' + (c.id === S.c.cicloId ? ' plan-ciclo--on' : '') + '" data-plan="ciclo|' + c.id + '"><b>' + esc(c.titulo) + '</b><span>' + dm(c.inicio) + ' a ' + dm(c.fim) + (c.situacao === 'draft' ? ' · rascunho' : c.situacao === 'closed' ? ' · encerrado' : '') + '</span></button>';
    }).join('');
    return cartaoPlano(d, ger) + '<h3 class="g-section-title">Objetivos do ano</h3>' + (objs.length ? '<div class="plan-cards">' + cards + '</div>' : vazio('Nenhum objetivo ainda.')) +
      (ed ? linha(bt('form', 'objetivo', '+ Novo objetivo')) : '') + '<h3 class="g-section-title">Os ciclos do ano</h3>' +
      (ciclos ? '<div class="plan-ciclos">' + ciclos + '</div>' : mudo('Nenhum ciclo ainda.')) + (ed ? linha(bt('form', 'ciclo', '+ Novo ciclo')) : '') + proximos(d);
  }

  /* Ciclo: o que entregamos, como vamos chegar lá, encontros */
  function precisaDeVoce(d, ger) {
    var pend = vivas(todasAcoes()).filter(function (a) { return a.atrasada || a.situacao === 'blocked' || aAvaliar(a); });
    if (!pend.length) return '';
    return cartao(topo('Precisa de você', pend.length > 5 ? bt('aba', 'acoes', 'Ver as ' + pend.length) : '') + pend.slice(0, 5).map(function (a) {
      var r = a.devolutivas.filter(function (x) { return x.situacao === 'submitted' && x.podeAvaliar; })[0];
      return sep(topo(nome('abrir', a.id, a.titulo), seloAcao(a)) + mudo(esc(a.responsavel || 'Sem responsável') + (a.prazo ? ' · até ' + br(a.prazo) : '') + (r && r.resultados ? ' · "' + esc(r.resultados) + '"' : '')) +
        botoes(r ? pri('aprovar', r.id, 'Aprovar') + bt('ajustar', r.id, 'Pedir ajustes') : ''));
    }).join(''));
  }
  function estrategiaCiclo(s, d, ger) {
    var ed = ger && aberto(d), ab = !!S.abertos[s.id], o = s.objetivos[0], m = o ? pior(o) : null;
    var grupos = S.c.grupos.filter(function (g) { return g.estrategias.indexOf(s.id) >= 0; });
    var com = grupos.filter(function (g) { return g.acoes.some(function (a) { return a.estrategiaId === s.id; }); }).length;
    var lider = o ? vivas(o.acoes).filter(function (a) { return !a.grupoId; }) : [];
    var h = '<p class="g-muted" style="margin:0">' + (o ? 'Para ' + esc(o.titulo) : 'Sem objetivo') + '</p><h3 class="g-card__title">' + nome('verEstr', s.id, s.titulo) + '</h3>' +
      (m ? barra(m.atingimento) + '<p style="margin:var(--g-s1) 0 0"><b>' + num(m.realizado) + ' de ' + num(m.meta) + '</b> ' + esc(m.nome) + '</p>' : mudo('Sem meta.')) +
      botoes((grupos.length ? selo(com + ' de ' + grupos.length + ' grupos com ação', com === grupos.length ? 'success' : 'warning') : '') + bt('abre', s.id, ab ? 'Fechar' : 'Ver ações e grupos', 'g-btn--ghost'));
    if (!ab) return cartao(h);
    h += p('Como', s.descricao) + (o ? o.metas.map(function (x) { return metaHtml(x, ed); }).join('') : '') +
      sep('<b>A liderança faz</b>' + (lider.length ? lider.map(function (a) { return itemAcao(a, a.podeDevolver && aberto(d), aAvaliar(a) ? ' · a avaliar' : ''); }).join('') : mudo('Nada registrado.')) +
        botoes((s.podeAcao && aberto(d) ? bt('form', 'acao||' + s.id, '+ Ação') : '') + (ed ? bt('form', 'meta||' + s.id, '+ Meta') : ''))) +
      sep('<b>Os grupos fazem:</b> ' + esc(s.pedido || 'cada grupo define a sua ação') + (grupos.length ? grupos.map(function (g) {
        var l = g.acoes.filter(function (a) { return a.estrategiaId === s.id; });
        return '<div class="plan-item"><div>' + nome('verGrupo', g.id, g.nome) + '<p class="g-muted" style="margin:0">' + (l.length ? l.filter(function (a) { return a.situacao === 'done'; }).length + ' de ' + l.length + ' feitas' : 'sem ação ainda') + '</p></div></div>';
      }).join('') : mudo('Nenhum GC alcançado.'))) +
      (ed ? botoes(bt('form', 'estrategia|' + s.id, 'Editar estratégia') + bt('cancelar', 'estrategia|' + s.id, 'Excluir estratégia', 'g-btn--ghost')) : '');
    return cartao(h);
  }
  function materiaisHtml(c, ed) {
    var l = c ? c.materiais : [];
    return (l.length ? l.map(function (m) {
      return sep(topo('<span class="g-muted">' + TIPO_MAT[m.tipo || 'material'] + (m.semana ? ' · semana ' + m.semana : '') + '</span><br>' + esc(m.titulo), (m.obrigatorio ? selo(m.lidoEm ? 'Lido' : 'Leitura obrigatória', m.lidoEm ? 'success' : 'warning') : '') +
        bt('abrirMat', m.id, 'Abrir') + (ed ? bt('form', 'material|' + m.id, 'Editar') + bt('cancelar', 'material|' + m.id, 'Retirar', 'g-btn--ghost') : '')) + (m.leituras != null ? mudo(m.leituras + ' confirmação(ões)') : ''));
    }).join('') : mudo('Nenhum material ainda.'));
  }
  function telaCiclo(d, ger) {
    var c = cicloSel(); if (!c) return semCiclo();
    var dc = cicloDoPlano(c.id), edc = ger && aberto(d) && c.situacao !== 'closed', ativo = ger && aberto(d) && c.situacao === 'active';
    var es = d.estrategias.filter(function (s) { return s.cicloId === c.id; }), soltas = d.estrategias.filter(function (s) { return !s.cicloId; });
    var px = proximoEncontro(), falta = S.c.grupos.filter(function (g) { return situacaoGrupo(g)[0] !== 'success'; }).length;
    var h = cabecalhoCiclo() + (ger && c.situacao === 'draft' ? aviso('Só quem define o planejamento vê este ciclo. ' + pri('ativar', c.id, 'Ativar o ciclo'), 'info') : '');
    if (ger) h += px ? hero('Seu próximo passo', esc(px.titulo) + ' em ' + dm(px.data), falta ? falta + ' grupo(s) precisam de atenção' : 'Todos os grupos em dia', pri('reuniao', px.id, 'Preparar a reunião'))
      : (edc ? hero('Seu próximo passo', 'Marcar um encontro', 'Sem encontro marcado neste ciclo.', pri('encontro', c.id, 'Marcar encontro')) : '');
    h += precisaDeVoce(d, ger) + '<h3 class="g-section-title">1. O que entregamos aos grupos</h3>' +
      cartao(topo('Por que este ciclo', edc ? bt('form', 'ciclo|' + c.id, 'Editar') : '') + (c.orientacoes ? '<p style="margin:var(--g-s2) 0 0">' + esc(c.orientacoes).replace(/\n/g, '<br>') + '</p>' : mudo('Escreva onde a igreja está e qual o foco.'))) +
      cartao(topo('Livros, materiais e recados', edc ? bt('form', 'material||' + c.id, 'Adicionar') : '') + materiaisHtml(dc, edc)) +
      '<h3 class="g-section-title">2. Como vamos chegar lá</h3>' + (es.length ? es.map(function (s) { return estrategiaCiclo(s, d, ger); }).join('') : vazio('Nenhuma estratégia neste ciclo.')) +
      (edc ? linha(pri('form', 'estrategia', '+ Nova estratégia')) : '') +
      (ger && soltas.length ? cartao(topo('Estratégias sem ciclo') + soltas.map(function (s) { return sep(topo(nome('verEstr', s.id, s.titulo), bt('form', 'estrategia|' + s.id, 'Escolher o ciclo'))); }).join('')) : '') +
      '<h3 class="g-section-title">3. Nossos encontros</h3>' + cartao((encontros().length ? encontros().map(function (e) {
        return sep(topo(esc(e.titulo) + ' <span class="g-muted">' + br(e.data) + (e.inicio ? ' ' + String(e.inicio).slice(0, 5) : '') + '</span>', selo(e.data < hoje() ? 'Já passou' : px && px.id === e.id ? 'Próximo' : 'Marcado', px && px.id === e.id ? 'coral' : 'neutral') + bt('reuniao', e.id, 'Abrir')));
      }).join('') : mudo('Nenhum encontro marcado.')) + botoes(edc ? bt('encontro', c.id, '+ Encontro') : ''));
    h += linha((ativo && d.plano.situacao === 'published' ? bt('encerrar', 'ciclo|' + c.id, 'Encerrar ciclo') : edc ? bt('cancelar', 'ciclo|' + c.id, 'Cancelar ciclo', 'g-btn--ghost') : '') +
      (c.situacao === 'closed' && S.acesso.vePlano ? bt('retrato', c.id, 'Ver retrato') : ''));
    return h;
  }

  /* Grupos: combinado e ações de cada GC */
  function planoGrupo(g, d) {
    var c = cicloSel(), pode = (S.acesso.gerencia || g.lidero) && c.situacao === 'active' && aberto(d), k = g.combinado;
    var h = cartao(topo('Nosso combinado', pode ? (k ? bt('combinado', g.id, 'Editar') : pri('combinado', g.id, 'Combinar agora')) : '') + (k ?
      p('A liderança espera', k.espera) + p('O grupo se compromete', k.compromete) + p('O grupo precisa', k.precisa) : mudo('Primeiro passo: combinar o que se espera de cada lado.')));
    var es = d.estrategias.filter(function (s) { return g.estrategias.indexOf(s.id) >= 0; });
    return h + (es.length ? es.map(function (s) {
      var l = g.acoes.filter(function (a) { return a.estrategiaId === s.id; });
      return cartao('<h3 class="g-card__title">' + esc(s.titulo) + '</h3>' + (s.pedido ? mudo('Pedido: ' + esc(s.pedido)) : '') + l.map(function (a) {
        return itemAcao(a, podeMarcar(a, g) && c.situacao === 'active' && aberto(d), pode ? ' · ' + bt('acaoGrupo', g.id + '|' + s.id + '|' + a.id, 'Editar', 'g-btn--ghost') + bt('acao', a.id + '|cancelled', 'Excluir', 'g-btn--ghost') : '');
      }).join('') + (l.length ? '' : mudo('Sem ação ainda.')) + (pode ? botoes(bt('acaoGrupo', g.id + '|' + s.id, '+ Ação do grupo')) : ''));
    }).join('') : vazio('Nenhuma estratégia neste ciclo para este grupo.'));
  }
  function telaGrupos(d) {
    if (!cicloSel()) return semCiclo();
    var g = meuGrupo(); if (!g) return cabecalhoCiclo() + vazio('Nenhum GC para mostrar.');
    var lista = '<div class="plan-ciclos">' + S.c.grupos.map(function (x) {
      var st = situacaoGrupo(x);
      return '<button type="button" class="plan-ciclo' + (x.id === g.id ? ' plan-ciclo--on' : '') + '" data-plan="grupo|' + x.id + '"><b>' + esc(x.nome) + '</b><span>' + esc((x.lideres || []).join(', ')) + '</span>' + selo(st[1], st[0]) + '</button>';
    }).join('') + '</div>';
    return cabecalhoCiclo() + lista + '<h3 class="g-section-title">' + esc(g.nome) + '</h3>' + planoGrupo(g, d);
  }

  /* Reunião: um grupo por vez, em 4 perguntas */
  function telaReuniao(d) {
    if (!cicloSel()) return semCiclo();
    var l = encontros(), c = cicloSel();
    if (!l.length) return cabecalhoCiclo() + vazio('Nenhum encontro marcado neste ciclo.') + (S.acesso.gerencia && aberto(d) ? linha(pri('encontro', c.id, 'Marcar encontro')) : '');
    var e = l.filter(function (x) { return x.id === S.enc; })[0] || proximoEncontro() || l[l.length - 1]; S.enc = e.id;
    var g = meuGrupo(), h = topo(esc(e.titulo), '<select class="g-select g-select--compact" data-plan-sel="enc" aria-label="Encontro">' + l.map(function (x) {
      return '<option value="' + x.id + '"' + (x.id === e.id ? ' selected' : '') + '>' + dm(x.data) + ' · ' + esc(x.titulo) + '</option>'; }).join('') + '</select>') + mudo(br(e.data) + ' · um grupo por vez, em 4 perguntas');
    if (!g) return h + vazio('Nenhum GC para mostrar.');
    var pode = (S.acesso.gerencia || g.lidero) && c.situacao === 'active' && aberto(d), reg = (g.registros || []).filter(function (x) { return x.eventoId === e.id; })[0];
    var pend = g.acoes.filter(function (a) { return a.situacao !== 'done'; }), k = g.combinado, corpoP;
    if (S.passo === 0) corpoP = k ? p('A liderança espera', k.espera) + p('O grupo se compromete', k.compromete) + p('O grupo precisa', k.precisa) : mudo('Este grupo ainda não combinou as expectativas.') + (pode ? botoes(pri('combinado', g.id, 'Combinar agora')) : '');
    else if (S.passo === 1) corpoP = g.acoes.length ? g.acoes.map(function (a) { return itemAcao(a, podeMarcar(a, g) && pode); }).join('') : mudo('O grupo ainda não tem ações.');
    else if (S.passo === 2) corpoP = '<div class="g-field"><label for="plan-obs">O que foi bom, o que travou e do que precisam</label><textarea class="g-textarea" rows="4" id="plan-obs"' + (pode ? '' : ' disabled') + '>' + esc(S.obs[e.id + g.id] != null ? S.obs[e.id + g.id] : reg ? reg.obs || '' : '') + '</textarea></div>';
    else corpoP = (pend.length ? pend.map(function (a) { return itemAcao(a, podeMarcar(a, g) && pode); }).join('') : mudo('Nada em aberto.')) + (pode ? botoes(d.estrategias.filter(function (s) { return g.estrategias.indexOf(s.id) >= 0; }).map(function (s) {
      return bt('acaoGrupo', g.id + '|' + s.id, '+ ' + esc(s.titulo)); }).join('')) : '');
    return h + chipsGrupo() + cartao('<p class="g-muted" style="margin:0">Pergunta ' + (S.passo + 1) + ' de 4 · ' + esc(g.nome) + (reg ? ' · já registrado' : '') + '</p><h3 class="g-card__title">' + PASSOS[S.passo] + '</h3>' + corpoP +
      botoes((S.passo ? bt('passo', S.passo - 1, 'Voltar', 'g-btn--ghost') : '') + (S.passo < 3 ? pri('passo', S.passo + 1, 'Próxima') : pode ? pri('registrar', g.id, 'Encerrar este grupo') : ''))) +
      (e.ata ? cartao(topo('Ata') + '<p style="margin:var(--g-s2) 0 0">' + esc(e.ata).replace(/\n/g, '<br>') + '</p>') : '');
  }

  /* Líder de GC (e quem participa): esta semana, nosso plano, estudar */
  function telaSemana(d) {
    var c = cicloSel(), g = c ? meuGrupo() : null, h = '';
    if (c) {
      var w = semana(c), mats = (cicloDoPlano(c.id) || { materiais: [] }).materiais;
      var m = mats.filter(function (x) { return x.semana === w.n; })[0] || mats.filter(function (x) { return x.tipo === 'book'; })[0] || mats[0];
      h += cabecalhoCiclo(g ? esc(g.nome) : '');
      if (m) h += hero('Nesta semana no grupo', esc(m.titulo), TIPO_MAT[m.tipo || 'material'], pri('abrirMat', m.id, 'Abrir o material'));
      if (g) {
        var pend = g.acoes.filter(function (a) { return a.situacao !== 'done'; });
        h += cartao(topo('O que falta fazer no grupo', bt('aba', 'meu', 'Nosso plano')) + (pend.length ? pend.map(function (a) { return itemAcao(a, podeMarcar(a, g) && aberto(d)); }).join('') : mudo(g.combinado ? 'Tudo em dia.' : 'Comece combinando e criando as ações do grupo.')));
      }
      var px = proximoEncontro();
      if (px) h += cartao(topo('Próximo encontro de líderes', bt('reuniao', px.id, 'Abrir')) + mudo(br(px.data) + ' · ' + esc(px.titulo)));
    }
    return h + telaLider(d);
  }
  function telaMeu(d) {
    if (!cicloSel()) return semCiclo();
    var g = meuGrupo();
    return cabecalhoCiclo() + (g ? chipsGrupo() + '<h3 class="g-section-title">' + esc(g.nome) + '</h3>' + planoGrupo(g, d) : vazio('Você não está em um GC.'));
  }
  function telaEstudar(d) {
    var c = cicloSel(); if (!c) return semCiclo();
    return cabecalhoCiclo() + (c.orientacoes ? cartao(topo('Por que este ciclo') + '<p style="margin:var(--g-s2) 0 0">' + esc(c.orientacoes).replace(/\n/g, '<br>') + '</p>') : '') + cartao(topo('Para estudar') + materiaisHtml(cicloDoPlano(c.id), false));
  }

  /* ───── formulários ───── */
  function opcoes(mapa) { return Object.keys(mapa).map(function (k) { return [k, mapa[k]]; }); }
  function campo(c, v) {
    var id = 'pf-' + c.k, h;
    if (c.t === 'check') return '<label style="display:flex;gap:var(--g-s2);align-items:center;margin-bottom:var(--g-s3)"><input type="checkbox" id="' + id + '"' + (v ? ' checked' : '') + '> ' + c.r + '</label>';
    if (c.t === 'area') h = '<textarea class="g-textarea" rows="3" id="' + id + '">' + esc(v || '') + '</textarea>';
    else if (c.t === 'sel') h = '<select class="g-select" id="' + id + '">' + c.o.map(function (o) { return '<option value="' + esc(o[0]) + '"' + (String(v == null ? '' : v) === String(o[0]) ? ' selected' : '') + '>' + esc(o[1]) + '</option>'; }).join('') + '</select>';
    else if (c.t === 'multi') {
      var marc = v || [];
      return '<fieldset style="border:var(--g-border);border-radius:var(--g-r-sm);margin:0 0 var(--g-s3);padding:var(--g-s2);max-height:180px;overflow:auto" id="' + id + '"><legend>' + c.r + '</legend>' + (c.o.length > 8 ? '<input class="g-input" type="search" data-plan-busca placeholder="Buscar pelo nome…" aria-label="Buscar em ' + esc(c.r) + '" style="margin-bottom:var(--g-s2)">' : '') + (c.o.map(function (o) {
        return '<label style="display:flex;gap:var(--g-s2);align-items:center"><input type="checkbox" value="' + esc(o[0]) + '"' + (marc.indexOf(o[0]) >= 0 ? ' checked' : '') + '> ' + esc(o[1]) + '</label>'; }).join('') || '<span class="g-muted">Nada a escolher.</span>') + '</fieldset>';
    } else h = '<input class="g-input" type="' + (c.t || 'text') + '" id="' + id + '" value="' + esc(v == null ? '' : v) + '"' + (c.t === 'number' ? ' step="any"' : '') + '>';
    return '<div class="g-field"><label for="' + id + '">' + c.r + '</label>' + h + '</div>';
  }
  function ler(c) {
    var el = document.getElementById('pf-' + c.k); if (!el) return undefined;
    if (c.t === 'check') return el.checked;
    if (c.t === 'multi') return Array.prototype.map.call(el.querySelectorAll('input:checked'), function (i) { return i.value; });
    return el.value.trim();
  }
  function abrirForm(titulo, campos, val, salvar, rotulo, meta) {
    S.form = { campos: campos, salvar: salvar, tipo: meta && meta.tipo, pai: meta && meta.pai };
    var g = G(); g.abrirModal('<h2 class="g-h2">' + titulo + '</h2>' + campos.map(function (c) { return campo(c, val[c.k]); }).join('') +
      linha('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-plan="salvar|">' + (rotulo || 'Salvar') + '</button>'));
  }
  function opc() { return S.opc ? Promise.resolve(S.opc) : rpc('v39_sp_options').then(function (o) { return (S.opc = o); }); }
  function achar(tipo, id) {
    var d = S.d, r = null;
    if (!d || !id) return {};
    if (tipo === 'plano') return d.plano;
    if (tipo === 'objetivo') return (d.objetivos || []).filter(function (o) { return o.id === id; })[0] || {};
    d.ciclos.forEach(function (c) { if (tipo === 'ciclo' && c.id === id) r = c; c.materiais.forEach(function (m) { if (tipo === 'material' && m.id === id) r = m; }); });
    d.compromissos.forEach(function (e) { if (tipo === 'compromisso' && e.id === id) r = e; });
    todasEstr().forEach(function (s) { if (tipo === 'estrategia' && s.id === id) r = s; });
    objetivos().forEach(function (o) {
      o.metas.forEach(function (m) { if (tipo === 'meta' && m.id === id) r = m; });
    });
    todasAcoes().forEach(function (a) { if (tipo === 'acao' && a.id === id) r = a; });
    return r || {};
  }
  function chaveArea(a) { return a.tipo + ':' + (a.id || ''); }
  function areasDe(v) { return (v || []).map(function (s) { var p2 = s.split(':'); return { tipo: p2[0], id: p2[1] || null }; }); }

  function form(tipo, id, pai) {
    var novo = !id, v = novo ? {} : achar(tipo, id), revisao = S.corretiva || null; S.corretiva = null;
    var precisaOpc = ['meta', 'estrategia', 'acao', 'compromisso'].indexOf(tipo) >= 0;
    var preCiclo = S.preCiclo || null; S.preCiclo = null;
    (precisaOpc ? opc() : Promise.resolve({ areas: [], pessoas: [] })).then(function (o) {
      var grupos = [['', 'Nenhum']].concat((o.grupos || []).map(function (g) { return [g.id, g.nome]; }));
      var locais = [['', 'Outro / não cadastrado']].concat((o.locais || []).map(function (l) { return [l.id, l.nome]; }));
      var areas = o.areas.map(function (a) { return [chaveArea(a), a.nome]; }), pessoas = o.pessoas.map(function (x) { return [x.id, x.nome]; });
      var ciclos = [['', 'Plano todo']].concat((S.d ? S.d.ciclos : []).filter(function (c) { return c.situacao === 'active'; }).map(function (c) { return [c.id, c.tema]; }));
      var abertos = (S.d ? S.d.ciclos : []).filter(function (c) { return c.situacao === 'active' || c.situacao === 'draft'; }).map(function (c) { return [c.id, c.tema + (c.situacao === 'draft' ? ' (rascunho)' : '')]; });
      var T = { k: 'titulo', r: 'Título' }, val = {}, campos, extra = {}, nome;
      if (tipo === 'valor') {
        return abrirForm('Lançar realizado', [{ k: 'data', r: 'Referência', t: 'date' }, { k: 'valor', r: 'Valor', t: 'number' }, { k: 'nota', r: 'Fonte / observação' }], { data: new Date().toISOString().slice(0, 10) },
          function (x) { if (!x.data || x.valor === '') return Promise.reject(new Error('Informe a data e o valor.')); return rpc('v39_sp_goal_value', { p_goal_id: id, p_data: x.data, p_valor: Number(x.valor), p_nota: x.nota || null }); });
      }
      if (tipo === 'devolutiva') {
        return abrirForm('Devolutiva', [{ k: 'progresso', r: 'Andamento (%)', t: 'number' }, { k: 'resultados', r: 'Resultados', t: 'area' }, { k: 'dificuldades', r: 'Dificuldades', t: 'area' }, { k: 'evidencia', r: 'Evidência (descrição ou link)' }], {},
          function (x) { return rpc('v39_sp_report', { p_action_id: id, p: x }); }, 'Enviar');
      }
      if (tipo === 'plano') { nome = 'Planejamento';
        campos = [{ k: 'titulo', r: 'Tema' }, { k: 'inicio', r: 'Início', t: 'date' }, { k: 'fim', r: 'Fim', t: 'date' }, { k: 'proposito', r: 'Propósito', t: 'area' }, { k: 'direcionamento', r: 'Direcionamento pastoral', t: 'area' }];
        var ano = new Date().getFullYear() + 1;
        val = novo ? { inicio: ano + '-01-01', fim: ano + '-12-31' } : { titulo: v.tema, inicio: v.inicio, fim: v.fim, proposito: v.proposito, direcionamento: v.direcionamento };
      } else if (tipo === 'ciclo') { nome = 'Ciclo';
        campos = [{ k: 'titulo', r: 'Tema' }, { k: 'inicio', r: 'Início', t: 'date' }, { k: 'fim', r: 'Fim', t: 'date' }, { k: 'orientacoes', r: 'Por que este ciclo (contexto e foco)', t: 'area' }, { k: 'rascunho', r: 'Rascunho: só quem define o planejamento vê', t: 'check' }];
        val = { titulo: v.tema, inicio: v.inicio, fim: v.fim, orientacoes: v.orientacoes, rascunho: v.situacao === 'draft' };
      } else if (tipo === 'material') { nome = 'Material'; extra.cicloId = pai || null;
        campos = [T, { k: 'tipo', r: 'O que é', t: 'sel', o: opcoes(TIPO_MAT) }, { k: 'semana', r: 'Semana do ciclo (opcional)', t: 'number' }, { k: 'url', r: 'Link (https://…)' }, { k: 'texto', r: 'Texto', t: 'area' }, { k: 'obrigatorio', r: 'Leitura obrigatória', t: 'check' }];
        val = novo ? { tipo: 'material' } : v;
      } else if (tipo === 'objetivo') { nome = 'Objetivo';
        campos = [{ k: 'titulo', r: 'Aonde queremos chegar no ano?' }, { k: 'descricao', r: 'Descrição', t: 'area' }];
        val = { titulo: v.titulo, descricao: v.descricao };
      } else if (tipo === 'meta') { nome = 'Meta'; extra.estrategiaId = v.estrategiaId || pai;
        campos = [{ k: 'titulo', r: 'Indicador' }, { k: 'fonte', r: 'Fonte do realizado', t: 'sel', o: opcoes(FONTE) }, { k: 'periodo', r: 'Período', t: 'sel', o: opcoes(PERIODO) },
          { k: 'area', r: 'Recorte', t: 'sel', o: [['church:', 'Igreja toda']].concat(areas.filter(function (a) { return /^(gc|sector|ministry):/.test(a[0]); }).map(function (a) { return [a[0], ({ gc: 'GC', sector: 'Setor', ministry: 'Ministério' })[a[0].split(':')[0]] + ' · ' + a[1]]; })) },
          { k: 'linhaBase', r: 'Linha de base', t: 'number' }, { k: 'meta', r: 'Meta', t: 'number' }, { k: 'unidade', r: 'Unidade' }, { k: 'formula', r: 'Fórmula / como se mede' }];
        if (!novo && S.d.plano.situacao === 'published') campos.push({ k: 'motivoAlteracao', r: 'Motivo da alteração (obrigatório para mudar meta, base, fonte ou período)' });
        val = novo ? { fonte: 'manual', periodo: 'annual', area: 'church:' } : { titulo: v.nome, fonte: v.fonte, periodo: v.periodo, area: v.areaTipo + ':' + (v.areaId || ''), linhaBase: v.linhaBase, meta: v.meta, unidade: v.unidade, formula: v.formula };
      } else if (tipo === 'estrategia') { nome = 'Estratégia';
        campos = [{ k: 'objetivoId', r: 'Para qual objetivo?', t: 'sel', o: [['', 'Escolha…']].concat((S.d.objetivos || []).map(function (o) { return [o.id, o.titulo]; })) }, { k: 'cicloId', r: 'Em qual ciclo?', t: 'sel', o: [['', 'Escolha…']].concat(abertos) },
          { k: 'titulo', r: 'O que vamos fazer?' }, { k: 'pedido', r: 'O que cada grupo vai fazer?' }, { k: 'descricao', r: 'Como (orientação)', t: 'area' }, { k: 'areas', r: 'Áreas responsáveis (nada marcado = todos os GCs)', t: 'multi', o: areas }];
        val = novo ? { objetivoId: pai, cicloId: S.cicloId } : { objetivoId: v.objetivoId, cicloId: v.cicloId, titulo: v.titulo, pedido: v.pedido, descricao: v.descricao, areas: (v.areas || []).map(chaveArea) };
      } else if (tipo === 'acao') { nome = 'Ação'; extra.estrategiaId = novo ? pai || null : v.estr.id;
        campos = [T, { k: 'descricao', r: 'Descrição', t: 'area' }, { k: 'areas', r: 'Áreas envolvidas', t: 'multi', o: areas },
          { k: 'responsavelId', r: 'Responsável principal', t: 'sel', o: [['', 'Escolha…']].concat(pessoas) }, { k: 'participantes', r: 'Participantes', t: 'multi', o: pessoas },
          { k: 'grupoId', r: 'Incluir um grupo do Mensagens', t: 'sel', o: grupos },
          { k: 'prazo', r: 'Prazo', t: 'date' }, { k: 'prioridade', r: 'Prioridade', t: 'sel', o: [['low', 'Baixa'], ['normal', 'Normal'], ['high', 'Alta']] },
          { k: 'dependeDe', r: 'Depende de', t: 'multi', o: todasAcoes().filter(function (a) { return a.id !== id && a.situacao !== 'cancelled'; }).map(function (a) { return [a.id, a.titulo]; }) },
          { k: 'esperado', r: 'Resultado esperado', t: 'area' }];
        if (novo && !pai) { delete extra.estrategiaId; campos.splice(1, 0, { k: 'estrategiaId', r: 'Estratégia', t: 'sel', o: [['', 'Escolha…']].concat(todasEstr().filter(function (s) { return s.podeAcao && s.objetivos.length; }).map(function (s) { return [s.id, s.titulo]; })) }); }
        val = novo ? { prioridade: 'normal' } : { titulo: v.titulo, descricao: v.descricao, areas: v.areas.map(chaveArea), responsavelId: v.responsavelId, participantes: v.participantes, prazo: v.prazo, prioridade: v.prioridade, dependeDe: v.dependeDe, esperado: v.esperado };
      } else { nome = 'Compromisso';
        var estr = [['', 'Nenhuma']].concat(todasEstr().filter(function (s) { return S.acesso.gerencia || s.podeAcao; }).map(function (s) { return [s.id, s.titulo]; }));
        extra.acaoId = v.acaoId || null;
        campos = [T, { k: 'tipo', r: 'Tipo', t: 'sel', o: opcoes(TIPO) }, { k: 'cicloId', r: 'Ciclo', t: 'sel', o: ciclos }, { k: 'estrategiaId', r: 'Estratégia', t: 'sel', o: estr },
          { k: 'modoData', r: 'Data', t: 'sel', o: [['absolute', 'Data fixa'], ['relative', 'Dias após o início do ciclo (ou do plano)']] }, { k: 'data', r: 'Data fixa', t: 'date' }, { k: 'dias', r: 'Dias após o início', t: 'number' },
          { k: 'inicio', r: 'Começa', t: 'time' }, { k: 'fim', r: 'Termina', t: 'time' }, { k: 'localId', r: 'Local cadastrado', t: 'sel', o: locais }, { k: 'local', r: 'Local (se não for cadastrado)' }, { k: 'areas', r: 'Calendários (ministérios e GCs)', t: 'multi', o: areas },
          { k: 'veIgreja', r: 'Visível para toda a igreja', t: 'check' }, { k: 'veAreas', r: 'Visível para os integrantes das áreas', t: 'check' }, { k: 'veLideres', r: 'Visível para as lideranças das áreas', t: 'check' },
          { k: 'pessoas', r: 'Visível também para (nada marcado acima e aqui = restrito)', t: 'multi', o: pessoas },
          { k: 'grupoId', r: 'Incluir um grupo do Mensagens em quem vê', t: 'sel', o: grupos },
          { k: 'lembretes', r: 'Lembretes no app', t: 'multi', o: LEMBRETE },
          { k: 'participacao', r: 'Participação', t: 'sel', o: opcoes(PART) }, { k: 'obs', r: 'Observações', t: 'area' }, { k: 'ata', r: 'Ata', t: 'area' }];
        val = novo ? { tipo: 'meeting', modoData: 'absolute', participacao: 'info', estrategiaId: pai, cicloId: preCiclo } : { titulo: v.titulo, tipo: v.tipo, cicloId: v.cicloId, estrategiaId: v.estrategiaId, modoData: v.modoData, data: v.modoData === 'absolute' ? v.data : '',
          dias: v.dias, inicio: v.inicio, fim: v.fim, localId: v.localId, local: v.localTexto, lembretes: (v.lembretes || []).map(String), areas: v.areas.map(chaveArea), veIgreja: v.veIgreja, veAreas: v.veAreas, veLideres: v.veLideres, pessoas: v.pessoas, participacao: v.participacao, obs: v.obs, ata: v.ata };
      }
      if (!S.acesso.gerencia) campos = campos.filter(function (c) { return c.k !== 'grupoId' && c.k !== 'veIgreja'; });
      abrirForm((novo ? 'Novo: ' : 'Editar: ') + nome.toLowerCase(), campos, val, function (x) {
        var dados = {}; Object.keys(x).forEach(function (k) { dados[k] = x[k]; }); Object.keys(extra).forEach(function (k) { dados[k] = extra[k]; });
        if (tipo === 'meta') { var a = areasDe([x.area])[0]; dados.areaTipo = a.tipo; dados.areaId = a.id; delete dados.area;
          if (a.tipo === 'ministry' && FONTE_MIN.indexOf(x.fonte) < 0) return Promise.reject(new Error('No recorte por ministério, a fonte pode ser: ' + FONTE_MIN.map(function (k) { return FONTE[k]; }).join(', ') + '.'));
          if (x.fonte === 'ministry_volunteers' && a.tipo !== 'ministry') return Promise.reject(new Error('Escolha o ministério no campo Recorte.'));
          if (x.meta === '') return Promise.reject(new Error('Informe a meta.')); }
        else if (x.areas) dados.areas = areasDe(x.areas);
        if (tipo === 'acao' && novo && !dados.estrategiaId) return Promise.reject(new Error('Escolha a estratégia.'));
        if (tipo === 'estrategia' && (!dados.objetivoId || !dados.cicloId)) return Promise.reject(new Error('Escolha o objetivo e o ciclo.'));
        if ((tipo === 'plano' || tipo === 'ciclo') && (!x.inicio || !x.fim || x.fim < x.inicio)) return Promise.reject(new Error('Confira o início e o fim.'));
        if (tipo === 'plano') dados.planoId = null; else dados.planoId = S.planoId;
        return rpc(tipo === 'plano' || tipo === 'compromisso' ? 'v39_sp_save' : 'v39_sp_ciclo_save', { p_entidade: tipo, p_id: novo ? null : id, p: dados }).then(function (nid) {
          if (tipo === 'ciclo' && novo) S.cicloId = nid;
          if (tipo === 'plano' && novo) S.planoId = nid;
          if (!revisao || tipo !== 'acao' || !novo) return nid;
          return rpc('v39_sp_checkin_action', { p_checkin_id: revisao, p_action_id: nid }).then(function () { return nid; })
            .catch(function (e) { toast('Ação criada, mas não ficou ligada à revisão: ' + msg(e), true); return nid; });
        });
      }, null, { tipo: tipo, pai: pai });
    }).catch(function (e) { toast(msg(e), true); });
  }

  /* ───── ações ───── */
  var PASSO = { objetivo: 'estrategia', estrategia: 'meta', meta: 'acao' };
  function feito(txt) { return function () { toast(txt || 'Salvo ✓'); S.cal = {}; G().fechar(); return carregar(); }; }
  function proximoPasso(f, nid) {
    if (!S.guia || !PASSO[f.tipo]) { S.guia = false; return; }
    var pai = f.tipo === 'meta' ? f.pai : nid;
    form(PASSO[f.tipo], null, pai);
  }
  function falha(e) { toast(msg(e), true); }
  function pedir(titulo, rotulo, obrig, fn, botao) {
    abrirForm(titulo, [{ k: 'txt', r: rotulo, t: 'area' }], {}, function (x) { if (obrig && !x.txt) return Promise.reject(new Error('Preencha: ' + rotulo)); return fn(x.txt || null); }, botao || 'Confirmar');
  }

  function guardaObs() { var el = document.getElementById('plan-obs'); if (el && !el.disabled && S.enc && S.g) S.obs[S.enc + S.g] = el.value; }
  function recarregaCiclo() { S.c = null; pintar(); carregarCiclo().then(pintar).catch(function (e) { S.erro = msg(e); S.cicloId = null; carregar(); }); }
  var A = {
    aba: function (v) { guardaObs(); S.aba = v; S.painel = null; S.revs = null; S.passo = 0; G().fechar(); pintar(); if (v === 'result' || v === 'rev') carregar(); },
    legenda: function () { S.legenda = !S.legenda; pintar(); },
    abre: function (id) { S.abertos[id] = S.aba === 'acoes' ? S.abertos[id] === false : !S.abertos[id]; pintar(); },
    ciclo: function (id) { S.cicloId = id; S.aba = 'ciclo'; S.abertos = {}; recarregaCiclo(); },
    grupo: function (id) { guardaObs(); S.g = id; S.passo = 0; pintar(); },
    verGrupo: function (id) { S.g = id; S.aba = 'grupos'; G().fechar(); pintar(); },
    reuniao: function (id) { S.enc = id; S.passo = 0; S.aba = 'reuniao'; pintar(); },
    passo: function (n) { guardaObs(); S.passo = Number(n); pintar(); },
    encontro: function (cid) { S.preCiclo = cid; form('compromisso'); },
    ativar: function (cid) {
      var c = cicloDoPlano(cid);
      rpc('v39_sp_ciclo_save', { p_entidade: 'ciclo', p_id: cid, p: { titulo: c.tema, inicio: c.inicio, fim: c.fim, orientacoes: c.orientacoes, rascunho: false } }).then(feito('Ciclo ativado ✓')).catch(falha);
    },
    marca: function (id, st) { rpc('v39_sp_status', { p_entidade: 'acao', p_id: id, p_status: st, p_motivo: null, p_resultado: null }).then(function () { return carregar(); }).catch(falha); },
    combinado: function (gid) {
      var g = S.c.grupos.filter(function (x) { return x.id === gid; })[0], cid = S.c.cicloId; if (!g) return;
      abrirForm('Combinado · ' + esc(g.nome), [{ k: 'espera', r: 'A liderança espera', t: 'area' }, { k: 'compromete', r: 'O grupo se compromete', t: 'area' }, { k: 'precisa', r: 'O grupo precisa', t: 'area' }], g.combinado || {}, function (x) {
        x.grupoId = gid; x.cicloId = cid; return rpc('v39_sp_ciclo_save', { p_entidade: 'combinado', p_id: null, p: x });
      });
    },
    acaoGrupo: function (gid, estId, acaoId) {
      var g = S.c.grupos.filter(function (x) { return x.id === gid; })[0]; if (!g) return;
      var a = g.acoes.filter(function (x) { return x.id === acaoId; })[0];
      var pessoas = (g.pessoas || []).map(function (x) { return [x.id, x.nome]; });
      abrirForm((a ? 'Editar' : 'Nova') + ' ação · ' + esc(g.nome), [{ k: 'titulo', r: 'O que vamos fazer?' }, { k: 'responsavelId', r: 'Quem cuida disso?', t: 'sel', o: [['', 'Eu']].concat(pessoas) },
        { k: 'prazo', r: 'Até quando?', t: 'date' }, { k: 'semanal', r: 'Repete toda semana', t: 'check' }], a ? { titulo: a.titulo, responsavelId: a.responsavelId, prazo: a.prazo, semanal: a.semanal } : { responsavelId: S.c.euPessoaId }, function (x) {
        if (!x.titulo) return Promise.reject(new Error('Escreva o que vamos fazer.'));
        x.grupoId = gid; x.estrategiaId = estId;
        return rpc('v39_sp_ciclo_save', { p_entidade: 'acao_grupo', p_id: a ? a.id : null, p: x });
      });
    },
    registrar: function (gid) {
      var obs = S.obs[S.enc + gid], g = S.c.grupos.filter(function (x) { return x.id === gid; })[0];
      var reg = (g.registros || []).filter(function (x) { return x.eventoId === S.enc; })[0];
      rpc('v39_sp_ciclo_save', { p_entidade: 'reuniao_grupo', p_id: null, p: { grupoId: gid, eventoId: S.enc, obs: obs != null ? obs : reg ? reg.obs : null } }).then(function () {
        toast('Registro salvo ✓'); delete S.obs[S.enc + gid];
        var l = S.c.grupos, i = l.map(function (x) { return x.id; }).indexOf(gid); S.g = l[(i + 1) % l.length].id; S.passo = 0; return carregar();
      }).catch(falha);
    },
    abrir: function (id) { var a = todasAcoes().filter(function (x) { return x.id === id; })[0]; if (a) janela(acaoHtml(a)); },
    verObj: function (id) { var o = (S.d.objetivos || []).filter(function (x) { return x.id === id; })[0]; if (o) janela(objHtml(o, S.d, S.acesso.gerencia)); },
    verEstr: function (id) { var s = todasEstr().filter(function (x) { return x.id === id; })[0]; if (s) janela(estrHtml(s, S.d, S.acesso.gerencia)); },
    retrato: function (id) { S.cicloPainel = id; A.aba('result'); },
    abrirMat: function (id) {
      var m = achar('material', id); if (!m.id) return;
      var confirma = m.obrigatorio && !m.lidoEm && S.d.plano.situacao !== 'draft';
      G().abrirModal('<h2 class="g-h2">' + esc(m.titulo) + '</h2>' + (m.texto ? '<p>' + esc(m.texto).replace(/\n/g, '<br>') + '</p>' : '') +
        (m.url ? '<p><a class="g-btn g-btn--outline g-btn--sm" target="_blank" rel="noopener noreferrer" href="' + esc(m.url) + '">Abrir link</a></p>' : '') +
        linha('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">' + (confirma ? 'Depois' : 'Fechar') + '</button>' + (confirma ? pri('ler', id, 'Confirmar leitura') : '')));
    },
    recarregar: function () { carregar(); },
    historico: function () { rpc('v39_sp_history_list', { p_plan_id: S.planoId }).then(function (l) { janela(histHtml(l || [])); }).catch(falha); },
    corretiva: function (id) { S.corretiva = id; form('acao'); },
    revisao: function (id) {
      var r = (S.revs || []).filter(function (x) { return x.id === id; })[0];
      var campos = [{ k: 'resumo', r: 'O que aconteceu no mês', t: 'area' }, { k: 'dificuldades', r: 'Dificuldades', t: 'area' }, { k: 'decisoes', r: 'Decisões', t: 'area' }];
      if (!r) campos.unshift({ k: 'mes', r: 'Mês revisado', t: 'month' });
      abrirForm(r ? 'Editar revisão de ' + mesBR(r.mes) : 'Nova revisão mensal', campos, r || { mes: mesAnterior() < S.d.plano.inicio.slice(0, 7) ? hoje().slice(0, 7) : mesAnterior() }, function (x) {
        if (!r && !x.mes) return Promise.reject(new Error('Escolha o mês.'));
        if (!x.resumo) return Promise.reject(new Error('Escreva o que aconteceu no mês.'));
        return rpc('v39_sp_checkin_save', { p_plan_id: S.planoId, p_id: r ? r.id : null, p: x });
      });
    },
    excluirRev: function (id) {
      pedir('Excluir revisão (as ações continuam no objetivo)', 'Motivo (fica no histórico)', true,
        function (t) { return rpc('v39_sp_checkin_save', { p_plan_id: S.planoId, p_id: id, p: { excluir: true, motivo: t } }); }, 'Excluir');
    },
    fechar: function () { S.guia = false; G().fechar(); },
    form: function (v, v2, v3) { S.guia = false; form(v, v2 || null, v3 || null); },
    salvar: function (a, b, c, btn) {
      var f = S.form; if (!f) return;
      var x = {}; f.campos.forEach(function (cp) { x[cp.k] = ler(cp); });
      btn.disabled = true;
      f.salvar(x).then(function (nid) { return feito()().then(function () { proximoPasso(f, nid); }); }).catch(function (e) { btn.disabled = false; falha(e); });
    },
    ler: function (id) { rpc('v39_sp_read_material', { p_material_id: id }).then(function () { toast('Leitura confirmada ✓'); G().fechar(); carregar(); }).catch(falha); },
    acao: function (id, st) {
      var vai = function (motivo, res) { return rpc('v39_sp_status', { p_entidade: 'acao', p_id: id, p_status: st, p_motivo: motivo || null, p_resultado: res || null }); };
      if (st === 'cancelled' || st === 'blocked') pedir(st === 'blocked' ? 'Bloquear ação' : 'Excluir ação', st === 'blocked' ? 'Motivo' : 'Motivo (fica no histórico)', true, function (t) { return vai(t); });
      else if (st === 'done') pedir('Concluir ação', 'Resultado realizado', false, function (t) { return vai(null, t); }, 'Concluir');
      else vai().then(feito()).catch(falha);
    },
    cancelar: function (tipo, id) {
      var nomes = { plano: 'plano', ciclo: 'ciclo', material: 'material', estrategia: 'estratégia', objetivo: 'objetivo', meta: 'meta', compromisso: 'compromisso' };
      var objs = tipo === 'estrategia' ? objetivos().filter(function (o) { return o.estr.id === id; }) : tipo === 'objetivo' ? objetivos().filter(function (o) { return o.id === id; }) : [];
      var estrs = tipo === 'objetivo' ? objs.length : 0;
      var metas = 0, acoes = 0; objs.forEach(function (o) { metas += o.metas.length; acoes += vivas(o.acoes).length; });
      var junto = [];
      if (estrs) junto.push(estrs + ' estratégia(s)');
      if (metas) junto.push(metas + ' meta(s)');
      if (acoes) junto.push(acoes + ' ação(ões)');
      pedir('Excluir ' + nomes[tipo] + (junto.length ? ' e também ' + junto.join(', ') : ''), 'Motivo (fica no histórico)', true,
        function (t) { return rpc('v39_sp_status', { p_entidade: tipo, p_id: id, p_status: 'cancelled', p_motivo: t }); }, 'Excluir');
    },
    aprovar: function (id) { rpc('v39_sp_review', { p_report_id: id, p_decisao: 'approved' }).then(feito('Aprovada ✓')).catch(falha); },
    ajustar: function (id) { pedir('Pedir ajustes', 'O que ajustar', true, function (t) { return rpc('v39_sp_review', { p_report_id: id, p_decisao: 'adjust', p_nota: t }); }); },
    encerrar: function (tipo, id) {
      var alvo = tipo === 'plano' ? S.d.plano : achar('ciclo', id);
      var abertas = tipo === 'plano' ? todasAcoes().filter(function (a) { return a.situacao !== 'done' && a.situacao !== 'cancelled'; }).length : 0;
      abrirForm('Encerrar ' + (tipo === 'plano' ? 'plano' : 'ciclo ' + esc(alvo.tema || '')), [{ k: 'r', r: 'Resumo do que foi feito', t: 'area' }, { k: 'a', r: 'Aprendizados', t: 'area' }], {}, function (x) {
        if (!x.r) return Promise.reject(new Error('Escreva o resumo.'));
        return rpc('v39_sp_close', { p_entidade: tipo, p_id: id, p_resumo: x.r, p_aprendizados: x.a || null }).then(function () { S.aba = 'result'; S.cicloPainel = tipo === 'ciclo' ? id : ''; S.painel = null; });
      }, 'Encerrar');
      if (abertas) toast(abertas + ' ação(ões) ainda abertas continuam registradas.');
    },
    previa: function () {
      rpc('v39_sp_preview', { p_plan_id: S.planoId }).then(function (r) {
        G().abrirModal('<h2 class="g-h2">Prévia da publicação</h2>' + linha(selo(r.areas + ' área(s)') + selo(r.participantes + ' participante(s)') + selo(r.compromissos + ' compromisso(s)') + selo(r.entregas + ' entrega(s)')) +
          (r.semResponsavel ? '<div style="margin-top:var(--g-s3)">' + aviso(r.semResponsavel + ' ação(ões) sem responsável.') + '</div>' : '') +
          '<h3 class="g-card__title">Conflitos</h3>' + (r.conflitos.length ? r.conflitos.map(function (c) { return sep(br(c.data) + ' · ' + esc(c.compromisso) + ': <b>' + esc(c.com) + '</b>'); }).join('') : mudo('Nenhum conflito de data e horário.')) +
          (r.restritos ? mudo(r.restritos + ' compromisso(s) restrito(s).') : '') +
          botoes('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">Voltar</button><button type="button" class="g-btn g-btn--primary" data-plan="publicar|">Publicar</button>'));
      }).catch(falha);
    },
    publicar: function (a, b, c, btn) { btn.disabled = true; rpc('v39_sp_publish', { p_plan_id: S.planoId }).then(feito('Planejamento publicado ✓')).catch(function (e) { btn.disabled = false; falha(e); }); },
    ver: function (planoId) { S.planoId = planoId || S.planoId; S.aba = 'comp'; S.d = null; G().fechar(); G().irAba('planejamento'); carregar(); },
    evento: function (id) {
      var e = S.calItens && S.calItens[id]; if (!e) return;
      G().abrirModal('<h2 class="g-h2">' + esc(e.titulo) + '</h2><p>' + esc(TIPO[e.tipo]) + ' · ' + br(e.data) + (e.inicio ? ' ' + e.inicio : '') + (e.local ? ' · ' + esc(e.local) : '') + '</p>' +
        mudo('Participação ' + PART[e.participacao].toLowerCase()) + botoes('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">Fechar</button>' + (acesso() ? '<button type="button" class="g-btn g-btn--primary" data-plan="ver|' + e.planoId + '">Ver no Planejamento</button>' : '')));
    }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-plan]'); if (!t) return;
    ev.preventDefault(); ev.stopPropagation();
    var p2 = t.getAttribute('data-plan').split('|'); if (A[p2[0]]) A[p2[0]](p2[1], p2[2], p2[3], t);
  }, true);
  document.addEventListener('change', function (ev) {
    var q = ev.target.getAttribute && ev.target.getAttribute('data-plan-sel'); if (!q) return;
    if (q.indexOf('f-') === 0) { S.filtro[q.slice(2)] = ev.target.value; pintar(); return; }
    if (q === 'cic') { S.cicloId = ev.target.value; S.abertos = {}; S.enc = null; S.passo = 0; recarregaCiclo(); return; }
    if (q === 'enc') { S.enc = ev.target.value; S.passo = 0; pintar(); return; }
    if (q === 'plano') { S.planoId = ev.target.value; S.d = null; S.c = null; S.cicloId = null; S.g = null; S.enc = null; S.passo = 0; S.obs = {}; S.cicloPainel = ''; S.filtro = {}; S.abertos = {}; S.guia = false; } else S.cicloPainel = ev.target.value;
    S.painel = null; S.revs = null; pintar(); carregar();
  });

  document.addEventListener('input', function (ev) {
    var el = ev.target; if (!el.hasAttribute || !el.hasAttribute('data-plan-busca')) return;
    var q = el.value.toLowerCase();
    Array.prototype.forEach.call(el.parentNode.querySelectorAll('label'), function (l) { l.style.display = !q || l.textContent.toLowerCase().indexOf(q) >= 0 ? 'flex' : 'none'; });
  });

  /* ───── camada "Planejamento Estratégico" nos calendários ───── */
  function calItens(ctx, area) {
    acesso();   // já pergunta ao banco, para o "Ver no Planejamento" saber se aparece
    var chave = ctx + '|' + (area ? area.id : ''), c = S.cal[chave];
    if (!c || Date.now() - c.t > 120000) {
      c = S.cal[chave] = { t: Date.now(), l: c ? c.l : [] };
      var h = new Date(), de = new Date(h.getTime() - 100 * 864e5).toISOString().slice(0, 10), ate = new Date(h.getTime() + 290 * 864e5).toISOString().slice(0, 10);
      rpc('v39_sp_calendar', { p_de: de, p_ate: ate, p_area_type: area ? area.tipo : null, p_area_id: area ? area.id : null })
        .then(function (r) { c.l = r || []; if (window.G2_CAL) window.G2_CAL.repintar(ctx); }).catch(function (e) { console.warn('[PLAN] calendário', e); });
    }
    return c.l;
  }
  function areaDoCalendario(ctx) {
    if (ctx === 'cultos' || ctx === 'gabinete') return { ok: true, area: null };
    if (ctx.indexOf('min-') === 0) return { ok: uuid(ctx.slice(4)), area: { tipo: 'ministry', id: ctx.slice(4) } };
    if (ctx === 'gcag') { var g = window.__gcLV && window.__gcLV.gcA && window.__gcLV.gcA(); return { ok: !!(g && uuid(g.id)), area: g ? { tipo: 'gc', id: g.id } : null }; }
    return { ok: false };
  }
  if (window.G2_CAL) {
    var htmlOriginal = window.G2_CAL.html;
    window.G2_CAL.html = function (ctx, fonte, opts) {
      return htmlOriginal.call(this, ctx, function () {
        var r = fonte.apply(this, arguments), a = areaDoCalendario(ctx);
        if (!a.ok || !igrejaId()) return r;
        var l = calItens(ctx, a.area);
        if (!l.length) return r;
        l.forEach(function (e) { S.calItens[e.id] = e; });
        return {
          camadas: (r.camadas || []).concat([{ id: 'plan', nome: 'Planejamento Estratégico', cor: 'var(--g-lavender)', rotulo: 'vê' }]),
          itens: (r.itens || []).concat(l.map(function (e) {
            return { id: 'plan-' + e.id, titulo: e.titulo, data: e.data, ini: e.inicio || '', fim: e.fim || '', camada: 'plan', cor: 'var(--g-lavender)', tipo: 'Planejamento',
              local: e.local || '', sub: 'Planejamento · ' + TIPO[e.tipo], cancelado: e.cancelado, attrs: 'data-plan="evento|' + e.id + '"' };
          }))
        };
      }, opts);
    };
  }
})();
