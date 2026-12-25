/* 2Gather v39 · Calendário (visões Mês / Semana / Dia / Agenda) · CAL-1A
   CAL-1A: só front, sem SQL. Motor de calendário usado por Cultos e eventos (app.js, aba "Calendário") e pela
          Agenda de cada ministério (app_v39_ministerios.js, botão "Calendário"). No computador: barra lateral com
          mini calendário, "Meus calendários" e próximos eventos. No celular (até 768 px): padrão do Outlook
          (cabeçalho com o mês, faixa da semana, Dia inteiro, linha do tempo de 24 h, mês com até 3 eventos e "+N").
          Não grava nada: cada evento leva os atributos de clique da tela que o usou (data-a do app.js, data-m de
          Ministérios), então o clique abre o mesmo card e os mesmos botões, com as mesmas permissões de hoje.
          Exporta .ics e monta o link "Adicionar ao Google Agenda" só com título, data, horário, local e tipo (LGPD).
   ENVIOS-LAYOUT-1: opts.tituloCamadas troca o título "Meus calendários" (Mensagens › Agenda de envios usa "Mostrar").
   API: G2_CAL.html(ctx, fonte, opts) · G2_CAL.repintar(ctx) · G2_CAL.linkGoogle(item) · G2_CAL.ics(itens, nome)
        fonte() → { itens: [{ id, titulo, data:'AAAA-MM-DD', ini:'HH:MM'|'', fim, cor, camada, attrs, listrado, cinza,
                              icone, sub, local, tipo, cancelado }], camadas: [{ id, nome, cor, rotulo, ligada }] }
   CAL-1C: arrastar para reagendar. Só o item com movel:true se move, e só se a tela passou opts.onMover(item, {data, ini, fim}).
          O motor não grava: pergunta "Mover de ... para ...?" e chama onMover, que salva pela mesma função do botão Salvar
          (o banco confere permissão, trava de 24 h, choque de local e aprovação). Mês: muda o dia e mantém o horário.
          Semana e Dia: muda dia e horário (de 15 em 15 min) e mantém a duração. Celular: segurar o evento (toque longo) e arrastar.
          item.notaMover (opcional) entra na pergunta. Não deixa soltar num dia/horário que já passou (para isso, Editar).
   Carregar DEPOIS do app.js. Diagnóstico no Console: G2_CAL.versao, G2_CAL._ctx */
(function () {
  'use strict';
  var VERSAO = 'CAL-PREF-1';   // CAL-PREF-1: lembra os calendários marcados e a visão (Mês/Semana/Dia/Agenda) de cada usuário neste aparelho. Antes: CAL-TELA-1: contraste dos ícones do topo (celular), dias fora do mês e número de hoje. Antes: CAL-CLIQUE-1 · CAL-1I (FERIADOS-1): feriados marcados com o nome em todas as visões. Antes: CAL-1H · CAL-1G (ENVIO-VOL-1): opções diaExtra e topoDia. Antes: CAL-1F · ENVIOS-LAYOUT-1: opção tituloCamadas (Agenda de envios: "Mostrar" com os status). Antes: CAL-1E · AGENDA-PERIODO-1: item com dataFim aparece em cada dia do período; exporta o período inteiro. Antes: CAL-1D
  var VERSAO_ANT = 'CAL-CLIQUE-1';   // CAL-1D (GC-EVT-3): opções mvisPadrao e mesLista (mês com bolinhas e a lista do dia embaixo, no celular). Antes: CAL-1C   // CAL-1C: arrastar para reagendar. Antes: CAL-1A
  if (window.G2_CAL) return;
  var C = window.G2_CAL = { versao: VERSAO };
  console.info('[2Gather] calendario ' + VERSAO);

  /* ───────── utilidades ───────── */
  var DIAS = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];
  var DC = ['DOM', 'SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SÁB'];
  var MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  var HH = 44;   // altura de 1 hora na linha do tempo do computador (px)
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function iso(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function pd(s) { var p = String(s || '').split('-'); return new Date(+p[0], +p[1] - 1, +p[2]); }
  function mn(h) { var m = String(h || '').match(/^(\d{1,2}):(\d{2})/); return m ? +m[1] * 60 + +m[2] : null; }
  function hm(m) { m = ((m % 1440) + 1440) % 1440; return pad(Math.floor(m / 60)) + ':' + pad(m % 60); }
  function hoje() { return iso(new Date()); }
  /* FERIADOS-1: marca o dia e mostra o nome. Feriado não é evento: não entra na contagem, na busca nem no .ics */
  function fer(k) { return window.G2_FERIADOS ? window.G2_FERIADOS.texto(k) : ''; }
  function ferCls(k) { return (fer(k) ? ' fer' : '') + (window.G2_BLOQ && window.G2_BLOQ.pintaDia(k, CTXD) ? ' blq' : ''); }
  /* BLOQUEIO-1: dias sem atividade, conforme o calendário que está sendo desenhado */
  var CTXD = '';
  function blq(k) { return window.G2_BLOQ ? window.G2_BLOQ.noCalendario(k, CTXD) : ''; }
  function dicaDia(k) { return [fer(k) ? window.G2_FERIADOS.dica(k) : '', blq(k)].filter(Boolean).join(' · '); }
  function ferTit(k) { var t = dicaDia(k); return t ? ' title="' + esc(t) + '"' : ''; }
  function ferNome(k) { var t = fer(k), b = blq(k); return (t ? '<span class="gcal-fer" title="' + esc(window.G2_FERIADOS.dica(k)) + '">' + esc(t) + '</span>' : '') + (b ? '<span class="gcal-blq" title="' + esc(b) + '">' + esc(b) + '</span>' : ''); }
  function selos(k) { return (fer(k) ? ' <span class="fer-selo">' + esc(window.G2_FERIADOS.dica(k)) + '</span>' : '') + (blq(k) ? ' <span class="gcal-blq">' + esc(blq(k)) + '</span>' : ''); }
  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }
  function mobile() { return window.matchMedia ? window.matchMedia('(max-width: 768px)').matches : window.innerWidth <= 768; }
  function hora(e) { return e.ini ? e.ini + (e.fim ? '–' + e.fim : '') : 'dia todo'; }
  function soft(c) { return 'background:var(--g-cloud);background:color-mix(in srgb,' + c + ' 15%,var(--g-surface));'; }
  function faixa(e) { var i = mn(e.ini), f = mn(e.fim); if (i === null) return [0, 1440]; if (f === null || f <= i) f = Math.min(i + 120, 1440); return [i, f]; }
  function inicioSemana(d) { var s = new Date(d); s.setDate(s.getDate() - s.getDay()); return s; }
  function diasSemana(r) { var s = inicioSemana(r), l = []; for (var i = 0; i < 7; i++) { var d = new Date(s); d.setDate(s.getDate() + i); l.push(d); } return l; }

  /* ───────── contexto (estado de cada tela que usa o calendário) ───────── */
  var CTX = {};
  C._ctx = CTX;
  function novoEstado(opts) { return { vis: opts.visPadrao || 'mes', mvis: opts.mvisPadrao || 'dia', ref: new Date(), ocultos: {}, vistas: {}, busca: '', mExp: false, mMenu: false, mBusca: false, rolouKey: '' }; }
  /* CAL-PREF-1: só o que a pessoa escolheu é guardado (por usuário e por tela, neste aparelho); calendário novo segue o padrão */
  function quem() { try { var u = cfg.usuario; return u && u.id ? u.id + ':' + (u.igrejaId || '') : ''; } catch (e) { return ''; } }
  function chavePref(ctx) { var q = quem(); return q ? '2g.cal.pref:' + q + ':' + ctx : ''; }
  function lerPref(ctx) {
    var p = null; try { var k = chavePref(ctx); if (k) p = JSON.parse(localStorage.getItem(k)); } catch (e) { p = null; }
    p = p && typeof p === 'object' ? p : {}; p.camadas = p.camadas || {}; return p;
  }
  function gravarPref(ctx, muda) { try { var k = chavePref(ctx); if (!k) return; var p = lerPref(ctx); muda(p); localStorage.setItem(k, JSON.stringify(p)); } catch (e) { } }
  function aplicarPref(st, ctx) {
    var p = lerPref(ctx);
    Object.keys(p.camadas).forEach(function (id) { st.vistas[id] = 1; st.ocultos[id] = !p.camadas[id]; });
    if (['dia', 'semana', 'mes', 'agenda'].indexOf(p.vis) >= 0) { st.vis = p.vis; st.mvis = p.vis; }
    return st;
  }
  function dados(c) {
    var f = {}; try { f = c.fonte() || {}; } catch (e) { console.warn('[2Gather][calendario]', e); }
    var camadas = f.camadas || [], st = c.st;
    camadas.forEach(function (k) { if (!st.vistas[k.id]) { st.vistas[k.id] = 1; if (k.ligada === false) st.ocultos[k.id] = true; } });
    var q = st.busca.trim().toLowerCase();
    var itens = (f.itens || []).filter(function (e) {
      return e && e.data && !st.ocultos[e.camada] && (!q || (String(e.titulo) + ' ' + (e.sub || '') + ' ' + (e.tipo || '') + ' ' + (e.local || '')).toLowerCase().indexOf(q) >= 0);
    });
    return { itens: periodos(itens), camadas: camadas };
  }
  /* AGENDA-PERIODO-1: item com dataFim (evento de vários dias) aparece em cada dia do período. 1º dia: do início até 23:59;
     dias do meio: dia todo; último dia: de 00:00 até o término. As cópias apontam para o original (_orig): o clique abre o mesmo
     evento e a exportação (.ics / Google) leva o período inteiro. Evento de vários dias não se arrasta (muda pelo Editar). */
  function periodos(itens) {
    var out = [], linhas = [];   // AGENDA-DATAS-1: cada período ocupa a mesma linha em todos os seus dias, para a barra ficar contínua
    itens.slice().sort(function (a, b) { return (a.data + a.titulo) < (b.data + b.titulo) ? -1 : 1; }).forEach(function (e) {
      if (!e.dataFim || e.dataFim <= e.data) { out.push(e); return; }
      var d = pd(e.data), fimD = pd(e.dataFim), n = Math.round((fimD - d) / 864e5) + 1, i = 0;
      if (n > 62) n = 62;
      var lane = 0; while (linhas[lane] && linhas[lane] >= e.data) lane++; linhas[lane] = e.dataFim;
      for (; i < n; i++) {
        var c = {}; for (var k in e) c[k] = e[k];
        var dd = new Date(d); dd.setDate(d.getDate() + i);
        c.data = iso(dd); c._orig = e; c.movel = false; c.dataFim = ''; c.lane = lane; c.pos = i === 0 ? 'ini' : i === n - 1 ? 'fim' : 'meio';
        c.sub = (e.sub ? e.sub + ' · ' : '') + 'dia ' + (i + 1) + ' de ' + n;
        if (i === 0) { c.fim = e.ini ? '23:59' : ''; }
        else if (i === n - 1) { c.ini = e.fim ? '00:00' : ''; c.fim = e.fim || ''; }
        else { c.ini = ''; c.fim = ''; }
        out.push(c);
      }
    });
    return out;
  }
  function original(e) { return (e && e._orig) || e; }
  /* AGENDA-DATAS-1: no dia, os períodos vêm primeiro, cada um na sua linha (vaga = espaço vazio); depois os demais */
  function empilhar(l) {
    var per = [], resto = [];
    l.forEach(function (e) { if (e._orig) { per[e.lane] = e; } else resto.push(e); });
    for (var i = 0; i < per.length; i++) if (!per[i]) per[i] = null;
    return per.concat(resto);
  }
  function barra(e, col) { return e._orig ? ' gcal-per gcal-per-' + e.pos + (col === 0 ? ' gcal-per-sem' : '') : ''; }
  function rotuloPer(e, col) { return !e._orig || e.pos === 'ini' || col === 0 ? esc(e.titulo) : '&nbsp;'; }
  function unicos(l) { var vis = [], o = []; l.forEach(function (e) { var x = original(e); if (vis.indexOf(x) < 0) { vis.push(x); o.push(x); } }); return o; }
  function doDia(D, k) { return D.itens.filter(function (e) { return e.data === k; }).sort(function (a, b) { return (a.ini || '') < (b.ini || '') ? -1 : 1; }); }

  /* ───────── API ───────── */
  C.html = function (ctx, fonte, opts) {
    opts = opts || {};
    var c = CTX[ctx];
    if (!c || c.dono !== quem()) c = CTX[ctx] = { st: aplicarPref(novoEstado(opts), ctx), dono: quem() };
    c.fonte = fonte; c.opts = opts; c.mob = mobile();
    estilo();
    setTimeout(function () { ajustar(ctx); }, 0);
    return '<div class="gcal' + (c.mob ? ' gcal--m' : '') + (opts.novoAttrs ? ' gcal--novo' : '') + '" id="gcal-' + esc(ctx) + '" data-ctx="' + esc(ctx) + '">' + interno(c, ctx) + '</div>';
  };
  C.repintar = function (ctx) {
    var c = CTX[ctx], el = document.getElementById('gcal-' + ctx);
    if (!c || !el) return;
    c.mob = mobile(); el.classList.toggle('gcal--m', c.mob);
    var tl = el.querySelector('.gcal-tl'), top = tl ? tl.scrollTop : null;
    el.innerHTML = interno(c, ctx);
    var tl2 = el.querySelector('.gcal-tl');
    if (tl2 && top !== null && c.st.rolouKey === chaveRolagem(c)) tl2.scrollTop = top;
    ajustar(ctx);
  };
  C.irPara = function (ctx, dataIso, vis) { var c = CTX[ctx]; if (!c) return; c.st.ref = pd(dataIso); if (vis) { c.st.vis = vis; c.st.mvis = vis === 'agenda' ? 'agenda' : vis; } C.repintar(ctx); };
  /* AGENDA-PERIODO-1: início e fim para exportar; com dataFim o fim cai no último dia do período */
  function intervalo(e) {
    e = original(e);
    var d0 = e.data.replace(/-/g, ''), ult = e.dataFim && e.dataFim > e.data ? e.dataFim : '';
    if (!e.ini) { var dd = pd(ult || e.data); dd.setDate(dd.getDate() + 1); return { dia: true, ini: d0, fim: iso(dd).replace(/-/g, '') }; }
    var f = faixa(e), dFim = pd(ult || e.data);
    if (!ult && mn(e.fim) !== null && mn(e.fim) <= mn(e.ini)) dFim.setDate(dFim.getDate() + 1);
    var hf = mn(e.fim) !== null ? mn(e.fim) : ult ? 1439 : f[1];
    return { dia: false, ini: d0 + 'T' + e.ini.replace(':', '') + '00', fim: iso(dFim).replace(/-/g, '') + 'T' + hm(hf).replace(':', '') + '00' };
  }
  C.linkGoogle = function (e) {
    var t = intervalo(e), dt = t.ini + '/' + t.fim; e = original(e);
    return 'https://calendar.google.com/calendar/render?action=TEMPLATE&text=' + encodeURIComponent(e.titulo || 'Evento') + '&dates=' + dt +
      '&ctz=America/Sao_Paulo' + (e.tipo ? '&details=' + encodeURIComponent(e.tipo) : '') + (e.local ? '&location=' + encodeURIComponent(e.local) : '');
  };
  C.ics = function (itens, nome) {
    var stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
    var lim = function (s) { return String(s || '').replace(/\\/g, '\\\\').replace(/[,;]/g, function (x) { return '\\' + x; }).replace(/\r?\n/g, '\\n'); };
    var l = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//2Gather//Calendario CAL-1A//PT-BR', 'CALSCALE:GREGORIAN', 'X-WR-TIMEZONE:America/Sao_Paulo'];
    unicos(itens).forEach(function (e) {
      l.push('BEGIN:VEVENT', 'UID:' + lim(e.id) + '@2gather.app.br', 'DTSTAMP:' + stamp);
      var t = intervalo(e);
      if (t.dia) l.push('DTSTART;VALUE=DATE:' + t.ini, 'DTEND;VALUE=DATE:' + t.fim);
      else l.push('DTSTART;TZID=America/Sao_Paulo:' + t.ini, 'DTEND;TZID=America/Sao_Paulo:' + t.fim);
      l.push('SUMMARY:' + lim(e.titulo));
      if (e.local) l.push('LOCATION:' + lim(e.local));
      if (e.tipo) l.push('DESCRIPTION:' + lim(e.tipo));
      l.push('END:VEVENT');
    });
    l.push('END:VCALENDAR');
    var blob = new Blob([l.join('\r\n')], { type: 'text/calendar;charset=utf-8' }), a = document.createElement('a');
    a.href = URL.createObjectURL(blob); a.download = (nome || '2gather') + '.ics';
    document.body.appendChild(a); a.click(); setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
    return itens.length;
  };

  /* ───────── desenho ───────── */
  function interno(c, ctx) { CTXD = ctx; return c.mob ? telaCelular(c, ctx) : telaComputador(c, ctx); }
  function titulo(st) {
    var r = st.ref;
    if (st.vis === 'mes' || st.vis === 'agenda') return cap(MESES[r.getMonth()]) + ' de ' + r.getFullYear();
    if (st.vis === 'semana') { var s = inicioSemana(r), f = new Date(s); f.setDate(f.getDate() + 6); return pad(s.getDate()) + (s.getMonth() !== f.getMonth() ? ' de ' + MESES[s.getMonth()] : '') + ' – ' + pad(f.getDate()) + ' de ' + MESES[f.getMonth()]; }
    return DIAS[r.getDay()] + ', ' + pad(r.getDate()) + ' de ' + MESES[r.getMonth()];
  }
  function cal(a, v, ctx, extra) { return ' data-cal="' + a + '" data-ctx="' + esc(ctx) + '"' + (v != null ? ' data-v="' + esc(v) + '"' : '') + (extra || ''); }
  function icoSt(e) { return e.icone ? '<span class="gcal-ic">' + e.icone + '</span>' : ''; }

  function telaComputador(c, ctx) {
    var st = c.st, o = c.opts, D = dados(c), h = '<div class="gcal-d"><aside class="gcal-side">';
    if (o.lateralTopo) h += o.lateralTopo;
    h += '<div class="gcal-box">' + miniCal(st, D, ctx) + '</div>';
    if (D.camadas.length) h += '<div class="gcal-box"><h4>' + esc(o.tituloCamadas || 'Meus calendários') + '</h4>' + listaCamadas(c, D, ctx) + '</div>';
    h += '<div class="gcal-box"><h4>Próximos</h4>' + proximos(D) + '</div></aside><div class="gcal-main"><div class="gcal-tb">' +
      '<button type="button" class="g-btn g-btn--outline g-btn--sm"' + cal('hoje', null, ctx) + '>Hoje</button>' +
      '<button type="button" class="gcal-ico"' + cal('nav', '-1', ctx) + ' aria-label="Anterior">‹</button><button type="button" class="gcal-ico"' + cal('nav', '1', ctx) + ' aria-label="Próximo">›</button>' +
      '<h3 class="gcal-tit">' + esc(titulo(st)) + '</h3><span class="gcal-sp"></span>' +
      '<input class="gcal-busca" placeholder="Buscar..." value="' + esc(st.busca) + '"' + cal('busca', null, ctx) + '>' +
      '<div class="gcal-seg" role="tablist">' + [['mes', 'Mês'], ['semana', 'Semana'], ['dia', 'Dia'], ['agenda', 'Agenda']].map(function (v) {
        return '<button type="button" role="tab" aria-selected="' + (st.vis === v[0]) + '" class="' + (st.vis === v[0] ? 'on' : '') + '"' + cal('vis', v[0], ctx) + '>' + v[1] + '</button>'; }).join('') + '</div>' +
      (o.exportar !== false ? '<button type="button" class="g-btn g-btn--outline g-btn--sm"' + cal('ics', null, ctx) + ' title="Baixar os eventos visíveis deste período (.ics) para o Google Agenda, Outlook ou iPhone">Exportar .ics</button>' : '') + '</div>';
    if (st.vis === 'dia' && o.topoDia) h += o.topoDia(iso(st.ref));
    h += st.vis === 'mes' ? mes(st, D, ctx) : st.vis === 'agenda' ? agenda(st, D) : timeline(st, D, ctx, st.vis === 'dia' ? [new Date(st.ref)] : diasSemana(st.ref), false);
    h += '<div class="gcal-leg">' + dicaMover(c, D, false) + (o.legenda || '') + '</div></div></div>';
    return h;
  }
  function miniCal(st, D, ctx) {
    var r = st.ref, s = inicioSemana(new Date(r.getFullYear(), r.getMonth(), 1)), hj = hoje(), sel = iso(r);
    var h = '<div class="gcal-mh"><button type="button" class="gcal-ico"' + cal('mesmini', '-1', ctx) + ' aria-label="Mês anterior">‹</button><b>' + cap(MESES[r.getMonth()]) + ' ' + r.getFullYear() + '</b><button type="button" class="gcal-ico"' + cal('mesmini', '1', ctx) + ' aria-label="Próximo mês">›</button></div><div class="gcal-mini">';
    DC.forEach(function (d) { h += '<span class="h">' + d.charAt(0) + '</span>'; });
    for (var i = 0; i < 42; i++) { var d = new Date(s); d.setDate(s.getDate() + i); var k = iso(d);
      h += '<button type="button" class="d' + (d.getMonth() !== r.getMonth() ? ' fora' : '') + (k === hj ? ' hoje' : '') + (k === sel ? ' sel' : '') + (doDia(D, k).length ? ' tem' : '') + ferCls(k) + '"' + ferTit(k) + cal('dia', k, ctx) + '>' + d.getDate() + '</button>'; }
    return h + '</div>';
  }
  function listaCamadas(c, D, ctx) {
    var grupos = {}, ordem = [];
    D.camadas.forEach(function (k) { var g = k.grupo || ''; if (!grupos[g]) { grupos[g] = []; ordem.push(g); } grupos[g].push(k); });
    return ordem.map(function (g) {
      return (g ? '<div class="gcal-sub">' + esc(g) + '</div>' : '') + grupos[g].map(function (k) {
        return '<label class="gcal-cam"><input type="checkbox"' + (c.st.ocultos[k.id] ? '' : ' checked') + cal('camada', k.id, ctx) + '><span class="sw" style="background:' + k.cor + '"></span><span class="nm">' + esc(k.nome) + '</span>' + (k.rotulo ? '<small>' + esc(k.rotulo) + '</small>' : '') + '</label>';
      }).join('');
    }).join('') + (c.opts.notaCamadas ? '<div class="gcal-nota">' + c.opts.notaCamadas + '</div>' : '');
  }
  function proximos(D) {
    var agora = new Date(), hj = hoje(), mAg = agora.getHours() * 60 + agora.getMinutes();
    var l = D.itens.filter(function (e) { return !e.cancelado && !e.cinza && (e.data > hj || (e.data === hj && faixa(e)[1] > mAg)); })
      .sort(function (a, b) { return (a.data + (a.ini || '')) < (b.data + (b.ini || '')) ? -1 : 1; })
      .filter(function (e, i, l) { var o = original(e); return !l.slice(0, i).some(function (x) { return original(x) === o; }); }).slice(0, 4);   // AGENDA-PERIODO-1: um período aparece uma vez
    return l.map(function (e) { var d = pd(e.data), o = original(e), q = o.dataFim && o.dataFim > o.data ? pd(o.dataFim) : null;
      var hr = q ? (e === o || e.data === o.data ? (o.ini || 'dia todo') : 'em andamento') + ' até ' + DIAS[q.getDay()].slice(0, 3).toLowerCase() + ', ' + pad(q.getDate()) + '/' + pad(q.getMonth() + 1) + (o.fim ? ' ' + o.fim : '') : hora(e);   // AGENDA-PERIODO-1
      return '<div class="gcal-prox" role="button" tabindex="0" ' + (e.attrs || '') + '><span class="dot" style="background:' + e.cor + '"></span><div><div class="t">' + esc(e.titulo) + '</div><div class="s">' + DIAS[d.getDay()].slice(0, 3) + ', ' + pad(d.getDate()) + ' de ' + MESES[d.getMonth()].slice(0, 3) + ' · ' + hr + '</div></div></div>';
    }).join('') || '<div class="gcal-nota">Nada agendado.</div>';
  }
  function dicaMover(c, D, cel) {   // CAL-1C: dica só para quem tem algum evento que pode mover
    if (typeof c.opts.onMover !== 'function' || !D.itens.some(function (e) { return e.movel; })) return '';
    return '<span><b>↔ ' + (cel ? 'Segure um evento e arraste</b> (na visão Dia ou Semana) para mudar o dia ou o horário' : 'Arraste um evento</b> para mudar o dia (Mês) ou o dia e o horário (Semana/Dia)') + '</span>';
  }
  function mov(e) { return e.movel ? ' data-mov="' + esc(e.id) + '"' : ''; }   // CAL-1C
  function dica(e) { return e.movel ? ' · arraste para mudar a data' : ''; }
  function chip(e, col) {
    if (!e) return '<div class="gcal-chip gcal-vago" aria-hidden="true">&nbsp;</div>';
    return '<div class="gcal-chip' + barra(e, col) + (e.cancelado ? ' cancel' : '') + (e.feito ? ' feito' : '') + (e.listrado ? ' lis' : '') + '" role="button" tabindex="0" ' + (e.attrs || '') + mov(e) + ' style="' + soft(e.cor) + 'border-left-color:' + e.cor + '" title="' + esc(e.titulo + ' · ' + hora(e) + (e.sub ? ' · ' + e.sub : '') + dica(e)) + '">' +
      (e.ini && (!e._orig || e.pos === 'ini') ? '<span class="h">' + esc(e.ini) + '</span>' : '') + '<span class="tt">' + rotuloPer(e, col) + '</span>' + (!e._orig || e.pos === 'ini' ? icoSt(e) : '') + '</div>';
  }
  // ENVIO-VOL-1: a tela pode pôr um resumo dentro do dia do mês (diaExtra) e acima da visão Dia (topoDia)
  function extraDia(ctx, k) { var o = CTX[ctx] && CTX[ctx].opts; return o && o.diaExtra ? o.diaExtra(k) : ''; }
  function mes(st, D, ctx) {
    var r = st.ref, s = inicioSemana(new Date(r.getFullYear(), r.getMonth(), 1)), hj = hoje(), h = '<div class="gcal-mes">';
    DC.forEach(function (d) { h += '<div class="wd">' + d + '</div>'; });
    for (var i = 0; i < 42; i++) {
      var d = new Date(s); d.setDate(s.getDate() + i); var k = iso(d), l = empilhar(doDia(D, k));
      if (i === 35 && d.getMonth() !== r.getMonth()) break;
      h += '<div class="cel' + (d.getMonth() !== r.getMonth() ? ' fora' : '') + (k === hj ? ' hoje' : '') + ferCls(k) + '" data-k="' + k + '"><button type="button" class="n"' + cal('dia', k, ctx) + ' aria-label="Abrir o dia ' + d.getDate() + '">' + d.getDate() + '</button>' + ferNome(k) + extraDia(ctx, k) +
        l.slice(0, 3).map(function (e) { return chip(e, i % 7); }).join('') + (l.length > 3 ? '<button type="button" class="mais"' + cal('dia', k, ctx) + '>+' + (l.length - 3) + ' mais</button>' : '') + '</div>';
    }
    return h + '</div>';
  }
  function agenda(st, D) {
    var r = st.ref, hj = hoje(), l = D.itens.filter(function (e) { var d = pd(e.data); return d.getMonth() === r.getMonth() && d.getFullYear() === r.getFullYear(); })
      .sort(function (a, b) { return (a.data + (a.ini || '')) < (b.data + (b.ini || '')) ? -1 : 1; })
      .filter(function (e, i, l) { var o = original(e); return !l.slice(0, i).some(function (x) { return original(x) === o; }); });   // AGENDA-DATAS-1
    var h = '<div class="gcal-ag">', ult = '';
    var dm = function (s) { return s.slice(8, 10) + '/' + s.slice(5, 7); };
    var cabDia = function (k) { var d = pd(k); return '<div class="g">' + DIAS[d.getDay()] + ', ' + pad(d.getDate()) + ' de ' + MESES[d.getMonth()] + (k === hj ? ' · hoje' : '') + selos(k) + '</div>'; };
    var soFer = [], nDias = new Date(r.getFullYear(), r.getMonth() + 1, 0).getDate();   // FERIADOS-1
    for (var n = 1; n <= nDias; n++) { var kf = iso(new Date(r.getFullYear(), r.getMonth(), n)); if ((fer(kf) || blq(kf)) && !l.some(function (e) { return e.data === kf; })) soFer.push(kf); }
    l.forEach(function (e) {
      while (soFer.length && soFer[0] < e.data) h += cabDia(soFer.shift());
      if (e.data !== ult) { ult = e.data; h += cabDia(e.data); }
      h += '<div class="it' + (e.cancelado ? ' cancel' : '') + (e.feito ? ' feito' : '') + '" role="button" tabindex="0" ' + (e.attrs || '') + '><span class="bar" style="background:' + e.cor + '"></span><span class="hr">' + (e._orig ? dm(e._orig.data) + '–' + dm(e._orig.dataFim) : hora(e)) + '</span><span class="tt">' + esc(e.titulo) +
        ((e._orig ? e._orig.sub : e.sub) ? ' <span class="g-muted" style="font-weight:400">· ' + esc(e._orig ? e._orig.sub : e.sub) + '</span>' : '') + '</span>' + icoSt(e) + '</div>';
    });
    while (soFer.length) h += cabDia(soFer.shift());
    return h + (l.length ? '' : '<div class="gcal-nota" style="padding:18px">Nada neste mês.</div>') + '</div>';
  }
  /* eventos que se sobrepõem lado a lado (como o Outlook) */
  function faixas(l) {
    var ord = l.slice().sort(function (a, b) { return faixa(a)[0] - faixa(b)[0]; }), out = {}, grupo = [], fimG = -1, cols = [];
    function fecha() { grupo.forEach(function (e) { out[e.id].n = cols.length; }); grupo = []; cols = []; }
    ord.forEach(function (e) {
      var f = faixa(e);
      if (f[0] >= fimG) { fecha(); fimG = -1; }
      var c = 0; while (cols[c] !== undefined && cols[c] > f[0]) c++;
      cols[c] = f[1]; out[e.id] = { i: c, ini: f[0], fim: f[1] }; grupo.push(e); fimG = Math.max(fimG, f[1]);
    });
    fecha(); return out;
  }
  function timeline(st, D, ctx, dias, cel) {
    var n = dias.length, um = n === 1, hj = hoje(), agora = new Date(), alt = cel ? 'var(--gcal-mh)' : HH + 'px';
    var gc = (cel ? '38px' : '52px') + ' repeat(' + n + ',minmax(0,1fr))', h = '';
    if (cel && um) { var d0 = dias[0], q = doDia(D, iso(d0)).length; h += '<div class="gcal-dayhd"><span><b>' + d0.getDate() + '</b>' + DC[d0.getDay()].toLowerCase() + '.</span><span>' + (q ? q + ' evento(s)' : 'Nada neste dia') + '</span></div>'; }
    if (!cel) h += '<div class="gcal-th" style="grid-template-columns:' + gc + '"><div></div>' + dias.map(function (d) { var k = iso(d); return '<button type="button" class="' + (k === hj ? 'hoje' : '') + ferCls(k) + '"' + ferTit(k) + cal('dia', k, ctx) + '>' + DC[d.getDay()] + '<b>' + d.getDate() + '</b></button>'; }).join('') + '</div>';
    var todos = dias.map(function (d) { return empilhar(doDia(D, iso(d)).filter(function (e) { return !e.ini || e._orig; })); });
    if (cel || todos.some(function (l) { return l.length; }) || dias.some(function (d) { return fer(iso(d)) || blq(iso(d)); }))
      h += '<div class="gcal-allday" style="grid-template-columns:' + gc + '"><div class="lb">Dia<br>inteiro</div>' + todos.map(function (l, ix) { return '<div class="c' + ferCls(iso(dias[ix])) + '" data-k="' + iso(dias[ix]) + '">' + ferNome(iso(dias[ix])) + l.map(function (e) {
        if (!e) return '<div class="gcal-chip gcal-vago" aria-hidden="true">&nbsp;</div>';
        return '<div class="gcal-chip' + barra(e, ix) + (e.listrado ? ' lis' : '') + (e.cancelado ? ' cancel' : '') + (e.feito ? ' feito' : '') + '" role="button" tabindex="0" ' + (e.attrs || '') + mov(e) + ' style="' + soft(e.cor) + 'border-left-color:' + e.cor + '"><span class="tt">' + rotuloPer(e, ix) + '</span></div>'; }).join('') + '</div>'; }).join('') + '</div>';
    h += '<div class="gcal-tl" style="grid-template-columns:' + gc + ';' + (cel ? '' : '--gcal-hh:' + HH + 'px') + '"><div class="hrs">';
    for (var x = 0; x < 24; x++) h += '<div>' + (cel ? (x ? x : '') : pad(x) + ':00') + '</div>';
    h += '</div>';
    dias.forEach(function (d) {
      var k = iso(d), l = doDia(D, k).filter(function (e) { return !!e.ini && !e._orig; }), fx = faixas(l);
      h += '<div class="col' + (k === hj ? ' hoje' : '') + '" data-k="' + k + '">';
      if (k === hj) h += '<div class="agora" style="top:calc(' + alt + ' * ' + ((agora.getHours() * 60 + agora.getMinutes()) / 60) + ')"></div>';
      l.forEach(function (e) {
        var f = fx[e.id], w = 100 / f.n, estreito = !um || f.n > 2;
        var pos = um ? 'left:calc(' + (f.i * w) + '% + 2px);width:calc(' + w + '% - 4px);' : 'left:' + (2 + f.i * 7) + 'px;right:2px;z-index:' + (1 + f.i) + ';';
        h += '<div class="gcal-bl' + (e.listrado ? ' lis' : '') + (e.cancelado ? ' cancel' : '') + (e.feito ? ' feito' : '') + (estreito ? ' estreito' : '') + '" role="button" tabindex="0" ' + (e.attrs || '') + mov(e) + ' title="' + esc(e.titulo + ' · ' + hora(e) + (e.sub ? ' · ' + e.sub : '') + (e.movel ? ' · arraste para mudar dia e horário' : '')) + '" ' +
          'style="top:calc(' + alt + ' * ' + (f.ini / 60) + ' + 1px);height:calc(' + alt + ' * ' + ((f.fim - f.ini) / 60) + ' - 2px);' + pos + soft(e.cor) + 'border-left-color:' + e.cor + '">' +
          '<b>' + esc(e.titulo) + ' ' + (e.icone || '') + '</b>' + (estreito ? '' : '<small>' + hora(e) + (e.sub ? ' · ' + esc(e.sub) : '') + '</small>') + '</div>';
      });
      h += '</div>';
    });
    return h + '</div>';
  }

  /* ───────── celular: padrão Outlook ───────── */
  var IC = {
    dia: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="4" y="4" width="16" height="16" rx="3"/><path d="M4 9h16"/></svg>',
    semana: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="4" width="18" height="16" rx="3"/><path d="M9 4v16M15 4v16"/></svg>',
    mes: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="4" width="18" height="16" rx="3"/><circle cx="8" cy="10" r=".9" fill="currentColor"/><circle cx="12" cy="10" r=".9" fill="currentColor"/><circle cx="16" cy="10" r=".9" fill="currentColor"/><circle cx="8" cy="15" r=".9" fill="currentColor"/><circle cx="12" cy="15" r=".9" fill="currentColor"/><circle cx="16" cy="15" r=".9" fill="currentColor"/></svg>',
    agenda: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01"/></svg>',
    busca: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/></svg>'
  };
  function telaCelular(c, ctx) {
    var st = c.st, o = c.opts, D = dados(c), r = st.ref, v = st.mvis, h = '<div class="gcal-mtop"><div class="row">';
    h += '<button type="button" class="mtit"' + cal('mexp', null, ctx) + '>' + MESES[r.getMonth()] + (r.getFullYear() !== new Date().getFullYear() ? '<small>' + r.getFullYear() + '</small>' : '') + '</button><span class="gcal-sp"></span>' +
      (iso(r) !== hoje() ? '<button type="button" class="mhoje"' + cal('hoje', null, ctx) + '>Hoje</button>' : '') +
      '<div class="pill"><button type="button" class="' + (st.mMenu ? 'on' : '') + '"' + cal('mmenu', null, ctx) + ' aria-label="Trocar a visão">' + IC[v] + '</button>' +
      '<button type="button" class="' + (st.mBusca ? 'on' : '') + '"' + cal('mbusca', null, ctx) + ' aria-label="Buscar">' + IC.busca + '</button></div></div>';
    if (st.mMenu) {
      h += '<div class="mmenu">' + [['dia', 'Dia'], ['semana', 'Semana'], ['mes', 'Mês'], ['agenda', 'Agenda']].map(function (x) {
        return '<button type="button" class="' + (v === x[0] ? 'on' : '') + '"' + cal('mvis', x[0], ctx) + '>' + IC[x[0]] + x[1] + '</button>'; }).join('') +
        (D.camadas.length ? '<hr><div class="mcam">' + listaCamadas(c, D, ctx) + '</div>' : '') + (o.menuExtra || '') +
        (o.exportar !== false ? '<button type="button"' + cal('ics', null, ctx) + '>Exportar .ics</button>' : '') + '</div>';
    }
    if (st.mBusca) h += '<input class="mbusca" placeholder="Buscar evento, pregador, tipo..." value="' + esc(st.busca) + '"' + cal('busca', null, ctx) + '>';
    if (v === 'dia' || v === 'semana') {
      h += st.mExp ? stripMes(st, D, ctx) : stripSemana(st, D, ctx);
      h += '<button type="button" class="handle"' + cal('mexp', null, ctx) + ' aria-label="' + (st.mExp ? 'Recolher o mês' : 'Abrir o mês') + '"></button>';
    }
    h += '</div>';
    if (v === 'dia' && o.topoDia) h += o.topoDia(iso(r));
    if (v === 'dia') h += timeline(st, D, ctx, [new Date(r)], true);
    else if (v === 'semana') h += timeline(st, D, ctx, diasSemana(r), true);
    else if (v === 'mes') h += mesCel(st, D, ctx);
    else h += agenda(st, D);
    if (o.legenda || dicaMover(c, D, true)) h += '<div class="gcal-leg">' + dicaMover(c, D, true) + (o.legenda || '') + '</div>';
    if (o.novoAttrs) h += '<button type="button" class="gcal-fab" ' + o.novoAttrs + ' aria-label="' + esc(o.novoRotulo || 'Novo evento') + '">+</button>';
    return h;
  }
  function stripSemana(st, D, ctx) {
    var hj = hoje(), sel = iso(st.ref), h = '<div class="strip">';
    DC.forEach(function (d) { h += '<div class="l">' + d.charAt(0) + '</div>'; });
    diasSemana(st.ref).forEach(function (d) { var k = iso(d);
      h += '<button type="button" class="n' + (k === hj ? ' hoje' : '') + (k === sel ? ' sel' : '') + ferCls(k) + '"' + ferTit(k) + cal('mdia', k, ctx) + '><span>' + d.getDate() + '</span>' + (doDia(D, k).length ? '<i></i>' : '') + '</button>'; });
    return h + '</div>';
  }
  function stripMes(st, D, ctx) {
    var r = st.ref, s = inicioSemana(new Date(r.getFullYear(), r.getMonth(), 1)), hj = hoje(), h = '<div class="strip">';
    DC.forEach(function (d) { h += '<div class="l">' + d.charAt(0) + '</div>'; });
    for (var i = 0; i < 42; i++) { var d = new Date(s); d.setDate(s.getDate() + i); var k = iso(d);
      if (i === 35 && d.getMonth() !== r.getMonth()) break;
      h += '<button type="button" class="n' + (d.getMonth() !== r.getMonth() ? ' fora' : '') + (k === hj ? ' hoje' : '') + (k === iso(r) ? ' sel' : '') + ferCls(k) + '"' + ferTit(k) + cal('mdia', k, ctx, ' data-fechar="1"') + '><span>' + d.getDate() + '</span>' + (doDia(D, k).length ? '<i></i>' : '') + '</button>'; }
    return h + '</div>';
  }
  function mesCel(st, D, ctx) {
    if (CTX[ctx] && CTX[ctx].opts.mesLista) return mesLista(st, D, ctx);
    var r = st.ref, p = new Date(r.getFullYear(), r.getMonth(), 1), off = p.getDay(), nd = new Date(r.getFullYear(), r.getMonth() + 1, 0).getDate(), tot = Math.ceil((off + nd) / 7) * 7, hj = hoje();
    var h = '<div class="mwd">' + DC.map(function (d) { return '<span>' + d.charAt(0) + '</span>'; }).join('') + '</div><div class="mmes">';
    for (var i = 0; i < tot; i++) {
      var dn = i - off + 1;
      if (dn < 1 || dn > nd) { h += '<div class="mcel vazio"></div>'; continue; }
      var d = new Date(r.getFullYear(), r.getMonth(), dn), k = iso(d), l = empilhar(doDia(D, k));
      h += '<button type="button" class="mcel' + (k === hj ? ' hoje' : '') + (d.getDay() === 0 ? ' dom' : '') + ferCls(k) + '"' + cal('mabrir', k, ctx) + '><div class="n">' + (dn === 1 ? '1 de ' + MESES[r.getMonth()].slice(0, 3) : dn) + '</div>' + ferNome(k) + extraDia(ctx, k) +
        l.slice(0, 3).map(function (e) { if (!e) return '<div class="mchip gcal-vago" aria-hidden="true">&nbsp;</div>'; return '<div class="mchip' + barra(e, d.getDay()) + (e.listrado ? ' lis' : '') + (e.cancelado ? ' cancel' : '') + (e.feito ? ' feito' : '') + '" style="' + soft(e.cor) + 'border-left:3px solid ' + e.cor + '">' + rotuloPer(e, d.getDay()) + '</div>'; }).join('') +
        (l.length > 3 ? '<div class="mmais">+' + (l.length - 3) + ' ⌄</div>' : '') + '</button>';
    }
    return h + '</div>';
  }

  /* CAL-1D: mês com bolinhas (uma por item, na cor dele) e os itens do dia tocado embaixo; o item leva os atributos de clique da tela */
  function mesLista(st, D, ctx) {
    var r = st.ref, p = new Date(r.getFullYear(), r.getMonth(), 1), off = p.getDay(), nd = new Date(r.getFullYear(), r.getMonth() + 1, 0).getDate(), tot = Math.ceil((off + nd) / 7) * 7, hj = hoje();
    var sel = st.selDia && pd(st.selDia).getMonth() === r.getMonth() ? st.selDia : (pd(hj).getMonth() === r.getMonth() && pd(hj).getFullYear() === r.getFullYear() ? hj : iso(p));
    var h = '<div class="mwd">' + DC.map(function (d) { return '<span>' + d.charAt(0) + '</span>'; }).join('') + '</div><div class="mmes">';
    for (var i = 0; i < tot; i++) {
      var dn = i - off + 1;
      if (dn < 1 || dn > nd) { h += '<div class="mcel vazio" style="min-height:44px"></div>'; continue; }
      var d = new Date(r.getFullYear(), r.getMonth(), dn), k = iso(d), l = doDia(D, k), on = k === sel;
      h += '<button type="button" class="mcel' + (k === hj ? ' hoje' : '') + (d.getDay() === 0 ? ' dom' : '') + ferCls(k) + '"' + ferTit(k) + cal('mabrir', k, ctx) + ' style="min-height:44px;text-align:center;' + (on ? 'background:var(--g-cloud);box-shadow:inset 0 0 0 2px var(--g-ink);' : '') + '">' +
        '<div class="n" style="margin:0">' + dn + '</div><div style="line-height:6px;height:8px">' + l.slice(0, 4).map(function (e) { return '<span style="display:inline-block;width:6px;height:6px;border-radius:50%;margin:0 1px;background:' + e.cor + (e.feito ? ';opacity:.45' : '') + '"></span>'; }).join('') + '</div></button>';
    }
    h += '</div>';
    var ds = pd(sel), it = doDia(D, sel);
    h += '<div style="padding:10px 12px"><div style="font-size:11px;font-weight:800;letter-spacing:.6px;color:var(--g-muted)">' + DIAS[ds.getDay()].toUpperCase() + ', ' + pad(ds.getDate()) + '/' + pad(ds.getMonth() + 1) + (sel === hj ? ' · HOJE' : '') + '</div>' + (fer(sel) || blq(sel) ? '<div style="margin-top:8px">' + selos(sel) + '</div>' : '') +
      (it.length ? it.map(function (e) {
        return '<div role="button" tabindex="0" ' + (e.attrs || '') + ' style="display:flex;gap:10px;align-items:center;cursor:pointer;border-left:3px solid ' + e.cor + ';' + soft(e.cor) + 'border-radius:8px;padding:8px 10px;margin-top:8px">' +
          '<div style="min-width:42px;font-size:12px;font-weight:700;line-height:1.3">' + (e.ini || 'dia todo') + (e.fim ? '<br><span style="font-weight:500;color:var(--g-muted)">' + e.fim + '</span>' : '') + '</div>' +
          '<div style="flex:1;min-width:0"><div style="font-size:10.5px;font-weight:800;letter-spacing:.5px;color:var(--g-muted)">' + esc(String(e.tipo || '').toUpperCase()) + '</div>' +
          '<div style="font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">' + esc(e.titulo) + '</div>' + (e.sub ? '<div style="font-size:12px;color:var(--g-graphite)">' + esc(e.sub) + '</div>' : '') + '</div><span aria-hidden="true">›</span></div>';
      }).join('') : '<div style="font-size:12.5px;color:var(--g-muted);margin-top:8px">Nada neste dia.</div>') + '</div>';
    return h;
  }

  /* ───────── ações (data-cal) ───────── */
  function nav(c, n) {
    var st = c.st, r = new Date(st.ref), vis = c.mob ? st.mvis : st.vis;
    if (vis === 'mes' || vis === 'agenda' || (c.mob && st.mExp)) r.setMonth(r.getMonth() + n, 1);
    else r.setDate(r.getDate() + (vis === 'semana' ? 7 : 1) * n);
    st.ref = r;
  }
  function acao(a, v, ctx, t) {
    var c = CTX[ctx]; if (!c) return;
    var st = c.st;
    if (a === 'nav') nav(c, +v);
    else if (a === 'hoje') st.ref = new Date();
    else if (a === 'vis') { st.vis = v; st.mvis = v; gravarPref(ctx, function (p) { p.vis = v; }); }
    else if (a === 'mesmini') { var r = new Date(st.ref); r.setMonth(r.getMonth() + (+v), 1); st.ref = r; }
    else if (a === 'dia') { st.ref = pd(v); if (st.vis === 'mes' || st.vis === 'agenda') st.vis = 'dia'; }
    else if (a === 'ics') { var D = dados(c), lst = periodo(c, D.itens).filter(function (e) { return !e.cancelado && !e.cinza && !e.semExport; });   // semExport: atendimento pastoral não sai do app
      if (!lst.length) return aviso('Nenhum evento visível neste período.');
      C.ics(lst, (c.opts.nomeArquivo || '2gather') + '-' + iso(st.ref).slice(0, 7)); aviso(lst.length + ' evento(s) exportado(s). Abra o arquivo no Google Agenda, Outlook ou iPhone.'); st.mMenu = false; }
    else if (a === 'mexp') st.mExp = !st.mExp;
    else if (a === 'mmenu') st.mMenu = !st.mMenu;
    else if (a === 'mbusca') { st.mBusca = !st.mBusca; if (!st.mBusca) st.busca = ''; }
    else if (a === 'mvis') { st.mvis = v; st.vis = v; st.mMenu = false; st.mExp = false; gravarPref(ctx, function (p) { p.vis = v; }); }
    else if (a === 'mdia') { st.ref = pd(v); if (t.getAttribute('data-fechar')) st.mExp = false; }
    else if (a === 'mabrir') { if (c.opts.mesLista && st.selDia === v && c.opts.novoAttrs) return criar(c, ctx, v, null); if (c.opts.mesLista) st.selDia = v; else { st.ref = pd(v); st.mvis = 'dia'; } }   // CAL-1D
    else return;
    C.repintar(ctx);
    if (a === 'mbusca' && st.mBusca) foco(ctx);
  }
  function periodo(c, itens) {
    var st = c.st, vis = c.mob ? st.mvis : st.vis, r = st.ref;
    if (vis === 'dia') return itens.filter(function (e) { return e.data === iso(r); });
    if (vis === 'semana') { var ks = diasSemana(r).map(iso); return itens.filter(function (e) { return ks.indexOf(e.data) >= 0; }); }
    return itens.filter(function (e) { var d = pd(e.data); return d.getMonth() === r.getMonth() && d.getFullYear() === r.getFullYear(); });
  }
  function aviso(t) { var g = window.__gc; if (g && g.toast) g.toast(t); else if (typeof window.toast === 'function') window.toast(t); }
  function foco(ctx) { var el = document.querySelector('#gcal-' + ctx + ' [data-cal="busca"]'); if (el) { el.focus(); el.setSelectionRange(el.value.length, el.value.length); } }
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest('[data-cal],[data-a],[data-m]');
    if (!t || !t.hasAttribute('data-cal')) return;
    var qual = t.getAttribute('data-cal'); if (qual === 'busca' || qual === 'camada') return;   // camada: tratada no "change" da caixa
    ev.preventDefault(); ev.stopPropagation();
    acao(t.getAttribute('data-cal'), t.getAttribute('data-v'), t.getAttribute('data-ctx'), t);
  }, true);
  document.addEventListener('change', function (ev) {
    var t = ev.target; if (!t || t.getAttribute('data-cal') !== 'camada') return;
    var c = CTX[t.getAttribute('data-ctx')]; if (!c) return;
    c.st.ocultos[t.getAttribute('data-v')] = !t.checked;
    gravarPref(t.getAttribute('data-ctx'), function (p) { p.camadas[t.getAttribute('data-v')] = t.checked; });
    if (c.opts.onCamada) try { c.opts.onCamada(t.getAttribute('data-v'), t.checked); } catch (e) { console.warn(e); }
    C.repintar(t.getAttribute('data-ctx'));
  });
  document.addEventListener('input', function (ev) {
    var t = ev.target; if (!t || t.getAttribute('data-cal') !== 'busca') return;
    var ctx = t.getAttribute('data-ctx'), c = CTX[ctx]; if (!c) return;
    c.st.busca = t.value; C.repintar(ctx); foco(ctx);
  });
  document.addEventListener('keydown', function (ev) {   // Enter/Espaço nos eventos e dias (role=button em div)
    if (ev.key !== 'Enter' && ev.key !== ' ') return;
    var t = ev.target; if (!t || !t.closest || !t.closest('.gcal') || t.tagName === 'BUTTON' || t.tagName === 'INPUT') return;
    if (t.getAttribute('role') === 'button') { ev.preventDefault(); t.click(); }
  });
  function chaveRolagem(c) { return (c.mob ? 'm' : 'd') + (c.mob ? c.st.mvis : c.st.vis) + iso(c.st.ref); }
  function ajustar(ctx) {
    var c = CTX[ctx], el = document.getElementById('gcal-' + ctx); if (!c || !el) return;
    var tl = el.querySelector('.gcal-tl');
    if (tl && c.st.rolouKey !== chaveRolagem(c)) {
      c.st.rolouKey = chaveRolagem(c);
      var px = c.mob ? 52 : HH, temHoje = Array.prototype.some.call(el.querySelectorAll('.gcal-tl .col'), function (x) { return x.classList.contains('hoje'); });
      tl.scrollTop = (temHoje ? Math.max(0, new Date().getHours() - 2) : 7) * px;
    }
    if (!c.mob || el._toque) return;
    el._toque = 1; var x0 = null, y0 = null;   // deslizar troca de dia / semana / mês
    el.addEventListener('touchstart', function (t) { if (!t.target.closest('.strip,.gcal-tl,.mmes')) { x0 = null; return; } x0 = t.touches[0].clientX; y0 = t.touches[0].clientY; }, { passive: true });
    el.addEventListener('touchend', function (t) {
      if (x0 === null) return; if (ARR || Date.now() - SUPRIME < 700) { x0 = null; return; }   // CAL-1C: soltar um evento não troca de dia
      var dx = t.changedTouches[0].clientX - x0, dy = t.changedTouches[0].clientY - y0; x0 = null;
      if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5) { nav(c, dx < 0 ? 1 : -1); C.repintar(ctx); }
    });
  }
  var mobAnt = mobile();
  window.addEventListener('resize', function () {
    var m = mobile(); if (m === mobAnt) return; mobAnt = m;
    Object.keys(CTX).forEach(function (k) { if (document.getElementById('gcal-' + k)) C.repintar(k); });
  });

  /* ───────── CAL-1C: arrastar para reagendar ───────── */
  var ARR = null, SUPRIME = 0, DS = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
  function itemPor(c, id) { var l = dados(c).itens; for (var i = 0; i < l.length; i++) if (String(l[i].id) === id) return l[i]; return null; }
  function duracao(e) { var i = mn(e.ini), f = mn(e.fim); return i === null || f === null ? null : (f - i + 1440) % 1440; }
  function maxIni(e) { var d = duracao(e), f = mn(e.fim), i = mn(e.ini); return d === null || f <= i ? 1425 : Math.max(0, Math.floor((1439 - d) / 15) * 15); }   // não passa da meia-noite
  function quando(x, mesmoDia) { var d = pd(x.data); return (mesmoDia ? '' : DS[d.getDay()] + ', ' + pad(d.getDate()) + '/' + pad(d.getMonth() + 1) + (x.ini ? ' ' : '')) + (x.ini || (mesmoDia ? 'dia todo' : '')); }
  function novoDe(a) {
    var e = a.it, n = { data: a.alvo.data, ini: e.ini || '', fim: e.fim || '' };
    if (a.alvo.min != null) { n.ini = hm(a.alvo.min); var d = duracao(e); n.fim = d === null ? (e.fim || '') : hm(a.alvo.min + d); }
    return n;
  }
  function rotulo(a) { if (!a.lb) return; a.lb.textContent = a.alvo ? (a.alvo.min != null ? quando(novoDe(a), a.alvo.data === a.it.data) : quando({ data: a.alvo.data }, false)) : 'solte no calendário'; }
  function comecar() {
    var a = ARR; if (!a || a.ativo) return;
    a.ativo = true; clearTimeout(a.t);
    var r = a.el.getBoundingClientRect(), g = a.el.cloneNode(true);
    g.removeAttribute('data-mov'); g.removeAttribute('data-a'); g.removeAttribute('data-m'); g.removeAttribute('id');
    g.classList.add('gcal-fant'); g.style.position = 'fixed'; g.style.right = 'auto'; g.style.margin = '0';
    g.style.width = r.width + 'px'; g.style.height = r.height + 'px'; g.style.left = r.left + 'px'; g.style.top = r.top + 'px';
    a.lb = document.createElement('span'); a.lb.className = 'gcal-arr-h'; g.insertBefore(a.lb, g.firstChild);
    document.body.appendChild(g); a.g = g; a.ox = a.x0 - r.left; a.oy = a.y0 - r.top;
    a.el.classList.add('gcal-arr-orig'); document.body.classList.add('gcal-arrastando');
    if (a.toque && navigator.vibrate) try { navigator.vibrate(25); } catch (x) { /* sem vibração */ }
    a.alvo = { data: a.it.data, min: a.bloco ? mn(a.it.ini) : null }; rotulo(a);
  }
  function marcar(a, el) { if (a.cel === el) return; if (a.cel) a.cel.classList.remove('gcal-alvo'); a.cel = el; if (el) el.classList.add('gcal-alvo'); }
  function moverPara(x, y) {
    var a = ARR, raiz = document.getElementById('gcal-' + a.ctx), t = document.elementFromPoint(x, y);
    if (!raiz) return limpar();
    var tl = raiz.querySelector('.gcal-tl');
    if (tl && a.bloco) { var tr = tl.getBoundingClientRect(); if (y < tr.top + 28) tl.scrollTop -= 14; else if (y > tr.bottom - 28) tl.scrollTop += 14; }   // rola a linha do tempo nas bordas
    a.alvo = null;
    if (t && raiz.contains(t)) {
      if (a.bloco) {
        var col = t.closest('.gcal-tl .col');
        if (col) {
          var cr = col.getBoundingClientRect(), hh = cr.height / 24, m = Math.round(((y - a.oy - cr.top) / hh * 60) / 15) * 15;
          m = Math.max(0, Math.min(m, maxIni(a.it)));
          a.alvo = { data: col.getAttribute('data-k'), min: m };
          a.g.style.left = (cr.left + 2) + 'px'; a.g.style.width = Math.max(40, cr.width - 4) + 'px'; a.g.style.top = (cr.top + m / 60 * hh) + 'px';
          marcar(a, null); rotulo(a); return;
        }
      } else {
        var cel = t.closest('.gcal-mes .cel[data-k], .gcal-allday .c[data-k]');
        if (cel) { a.alvo = { data: cel.getAttribute('data-k'), min: null }; marcar(a, cel); }
      }
    }
    if (!a.alvo) marcar(a, null);
    a.g.style.left = (x - a.ox) + 'px'; a.g.style.top = (y - a.oy) + 'px'; rotulo(a);
  }
  function limpar() {
    var a = ARR; if (!a) return;
    clearTimeout(a.t);
    if (a.ativo) { SUPRIME = Date.now(); marcar(a, null); if (a.g && a.g.parentNode) a.g.parentNode.removeChild(a.g); a.el.classList.remove('gcal-arr-orig'); document.body.classList.remove('gcal-arrastando'); }
    ARR = null;
  }
  function soltar() {
    var a = ARR; limpar();
    if (!a.alvo) return;
    var e = a.it, n = novoDe(a);
    if (n.data === e.data && n.ini === (e.ini || '')) return;
    var agora = new Date(), lim = iso(agora) + ' ' + pad(agora.getHours()) + ':' + pad(agora.getMinutes());
    if (n.data + ' ' + (n.ini || '23:59') < lim) return aviso('Não dá para arrastar para um dia ou horário que já passou. Para isso, abra o evento e use Editar.');
    var mesmo = n.data === e.data, txt = 'Mover "' + e.titulo + '"\nde ' + quando(e, mesmo) + (e.fim && e.ini ? '–' + e.fim : '') + '\npara ' + quando(n, mesmo) + (n.fim && n.ini ? '–' + n.fim : '') + '?' + (e.notaMover ? '\n\n' + e.notaMover : '');
    confirmar(txt, 'Mover').then(function (ok) {
      if (!ok) return;
      var c = CTX[a.ctx]; if (!c || !c.opts.onMover) return;
      var pr; try { pr = Promise.resolve(c.opts.onMover(e, n)); } catch (x) { pr = Promise.reject(x); }
      pr.catch(function (x) { aviso((x && x.message) || 'Não foi possível mover o evento.'); }).then(function () { C.repintar(a.ctx); });
    });
  }
  function confirmar(texto, ok) {   // janela própria (o PWA no Android recusa as caixas nativas, ver PROMPT-1)
    return new Promise(function (res) {
      var foco = document.activeElement, ov = document.createElement('div'), feito = false;
      ov.className = 'g-overlay g-overlay--sheet'; ov.style.zIndex = '10050';
      ov.setAttribute('role', 'dialog'); ov.setAttribute('aria-modal', 'true'); ov.setAttribute('aria-labelledby', 'gcal-cf-t');
      ov.innerHTML = '<div class="g-modal"><div class="g-modal__head"><h3 class="g-h3">Reagendar</h3></div><div class="g-modal__body"><p id="gcal-cf-t" style="margin:0;white-space:pre-line;line-height:1.45"></p></div>' +
        '<div class="g-modal__foot"><button type="button" class="g-btn g-btn--outline" data-fechar="1" data-x="0">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-x="1">' + esc(ok || 'OK') + '</button></div></div>';
      ov.querySelector('#gcal-cf-t').textContent = texto;
      function fim(v) { if (feito) return; feito = true; if (ov.parentNode) ov.parentNode.removeChild(ov); try { if (foco && foco.focus && foco.isConnected) foco.focus(); } catch (x) { /* foco perdido */ } res(v); }
      ov.addEventListener('click', function (ev) { var b = ev.target.closest('[data-x]'); if (b) { ev.stopPropagation(); fim(b.getAttribute('data-x') === '1'); } else if (ev.target === ov) fim(false); });
      ov.addEventListener('keydown', function (ev) { if (ev.key === 'Escape') { ev.preventDefault(); ev.stopPropagation(); fim(false); } });
      document.body.appendChild(ov);
      try { ov.querySelector('[data-x="1"]').focus(); } catch (x) { /* sem foco */ }
    });
  }
  /* CAL-CLIQUE-1: tocar num dia ou horário vazio abre o mesmo "novo" do botão, com data e hora. Só quem tem o botão. */
  var PEND = null;
  var CAMPOS = [['ev-data', 'ev-ini', 'ev-fim'], ['me-data', 'me-ini', 'me-fim'], ['ag-data', 'ag-hora', null], ['et-data', 'et-ini', 'et-fim']];
  function por(id, v) { var el = id && document.getElementById(id); if (!el) return; el.value = v; el.dispatchEvent(new Event('change', { bubbles: true })); }
  function preencher(q) {
    var f = CAMPOS.filter(function (x) { return document.getElementById(x[0]); })[0];
    if (!f) return false;
    por(f[0], q.data);
    if (q.ini != null) { por(f[1], hm(q.ini)); por(f[2], hm(Math.min(q.ini + 60, 1439))); }
    return true;
  }
  function criar(c, ctx, data, ini) {
    var raiz = document.getElementById('gcal-' + ctx); if (!raiz || !c.opts.novoAttrs) return;
    var d = document.createElement('div'); d.hidden = true; d.innerHTML = '<button type="button" ' + c.opts.novoAttrs + '></button>';
    raiz.appendChild(d); PEND = null; d.firstChild.click(); d.remove();
    var q = { data: data, ini: ini };
    if (!preencher(q)) PEND = q;   // agenda do GC pergunta antes: encontro ou evento
  }
  document.addEventListener('click', function (ev) {
    if (!PEND) return;
    var q = PEND, esc2 = ev.target.closest && ev.target.closest('[data-a="agNovoEnc"],[data-a="agNovoEvt"]');
    PEND = null;
    if (esc2) setTimeout(function () { preencher(q); }, 200);
  }, true);
  document.addEventListener('click', function (ev) {
    var t = ev.target; if (!t.closest) return;
    var cel = t.closest('.gcal--novo .gcal-mes .cel, .gcal--novo .gcal-tl .col, .gcal--novo .gcal-allday .c'); if (!cel) return;
    var x = t.closest('button,a,input,select,label,[role="button"],[data-cal],[data-a],[data-m]');
    if (x && cel.contains(x)) return;   // clicou num evento, no número do dia ou num botão
    var ctx = cel.closest('.gcal').getAttribute('data-ctx'), c = CTX[ctx]; if (!c) return;
    var ini = null;
    if (cel.classList.contains('col')) { var r = cel.getBoundingClientRect(); ini = Math.max(0, Math.min(1410, Math.floor((ev.clientY - r.top) / r.height * 48) * 30)); }
    criar(c, ctx, cel.getAttribute('data-k'), ini);
  });
  document.addEventListener('pointerdown', function (ev) {
    if (ARR || (ev.pointerType === 'mouse' && ev.button !== 0)) return;
    var el = ev.target.closest && ev.target.closest('.gcal [data-mov]'); if (!el) return;
    var raiz = el.closest('.gcal'), ctx = raiz.getAttribute('data-ctx'), c = CTX[ctx];
    if (!c || typeof c.opts.onMover !== 'function') return;
    var it = itemPor(c, el.getAttribute('data-mov')); if (!it || !it.movel) return;
    ARR = { ctx: ctx, it: it, el: el, bloco: el.classList.contains('gcal-bl'), x0: ev.clientX, y0: ev.clientY, id: ev.pointerId, toque: ev.pointerType !== 'mouse', ativo: false, alvo: null };
    if (ARR.toque) ARR.t = setTimeout(comecar, 450);   // celular: segurar para pegar o evento; mexer antes disso é rolar a tela
  });
  document.addEventListener('pointermove', function (ev) {
    if (!ARR || ev.pointerId !== ARR.id) return;
    if (!ARR.ativo) {
      var dist = Math.abs(ev.clientX - ARR.x0) + Math.abs(ev.clientY - ARR.y0);
      if (ARR.toque) { if (dist > 10) limpar(); return; }
      if (dist < 6) return;
      comecar();
    }
    ev.preventDefault(); moverPara(ev.clientX, ev.clientY);
  }, { passive: false });
  document.addEventListener('pointerup', function (ev) { if (!ARR || ev.pointerId !== ARR.id) return; if (ARR.ativo) soltar(); else limpar(); });
  document.addEventListener('pointercancel', function (ev) { if (ARR && ev.pointerId === ARR.id) limpar(); });
  document.addEventListener('touchmove', function (ev) { if (ARR && ARR.ativo) ev.preventDefault(); }, { passive: false });   // segurou o evento: a tela não rola
  document.addEventListener('contextmenu', function (ev) { if (ARR || (ev.target.closest && ev.target.closest('.gcal [data-mov]'))) ev.preventDefault(); });
  document.addEventListener('keydown', function (ev) { if (ev.key === 'Escape' && ARR && ARR.ativo) { ev.preventDefault(); limpar(); } });
  window.addEventListener('click', function (ev) {   // soltar o evento não abre o card
    if (!SUPRIME || Date.now() - SUPRIME > 400) return;
    SUPRIME = 0; ev.preventDefault(); ev.stopPropagation(); if (ev.stopImmediatePropagation) ev.stopImmediatePropagation();
  }, true);

  /* ───────── estilo (tokens do Design Kit; sem cor fixa) ───────── */
  function estilo() {
    if (document.getElementById('gcal-css')) return;
    var s = document.createElement('style'); s.id = 'gcal-css';
    s.textContent = [
      '.gcal{--gcal-mh:52px;margin-top:4px}',
      '.gcal-d{display:grid;grid-template-columns:240px minmax(0,1fr);gap:16px;align-items:start}',
      '.gcal-side{display:flex;flex-direction:column;gap:12px}',
      '.gcal-side>.g-btn{width:100%;white-space:normal}',
      '.gcal-box{background:var(--g-surface);border:1px solid var(--g-line);border-radius:var(--g-r-lg,16px);padding:12px}',
      '.gcal-box h4{font:700 13px var(--g-font-display,inherit);margin:0 0 8px;color:var(--g-ink)}',
      '.gcal-mh{display:flex;align-items:center;justify-content:space-between;font-size:13px;margin-bottom:6px}',
      '.gcal-mini{display:grid;grid-template-columns:repeat(7,1fr);gap:2px;text-align:center;font-size:12px}',
      '.gcal-mini .h{color:var(--g-muted);font-weight:600;padding:2px 0}',
      '.gcal-mini .d{border:0;background:none;border-radius:8px;padding:5px 0;cursor:pointer;color:var(--g-ink);position:relative;font:inherit}',
      '.gcal-mini .d:hover{background:var(--g-hover,var(--g-cloud))}.gcal-mini .d.fora{color:var(--g-muted)}',
      '.gcal-mini .d.hoje{color:var(--pri);font-weight:800}.gcal-mini .d.sel{background:var(--g-ink);color:var(--g-on-ink,#fff)}',
      '.gcal-mini .d.tem:after{content:"";position:absolute;left:50%;bottom:1px;width:4px;height:4px;margin-left:-2px;border-radius:50%;background:var(--pri)}',
      '.gcal-sub{font-size:11px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.3px;margin:8px 0 2px}',
      '.gcal .gcal-cam{display:flex!important;align-items:center;gap:8px;font-size:13px!important;line-height:18px!important;padding:4px 0;margin:0!important;cursor:pointer;font-weight:500!important;color:var(--g-ink)!important}',   /* #main label (legacy.css) tem id na regra */
      '.gcal-cam input{width:16px;height:16px;margin:0;accent-color:var(--g-ink)}.gcal-cam .sw{width:10px;height:10px;border-radius:3px;flex:0 0 10px}',
      '.gcal-cam .nm{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.gcal-cam small{color:var(--g-muted);font-size:11px}',
      '.gcal-nota{font-size:11.5px;color:var(--g-muted);margin-top:6px;line-height:1.4}',
      '.gcal-prox{display:flex;gap:8px;padding:6px 4px;border-radius:8px;cursor:pointer}.gcal-prox:hover{background:var(--g-hover,var(--g-cloud))}',
      '.gcal-prox .dot{width:8px;height:8px;border-radius:50%;margin-top:6px;flex:0 0 8px}.gcal-prox .t{font-size:13px;font-weight:600}.gcal-prox .s{font-size:11.5px;color:var(--g-muted)}',
      '.gcal-main{background:var(--g-surface);border:1px solid var(--g-line);border-radius:var(--g-r-lg,16px);overflow:hidden;min-width:0}',
      '.gcal-tb{display:flex;align-items:center;gap:8px;padding:10px 12px;border-bottom:1px solid var(--g-line);flex-wrap:wrap}',
      '.gcal-tit{font:800 18px var(--g-font-display,inherit);margin:0 4px;color:var(--g-ink)}.gcal-sp{flex:1}',
      '.gcal-ico{border:0;background:none;width:32px;height:32px;border-radius:50%;font-size:20px;cursor:pointer;color:var(--g-ink)}.gcal-ico:hover{background:var(--g-hover,var(--g-cloud))}',
      '.gcal input.gcal-busca{width:170px!important;flex:0 0 170px;padding:7px 10px!important;font-size:13px!important;margin:0!important;min-height:0}',
      '.gcal input.mbusca{margin:10px 0 4px!important}',
      '.gcal-seg{display:inline-flex;background:var(--g-cloud);border-radius:10px;padding:3px}',
      '.gcal-seg button{border:0;background:none;padding:6px 11px;border-radius:8px;font:600 13px var(--g-font-ui,inherit);cursor:pointer;color:var(--g-muted)}',
      '.gcal-seg button.on{background:var(--g-surface);color:var(--g-ink);box-shadow:var(--g-shadow)}',
      '.gcal-leg{display:flex;gap:14px;flex-wrap:wrap;font-size:11.5px;color:var(--g-muted);padding:8px 12px;border-top:1px solid var(--g-line)}',
      '.gcal-leg:empty{display:none}',
      '.gcal-ic{margin-left:auto;font-size:10px;flex:0 0 auto}',
      '.gcal-chip{display:flex;align-items:center;gap:4px;border-radius:6px;padding:2px 6px;margin-top:3px;font-size:11.5px;cursor:pointer;border-left:3px solid;overflow:hidden;white-space:nowrap;color:var(--g-ink)}',
      '.gcal-chip .h{font-weight:700;font-variant-numeric:tabular-nums}.gcal-chip .tt{overflow:hidden;text-overflow:ellipsis}',
      '.gcal-vago{visibility:hidden}',
      '.gcal--m .mmes .mcel{display:flex;flex-direction:column;justify-content:flex-start;align-items:stretch}',
      '.gcal-mes .gcal-per,.gcal-allday .gcal-per{position:relative;z-index:1}',
      '.gcal-mes .gcal-per-ini{margin-right:-5px;border-radius:6px 0 0 6px}.gcal-mes .gcal-per-meio{margin-left:-4px;margin-right:-5px;border-radius:0;border-left-width:0!important}.gcal-mes .gcal-per-fim{margin-left:-4px;border-radius:0 6px 6px 0;border-left-width:0!important}',
      '.gcal-allday .gcal-per-ini{margin-right:-3px;border-radius:6px 0 0 6px}.gcal-allday .gcal-per-meio{margin-left:-3px;margin-right:-3px;border-radius:0;border-left-width:0!important}.gcal-allday .gcal-per-fim{margin-left:-3px;border-radius:0 6px 6px 0;border-left-width:0!important}',
      '.gcal--m .mchip.gcal-per-ini{margin-right:-3px;border-radius:5px 0 0 5px}.gcal--m .mchip.gcal-per-meio{margin-left:-2px;margin-right:-3px;border-radius:0;border-left-width:0!important}.gcal--m .mchip.gcal-per-fim{margin-left:-2px;border-radius:0 5px 5px 0;border-left-width:0!important}',
      '.gcal-chip:hover,.gcal-bl:hover{filter:brightness(.96)}',
      '.lis{background-image:repeating-linear-gradient(135deg,rgba(255,255,255,.55) 0 5px,transparent 5px 10px)!important}',
      '.cancel{opacity:.55;text-decoration:line-through}',
      '.feito{opacity:.55}',   // AGENDA-ACOES-1
      '.gcal-mes{display:grid;grid-template-columns:repeat(7,minmax(0,1fr))}',
      '.gcal-mes .wd{font-size:11px;font-weight:700;color:var(--g-muted);text-align:center;padding:6px 0;border-bottom:1px solid var(--g-line)}',
      '.gcal-mes .cel{min-height:104px;border-right:1px solid var(--g-line);border-bottom:1px solid var(--g-line);padding:4px;min-width:0}',
      '.gcal-mes .cel:nth-child(7n+7){border-right:0}.gcal-mes .cel.fora{background:var(--g-canvas,var(--g-cloud))}.gcal-mes .cel.fora .n{opacity:.5}',
      '.gcal-mes .n{border:0;background:none;font:600 12px var(--g-font-ui,inherit);width:24px;height:24px;border-radius:50%;cursor:pointer;color:var(--g-ink)}',
      '.gcal-mes .cel.hoje .n{background:var(--g-ink);color:var(--g-surface)}',
      '.gcal-mes .mais{border:0;background:none;font-size:11.5px;color:var(--g-muted);font-weight:700;cursor:pointer;padding:2px 4px}',
      '.gcal-ag .g{font-size:12px;font-weight:700;color:var(--g-muted);padding:12px 14px 4px;text-transform:uppercase;letter-spacing:.3px}',
      '.gcal-ag .it{display:flex;align-items:center;gap:10px;padding:9px 14px;cursor:pointer;border-bottom:1px solid var(--g-line)}.gcal-ag .it:hover{background:var(--g-hover,var(--g-cloud))}',
      '.gcal-ag .bar{width:4px;align-self:stretch;border-radius:4px}.gcal-ag .hr{font-size:12.5px;color:var(--g-muted);width:92px;flex:0 0 92px;font-variant-numeric:tabular-nums}.gcal-ag .tt{font-weight:600;font-size:14px;flex:1;min-width:0}',
      '.gcal-mes .cel.fer,.gcal-mes .cel.fora.fer,.gcal-allday .c.fer,.gcal-th button.fer,.gcal--m .mcel.fer{background:var(--g-warning-soft)}',
      '.gcal-fer{display:block;font-size:10.5px;font-weight:800;line-height:1.25;color:var(--g-warning-ink,var(--g-graphite));margin:1px 2px 3px;overflow-wrap:anywhere;text-align:left}',
      '.gcal--m .mcel .gcal-fer{font-size:9px}',
      '.gcal-mini .d.fer:not(.sel){background:var(--g-warning-soft);color:var(--g-warning-ink,var(--g-graphite));font-weight:800}',
      '.gcal-mtop .strip .n.fer:not(.sel) span{background:var(--g-warning-soft);color:var(--g-warning-ink,var(--g-graphite))}',
      '.gcal-mes .cel.blq,.gcal-mes .cel.fora.blq,.gcal-allday .c.blq,.gcal-th button.blq,.gcal--m .mcel.blq{background:var(--g-lavender-soft)}',
      '.gcal-mini .d.blq:not(.sel),.gcal-mtop .strip .n.blq:not(.sel) span{background:var(--g-lavender-soft);color:var(--g-lavender-ink,var(--g-graphite));font-weight:800}',
      '.gcal--novo .gcal-mes .cel,.gcal--novo .gcal-tl .col,.gcal--novo .gcal-allday .c{cursor:pointer}',
      '.gcal-blq{display:block;font-size:10.5px;font-weight:800;line-height:1.25;color:var(--g-lavender-ink,var(--g-graphite));margin:1px 2px 3px;overflow-wrap:anywhere;text-align:left;text-transform:none;letter-spacing:0}',
      '.gcal--m .mcel .gcal-blq{font-size:9px}.gcal-ag .g .gcal-blq{display:inline}',
      '.gcal-th{display:grid;border-bottom:1px solid var(--g-line)}',
      '.gcal-th button{border:0;background:none;font:600 11px var(--g-font-ui,inherit);color:var(--g-muted);padding:6px 0;cursor:pointer}',
      '.gcal-th b{display:block;font-size:18px;color:var(--g-ink)}.gcal-th .hoje b{color:var(--pri)}',
      '.gcal-allday{display:grid;border-bottom:1px solid var(--g-line);background:var(--g-surface)}',
      '.gcal-allday .lb{font-size:10px;color:var(--g-muted);text-align:center;padding:4px 0;line-height:1.1}.gcal-allday .c{padding:2px;min-width:0;border-left:1px solid var(--g-line)}',
      '.gcal-tl{display:grid;max-height:640px;overflow-y:auto;position:relative}',
      '.gcal-tl .hrs div{height:var(--gcal-hh,var(--gcal-mh));font-size:10.5px;color:var(--g-muted);text-align:right;padding-right:6px;transform:translateY(-6px)}',
      '.gcal-tl .col{position:relative;border-left:1px solid var(--g-line);height:calc(var(--gcal-hh,var(--gcal-mh)) * 24);background:repeating-linear-gradient(to bottom,transparent 0,transparent calc(var(--gcal-hh,var(--gcal-mh)) - 1px),var(--g-line) calc(var(--gcal-hh,var(--gcal-mh)) - 1px),var(--g-line) var(--gcal-hh,var(--gcal-mh)))}',
      '.gcal-tl .col.hoje{background-color:var(--g-cloud);background-color:color-mix(in srgb,var(--g-coral-soft) 40%,transparent)}',
      '.gcal-tl .agora{position:absolute;left:0;right:0;height:2px;background:var(--pri);z-index:5}.gcal-tl .agora:before{content:"";position:absolute;left:-5px;top:-4px;width:10px;height:10px;border-radius:50%;background:var(--pri)}',
      '.gcal-bl{position:absolute;border-radius:7px;padding:4px 6px;overflow:hidden;cursor:pointer;border-left:4px solid;font-size:12px;line-height:1.25;box-shadow:0 0 0 1.5px var(--g-surface)}',
      '.gcal-bl b{display:block;color:var(--g-ink);font-weight:700;overflow:hidden;text-overflow:ellipsis}',
      '.gcal-bl small{display:block;color:var(--g-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:11px}',
      '.gcal-bl.estreito{padding:3px}.gcal-bl.estreito b{font-size:10.5px;line-height:1.15;white-space:normal;word-break:normal}',
      /* celular */
      '.gcal--m{margin:0 -4px}',
      '.gcal-mtop{background:var(--g-ink);color:var(--g-on-ink,#fff);border-radius:18px 18px 0 0;padding:12px 12px 4px;position:relative}',
      '.gcal-mtop .row{display:flex;align-items:center;gap:8px}',
      '.gcal-mtop .mtit{border:0;background:none;color:inherit;font:800 28px var(--g-font-display,inherit);letter-spacing:-.5px;padding:0;cursor:pointer}',
      '.gcal-mtop .mtit small{font-size:14px;font-weight:600;opacity:.7;margin-left:6px}',
      '.gcal-mtop .mhoje{border:1px solid rgba(255,255,255,.35);background:none;color:inherit;border-radius:99px;padding:6px 12px;font:600 13px var(--g-font-ui,inherit);cursor:pointer}',
      '.gcal-mtop .pill{color:inherit;display:flex;background:rgba(255,255,255,.12);border-radius:99px;padding:3px}',
      '.gcal-mtop .pill button{border:0;background:none;color:inherit;width:40px;height:36px;border-radius:99px;display:grid;place-items:center;cursor:pointer}.gcal-mtop .pill button.on{background:rgba(255,255,255,.22)}',
      '.gcal-mtop .mmenu{position:absolute;right:12px;top:58px;z-index:20;background:var(--g-surface);color:var(--g-ink);border-radius:16px;box-shadow:var(--g-shadow-lg);padding:6px;min-width:230px;max-height:70vh;overflow:auto}',
      '.gcal-mtop .mmenu>button{display:flex;align-items:center;gap:12px;width:100%;border:0;background:none;padding:10px 12px;border-radius:10px;font:500 15px var(--g-font-ui,inherit);cursor:pointer;color:var(--g-ink);text-align:left}',
      '.gcal-mtop .mmenu>button.on{background:var(--g-coral-soft);color:var(--g-coral-deep)}.gcal-mtop .mmenu hr{border:0;border-top:1px solid var(--g-line);margin:6px 0}',
      '.gcal-mtop .mcam{padding:0 10px 4px}',
      '.gcal-mtop .mbusca{width:100%;margin:10px 0 4px;border-radius:12px}',
      '.gcal-mtop .strip{display:grid;grid-template-columns:repeat(7,1fr);text-align:center;margin-top:8px;row-gap:2px}',
      '.gcal-mtop .strip .l{font-size:12px;font-weight:600;opacity:.7;padding:4px 0}',
      '.gcal-mtop .strip .n{border:0;background:none;color:inherit;font:600 16px var(--g-font-ui,inherit);padding:3px 0 6px;cursor:pointer;position:relative}',
      '.gcal-mtop .strip .n span{display:inline-grid;place-items:center;width:36px;height:36px;border-radius:50%}',
      '.gcal-mtop .strip .n.fora{opacity:.45}.gcal-mtop .strip .n.hoje span{box-shadow:inset 0 0 0 1.5px rgba(255,255,255,.6)}',
      '.gcal-mtop .strip .n.sel span{background:var(--g-coral);color:var(--g-on-coral,#fff);box-shadow:none}',
      '.gcal-mtop .strip .n i{position:absolute;left:50%;bottom:1px;width:4px;height:4px;margin-left:-2px;border-radius:50%;background:currentColor;opacity:.7}',
      '.gcal-mtop .handle{display:block;margin:4px auto 2px;width:42px;height:14px;border:0;background:none;cursor:pointer;position:relative}',
      '.gcal-mtop .handle:after{content:"";position:absolute;left:0;right:0;top:5px;height:4px;border-radius:4px;background:rgba(255,255,255,.4)}',
      '.gcal--m .gcal-dayhd{display:flex;justify-content:space-between;align-items:baseline;padding:10px 12px 4px;background:var(--g-surface);font-size:13px;color:var(--g-muted)}',
      '.gcal--m .gcal-dayhd b{font-size:20px;color:var(--g-ink);margin-right:4px}',
      '.gcal--m .gcal-allday,.gcal--m .gcal-tl,.gcal--m .mmes,.gcal--m .mwd,.gcal--m .gcal-ag,.gcal--m .gcal-dayhd{background:var(--g-surface)}',
      '.gcal--m .gcal-tl{max-height:calc(100vh - 330px);min-height:320px}',
      '.gcal--m .gcal-bl{font-size:12.5px}.gcal--m .gcal-allday .gcal-chip{font-size:11px}',
      '.gcal--m .mwd{display:grid;grid-template-columns:repeat(7,1fr);text-align:center;font-size:11px;font-weight:700;color:var(--g-muted);padding:6px 0;border-bottom:1px solid var(--g-line)}',
      '.gcal--m .mmes{display:grid;grid-template-columns:repeat(7,minmax(0,1fr))}',
      '.gcal--m .mcel{border:0;border-right:1px solid var(--g-line);border-bottom:1px solid var(--g-line);background:none;min-height:96px;padding:3px 2px;text-align:left;cursor:pointer;min-width:0;font:inherit;color:inherit;vertical-align:top;display:block}',
      '.gcal--m .mcel:nth-child(7n){border-right:0}.gcal--m .mcel .n{font-size:12px;font-weight:600;margin:0 0 3px 3px}',
      '.gcal--m .mcel.hoje .n{color:var(--pri);font-weight:800}.gcal--m .mcel.vazio{background:var(--g-canvas,var(--g-cloud))}',
      '.gcal--m .mchip{font-size:10.5px;line-height:1.2;border-radius:5px;padding:3px;margin-bottom:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:var(--g-ink);font-weight:600}',
      '.gcal--m .mmais{font-size:11px;color:var(--g-muted);font-weight:700;padding-left:3px}',
      '.gcal--m .gcal-leg{background:var(--g-surface);border-radius:0 0 18px 18px}',
      '.gcal-fab{position:fixed;right:18px;bottom:calc(var(--g-bottomnav-h,64px) + 18px + env(safe-area-inset-bottom));width:56px;height:56px;border-radius:18px;border:0;background:var(--g-coral);color:var(--g-on-coral,#fff);font-size:30px;line-height:1;box-shadow:var(--g-shadow-lg);z-index:30;cursor:pointer}',
      /* CAL-1C: arrastar */
      '.gcal [data-mov]{-webkit-touch-callout:none;-webkit-user-select:none;user-select:none}',
      '.gcal-arr-orig{opacity:.35}',
      '.gcal-fant{z-index:10040;pointer-events:none;box-shadow:var(--g-shadow-lg);opacity:.96;cursor:grabbing}',
      '.gcal-fant .gcal-arr-h{display:block;font:800 11px var(--g-font-ui,inherit);color:var(--g-ink);white-space:nowrap;margin-right:4px}',
      '.gcal-chip.gcal-fant{display:flex}',
      'body.gcal-arrastando,body.gcal-arrastando *{cursor:grabbing!important;-webkit-user-select:none;user-select:none}',
      '.gcal-alvo{outline:2px dashed var(--pri);outline-offset:-2px;background-color:var(--g-coral-soft)!important}',
      '@media (max-width:1100px) and (min-width:769px){.gcal-d{grid-template-columns:1fr}.gcal-side{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr))}}'
    ].join('\n');
    document.head.appendChild(s);
  }
})();
