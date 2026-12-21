/* PLAN-1: Planejamento Estratégico (sql/PLAN_1, contratos em docs/PLANEJAMENTO.md).
   Tela própria (aba "planejamento"); os compromissos entram como camada nos calendários da igreja, do ministério e do GC.
   Quem vê e quem edita é decidido pelo banco (app.v39_sp_*). Carregar DEPOIS do app.js e do app_v39_calendario.js. */
(function () {
  'use strict';
  if (window.G2_PLAN) return;
  var P = window.G2_PLAN = { versao: 'PLAN-1' };
  var S = { igreja: null, acesso: null, planos: null, planoId: null, d: null, painel: null, cicloPainel: '', aba: 'visao', acaoId: null, filtro: {}, opc: null, carregando: false, erro: '', form: null, cal: {}, calItens: {} };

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
  var SIT_ACAO = { pending: 'Pendente', in_progress: 'Em andamento', blocked: 'Bloqueada', done: 'Concluída', cancelled: 'Cancelada' };
  var SIT_DEV = { submitted: 'Aguardando avaliação', approved: 'Aprovada', adjust: 'Ajustes solicitados' };
  var FONTE = { manual: 'Lançamento manual', active_members: 'Membros ativos', net_growth: 'Crescimento líquido', unique_visitors: 'Visitantes únicos',
    culto_attendance: 'Presenças nos cultos', gc_attendance: 'Presenças nos GCs', gc_participation: 'Participação nos GCs', leaders_formed: 'Novos líderes de GC' };
  var PERIODO = { monthly: 'Mensal', cycle: 'Do ciclo', annual: 'Do plano' };
  var LEMBRETE = [['0', 'Na hora'], ['60', '1 hora antes'], ['1440', '1 dia antes'], ['10080', '1 semana antes']];   // as mesmas opções da Agenda
  var PART = { required: 'Obrigatória', optional: 'Opcional', info: 'Informativa' };

  /* ───── acesso e carga ───── */
  function acesso() {
    var id = igrejaId(); if (!id) return false;
    if (S.igreja !== id) {
      S = { igreja: id, acesso: null, planos: null, planoId: null, d: null, painel: null, cicloPainel: '', aba: 'visao', acaoId: null, filtro: {}, opc: null, carregando: false, erro: '', form: null, cal: {}, calItens: {} };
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
      if (d && S.aba === 'result' && S.acesso.vePlano) return rpc('v39_sp_panel', { p_plan_id: S.planoId, p_cycle_id: S.cicloPainel || null }).then(function (p) { S.painel = p; });
    }).catch(function (e) { S.erro = msg(e); if (!S.planos) S.planos = []; })
      .then(function () { S.carregando = false; pintar(); });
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
  function objetivos() { return S.d ? S.d.objetivos : []; }
  function todasEstr() { var l = []; objetivos().forEach(function (o) { o.estrategias.forEach(function (s) { l.push(s); }); }); return l; }
  function todasAcoes() { var l = []; todasEstr().forEach(function (s) { l = l.concat(s.acoes); }); return l; }
  function aAvaliar(a) { return a.devolutivas.some(function (r) { return r.situacao === 'submitted' && r.podeAvaliar; }); }
  function cicloAtual(d) {
    var h = hoje(), at = d.ciclos.filter(function (c) { return c.situacao === 'active'; });
    return at.filter(function (c) { return c.inicio <= h && c.fim >= h; })[0] || at.filter(function (c) { return c.inicio > h; }).sort(function (a, b) { return a.inicio < b.inicio ? -1 : 1; })[0] || null;
  }

  var ABAS = [['visao', 'Visão geral'], ['ciclos', 'Ciclos'], ['metas', 'Metas'], ['acoes', 'Estratégias e ações'], ['comp', 'Compromissos'], ['result', 'Resultados']];
  function corpo() {
    if (!igrejaId() || !S.acesso || S.planos === null) return vazio('Carregando planejamento…');
    var ger = S.acesso.gerencia, d = S.d, h = '';
    if (S.erro) h += aviso(esc(S.erro) + ' ' + bt('recarregar', '', 'Tentar de novo'));
    if (!S.planos.length) {
      return h + (ger ? cartao('<h2 class="g-h3">Comece o planejamento do ano</h2><ol><li>Tema, período e propósito</li><li>Ciclos sazonais</li><li>Objetivos e metas</li><li>Estratégias e áreas responsáveis</li><li>Revisar e publicar</li></ol>' + pri('form', 'plano', 'Criar planejamento'))
        : vazio('Nenhum planejamento publicado ainda.'));
    }
    h += linha('<select class="g-select g-select--compact" data-plan-sel="plano" aria-label="Planejamento">' + S.planos.map(function (x) {
      return '<option value="' + x.id + '"' + (x.id === S.planoId ? ' selected' : '') + '>' + esc(x.tema) + ' · ' + SIT_PLANO[x.situacao] + '</option>'; }).join('') + '</select>' +
      (ger ? bt('form', 'plano', 'Novo plano') : ''));
    if (!d) return h + vazio('Carregando…');
    h += '<div class="g-tabs" style="margin:var(--g-s4) 0">' + ABAS.filter(function (a) { return a[0] !== 'result' || S.acesso.vePlano; }).map(function (a) {
      return '<button type="button" class="g-tab' + (S.aba === a[0] ? ' is-active' : '') + '" data-plan="aba|' + a[0] + '">' + a[1] + '</button>'; }).join('') + '</div>';
    var tela = { visao: S.acesso.vePlano ? telaVisao : telaLider, ciclos: telaCiclos, metas: telaMetas, acoes: telaAcoes, comp: telaComp, result: telaResult }[S.aba] || telaVisao;
    return h + '<div style="display:flex;flex-direction:column;gap:var(--g-s3)">' + tela(d, ger) + '</div>';
  }

  /* visão geral */
  function cartaoPlano(d, ger) {
    var x = d.plano, ed = ger && aberto(d);
    var acoes = (x.situacao === 'published' ? selo('Publicado', 'success') : selo(SIT_PLANO[x.situacao])) + (ed ? bt('form', 'plano|' + x.id, 'Editar plano') : '') +
      (ed && x.situacao === 'draft' ? pri('previa', '', 'Revisar e publicar') : '');
    return cartao(topo(esc(x.tema), acoes) + mudo(br(x.inicio) + ' a ' + br(x.fim)) + p('Propósito', x.proposito) + p('Direcionamento pastoral', x.direcionamento) +
      p('Resumo do encerramento', x.resumo) + p('Aprendizados', x.aprendizados) +
      (ed ? botoes(x.situacao === 'draft' ? bt('cancelar', 'plano|' + x.id, 'Cancelar plano', 'g-btn--ghost') : bt('encerrar', 'plano|' + x.id, 'Encerrar plano', 'g-btn--ghost')) : ''));
  }
  function cartaoCiclo(d, lider) {
    var c = cicloAtual(d); if (!c) return '';
    var h = hoje(), comecou = c.inicio <= h, dias = Math.round((new Date((comecou ? c.fim : c.inicio) + 'T12:00:00') - new Date(h + 'T12:00:00')) / 864e5);
    var obrig = c.materiais.filter(function (m) { return m.obrigatorio; }), falta = obrig.filter(function (m) { return !m.lidoEm; });
    var txt = (comecou ? 'Faltam ' : 'Começa em ') + dias + ' dia(s)';
    var conf = obrig.filter(function (m) { return m.leituras != null; }).reduce(function (n, m) { return n + m.leituras; }, 0);
    if (!lider && obrig.length) txt += ' · leitura obrigatória: ' + conf + ' confirmação(ões)';
    return cartao(topo((comecou ? 'Ciclo atual · ' : 'Próximo ciclo · ') + esc(c.tema) + ' (' + dm(c.inicio) + ' a ' + dm(c.fim) + ')', lider ? '' : bt('aba', 'ciclos', 'Ver ciclo')) + mudo(txt) +
      (lider ? p('Orientação', c.orientacoes) : '') +
      (lider && falta.length && d.plano.situacao !== 'draft' ? '<div style="margin-top:var(--g-s3)">' + aviso('Você tem ' + falta.length + ' leitura(s) obrigatória(s). ' + bt('abrirMat', falta[0].id, 'Ler agora')) + '</div>' : ''));
  }
  function acaoResumo(a, btns) {
    var tom = a.atrasada ? 'danger' : a.situacao === 'done' ? 'success' : a.situacao === 'blocked' ? 'warning' : 'neutral';
    return sep(topo(esc(a.titulo), (a.prioridade === 'high' ? selo('Prioridade alta', 'coral') : '') + (aAvaliar(a) ? selo('Devolutiva a avaliar', 'warning') : '') + selo(a.atrasada ? 'Atrasada' : SIT_ACAO[a.situacao], tom)) +
      mudo(esc(a.responsavel || 'Sem responsável') + (a.areas.length ? ' · ' + esc(areasTxt(a.areas)) : '') + (a.prazo ? ' · até ' + br(a.prazo) : '')) +
      botoes(btns || bt('abrir', a.id, 'Abrir')));
  }
  function proximos(d) {
    var h = hoje(), l = d.compromissos.filter(function (e) { return e.situacao === 'planned' && e.data >= h; }).sort(function (a, b) { return (a.data + (a.inicio || '')) < (b.data + (b.inicio || '')) ? -1 : 1; }).slice(0, 3);
    return cartao(topo('Próximos compromissos', bt('aba', 'comp', 'Ver todos')) + (l.length ? l.map(function (e) { return sep('<b>' + dm(e.data) + (e.inicio ? ' · ' + e.inicio : '') + '</b> ' + esc(e.titulo)); }).join('') : mudo('Nenhum compromisso à frente.')));
  }
  function telaVisao(d, ger) {
    var metas = []; d.objetivos.forEach(function (o) { metas = metas.concat(o.metas); });
    var com = metas.filter(function (m) { return m.atingimento != null; });
    var acs = todasAcoes().filter(function (a) { return a.situacao !== 'cancelled'; });
    var atras = acs.filter(function (a) { return a.atrasada; }), aval = acs.filter(aAvaliar);
    var pend = acs.filter(function (a) { return a.atrasada || a.situacao === 'blocked' || aAvaliar(a); });
    return cartaoPlano(d, ger) +
      kpis(kpi(com.length ? Math.round(com.reduce(function (n, m) { return n + Number(m.atingimento); }, 0) / com.length) + '%' : '—', 'Atingimento médio das metas') +
        kpi(acs.filter(function (a) { return a.situacao === 'done'; }).length + '/' + acs.length, 'Ações concluídas') + kpi(atras.length, 'Ações atrasadas') + kpi(aval.length, 'Devolutivas a avaliar')) +
      cartaoCiclo(d, false) +
      cartao(topo('Precisa de você') + (pend.length ? pend.slice(0, 5).map(function (a) { return acaoResumo(a, aAvaliar(a) ? pri('abrir', a.id, 'Avaliar') : bt('abrir', a.id, 'Abrir')); }).join('') +
        (pend.length > 5 ? botoes(bt('aba', 'acoes', 'Ver as ' + pend.length)) : '') : mudo('Nada pendente.'))) +
      proximos(d);
  }
  function telaLider(d) {
    var minhas = todasAcoes().filter(function (a) { return a.podeDevolver && a.situacao !== 'cancelled'; });
    var podeNova = aberto(d) && todasEstr().some(function (s) { return s.podeAcao; });
    var apoio = d.objetivos.filter(function (o) { return o.metas.length && o.estrategias.some(function (s) { return s.podeAcao || s.acoes.some(function (a) { return a.podeDevolver; }); }); });
    return mudo('Suas responsabilidades') + cartaoCiclo(d, true) +
      cartao(topo('Minhas ações', podeNova ? bt('form', 'acao', 'Nova ação') : '') + (minhas.length ? minhas.map(function (a) {
        return acaoResumo(a, pri('form', 'devolutiva|' + a.id, 'Enviar devolutiva') + (a.situacao !== 'done' ? bt('acao', a.id + '|done', 'Concluir') : '') + bt('abrir', a.id, 'Abrir'));
      }).join('') : mudo('Nenhuma ação com você.'))) +
      apoio.map(function (o) { return cartao(topo('Meta que você apoia') + mudo(esc(o.titulo)) + o.metas.map(function (m) { return metaHtml(m, false); }).join('')); }).join('') +
      proximos(d);
  }

  /* ciclos e materiais */
  function telaCiclos(d, ger) {
    var x = d.plano, ed = ger && aberto(d), h = ed ? linha(pri('form', 'ciclo', 'Novo ciclo')) : '', hj = hoje();
    if (!d.ciclos.length) return h + vazio('Nenhum ciclo.');
    d.ciclos.forEach(function (c) {
      var edc = ed && c.situacao === 'active', nomes = [];
      d.objetivos.filter(function (o) { return o.cicloId === c.id; }).forEach(function (o) { o.estrategias.forEach(function (s) { (s.areas || []).forEach(function (a) { if (nomes.indexOf(a.nome) < 0) nomes.push(a.nome); }); }); });
      var sit = c.situacao === 'closed' ? selo('Encerrado') : c.inicio > hj ? selo('Começa em ' + dm(c.inicio)) : c.fim >= hj ? selo('Em andamento', 'success') : selo('Período terminado', 'warning');
      h += cartao(topo(esc(c.tema), sit) + mudo(br(c.inicio) + ' a ' + br(c.fim) + (nomes.length ? ' · ' + esc(nomes.join(', ')) : '')) + p('Orientação', c.orientacoes) + p('Resumo', c.resumo) + p('Aprendizados', c.aprendizados) +
        c.materiais.map(function (m) {
          return sep(topo(esc(m.titulo) + ' ' + (m.obrigatorio ? selo(m.lidoEm ? 'Lido' : 'Leitura obrigatória', m.lidoEm ? 'success' : 'warning') : ''),
            bt('abrirMat', m.id, 'Abrir') + (edc ? bt('form', 'material|' + m.id, 'Editar') + bt('cancelar', 'material|' + m.id, 'Retirar', 'g-btn--ghost') : '')) +
            (m.leituras != null ? mudo(m.leituras + ' confirmação(ões)') : ''));
        }).join('') +
        botoes((edc ? bt('form', 'ciclo|' + c.id, 'Editar ciclo') + bt('form', 'material||' + c.id, 'Adicionar material') +
          (x.situacao === 'published' ? bt('encerrar', 'ciclo|' + c.id, 'Encerrar ciclo') : bt('cancelar', 'ciclo|' + c.id, 'Cancelar ciclo', 'g-btn--ghost')) : '') +
          (c.situacao === 'closed' && S.acesso.vePlano ? bt('retrato', c.id, 'Ver retrato') : '')));
    });
    return h;
  }

  /* objetivos e metas */
  function metaHtml(m, ed) {
    return sep(topo(esc(m.nome), selo(FONTE[m.fonte], 'lavender')) +
      '<p style="margin:var(--g-s1) 0 0">' + num(m.realizado) + ' de ' + num(m.meta) + ' ' + esc(m.unidade || '') + (m.atingimento != null ? ' · <b>' + num(m.atingimento) + '%</b>' : '') + '</p>' + barra(m.atingimento) +
      mudo(PERIODO[m.periodo] + (m.linhaBase != null ? ' · base ' + num(m.linhaBase) : '') + (m.desvio != null ? ' · desvio ' + num(m.desvio) : '') + (m.formula ? ' · ' + esc(m.formula) : '')) +
      (ed ? botoes((m.fonte === 'manual' ? pri('form', 'valor|' + m.id, 'Lançar realizado') : '') + bt('form', 'meta|' + m.id, 'Editar') + bt('cancelar', 'meta|' + m.id, 'Retirar', 'g-btn--ghost')) : ''));
  }
  function telaMetas(d, ger) {
    var ed = ger && aberto(d), h = ed ? linha(pri('form', 'objetivo', 'Novo objetivo')) : '';
    if (!d.objetivos.length) return h + vazio('Nenhum objetivo.');
    d.objetivos.forEach(function (o) {
      var c = d.ciclos.filter(function (x) { return x.id === o.cicloId; })[0];
      h += cartao(topo(esc(o.titulo), selo(c ? c.tema : 'Plano todo', c ? 'lavender' : 'neutral')) + p('Descrição', o.descricao) +
        o.metas.map(function (m) { return metaHtml(m, ed); }).join('') +
        (ed ? botoes(bt('form', 'meta||' + o.id, 'Nova meta') + bt('form', 'estrategia||' + o.id, 'Nova estratégia') + bt('form', 'objetivo|' + o.id, 'Editar objetivo') + bt('cancelar', 'objetivo|' + o.id, 'Cancelar objetivo', 'g-btn--ghost')) : ''));
    });
    return h;
  }

  /* estratégias, ações e devolutivas */
  function filtroSel(k, rot, todos, lista) {
    return '<select class="g-select g-select--compact" data-plan-sel="f-' + k + '" aria-label="' + rot + '"><option value="">' + todos + '</option>' + lista.map(function (o) {
      return '<option value="' + esc(o[0]) + '"' + (S.filtro[k] === o[0] ? ' selected' : '') + '>' + esc(o[1]) + '</option>'; }).join('') + '</select>';
  }
  function telaAcoes(d, ger) {
    if (S.acaoId) { var a = todasAcoes().filter(function (x) { return x.id === S.acaoId; })[0]; if (a) return telaAcao(a, d); S.acaoId = null; }
    var ed = ger && aberto(d), estr = todasEstr();
    if (!estr.length) return vazio('Nenhuma estratégia.' + (ed ? '<br>Crie um objetivo na aba Metas e, nele, a primeira estratégia.' : ''));
    var areas = {}, resps = {};
    todasAcoes().forEach(function (x) { x.areas.forEach(function (y) { areas[chaveArea(y)] = y.nome; }); if (x.responsavelId) resps[x.responsavelId] = x.responsavel; });
    var f = S.filtro, filtrando = !!(f.area || f.sit || f.resp);
    var h = linha(filtroSel('area', 'Área', 'Todas as áreas', opcoes(areas)) + filtroSel('sit', 'Situação', 'Todas as situações', [['atrasada', 'Atrasadas']].concat(opcoes(SIT_ACAO))) + filtroSel('resp', 'Responsável', 'Todos os responsáveis', opcoes(resps)));
    var achou = 0;
    d.objetivos.forEach(function (o) {
      o.estrategias.forEach(function (s) {
        var l = s.acoes.filter(function (x) {
          return (!f.area || x.areas.some(function (y) { return chaveArea(y) === f.area; })) && (!f.sit || (f.sit === 'atrasada' ? x.atrasada : x.situacao === f.sit)) && (!f.resp || x.responsavelId === f.resp);
        });
        if (filtrando && !l.length) return;
        achou++;
        h += cartao('<div style="border-left:3px solid var(--g-coral);padding-left:var(--g-s3)">' + topo(esc(s.titulo)) + mudo(esc(o.titulo) + ' · ' + esc(areasTxt(s.areas) || 'Sem área definida')) + p('Orientação', s.descricao) + '</div>' +
          botoes((s.podeAcao && aberto(d) ? bt('form', 'acao||' + s.id, 'Nova ação') + bt('form', 'compromisso||' + s.id, 'Novo compromisso') : '') +
            (ed ? bt('form', 'estrategia|' + s.id, 'Editar estratégia') + bt('cancelar', 'estrategia|' + s.id, 'Cancelar estratégia', 'g-btn--ghost') : '')) +
          (l.length ? l.map(function (x) { return acaoResumo(x); }).join('') : sep('<span class="g-muted">Nenhuma ação.</span>')));
      });
    });
    return achou ? h : h + vazio('Nenhuma ação com esses filtros.');
  }
  function telaAcao(a) {
    var tom = a.atrasada ? 'danger' : a.situacao === 'done' ? 'success' : a.situacao === 'blocked' ? 'warning' : 'neutral';
    var dep = todasAcoes().filter(function (x) { return (a.dependeDe || []).indexOf(x.id) >= 0; }).map(function (x) { return x.titulo + ' (' + SIT_ACAO[x.situacao].toLowerCase() + ')'; }).join(', ');
    var b = '';
    if (a.podeDevolver && a.situacao !== 'cancelled') {
      if (a.situacao !== 'done') b += (a.situacao !== 'in_progress' ? bt('acao', a.id + '|in_progress', 'Iniciar') : '') + pri('acao', a.id + '|done', 'Concluir') + bt('acao', a.id + '|blocked', 'Bloquear');
      else b += bt('acao', a.id + '|in_progress', 'Reabrir');
    }
    if (a.podeEditar && a.situacao !== 'cancelled') b += bt('form', 'acao|' + a.id, 'Editar') + bt('acao', a.id + '|cancelled', 'Cancelar ação', 'g-btn--ghost');
    var h = linha(bt('abrir', '', '← Voltar', 'g-btn--ghost')) +
      cartao(topo(esc(a.titulo), (a.prioridade === 'high' ? selo('Prioridade alta', 'coral') : '') + selo(a.atrasada ? 'Atrasada' : SIT_ACAO[a.situacao], tom)) +
        mudo(esc(a.responsavel || 'Sem responsável') + (a.prazo ? ' · até ' + br(a.prazo) : '') + (a.areas.length ? ' · ' + esc(areasTxt(a.areas)) : '')) +
        p('Descrição', a.descricao) + p('Esperado', a.esperado) + p('Resultado realizado', a.realizado) + p('Depende de', dep) + p('Motivo', a.motivo) + botoes(b));
    return h + cartao(topo('Devolutivas', a.podeDevolver && a.situacao !== 'cancelled' ? pri('form', 'devolutiva|' + a.id, 'Enviar devolutiva') : '') +
      (a.devolutivas.length ? a.devolutivas.map(function (r) {
        return sep(topo(esc(r.autor || '') + ' · ' + br(r.quando), selo(SIT_DEV[r.situacao], r.situacao === 'approved' ? 'success' : 'warning')) +
          (r.progresso != null ? mudo('Andamento ' + r.progresso + '%') : '') + p('Resultados', r.resultados) + p('Dificuldades', r.dificuldades) + p('Evidência', r.evidencia) + p('Retorno', r.retorno) +
          (r.podeAvaliar && r.situacao === 'submitted' ? botoes(pri('aprovar', r.id, 'Aprovar') + bt('ajustar', r.id, 'Pedir ajustes')) : ''));
      }).join('') : mudo('Nenhuma devolutiva.')));
  }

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
  function abrirForm(titulo, campos, val, salvar, rotulo) {
    S.form = { campos: campos, salvar: salvar };
    var g = G(); g.abrirModal('<h2 class="g-h2">' + titulo + '</h2>' + campos.map(function (c) { return campo(c, val[c.k]); }).join('') +
      linha('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-plan="salvar|">' + (rotulo || 'Salvar') + '</button>'));
  }
  function opc() { return S.opc ? Promise.resolve(S.opc) : rpc('v39_sp_options').then(function (o) { return (S.opc = o); }); }
  function achar(tipo, id) {
    var d = S.d, r = null;
    if (!d || !id) return {};
    if (tipo === 'plano') return d.plano;
    d.ciclos.forEach(function (c) { if (tipo === 'ciclo' && c.id === id) r = c; c.materiais.forEach(function (m) { if (tipo === 'material' && m.id === id) r = m; }); });
    d.compromissos.forEach(function (e) { if (tipo === 'compromisso' && e.id === id) r = e; });
    d.objetivos.forEach(function (o) {
      if (tipo === 'objetivo' && o.id === id) r = o;
      o.metas.forEach(function (m) { if (tipo === 'meta' && m.id === id) r = m; });
      o.estrategias.forEach(function (s) { if (tipo === 'estrategia' && s.id === id) r = s; s.acoes.forEach(function (a) { if (tipo === 'acao' && a.id === id) r = a; }); });
    });
    return r || {};
  }
  function chaveArea(a) { return a.tipo + ':' + (a.id || ''); }
  function areasDe(v) { return (v || []).map(function (s) { var p2 = s.split(':'); return { tipo: p2[0], id: p2[1] || null }; }); }

  function form(tipo, id, pai) {
    var novo = !id, v = novo ? {} : achar(tipo, id);
    var precisaOpc = ['meta', 'estrategia', 'acao', 'compromisso'].indexOf(tipo) >= 0;
    (precisaOpc ? opc() : Promise.resolve({ areas: [], pessoas: [] })).then(function (o) {
      var grupos = [['', 'Nenhum']].concat((o.grupos || []).map(function (g) { return [g.id, g.nome]; }));
      var locais = [['', 'Outro / não cadastrado']].concat((o.locais || []).map(function (l) { return [l.id, l.nome]; }));
      var areas = o.areas.map(function (a) { return [chaveArea(a), a.nome]; }), pessoas = o.pessoas.map(function (x) { return [x.id, x.nome]; });
      var ciclos = [['', 'Plano todo']].concat((S.d ? S.d.ciclos : []).filter(function (c) { return c.situacao === 'active'; }).map(function (c) { return [c.id, c.tema]; }));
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
        campos = [{ k: 'titulo', r: 'Tema' }, { k: 'inicio', r: 'Início', t: 'date' }, { k: 'fim', r: 'Fim', t: 'date' }, { k: 'orientacoes', r: 'Orientações', t: 'area' }];
        val = { titulo: v.tema, inicio: v.inicio, fim: v.fim, orientacoes: v.orientacoes };
      } else if (tipo === 'material') { nome = 'Material'; extra.cicloId = pai || null;
        campos = [T, { k: 'url', r: 'Link (https://…)' }, { k: 'texto', r: 'Texto', t: 'area' }, { k: 'obrigatorio', r: 'Leitura obrigatória', t: 'check' }];
        val = v;
      } else if (tipo === 'objetivo') { nome = 'Objetivo';
        campos = [T, { k: 'cicloId', r: 'Ciclo', t: 'sel', o: ciclos }, { k: 'descricao', r: 'Descrição', t: 'area' }];
        val = { titulo: v.titulo, cicloId: v.cicloId, descricao: v.descricao };
      } else if (tipo === 'meta') { nome = 'Meta'; extra.objetivoId = v.objetivoId || pai;
        campos = [{ k: 'titulo', r: 'Indicador' }, { k: 'fonte', r: 'Fonte do realizado', t: 'sel', o: opcoes(FONTE) }, { k: 'periodo', r: 'Período', t: 'sel', o: opcoes(PERIODO) },
          { k: 'area', r: 'Recorte', t: 'sel', o: [['church:', 'Igreja toda']].concat(areas.filter(function (a) { return /^(gc|sector):/.test(a[0]); })) },
          { k: 'linhaBase', r: 'Linha de base', t: 'number' }, { k: 'meta', r: 'Meta', t: 'number' }, { k: 'unidade', r: 'Unidade' }, { k: 'formula', r: 'Fórmula / como se mede' }];
        if (!novo && S.d.plano.situacao === 'published') campos.push({ k: 'motivoAlteracao', r: 'Motivo da alteração (obrigatório para mudar meta, base, fonte ou período)' });
        val = novo ? { fonte: 'manual', periodo: 'annual', area: 'church:' } : { titulo: v.nome, fonte: v.fonte, periodo: v.periodo, area: v.areaTipo + ':' + (v.areaId || ''), linhaBase: v.linhaBase, meta: v.meta, unidade: v.unidade, formula: v.formula };
      } else if (tipo === 'estrategia') { nome = 'Estratégia'; extra.objetivoId = pai || null;
        campos = [T, { k: 'descricao', r: 'Orientação', t: 'area' }, { k: 'areas', r: 'Áreas responsáveis', t: 'multi', o: areas }];
        val = { titulo: v.titulo, descricao: v.descricao, areas: (v.areas || []).map(chaveArea) };
      } else if (tipo === 'acao') { nome = 'Ação'; extra.estrategiaId = pai || null;
        campos = [T, { k: 'descricao', r: 'Descrição', t: 'area' }, { k: 'areas', r: 'Áreas envolvidas', t: 'multi', o: areas },
          { k: 'responsavelId', r: 'Responsável principal', t: 'sel', o: [['', 'Escolha…']].concat(pessoas) }, { k: 'participantes', r: 'Participantes', t: 'multi', o: pessoas },
          { k: 'grupoId', r: 'Incluir um grupo do Mensagens', t: 'sel', o: grupos },
          { k: 'prazo', r: 'Prazo', t: 'date' }, { k: 'prioridade', r: 'Prioridade', t: 'sel', o: [['low', 'Baixa'], ['normal', 'Normal'], ['high', 'Alta']] },
          { k: 'dependeDe', r: 'Depende de', t: 'multi', o: todasAcoes().filter(function (a) { return a.id !== id && a.situacao !== 'cancelled'; }).map(function (a) { return [a.id, a.titulo]; }) },
          { k: 'esperado', r: 'Resultado esperado', t: 'area' }];
        if (novo && !pai) { delete extra.estrategiaId; campos.splice(1, 0, { k: 'estrategiaId', r: 'Estratégia', t: 'sel', o: [['', 'Escolha…']].concat(todasEstr().filter(function (s) { return s.podeAcao; }).map(function (s) { return [s.id, s.titulo]; })) }); }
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
        val = novo ? { tipo: 'meeting', modoData: 'absolute', participacao: 'info', estrategiaId: pai } : { titulo: v.titulo, tipo: v.tipo, cicloId: v.cicloId, estrategiaId: v.estrategiaId, modoData: v.modoData, data: v.modoData === 'absolute' ? v.data : '',
          dias: v.dias, inicio: v.inicio, fim: v.fim, localId: v.localId, local: v.localTexto, lembretes: (v.lembretes || []).map(String), areas: v.areas.map(chaveArea), veIgreja: v.veIgreja, veAreas: v.veAreas, veLideres: v.veLideres, pessoas: v.pessoas, participacao: v.participacao, obs: v.obs, ata: v.ata };
      }
      if (!S.acesso.gerencia) campos = campos.filter(function (c) { return c.k !== 'grupoId' && c.k !== 'veIgreja'; });
      abrirForm((novo ? 'Novo: ' : 'Editar: ') + nome.toLowerCase(), campos, val, function (x) {
        var dados = {}; Object.keys(x).forEach(function (k) { dados[k] = x[k]; }); Object.keys(extra).forEach(function (k) { dados[k] = extra[k]; });
        if (tipo === 'meta') { var a = areasDe([x.area])[0]; dados.areaTipo = a.tipo; dados.areaId = a.id; delete dados.area; if (x.meta === '') return Promise.reject(new Error('Informe a meta.')); }
        else if (x.areas) dados.areas = areasDe(x.areas);
        if (tipo === 'acao' && novo && !dados.estrategiaId) return Promise.reject(new Error('Escolha a estratégia.'));
        if ((tipo === 'plano' || tipo === 'ciclo') && (!x.inicio || !x.fim || x.fim < x.inicio)) return Promise.reject(new Error('Confira o início e o fim.'));
        if (tipo === 'plano') dados.planoId = null; else dados.planoId = S.planoId;
        return rpc('v39_sp_save', { p_entidade: tipo, p_id: novo ? null : id, p: dados }).then(function (nid) { if (tipo === 'plano' && novo) S.planoId = nid; });
      });
    }).catch(function (e) { toast(msg(e), true); });
  }

  /* ───── ações ───── */
  function feito(txt) { return function () { toast(txt || 'Salvo ✓'); S.cal = {}; G().fechar(); return carregar(); }; }
  function falha(e) { toast(msg(e), true); }
  function pedir(titulo, rotulo, obrig, fn, botao) {
    abrirForm(titulo, [{ k: 'txt', r: rotulo, t: 'area' }], {}, function (x) { if (obrig && !x.txt) return Promise.reject(new Error('Preencha: ' + rotulo)); return fn(x.txt || null); }, botao || 'Confirmar');
  }

  var A = {
    aba: function (v) { S.aba = v; S.acaoId = null; S.painel = null; pintar(); if (v === 'result') carregar(); },
    abrir: function (id) { S.aba = 'acoes'; S.acaoId = id || null; pintar(); },
    retrato: function (id) { S.cicloPainel = id; A.aba('result'); },
    abrirMat: function (id) {
      var m = achar('material', id); if (!m.id) return;
      var confirma = m.obrigatorio && !m.lidoEm && S.d.plano.situacao !== 'draft';
      G().abrirModal('<h2 class="g-h2">' + esc(m.titulo) + '</h2>' + (m.texto ? '<p>' + esc(m.texto).replace(/\n/g, '<br>') + '</p>' : '') +
        (m.url ? '<p><a class="g-btn g-btn--outline g-btn--sm" target="_blank" rel="noopener noreferrer" href="' + esc(m.url) + '">Abrir link</a></p>' : '') +
        linha('<button type="button" class="g-btn g-btn--ghost" data-plan="fechar|">' + (confirma ? 'Depois' : 'Fechar') + '</button>' + (confirma ? pri('ler', id, 'Confirmar leitura') : '')));
    },
    recarregar: function () { carregar(); },
    fechar: function () { G().fechar(); },
    form: function (v, v2, v3) { form(v, v2 || null, v3 || null); },
    salvar: function (a, b, c, btn) {
      var f = S.form; if (!f) return;
      var x = {}; f.campos.forEach(function (cp) { x[cp.k] = ler(cp); });
      btn.disabled = true;
      f.salvar(x).then(feito()).catch(function (e) { btn.disabled = false; falha(e); });
    },
    ler: function (id) { rpc('v39_sp_read_material', { p_material_id: id }).then(function () { toast('Leitura confirmada ✓'); G().fechar(); carregar(); }).catch(falha); },
    acao: function (id, st) {
      var vai = function (motivo, res) { return rpc('v39_sp_status', { p_entidade: 'acao', p_id: id, p_status: st, p_motivo: motivo || null, p_resultado: res || null }); };
      if (st === 'cancelled' || st === 'blocked') pedir(st === 'blocked' ? 'Bloquear ação' : 'Cancelar ação', 'Motivo', true, function (t) { return vai(t); });
      else if (st === 'done') pedir('Concluir ação', 'Resultado realizado', false, function (t) { return vai(null, t); }, 'Concluir');
      else vai().then(feito()).catch(falha);
    },
    cancelar: function (tipo, id) { pedir('Cancelar / retirar', 'Motivo', true, function (t) { return rpc('v39_sp_status', { p_entidade: tipo, p_id: id, p_status: 'cancelled', p_motivo: t }); }); },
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
    ver: function (planoId) { S.planoId = planoId || S.planoId; S.aba = 'comp'; S.acaoId = null; S.d = null; G().fechar(); G().irAba('planejamento'); carregar(); },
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
    if (q === 'plano') { S.planoId = ev.target.value; S.d = null; S.cicloPainel = ''; S.acaoId = null; S.filtro = {}; } else S.cicloPainel = ev.target.value;
    S.painel = null; pintar(); carregar();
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
    if (ctx === 'cultos') return { ok: true, area: null };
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
