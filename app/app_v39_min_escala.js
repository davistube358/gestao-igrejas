/* 2Gather v39 · Ministérios · MIN-ESC-1
   Todo ministério ganha:
   1) aba "Indisponibilidade": o MEMBRO marca no calendário os dias em que não pode servir; só o LÍDER (e master/pastor) vê a equipe toda;
   2) escala por evento (como o Kids, sem salas): o líder informa quem participa e a função no Editar/Ajustar evento; a pessoa confirma ou
      avisa que não pode (com motivo); cards da Agenda mostram quem está escalado e quem confirmou.
   O Kids mantém salas e escala pelo app_v39_kids.js; aqui o Kids só ganha a aba de indisponibilidade.
   Carregar DEPOIS do app_v39_ministerios.js. Requer no Supabase: sql/MIN_ESC_1_aplicar.sql.
   Sem o SQL aplicado, tudo some em silêncio (as telas antigas seguem iguais). */
(function () {
  'use strict';
  var VERSAO = 'MIN-ESC-10';   // MIN-ESC-10 (HOJE-2): Hoje com músicas e tons, função, chegada e recado. Antes: MIN-ESC-9: Hoje só no dia do culto. Antes: MIN-ESC-8: meu perfil na escala e paleta de cores na escala. Antes: MIN-ESC-7: rascunho x publicada, função principal da pessoa, "nunca junto com" na escala manual. Antes: MIN-ESC-5: escolher quem faz a função direto da escala. Antes: MIN-ESC-4 · MIN-PADRAO-1: aba Hoje; minhas escalas e resumo agora são os mesmos do Kids
  var M = window.G2_MIN;
  if (!M || !M._u) return;
  function U() { return M._u; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function $(id) { return document.getElementById(id); }
  function rpc(n, a) { return U().rpc(n, a); }
  function toast(t, e) { U().toast(t, e); }
  var MSG = {
    MIN_NOT_MEMBER: 'Só quem está na equipe do ministério marca indisponibilidade.', MIN_UNAVAIL_DATE_INVALID: 'Dia inválido: use de hoje até 400 dias.',
    MIN_STAFF_NOT_MEMBER: 'A pessoa precisa estar na equipe ativa do ministério.', MIN_STAFF_NO_LOGIN: 'Só quem tem acesso ao app pode ser escalado.',
    MIN_STAFF_DUPLICATE: 'Pessoa repetida na escala.', MIN_FUNCTION_LOCKED: 'Essa função é definida pelo líder.', MIN_RULE_CONFLICT: 'A mesma pessoa não pode estar em "junto com" e "nunca junto com".', MIN_NEVER_TOGETHER: 'Há duas pessoas marcadas como "nunca junto com" nesta escala. Tire uma delas.', MIN_FUNCTION_NOT_OF_PERSON: 'Essa função não está cadastrada para a pessoa. Marque na tela dela, em Equipe.', MIN_FUNCTION_INVALID: 'Função inválida ou inativa.', MIN_EVENT_CLOSED: 'Evento encerrado ou cancelado.',
    MIN_USE_KIDS_ROOMS: 'No Kids a escala é montada pelas salas.', MIN_STAFF_NOT_FOUND: 'Escala não encontrada.', REASON_REQUIRED: 'Informe o motivo.',
    PERMISSION_DENIED: 'Sem permissão neste ministério.', MIN_INACTIVE: 'Este ministério não está ativo.'
  };
  function msg(e) { var t = String((e && (e.message || e.code)) || e || ''); for (var k in MSG) if (t.indexOf(k) === 0) return MSG[k]; return U().traduz(e); }
  function semFuncao(e) { return /PGRST202|find the function/i.test(String((e && (e.message || e.code)) || '')); }
  function pill(txt, cor) { return '<span class="g-badge ' + gBadgeCls(cor) + '">' + esc(txt) + '</span>'; }   // DS-1
  var MESES = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
  var DSEM = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];
  function p2(n) { return ('0' + n).slice(-2); }
  function ymd(d) { return d.getFullYear() + '-' + p2(d.getMonth() + 1) + '-' + p2(d.getDate()); }
  function diaDe(iso) { var d = new Date(iso); return isNaN(d) ? '' : ymd(d); }
  function dm(s) { var a = String(s || '').split('-'); return a.length === 3 ? a[2] + '/' + a[1] : s; }
  function diaHora(iso) { var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }) + ' ' + p2(d.getHours()) + ':' + p2(d.getMinutes()); }
  var RESP = { pending: ['aguardando', 'var(--g-warning-ink)'], confirmed: ['confirmado', 'var(--g-success)'], declined: ['não pode', 'var(--g-danger)'] };

  var S = { off: false, un: {}, team: {}, mes: null, sel: null, hoje: {}, hojeEv: null, hojeAtual: null, ed: null, tabMode: 'equipe' };

  /* ───────── indisponibilidade ───────── */
  function mesAtual() { if (!S.mes) { var h = new Date(); S.mes = { a: h.getFullYear(), m: h.getMonth() }; } return S.mes; }
  function carregarUn(m, forcar) {
    var o = S.un[m.id]; if (S.off || (o && !forcar) ) return;
    S.un[m.id] = o || { carregando: true };
    rpc('v39_min_unavail_my', { p_ministry_id: m.id }).then(function (r) { S.un[m.id] = { podeMarcar: !!(r && r.podeMarcar), dias: (r && r.dias) || [] }; })
      .catch(function (e) { if (semFuncao(e)) S.off = true; S.un[m.id] = { erro: msg(e) }; }).then(function () { U().pintar(); });
    if (isLid(m) && (forcar || !S.team[m.id])) carregarTeam(m);
  }
  function carregarTeam(m) {
    rpc('v39_min_unavail_team', { p_ministry_id: m.id }).then(function (r) { S.team[m.id] = r || []; }).catch(function () { S.team[m.id] = S.team[m.id] || []; }).then(function () { U().pintar(); });
  }
  function isLid(m) { return m && (m.meuPapel === 'admin' || m.meuPapel === 'leader'); }
  function calendario(m, marcados, contagem, onAttr) {
    var c = mesAtual(), hoje = ymd(new Date()), limite = new Date(); limite.setDate(limite.getDate() + 400);
    var prim = new Date(c.a, c.m, 1), dias = new Date(c.a, c.m + 1, 0).getDate(), lim = ymd(limite);
    var h = '<div class="g-card" style="padding:12px 12px 14px;margin:0 0 8px">' +
      '<div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:8px">' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-x="mes" data-v="-1" aria-label="Mês anterior">‹</button>' +
      '<div style="font-weight:800">' + MESES[c.m] + ' ' + c.a + '</div>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-x="mes" data-v="1" aria-label="Próximo mês">›</button></div>' +
      '<div style="display:grid;grid-template-columns:repeat(7,1fr);gap:4px;text-align:center">' +
      DSEM.map(function (d) { return '<div class="sb" style="font-weight:700">' + d + '</div>'; }).join('');
    var feriados = [];
    for (var i = 0; i < prim.getDay(); i++) h += '<div></div>';
    for (var d = 1; d <= dias; d++) {
      var k = c.a + '-' + p2(c.m + 1) + '-' + p2(d), passado = k < hoje || k > lim, marc = marcados && marcados[k], n = contagem && contagem[k] || 0, sel = S.sel === k;
      var estilo = 'min-height:42px;border-radius:10px;font-weight:700;font-size:14px;position:relative;cursor:' + (passado ? 'default' : 'pointer') + ';' +
        'border:' + (marc ? '2px solid var(--g-danger)' : sel ? '2px solid var(--pri)' : '1px solid var(--ln)') + ';' +
        'background:' + (marc ? 'var(--g-cloud)' : 'var(--g-surface)') + ';color:' + (passado ? 'var(--g-muted)' : 'var(--g-ink)') + ';' + (k === hoje ? 'text-decoration:underline;' : '');
      var bq = window.G2_BLOQ ? G2_BLOQ.motivo(k, { min: m.id }) : '';   // BLOQUEIO-1
      if (bq) { feriados.push(dm(k) + ' · Sem atividade: ' + bq); estilo += 'background:var(--g-lavender-soft);'; }
      var fd = window.G2_FERIADOS ? G2_FERIADOS.dica(k) : '';   // FERIADOS-1
      if (fd) { feriados.push(dm(k) + ' · ' + fd); estilo += 'background:var(--g-warning-soft);' + (marc || sel ? '' : 'border-color:var(--g-warning);'); }
      var temEv = S.evDias && S.evDias[k];
      h += '<button type="button" ' + (passado ? 'disabled ' : 'data-x="' + onAttr + '" data-v="' + k + '" ') + 'style="' + estilo + '"' +
        (marc ? ' title="Indisponível' + (marc.motivo ? ': ' + esc(marc.motivo) : '') + (fd ? ' · ' + esc(fd) : '') + '"' : fd ? ' title="' + esc(fd) + '"' : '') + '>' + d +
        (temEv && !marc ? '<span aria-hidden="true" style="position:absolute;bottom:4px;left:calc(50% - 3px);width:6px;height:6px;border-radius:50%;background:var(--g-lavender-ink)"></span>' : '') +
        (n ? '<span style="position:absolute;top:2px;right:4px;font-size:10px;font-weight:800;color:var(--g-danger)">' + n + '</span>' : '') +
        (marc ? '<span style="position:absolute;bottom:1px;left:0;right:0;font-size:9px;color:var(--g-danger);font-weight:800">não posso</span>' : '') + '</button>';
    }
    return h + '</div>' + feriados.map(function (t) { return '<div style="margin-top:6px"><span class="fer-selo">' + esc(t) + '</span></div>'; }).join('') + '</div>';
  }
  function painelMeus(m) {
    var o = S.un[m.id];
    if (!o || o.carregando) return '<div class="g-empty">Carregando…</div>';
    if (o.erro) return '<div class="g-alert g-alert--danger">' + esc(o.erro) + '</div>';
    if (!o.podeMarcar) return '<div class="g-card"><div class="g-empty">Só quem está na equipe deste ministério marca indisponibilidade.</div></div>';
    var mp = {}; o.dias.forEach(function (d) { mp[d.dia] = d; });
    var h = '<div class="ini-sub" style="margin:0 0 8px">Toque no dia em que você <b>não pode</b>. Só o líder do ministério vê.</div>' + calendario(m, mp, null, 'dia') +
      (S.evDias && Object.keys(S.evDias).length ? '<div class="sb" style="margin:0 2px 6px">O ponto marca os dias com evento do ministério.</div>' : '');
    var l = o.dias.slice(); h += '<div class="nm" style="margin:10px 2px 6px">Meus dias marcados (' + l.length + ')</div>';
    h += l.length ? '<div class="g-card" style="padding:2px 14px">' + l.map(function (d) {
      return '<div class="row" style="padding:8px 0"><div class="info"><div class="nm">' + esc(dm(d.dia)) + '</div>' + (d.motivo ? '<div class="sb">' + esc(d.motivo) + '</div>' : '') + '</div>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-x="dia" data-v="' + esc(d.dia) + '">Tirar</button></div>';
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhum dia marcado.</div></div>';
    return h;
  }
  function painelEquipe(m) {
    var t = S.team[m.id];
    if (!t) return '<div class="g-empty">Carregando…</div>';
    var por = {}, cont = {}; t.forEach(function (x) { (por[x.dia] = por[x.dia] || []).push(x); cont[x.dia] = (cont[x.dia] || 0) + 1; });
    var h = '<div class="ini-sub" style="margin:0 0 8px">Dias em que alguém da equipe avisou que <b>não pode</b> (só você e a administração veem). O número no dia é a quantidade de pessoas.</div>' + calendario(m, null, cont, 'diaEq');
    var dias = Object.keys(por).sort(), foco = S.sel && por[S.sel] ? [S.sel] : dias;
    h += '<div class="nm" style="margin:10px 2px 6px">' + (S.sel && por[S.sel] ? 'Dia ' + esc(dm(S.sel)) : 'Próximos dias com indisponibilidade') + '</div>';
    h += foco.length ? '<div class="g-card" style="padding:2px 14px">' + foco.map(function (k) {
      return '<div style="padding:8px 0;border-bottom:1px solid var(--ln)"><div class="nm">' + esc(dm(k)) + '</div>' + por[k].map(function (x) {
        return '<div class="sb">' + esc(x.nome) + (x.motivo ? ' · ' + esc(x.motivo) : '') + '</div>'; }).join('') + '</div>';
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Ninguém marcou indisponibilidade.</div></div>';
    return h;
  }
  function diasDeEvento(evs) { var o = {}; (Array.isArray(evs) ? evs : []).forEach(function (e) { if (e.status !== 'cancelled') o[diaDe(e.inicio)] = 1; }); return o; }
  /* dias marcados de uma pessoa (só líder), para a tela da pessoa */
  function diasDe(m, pid) {
    if (S.off || !isLid(m)) return null;
    if (!S.team[m.id]) { if (!S.pedindoTeam) { S.pedindoTeam = true; carregarTeam(m); } return null; }
    return S.team[m.id].filter(function (x) { return x.pessoaId === pid; });
  }
  function telaIndisp(m, lid, evs) {
    S.evDias = diasDeEvento(evs);
    if (S.off) return '<div class="g-card"><div class="g-empty">Este recurso ainda não está disponível no servidor.</div></div>';
    carregarUn(m, false);
    var h = '';
    if (lid) h += '<div class="chips" style="margin:6px 0 10px"><button data-x="modo" data-v="equipe" class="' + (S.tabMode !== 'meus' ? 'on' : '') + '">Equipe</button>' +
      '<button data-x="modo" data-v="meus" class="' + (S.tabMode === 'meus' ? 'on' : '') + '">Meus dias</button></div>';
    return h + (lid && S.tabMode !== 'meus' ? painelEquipe(m) : painelMeus(m));
  }
  /* MIN-TELAS-1: tocar num dia livre abre a folha de motivo; tocar num marcado tira. Mesma RPC de antes. */
  var MOTIVOS = ['Viagem', 'Trabalho', 'Estudo', 'Saúde', 'Outro'];
  function meusMinisterios() { var l = (window.G2_MIN && G2_MIN._s && G2_MIN._s.lista) || []; return l.filter(function (x) { return x.status === 'active' && x.meuPapel && x.meuPapel !== 'admin'; }); }
  function marcarDia(v) {
    var m = U().minAtual(); if (!m) return;
    var o = S.un[m.id]; if (!o || !o.dias) return;
    if (o.dias.some(function (d) { return d.dia === v; })) return gravarDias(m, v, { ministerioId: m.id, desmarcar: [v] }, []);
    S.novo = { dia: v, motivo: '' };
    var outros = meusMinisterios().filter(function (x) { return x.id !== m.id; });
    var mine = window.G2_ESCALA && G2_ESCALA.minhas ? G2_ESCALA.minhas().filter(function (x) { return diaDe(x.inicio) === v && x.resposta !== 'declined'; }) : [];
    U().modal('<h2 class="g-h2">Não posso em ' + esc(dm(v)) + '</h2><label>Motivo (opcional)</label><div class="mn-chips">' +
      MOTIVOS.map(function (t) { return '<button type="button" data-x="motivo" data-v="' + t + '">' + t + '</button>'; }).join('') + '</div>' +
      '<input id="mx-motivo" maxlength="300" placeholder="Escreva o motivo" hidden>' +
      (outros.length ? '<label style="display:flex;gap:10px;align-items:center;min-height:44px"><input type="checkbox" id="mx-todos" style="width:20px;height:20px;margin:0"> Vale para todos os meus ministérios (' + (outros.length + 1) + ')</label>' : '') +
      (mine.length ? '<div class="g-alert g-alert--warning">Você está escalado(a) nesse dia. O líder será avisado.</div>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-x="confirmarDia">Marcar dia</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function escolherMotivo(v, t) {
    if (!S.novo) return; S.novo.motivo = S.novo.motivo === v ? '' : v;
    t.parentNode.querySelectorAll('button').forEach(function (b) { b.classList.toggle('on', b.getAttribute('data-v') === S.novo.motivo); });
    var c = $('mx-motivo'); if (c) c.hidden = S.novo.motivo !== 'Outro';
  }
  function confirmarDia() {
    var m = U().minAtual(); if (!m || !S.novo) return;
    var v = S.novo.dia, c = $('mx-motivo'), mot = S.novo.motivo === 'Outro' ? (c && c.value.trim()) || 'Outro' : S.novo.motivo;
    var outros = $('mx-todos') && $('mx-todos').checked ? meusMinisterios().filter(function (x) { return x.id !== m.id; }) : [];
    U().fecharModal(); S.novo = null;
    gravarDias(m, v, { ministerioId: m.id, marcar: [{ dia: v, motivo: mot || null }] }, outros);
  }
  function gravarDias(m, v, p, outros) {
    var tirando = !!p.desmarcar;
    rpc('v39_min_unavail_set', { p: p }).then(function (r) {
      S.un[m.id] = { podeMarcar: !!(r && r.podeMarcar), dias: (r && r.dias) || [] };
      var conflitos = (r && r.conflitos) || [], falhas = [];
      return Promise.all(outros.map(function (x) {
        return rpc('v39_min_unavail_set', { p: { ministerioId: x.id, marcar: p.marcar } }).then(function (o) { delete S.un[x.id]; conflitos = conflitos.concat((o && o.conflitos) || []); })
          .catch(function () { falhas.push(x.nome); });
      })).then(function () {
        if (falhas.length) toast('Dia marcado, mas não em: ' + falhas.join(', ') + '.', true);
        else if (conflitos.length) toast('Você já está escalado(a) em ' + conflitos.map(function (c) { return c.evento; }).join(', ') + '. O líder foi avisado.', true);
        else toast(tirando ? 'Dia desmarcado.' : 'Dia marcado: ' + dm(v) + (outros.length ? ' em todos os seus ministérios' : '') + '.');
        if (isLid(m)) carregarTeam(m); U().pintar();
      });
    }).catch(function (e) { toast(msg(e), true); });
  }

  /* ───────── aba "Hoje": evento de ontem a amanhã e quem está servindo (mesmo papel do "Hoje" do Kids) ───────── */
  function eventosHoje(evs) {
    var h0 = new Date(); h0.setHours(0, 0, 0, 0);
    var de = h0.getTime(), ate = de + 864e5;
    var ativos = (evs || []).filter(function (e) { return e.status !== 'cancelled'; }).sort(function (a, b) { return new Date(a.inicio) - new Date(b.inicio); });
    var hoje = ativos.filter(function (e) { var t = new Date(e.inicio).getTime(); return t >= de && t < ate; });
    if (hoje.length) {
      // o que está acontecendo agora (até 3h depois do início) ou o seguinte do dia
      var agora = hoje.filter(function (e) { return new Date(e.inicio).getTime() + 3 * 36e5 > Date.now(); })[0] || hoje[hoje.length - 1];
      return { hoje: true, lista: hoje, atual: agora };
    }
    var prox = ativos.filter(function (e) { return new Date(e.inicio).getTime() >= ate; })[0];
    return { hoje: false, lista: prox ? [prox] : [], atual: prox };
  }
  function carregarHoje(m, evId) {
    if (S.off || S.hoje[evId] !== undefined) return;
    S.hoje[evId] = null;
    Promise.all([rpc('v39_min_event_staff', { p_ministry_id: m.id, p_event_id: evId }), lerLocais(m.id, evId)]).then(function (rs) {
        var eq = (rs[0] && rs[0].equipe) || [], l = rs[1], nome = {};
        if (l) { l.locais.forEach(function (x) { nome[x.id] = x; }); eq.forEach(function (x) { x.posto = nome[l.de[x.pessoaId]] || null; }); }
        S.hoje[evId] = { equipe: eq };
      })
      .catch(function (e) { S.hoje[evId] = { erro: msg(e) }; }).then(function () { U().pintar(); });
  }
  function avatar(x) {
    var u = U().fotoUrl && U().fotoUrl(x.pessoaId);
    return '<span class="mn-av"' + (u ? ' style="background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')"' : '') + '>' + (u ? '' : esc(ini(x.nome))) + '</span>';
  }
  function ini(nome) { return String(nome || '?').trim().split(/\s+/).map(function (s) { return s[0]; }).slice(0, 2).join('').toUpperCase(); }
  function selosEsc(x) {
    var h = x.semResposta24h ? '<div class="sb" style="color:var(--g-danger);margin-top:4px">Sem resposta e o evento é em menos de 24 h.</div>' : '';
    if (x.whatsappEm) h += '<div class="sb" style="margin-top:4px">WhatsApp enviado em ' + esc(diaHora(x.whatsappEm)) + '</div>';
    return h;
  }
  /* MIN-TELAS-1 + HOJE-2: o voluntário e a liderança veem o mesmo "Hoje"; as listas de escala ficam na aba Escala */
  function minha(m, lid, evs) { return telaHoje(m, lid, evs); }
  function semDia(prox) {
    return '<div class="g-card"><div class="g-empty"><b>Nenhum culto hoje</b><br>O próximo é ' + esc(prox.nome) + ', ' + esc(diaHora(prox.inicio)) + '.</div></div>' +
      '<div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;margin-top:12px"><button class="g-btn g-btn--secondary" data-m="abaMin" data-v="agenda">Ver a escala</button><button class="g-btn g-btn--outline" data-x="hojeAtualizar">Atualizar</button></div>';
  }
  function kv(rotulo, valor) { return '<div class="mn-kvh"><span class="sb">' + rotulo + '</span><b>' + valor + '</b></div>'; }
  function musicaHoje(s, i) {
    var lk = [['cifra', 'Cifra'], ['letra', 'Letra'], ['audio', 'Ouvir'], ['video', 'Vídeo']].filter(function (l) { return /^https?:\/\//i.test(s[l[0]] || ''); }).map(function (l) {
      return '<a class="g-btn g-btn--outline g-btn--sm" href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer">' + l[1] + '</a>'; }).join('');
    return '<div class="mn-song"><span class="mn-song__n">' + (i + 1) + '</span><div class="info"><div class="nm">' + esc(s.nome) + '</div><div class="sb">' +
      [s.pessoa ? 'Canta: ' + esc(s.pessoa) : esc(s.artista || ''), s.bpm ? s.bpm + ' BPM' : ''].filter(Boolean).join(' · ') + '</div>' + (lk ? '<div class="mn-song__lk">' + lk + '</div>' : '') + '</div>' +
      '<span class="mn-song__tom" title="Tom">' + esc(s.tom || '–') + '</span></div>';
  }
  function linhaHoje(x, i, lid) {
    var st = RESP[x.resposta] || RESP.pending;
    return '<div class="mn-pp">' + avatar(x) + '<div class="info"><div class="nm">' + esc(x.nome) + '</div><div class="sb">' + window.G2_FUNICO(x.funcao) + esc(x.funcao) + (x.posto ? ' · ' + esc(x.posto.nome) : '') + (x.resposta === 'declined' && x.motivoRecusa ? ' · ' + esc(x.motivoRecusa) : '') + '</div>' + selosEsc(x) +
      (lid && x.whatsapp && !x.rascunho ? '<button class="g-btn g-btn--outline g-btn--sm"' + (x.semResposta24h || x.whatsappEm ? '' : ' data-g2-man="min_escala"') + ' style="margin-top:4px" data-x="hojeWhats" data-v="' + i + '">' + (x.resposta === 'pending' ? 'Lembrar' : 'Avisar') + ' pelo WhatsApp</button>' : '') +
      '</div>' + (x.rascunho ? pill('rascunho', 'var(--g-muted)') : pill(st[0], st[1])) + '</div>';
  }
  function telaHoje(m, lid, evs) {
    if (!evs) return '<div class="g-empty">Carregando agenda…</div>';
    if (evs.erro) return '<div class="g-alert g-alert--danger">' + esc(evs.erro) + '</div>';
    var atualizar = '<button class="g-btn g-btn--outline g-btn--sm" data-x="hojeAtualizar">Atualizar</button>';
    var h0 = eventosHoje(evs);
    if (!h0.hoje && h0.lista.length) return semDia(h0.atual);   // HOJE-1: só há conteúdo no dia do culto
    if (!h0.lista.length) return atualizar + '<div class="g-card" style="margin-top:8px"><div class="g-empty">Nenhum evento à frente.' + (m.acompanhaCultos ? ' Os eventos aparecem sozinhos quando o culto é criado.' : '') + '</div></div>';
    var e = h0.lista.filter(function (x) { return x.id === S.hojeEv; })[0] || h0.atual;
    carregarHoje(m, e.id);
    var d = S.hoje[e.id], aberto = !e.travado && e.status !== 'completed';
    var desde = Date.now() - new Date(e.inicio).getTime(), agora = desde >= 0 && desde < 3 * 36e5;
    var equipe = (d && d.equipe) || [], publicados = equipe.filter(function (x) { return !x.rascunho; }), rasc = equipe.length - publicados.length;
    var ok = publicados.filter(function (x) { return x.resposta === 'confirmed'; }).length, total = publicados.length;
    var cont = total ? ok + ' de ' + total + ' confirmado(s)' : '';
    var louvor = !!(window.G2_REP && window.G2_LOUVOR && window.G2_LOUVOR(m));
    var ex = window.G2_REP && G2_REP.dados ? G2_REP.dados(m, e) : null, info = (ex && ex.info) || {}, local = (ex && ex.local) || null, pontos = (ex && ex.pontos) || [];
    var onde = pontos.length ? pontos.map(function (p) { return p.nome; }).join(', ') : (local && local.nome) || e.local || '';
    var h = '';
    // mais de um culto no mesmo dia (manhã e noite): só os de hoje
    if (h0.lista.length > 1) h += '<div class="mn-chips">' + h0.lista.map(function (x) {
      return '<button type="button" data-x="hojeVer" data-v="' + esc(x.id) + '" class="' + (x.id === e.id ? 'on' : '') + '">' + esc(diaHora(x.inicio)) + '</button>'; }).join('') + '</div>';
    h += '<div class="mn-hj"><div class="mn-hj__eb">' + (e.status === 'completed' ? 'Hoje · encerrado' : agora ? 'Acontecendo agora' : 'Hoje') + (rasc && !total ? ' · Escala em rascunho' : '') + '</div><div class="mn-hj__nm">' + esc(e.nome) + '</div><div class="sb">' + esc(diaHora(e.inicio)) + (lid && cont ? ' · ' + cont : '') + '</div>' +
      '<button type="button" class="mn-hj__rec" data-x="hojeAtualizar" aria-label="Atualizar"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7"/></svg></button></div>';   // GAB-TELA-1: ícone no celular
    if (e.travado) h += '<div class="g-alert g-alert--warning">Evento travado (encerrado há mais de 24h).</div>';
    var meus = window.G2_ESCALA && G2_ESCALA.minhas ? G2_ESCALA.minhas().filter(function (x) { return x.eventoId === e.id; }) : [];
    meus.forEach(function (x) {
      var b = x.transferencia ? '<div class="sb">Troca pedida para ' + esc(x.transferencia.para) + '</div>' :
        (x.resposta !== 'confirmed' ? '<button class="g-btn g-btn--primary" data-e="mConfirmar" data-v="' + esc(x.staffId) + '">Confirmo</button>' : '') +
        (x.resposta !== 'declined' ? '<button class="g-btn g-btn--outline" data-e="mNaoPosso" data-v="' + esc(x.staffId) + '">Não posso</button>' : '') +
        (x.podeTrocar ? '<button class="g-btn g-btn--outline" data-e="mTransferir" data-v="' + esc(x.staffId) + '">Passar para outro</button>' : '');
      var meu = equipe.filter(function (q) { return q.staffId === x.staffId; })[0], posto = meu && meu.posto;
      h += '<div class="g-card mn-voce"><div class="mn-hj__eb">Você hoje' + (x.resposta === 'confirmed' ? ' · confirmado' : x.resposta === 'declined' ? ' · você avisou que não pode' : '') + '</div><div class="mn-hj__nm">' + window.G2_FUNICO(x.funcao) + esc(x.funcao) + '</div>' +
        (posto ? '<div class="nm">Seu local: ' + esc(posto.nome) + '</div>' + (posto.orientacoes ? '<div class="sb">' + esc(posto.orientacoes) + '</div>' : '') : '') +
        (info.chegada || onde ? '<div class="sb">' + [info.chegada ? esc(info.chegada) : '', esc(onde)].filter(Boolean).join(' · ') + '</div>' : '') + '<div class="mn-voce__bt">' + b + '</div></div>';
    });
    if (lid && rasc) h += '<div class="g-alert g-alert--warning">Rascunho: só a liderança vê. ' + rasc + (rasc > 1 ? ' pessoas ainda não foram avisadas.' : ' pessoa ainda não foi avisada.') + '</div>' +
      (aberto ? '<button class="g-btn g-btn--primary" style="width:100%" data-x="hojePublicar">Publicar e avisar (' + rasc + ')</button><div class="gap"></div>' : '');
    if (louvor) {
      h += '<div class="kd-sec">Músicas, na ordem' + (ex && !ex.erro ? '<small>' + ex.musicas.length + '</small>' : '') + '</div>';
      h += !ex ? '<div class="g-card"><div class="g-empty">Carregando…</div></div>' : ex.erro ? '<div class="g-alert g-alert--danger">' + esc(ex.erro) + '</div>' :
        ex.musicas.length ? '<div class="g-card mn-songs">' + ex.musicas.map(musicaHoje).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhuma música escolhida ainda.</div></div>';
    }
    var fazer = louvor ? '' : [info.orientacoes, local && local.orientacoes].concat(pontos.map(function (p) { return p.orientacoes; })).filter(Boolean);
    if (fazer && fazer.length) h += '<div class="g-card"><div class="nm">O que fazer</div>' + fazer.map(function (t) { return '<div class="sb">' + esc(t) + '</div>'; }).join('') + '</div>';
    var linhas = (!meus.length && info.chegada ? kv('Chegada', esc(info.chegada)) : '') + (onde ? kv('Local', esc(onde)) : '') +
      (louvor && info.orientacoes ? kv('Recado do líder', esc(info.orientacoes)) : '') + cores(info.paleta, info.cores);
    if (linhas) h += '<div class="g-card mn-kvs">' + linhas + '</div>';
    if (!d) return h + '<div class="g-empty">Carregando a escala…</div>';
    if (d.erro) return h + '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>';
    S.hojeAtual = { ev: e, equipe: equipe, mid: m.id };
    var idx = equipe.map(function (x, i) { return i; });
    var lista = function (ids) { return '<div class="g-card" style="padding:4px 16px">' + ids.map(function (i) { return linhaHoje(equipe[i], i, lid); }).join('') + '</div>'; };
    if (lid && equipe.length && window.G2_AUTO) h += G2_AUTO.marca('min_escala');   // AUTO-TRAVA-1
    if (lid) {
      var sem = idx.filter(function (i) { return !equipe[i].rascunho && equipe[i].resposta === 'pending'; });
      if (sem.length) h += '<div class="kd-sec">Ainda sem resposta<small>' + sem.length + '</small></div>' + lista(sem);
    }
    if (!equipe.length) h += '<div class="g-card"><div class="g-empty">Ninguém escalado ainda.</div></div>';
    else if (!lid && !louvor) h += '<div class="kd-sec">Servindo hoje<small>' + equipe.length + '</small></div>' + lista(idx);
    else h += '<button type="button" class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" data-x="hojeEquipe" aria-expanded="' + !!S.hojeEquipe + '">Equipe de hoje · ' + (cont || equipe.length + ' em rascunho') + '</button>' + (S.hojeEquipe ? lista(idx) : '');
    if (lid && aberto && window.G2_EVX) {
      G2_EVX.lembrar(m, e, { escalados: publicados });   // guarda o evento e os pendentes para o botão de lembrar
      var pend = publicados.filter(function (x) { return x.resposta === 'pending'; }).map(function (x) { return x.pessoaId; }).filter(function (v, i, a) { return a.indexOf(v) === i; }).length;
      if (pend) h += '<div class="g-card mn-lista">' + window.G2_MLIN('mens', 'Lembrar quem não respondeu', pend + (pend > 1 ? ' pessoas' : ' pessoa'), 'data-evx="lembrar"') + '</div>';
    }
    return h + '<div class="mn-hj__bts">' +
      (lid && aberto ? '<button class="g-btn g-btn--primary" data-x="escalar" data-v="' + esc(e.id) + '">' + (equipe.length ? 'Ajustar a escala' : 'Montar a escala') + '</button>' : '') +
      (lid && louvor ? '<button class="g-btn g-btn--outline" data-m="abrirEvM" data-v="' + esc(e.id) + '">Ordem e tons</button>' : '') +
      '<button class="g-btn g-btn--outline" data-m="abrirEv" data-v="' + esc(e.id) + '">Abrir o culto</button>' + atualizar.replace('class="', 'class="mn-hj__atu ') + '</div>';
  }

  /* MIN-ESC-7: função só entre as cadastradas na pessoa (a principal vem primeiro) e "nunca junto com" */
  function funsDe(mid, pid) { var p = (U().membros(mid) || []).filter(function (x) { return x.pessoaId === pid; })[0]; var m = U().minAtual(), at = ((m && m.funcoes) || []).filter(function (f) { return f.ativo; }).map(function (f) { return f.id; });
    return ((p && p.funcoes) || []).filter(function (f) { return !at.length || at.indexOf(f.id) >= 0; }); }
  function nuncaJunto(a, b) { return (S.regras || []).some(function (r) { return (r.pessoaId === a && (r.nuncaCom || []).indexOf(b) >= 0) || (r.pessoaId === b && (r.nuncaCom || []).indexOf(a) >= 0); }); }
  function pares(eq) { var o = []; eq.forEach(function (a, i) { eq.slice(i + 1).forEach(function (b) { if (nuncaJunto(a.pessoaId, b.pessoaId)) o.push(a.nome + ' e ' + b.nome); }); }); return o; }
  function carregarRegras(mid) { return rpc('v39_min_sched_config', { p_ministry_id: mid }).then(function (c) { S.regras = (c && c.regras) || []; }).catch(function () { S.regras = []; }); }
  function paraGravar(eq) { return eq.map(function (x) { return { pessoaId: x.pessoaId, funcaoId: x.funcaoId || null, funcao: x.funcaoId ? null : x.funcao || 'Voluntário' }; }); }
  function deServidor(x) { return { pessoaId: x.pessoaId, nome: x.nome, funcaoId: x.funcaoId || '', funcao: x.funcao, resposta: x.resposta, motivo: x.motivoRecusa, whatsapp: x.whatsapp, staffId: x.staffId, semResposta24h: x.semResposta24h, whatsappEm: x.whatsappEm, rascunho: !!x.rascunho }; }
  function comPrincipal(mid, x) { var f = funsDe(mid, x.pessoaId); if (x.funcaoId || x.funcao !== 'Voluntário' || !f.length) return false; x.funcaoId = f[0].id; x.funcao = f[0].nome; return true; }
  function abrirEscala(id) {
    var m = U().minAtual(); if (!m) return;
    var e = (U().eventos(m.id) || []).filter(function (x) { return x.id === id; })[0]; if (!e) return toast('Evento não encontrado. Toque em Atualizar.', true);
    U().modal('<h2 class="g-h2">Escala</h2><div class="ini-sub">' + esc(e.nome) + ' · ' + esc(diaHora(e.inicio)) + '</div>' + blocoEvento(e) + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }

  /* MIN-ESC-8: paleta do culto (cores escolhidas pela igreja: vêm do banco, não do tema) */
  function cores(nome, lista) {
    var l = (lista || []).filter(function (c) { return /^#[0-9A-Fa-f]{6}$/.test(c); });
    if (!nome && !l.length) return '';
    return '<div class="sb mn-cores" style="margin-top:4px">Cores da roupa' + (nome ? ': ' + esc(nome) : '') + ' ' + l.map(function (c) {
      return '<i title="' + c + '" style="display:inline-block;width:16px;height:16px;border-radius:50%;border:1px solid var(--g-line);margin-left:4px;vertical-align:-3px;background:' + c + '"></i>'; }).join('') + '</div>';   // ds-exception: cor gravada pela igreja
  }
  window.G2_CORES = cores;

  /* MIN-ESC-8: o próprio voluntário vê e altera o que é dele (funções e restrições) */
  var DIAS_S = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'], PERIODOS = [['manha', 'Manhã'], ['tarde', 'Tarde'], ['noite', 'Noite']];
  function chip(g, v, on, rotulo, travado) { return '<button type="button" data-x="pfChip" data-g="' + g + '" data-v="' + esc(v) + '" class="' + (on ? 'on' : '') + '" aria-pressed="' + !!on + '"' + (travado ? ' disabled style="opacity:.45" title="Definida pelo líder"' : '') + '>' + rotulo + '</button>'; }
  function abrirPerfil(mid) {
    var m = U().minAtual(); if (!m || m.id !== mid) return;
    U().modal('<h2 class="g-h2">Meu perfil na escala</h2><div class="sb">Carregando…</div>');
    rpc('v39_min_my_profile', { p_ministry_id: mid }).then(function (r) {
      var g = r.regra || {}, fs = r.funcoes || [], travadas = fs.some(function (f) { return f.travada; }), minhas = fs.filter(function (f) { return f.minha; });
      var dias = g.dias || [0, 1, 2, 3, 4, 5, 6], per = g.periodos || ['manha', 'tarde', 'noite'], nunca = g.nuncaCom || [], seg = g.semanasSeguidas !== false, cols = r.colegas || [];
      S.perf = { mid: mid };
      U().modal('<h2 class="g-h2">Meu perfil na escala</h2><div class="sb">' + esc(m.nome) + ' · o líder vê o que você marcar.</div>' +
        '<label>Meus instrumentos e funções</label>' + (fs.length ? '<div class="mn-chips">' + fs.map(function (f) { return chip('fun', f.id, f.minha, window.G2_FUNICO(f.nome) + esc(f.nome), f.travada); }).join('') + '</div>' +
          (travadas ? '<div class="sb">As funções apagadas são definidas pelo líder.</div>' : '') : '<div class="sb">O ministério ainda não tem funções cadastradas.</div>') +
        (fs.length ? '<label for="pf-princ">Função principal</label><select id="pf-princ"><option value="">A primeira marcada</option>' + fs.map(function (f) { return '<option value="' + esc(f.id) + '"' + (r.principalId === f.id ? ' selected' : '') + '>' + esc(f.nome) + (f.minha ? '' : ' (marque acima)') + '</option>'; }).join('') + '</select>' : '') +
        '<label for="pf-max">No máximo por mês</label><select id="pf-max"><option value="">Sem limite</option>' + [0, 1, 2, 3, 4, 5, 6, 8, 10].concat(g.maxMes > 10 || g.maxMes === 7 || g.maxMes === 9 ? [g.maxMes] : []).map(function (n) { return '<option value="' + n + '"' + (g.maxMes === n ? ' selected' : '') + '>' + n + '</option>'; }).join('') + '</select>' +
        '<label>Dias que posso</label><div class="mn-chips">' + DIAS_S.map(function (d, i) { return chip('dia', i, dias.indexOf(i) >= 0, d); }).join('') + '</div>' +
        '<label>Horários que posso</label><div class="mn-chips">' + PERIODOS.map(function (p) { return chip('per', p[0], per.indexOf(p[0]) >= 0, p[1]); }).join('') + '</div>' +
        '<label>Semanas seguidas</label><div class="mn-chips">' + chip('seg', 'sim', seg, 'Posso') + chip('seg', 'nao', !seg, 'Não posso') + '</div>' +
        (cols.length ? '<label>Nunca junto com</label><div class="mn-chips">' + cols.map(function (c) { return chip('nunca', c.id, nunca.indexOf(c.id) >= 0, esc(c.nome)); }).join('') + '</div>' +
          '<label for="pf-com">De preferência junto com</label><select id="pf-com"><option value="">Ninguém</option>' + cols.map(function (c) { return '<option value="' + esc(c.id) + '"' + (g.preferirCom === c.id ? ' selected' : '') + '>' + esc(c.nome) + '</option>'; }).join('') + '</select>' : '') +
        '<div class="gap"></div><button class="g-btn g-btn--primary" style="width:100%" data-x="pfSalvar">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    }).catch(function (e) { U().fecharModal(); toast(msg(e), true); });
  }
  function pfChip(v, t) {
    if (t.getAttribute('data-g') === 'seg') t.parentNode.querySelectorAll('button').forEach(function (b) { b.classList.remove('on'); b.setAttribute('aria-pressed', 'false'); });
    var on = t.getAttribute('data-g') === 'seg' || !t.classList.contains('on');
    t.classList.toggle('on', on); t.setAttribute('aria-pressed', String(on));
  }
  function marcados(g) { return Array.prototype.map.call(document.querySelectorAll('#modal [data-x="pfChip"][data-g="' + g + '"].on'), function (b) { return b.getAttribute('data-v'); }); }
  function pfSalvar() {
    if (!S.perf || S.gravandoPerf) return;
    var dias = marcados('dia').map(Number), per = marcados('per'), max = $('pf-max') ? $('pf-max').value : '';
    if (!dias.length || !per.length) return toast('Deixe pelo menos um dia e um horário.', true);
    var p = { ministerioId: S.perf.mid, funcoes: marcados('fun'), principalId: ($('pf-princ') || {}).value || null, maxMes: max === '' ? null : Number(max), dias: dias.length === 7 ? null : dias,
      periodos: per.length === 3 ? null : per, semanasSeguidas: marcados('seg')[0] !== 'nao', nuncaCom: marcados('nunca'), preferirCom: ($('pf-com') || {}).value || null };
    S.gravandoPerf = true;
    rpc('v39_min_my_profile_save', { p: p }).then(function () { U().fecharModal(); toast('Perfil salvo.'); S.hoje = {}; window.G2_MIN.recarregar(); })
      .catch(function (e) { toast(msg(e), true); }).then(function () { S.gravandoPerf = false; });
  }

  /* ───────── escala dentro do Editar/Ajustar evento (líder) ───────── */
  function blocoEvento(e) {
    var m = U().minAtual();
    if (S.off || !m || m.tipo === 'kids' || m.status !== 'active') return '';
    if (!isLid(m)) return '';
    if (!e || !e.id) return '<div class="sb" style="margin-top:12px">Depois de salvar, o evento reabre para você montar a escala (quem participa e a função).</div>';
    if (e.status === 'cancelled' || e.status === 'completed') return '';
    S.ed = { ev: e, mid: m.id, equipe: null, sujo: false };
    setTimeout(function () { carregarEd(); }, 30);
    return (window.G2_ESCAUTO && G2_ESCAUTO.noEvento ? '<div style="margin-top:14px">' + G2_ESCAUTO.noEvento(m, e) + '</div>' : '') + '<div id="mx-ed"><div class="sb">Carregando escala…</div></div>';
  }
  function carregarEd() {
    var ed = S.ed; if (!ed) return;
    Promise.all([rpc('v39_min_event_staff', { p_ministry_id: ed.mid, p_event_id: ed.ev.id }), rpc('v39_min_unavail_team', { p_ministry_id: ed.mid }), carregarRegras(ed.mid),
      rpc('v39_min_event_extra', { p_ministry_id: ed.mid, p_event_id: ed.ev.id }).catch(function () { return null; })]).then(function (r) {
      ed.info = (r[3] && r[3].info) || {};
      ed.equipe = ((r[0] && r[0].equipe) || []).map(deServidor);
      ed.equipe.forEach(function (x) { if (comPrincipal(ed.mid, x)) ed.sujo = true; });
      S.team[ed.mid] = r[1] || []; pintarEd();
      return lerLocais(ed.mid, ed.ev.id).then(function (l) {
        if (!l || S.ed !== ed) return;
        ed.locais = l.locais; ed.hist = l.historico; ed.pontos = l.pontos;
        ed.equipe.forEach(function (x) { x.localId = l.de[x.pessoaId] || ''; }); pintarEd();
      });
    }).catch(function (e) { var el = $('mx-ed'); if (el) el.innerHTML = '<div class="g-alert g-alert--danger">' + esc(msg(e)) + '</div>'; });
  }
  /* LOCAL-ESCALA-1: local de cada pessoa (ministérios que não são louvor nem Kids). Sem a RPC no banco, a parte some. */
  function ehLouvorM() { var m = U().minAtual(); return !!(m && window.G2_LOUVOR && window.G2_LOUVOR(m)); }
  function lerLocais(mid, eid) {
    if (ehLouvorM()) return Promise.resolve(null);
    return rpc('v39_min_event_spots', { p_ministry_id: mid, p_event_id: eid }).then(function (r) {
      var de = {}; ((r && r.equipe) || []).forEach(function (x) { de[x.pessoaId] = x.localId; });
      var ev = (U().eventos(mid) || []).filter(function (x) { return x.id === eid; })[0], m = U().minAtual();
      var ex = window.G2_REP && G2_REP.dados && ev ? G2_REP.dados(m, ev) : null;
      return { locais: (r && r.locais) || [], historico: (r && r.historico) || [], de: de, pontos: ((ex && ex.pontos) || []).map(function (p) { return p.id; }) };
    }).catch(function () { return null; });
  }
  /* preenche quem está sem local (ou redistribui todos): primeiro o local mais vazio, depois onde a pessoa serviu menos e há mais tempo */
  function sugerirLocais() {
    var ed = S.ed; if (!ed || !ed.equipe) return;
    if (!ed.locais) return toast('Carregando os locais, tente de novo.', true);
    if (!ed.locais.length) return toast('Cadastre os locais na aba Locais deste ministério.', true);
    if (!ed.equipe.length) return toast('Escale as pessoas antes de sugerir os locais.', true);
    var doEvento = ed.locais.filter(function (l) { return (ed.pontos || []).indexOf(l.id) >= 0; }), base = doEvento.length ? doEvento : ed.locais;
    var faltam = ed.equipe.filter(function (x) { return !x.localId; });
    if (!faltam.length) { faltam = ed.equipe.slice(); faltam.forEach(function (x) { x.localId = ''; }); }
    var carga = {}; ed.equipe.forEach(function (x) { if (x.localId) carga[x.localId] = (carga[x.localId] || 0) + 1; });
    var h = {}; (ed.hist || []).forEach(function (r) { h[r.pessoaId + '|' + r.localId] = r; });
    faltam.forEach(function (x) {
      var melhor = base.slice().sort(function (a, b) {
        var ha = h[x.pessoaId + '|' + a.id] || {}, hb = h[x.pessoaId + '|' + b.id] || {};
        var ca = a.pessoas || 1, cb = b.pessoas || 1, na = carga[a.id] || 0, nb = carga[b.id] || 0;   // primeiro os locais que ainda faltam gente
        return (na >= ca) - (nb >= cb) || na / ca - nb / cb || (ha.vezes || 0) - (hb.vezes || 0) || String(ha.ultima || '').localeCompare(String(hb.ultima || ''));
      })[0];
      x.localId = melhor.id; carga[melhor.id] = (carga[melhor.id] || 0) + 1;
    });
    ed.sujo = true; pintarEd(); toast('Locais sugeridos. Ajuste se quiser e salve.');
    var el = $('mx-ed'); if (el) el.scrollIntoView({ block: 'start', behavior: 'smooth' });
  }
  function indisponivel(ed, pessoaId) {
    var k = diaDe(ed.ev.inicio); return (S.team[ed.mid] || []).filter(function (x) { return x.pessoaId === pessoaId && x.dia === k; })[0] || null;
  }
  function opcoesFun(mid, funs, x) {   // só as funções da pessoa; "Voluntário" apenas para quem não tem nenhuma
    var minhas = funsDe(mid, x.pessoaId).filter(function (f) { return funs.some(function (g) { return g.id === f.id; }); });
    var h = minhas.map(function (f) { return '<option value="' + esc(f.id) + '"' + (x.funcaoId === f.id ? ' selected' : '') + '>' + esc(f.nome) + '</option>'; }).join('');
    if (x.funcaoId && !minhas.some(function (f) { return f.id === x.funcaoId; })) h += '<option value="' + esc(x.funcaoId) + '" selected>' + esc(x.funcao) + ' (não cadastrada)</option>';
    if (!minhas.length || !x.funcaoId) h += '<option value=""' + (x.funcaoId ? '' : ' selected') + '>' + esc(x.funcaoId || x.funcao === 'Voluntário' ? 'Voluntário' : x.funcao) + '</option>';
    return h;
  }
  function pintarEd() {
    var ed = S.ed, el = $('mx-ed'); if (!ed || !el || !ed.equipe) return;
    var m = U().minAtual(), mb = U().membros(ed.mid); mb = Array.isArray(mb) ? mb : [];
    var funs = (m.funcoes || []).filter(function (f) { return f.ativo; });
    var usados = {}; ed.equipe.forEach(function (x) { usados[x.pessoaId] = true; });
    var livres = mb.filter(function (p) { return p.status !== 'paused' && p.temLogin && !usados[p.pessoaId]; });
    var h = '<div class="nm" style="margin-bottom:4px">Escala do evento</div><div class="sb" style="margin-bottom:6px">Escolha quem participa e a função. Cada pessoa recebe o aviso e confirma pelo app.</div>';
    h += window.G2_AUTO ? G2_AUTO.marca('min_escala') : '';   // AUTO-TRAVA-1
    h += ed.equipe.length ? '<div class="g-card" style="padding:2px 12px;margin:0 0 8px">' + ed.equipe.map(function (x, i) {
      var st = RESP[x.resposta || 'pending'] || RESP.pending, ind = indisponivel(ed, x.pessoaId);
      return '<div style="padding:8px 0;border-bottom:1px solid var(--ln)"><div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap">' + avatar(x) + '<b>' + esc(x.nome) + '</b>' + (x.rascunho ? pill('rascunho', 'var(--g-muted)') : x.staffId ? pill(st[0], st[1]) : pill('novo', 'var(--pri)')) + '</div>' +
        '<div style="display:flex;gap:6px;margin-top:6px;align-items:center">' + window.G2_FUNICO(x.funcao, true) + '<select data-x-fun="' + i + '" style="flex:1" aria-label="Função de ' + esc(x.nome) + '">' + opcoesFun(ed.mid, funs, x) + '</select>' +
        '<button class="g-btn g-btn--outline g-btn--sm" style="color:var(--g-danger)" data-x="edTirar" data-v="' + i + '">Tirar</button></div>' +
        ((ed.locais || []).length ? '<select data-x-loc="' + i + '" style="width:100%;margin-top:6px" aria-label="Local de ' + esc(x.nome) + '"><option value="">Local: não definido</option>' + ed.locais.map(function (l) { return '<option value="' + esc(l.id) + '"' + (l.id === x.localId ? ' selected' : '') + '>Local: ' + esc(l.nome) + '</option>'; }).join('') + '</select>' : '') +
        (ind ? '<div class="sb" style="color:var(--g-danger);margin-top:4px">Atenção: marcou que não pode neste dia' + (ind.motivo ? ': ' + esc(ind.motivo) : '') + '</div>' : '') +
        (x.resposta === 'declined' && x.motivo ? '<div class="sb">Motivo: ' + esc(x.motivo) + '</div>' : '') +
        (x.staffId && !x.rascunho && x.whatsapp ? '<div style="margin-top:4px"><button class="g-btn g-btn--outline g-btn--sm"' + (x.semResposta24h || x.whatsappEm ? '' : ' data-g2-man="min_escala"') + ' data-x="edWhats" data-v="' + i + '">' + (x.resposta === 'pending' ? 'Lembrar' : 'Avisar') + ' pelo WhatsApp</button></div>' : '') + selosEsc(x) + '</div>';
    }).join('') + '</div>' : '<div class="g-card" style="margin:0 0 8px"><div class="g-empty">Ninguém escalado ainda.</div></div>';
    if ((ed.locais || []).length) {
      var doEv = ed.locais.filter(function (l) { return (ed.pontos || []).indexOf(l.id) >= 0; });
      h += '<div class="g-card" style="padding:10px 12px;margin:0 0 8px"><div class="nm">Pessoas por local</div>' + (doEv.length ? doEv : ed.locais).map(function (l) {
        var n = ed.equipe.filter(function (x) { return x.localId === l.id; }).length, c = l.pessoas || 1;
        return '<div style="display:flex;justify-content:space-between;gap:8px;margin-top:4px"><span class="sb">' + esc(l.nome) + '</span><span class="sb"' + (n < c ? ' style="color:var(--g-warning-ink)"' : '') + '>' + n + ' de ' + c + '</span></div>';
      }).join('') + '</div>';
    }
    h += livres.length ? '<div style="display:flex;gap:6px;align-items:center"><select id="mx-add" style="flex:1"><option value="">+ Escolher pessoa da equipe…</option>' +
      livres.map(function (p) { var ind = indisponivel(ed, p.pessoaId); var nj = ed.equipe.filter(function (x) { return nuncaJunto(x.pessoaId, p.pessoaId); })[0]; return '<option value="' + esc(p.pessoaId) + '"' + (nj ? ' disabled' : '') + '>' + esc(p.nome) + (nj ? ' (nunca junto com ' + esc(nj.nome) + ')' : ind ? ' (indisponível neste dia)' : '') + '</option>'; }).join('') + '</select>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-x="edAdd">Adicionar</button></div>' : '<div class="sb">Todos da equipe com acesso ao app já estão na escala (quem não tem acesso ao app não pode ser escalado).</div>';
    var novos = ed.equipe.filter(function (x) { return !x.staffId || x.rascunho; }).length, ruins = pares(ed.equipe);
    if (ed.equipe.some(function (x) { return x.rascunho; })) h = '<div class="g-alert g-alert--warning">Escala em rascunho: só a liderança vê. Ninguém marcado como rascunho foi avisado.</div>' + h;
    if (ruins.length) h += '<div class="g-alert g-alert--danger">Não podem servir juntos: ' + esc(ruins.join('; ')) + '. Tire um deles para salvar.</div>';
    h += '<div class="gap"></div><div class="nm">Paleta de cores</div>' + (cores(ed.info && ed.info.paleta, ed.info && ed.info.cores) || '<div class="sb">Nenhuma cor definida.</div>') +
      (window.G2_EVX ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" style="margin-top:6px" data-x="edPaleta">' + (ed.info && (ed.info.paleta || (ed.info.cores || []).length) ? 'Mudar as cores' : 'Definir as cores') + '</button>' : '');
    // um botão só, que acompanha o tipo escolhido: rascunho salva sem avisar; publicar avisa
    var pub = ed.tipo === 'publicar';
    h += '<div class="gap"></div>' + (novos
      ? '<div class="nm" style="margin-bottom:4px">Tipo</div><div class="mn-chips" role="group" aria-label="Tipo da escala"><button type="button" data-x="edTipo" data-v="rascunho" class="' + (pub ? '' : 'on') + '" aria-pressed="' + !pub + '">Rascunho</button><button type="button" data-x="edTipo" data-v="publicar" class="' + (pub ? 'on' : '') + '" aria-pressed="' + pub + '">Publicada</button></div>' +
        '<button class="g-btn g-btn--primary" style="width:100%" data-x="edSalvar" data-v="' + (pub ? 'publicar' : 'rascunho') + '">' + (pub ? 'Publicar e avisar (' + novos + ')' : 'Salvar rascunho') + '</button>'
      : '<button class="g-btn g-btn--primary" style="width:100%" data-x="edSalvar" data-v="publicar">Salvar escala</button>') +
      (ed.sujo ? '<div class="sb" style="margin-top:4px;color:var(--g-warning-ink)">Alterações ainda não salvas.</div>' : '');
    el.innerHTML = h;
  }
  function salvarEd(modo) {
    var ed = S.ed; if (!ed || !ed.equipe || S.gravandoEd) return;
    var ruins = pares(ed.equipe); if (ruins.length) return toast('Não podem servir juntos: ' + ruins.join('; ') + '.', true);
    var publicar = modo !== 'rascunho'; S.gravandoEd = true;
    rpc('v39_min_event_staff_set', { p: { ministerioId: ed.mid, eventoId: ed.ev.id, publicar: publicar, equipe: paraGravar(ed.equipe) } }).then(function (r) {
      var locs = ed.equipe.map(function (x) { return { pessoaId: x.pessoaId, localId: x.localId || null }; });
      var novaEq = (r.equipe || []).map(deServidor);
      novaEq.forEach(function (x) { var o = locs.filter(function (l) { return l.pessoaId === x.pessoaId; })[0]; x.localId = (o && o.localId) || ''; });
      ed.equipe = novaEq;
      if (ed.locais) rpc('v39_min_event_spots_set', { p: { ministerioId: ed.mid, eventoId: ed.ev.id, locais: locs } }).then(function () { S.hoje = {}; U().pintar(); }).catch(function (e) { toast('Escala salva, mas os locais não: ' + msg(e), true); });
      var ind = (r.indisponiveis || []).length;
      ed.sujo = false; S.hoje = {}; toast((publicar ? 'Escala salva. A equipe foi avisada.' : 'Rascunho salvo. Ninguém foi avisado.') + (ind ? ' Atenção: ' + ind + ' pessoa(s) marcaram que não podem neste dia.' : ''), !!ind);
      pintarEd(); window.G2_MIN.mudouEscala();
    }).catch(function (e) { toast(msg(e), true); }).then(function () { S.gravandoEd = false; });
  }
  function wa(x, ev) {
    var m = U().minAtual(); if (!x.whatsapp || !ev) return;
    var n = String(x.whatsapp).replace(/\D/g, ''); if (n.length <= 11) n = '55' + n;
    var t = 'Olá, ' + String(x.nome).split(' ')[0] + '! Você está escalado(a) no ' + (m ? m.nome : 'ministério') + ' em ' + diaHora(ev.inicio) + ' (' + x.funcao + '). Confirme pelo app 2Gather em "Minhas escalas". Obrigado!';
    window.open('https://wa.me/' + n + '?text=' + encodeURIComponent(t), '_blank', 'noopener');
    rpc('v39_min_schedule_whatsapp_sent', { p: { staffId: x.staffId } }).catch(function () { /* só registro */ });
  }

  /* ───────── MIN-ESC-5: escolher quem faz uma função, direto da linha da escala ───────── */
  function trocarFuncao(v) {
    var a = String(v || '').split('|'), m = U().minAtual(); if (!m) return;
    var t = { mid: m.id, eid: a[0], pid: a[1], nome: a.slice(2).join('|') };
    var f = (m.funcoes || []).filter(function (x) { return x.nome === t.nome; })[0];
    t.fid = f ? f.id : '';
    var ev = (U().eventos(m.id) || []).filter(function (x) { return x.id === t.eid; })[0];
    Promise.all([rpc('v39_min_event_staff', { p_ministry_id: t.mid, p_event_id: t.eid }), rpc('v39_min_unavail_team', { p_ministry_id: t.mid }), carregarRegras(t.mid)]).then(function (r) {
      t.equipe = (r[0] && r[0].equipe) || []; S.team[t.mid] = r[1] || []; S.troca = t;
      var na = {}; t.equipe.forEach(function (x) { na[x.pessoaId] = x.funcao; });
      var mb = (U().membros(t.mid) || []).filter(function (p) { return p.status !== 'paused' && p.temLogin && p.pessoaId !== t.pid && (!t.fid || (p.funcoes || []).some(function (f) { return f.id === t.fid; })); });
      var atual = t.equipe.filter(function (x) { return x.pessoaId === t.pid; })[0];
      U().modal('<h2 class="g-h2">' + esc(t.nome) + '</h2><div class="sb">' + (atual ? 'Hoje: ' + esc(atual.nome) : 'Sem ninguém escalado') + '</div>' +
        (mb.length ? mb.map(function (p) {
          var ind = ev && indisponivel({ mid: t.mid, ev: ev }, p.pessoaId);
          var nj = t.equipe.filter(function (x) { return x.pessoaId !== t.pid && x.pessoaId !== p.pessoaId && nuncaJunto(x.pessoaId, p.pessoaId); })[0];
          return '<div class="mn-pp"><div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + (nj ? 'Nunca junto com ' + esc(nj.nome) : ind ? 'Indisponível neste dia' : na[p.pessoaId] ? 'Já está em ' + esc(na[p.pessoaId]) + ' (muda para cá)' : 'Disponível') + '</div></div>' +
            (nj ? '' : '<button class="g-btn g-btn--outline g-btn--sm" data-x="trocaPor" data-v="' + esc(p.pessoaId) + '">Escolher</button>') + '</div>';
        }).join('') : '<div class="g-empty">Não há outra pessoa da equipe com acesso ao app e com essa função cadastrada.</div>') +
        (atual ? '<div class="gap"></div><button class="g-btn g-btn--outline" style="width:100%;color:var(--g-danger-ink)" data-x="trocaPor" data-v="">Tirar ' + esc(atual.nome) + ' da escala</button>' : '') +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    }).catch(function (x) { toast(msg(x), true); });
  }
  function trocaPor(pid) {
    var t = S.troca; if (!t || S.gravandoTroca) return; S.gravandoTroca = true;
    var publicar = t.equipe.length > 0 && !t.equipe.some(function (x) { return x.rascunho; });   // escala já publicada segue publicada; senão fica no rascunho
    var equipe = paraGravar(t.equipe.filter(function (x) { return x.pessoaId !== t.pid && x.pessoaId !== pid; }));
    if (pid) equipe.push({ pessoaId: pid, funcaoId: t.fid || null, funcao: t.fid ? null : t.nome });
    rpc('v39_min_event_staff_set', { p: { ministerioId: t.mid, eventoId: t.eid, publicar: publicar, equipe: equipe } }).then(function (r) {
      U().fecharModal(); S.hoje = {};
      toast((publicar ? 'Escala salva.' : 'Rascunho salvo. Publique para avisar a equipe.') + (r && r.indisponiveis && r.indisponiveis.length ? ' Atenção: há quem marcou que não pode neste dia.' : ''), !!(r && r.indisponiveis && r.indisponiveis.length));
      window.G2_MIN.mudouEscala();
    }).catch(function (x) { toast(msg(x), true); }).then(function () { S.gravandoTroca = false; });
  }

  /* ───────── cliques (data-x) ───────── */
  var ACOES = {
    perfil: abrirPerfil, pfChip: pfChip, pfSalvar: pfSalvar,
    edPaleta: function () {
      var ed = S.ed, m = U().minAtual(); if (!ed || !m || !window.G2_EVX) return;
      if (ed.sujo) return toast('Salve a escala antes de mudar as cores.', true);
      G2_EVX.paletaDe(m, ed.ev, function () { abrirEscala(ed.ev.id); });
    },
    trocarFun: trocarFuncao, trocaPor: trocaPor, escalar: abrirEscala,
    hojePublicar: function () {
      var h = S.hojeAtual; if (!h || S.gravandoEd) return;
      carregarRegras(h.mid).then(function () {
        var ruins = pares(h.equipe); if (ruins.length) return toast('Não podem servir juntos: ' + ruins.join('; ') + '. Ajuste a escala antes de publicar.', true);
        S.gravandoEd = true;
        return rpc('v39_min_event_staff_set', { p: { ministerioId: h.mid, eventoId: h.ev.id, publicar: true, equipe: paraGravar(h.equipe) } }).then(function () {
          S.hoje = {}; toast('Escala publicada. A equipe foi avisada.'); window.G2_MIN.mudouEscala();
        }).catch(function (e) { toast(msg(e), true); }).then(function () { S.gravandoEd = false; });
      });
    },
    mes: function (v) { var c = mesAtual(); var d = new Date(c.a, c.m + Number(v), 1); S.mes = { a: d.getFullYear(), m: d.getMonth() }; U().pintar(); },
    modo: function (v) { S.tabMode = v === 'meus' ? 'meus' : 'equipe'; S.sel = null; U().pintar(); },
    motivo: escolherMotivo, confirmarDia: confirmarDia,
    dia: marcarDia,
    diaEq: function (v) { S.sel = S.sel === v ? null : v; U().pintar(); },
    hojeVer: function (v) { S.hojeEv = v; U().pintar(); },
    hojeEquipe: function () { S.hojeEquipe = !S.hojeEquipe; U().pintar(); },
    hojeAtualizar: function () { var a = U().minAtual(); S.hoje = {}; if (window.G2_REP && S.hojeAtual) G2_REP.esquecer(S.hojeAtual.ev.id); if (a) window.G2_MIN.abrir(a.id, 'hoje'); if (window.G2_ESCALA) G2_ESCALA.recarregar(); },
    hojeWhats: function (v) { var h = S.hojeAtual; if (h && h.equipe[Number(v)]) wa(h.equipe[Number(v)], h.ev); },
    hojeExcluir: function () { var h = S.hojeAtual; if (h) window.G2_MIN.excluirEventoDireto(h.mid, h.ev.id, function () { S.hoje = {}; }); },
    edAdd: function () {
      var s = $('mx-add'), ed = S.ed; if (!s || !s.value || !ed) return toast('Escolha a pessoa.', true);
      var mb = (U().membros(ed.mid) || []).filter(function (p) { return p.pessoaId === s.value; })[0]; if (!mb) return;
      var novo = { pessoaId: mb.pessoaId, nome: mb.nome, funcaoId: '', funcao: 'Voluntário', resposta: null, staffId: null }; comPrincipal(ed.mid, novo);
      ed.equipe.push(novo); ed.sujo = true; pintarEd();
    },
    edTirar: function (v) { var ed = S.ed; if (!ed) return; ed.equipe.splice(Number(v), 1); ed.sujo = true; pintarEd(); },
    edSalvar: salvarEd,
    edTipo: function (v) { if (S.ed) { S.ed.tipo = v; pintarEd(); } },
    edWhats: function (v) { var ed = S.ed; if (ed && ed.equipe[Number(v)]) wa(ed.equipe[Number(v)], ed.ev); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest('[data-x]'); if (!t) return;
    if (!t.closest('#g2min') && !t.closest('#modal')) return;
    var a = t.getAttribute('data-x'); if (!ACOES[a]) return;
    ev.preventDefault(); ev.stopPropagation();
    try { ACOES[a](t.getAttribute('data-v'), t); } catch (e) { console.warn('[2Gather] min-escala', e); toast('Não foi possível concluir.', true); }
  });
  document.addEventListener('change', function (ev) {
    var t = ev.target; 
    var j = t && t.getAttribute && t.getAttribute('data-x-loc');
    if (j != null && S.ed && S.ed.equipe) { var y = S.ed.equipe[Number(j)]; if (y) { y.localId = t.value; S.ed.sujo = true; pintarEd(); } return; }
    var i = t && t.getAttribute && t.getAttribute('data-x-fun'); if (i == null || !S.ed || !S.ed.equipe) return;
    var x = S.ed.equipe[Number(i)]; if (!x) return;
    x.funcaoId = t.value; x.funcao = t.value ? t.options[t.selectedIndex].textContent : 'Voluntário'; S.ed.sujo = true; pintarEd();
  });

  window.G2_MINESC = { versao: VERSAO, sugerirLocais: sugerirLocais, abrirEscala: abrirEscala, trocarFuncao: trocarFuncao, ativo: function () { return !S.off; }, tela: telaIndisp, hoje: telaHoje, minha: minha, diasDe: diasDe, blocoEvento: blocoEvento, limparHoje: function () { S.hoje = {}; },
    limpar: function () { S.un = {}; S.team = {}; S.pedindoTeam = false; S.hoje = {}; S.hojeEv = null; S.hojeAtual = null; S.ed = null; } };
  console.info('[2Gather] ministérios ' + VERSAO);
})();
