/* 2Gather v39 · LOCAIS-1 (CAL-1B) — Locais da igreja, "Quem vê" e aprovação dos eventos de ministério para a igreja toda.
   Banco (CAL_1B, aplicado em 08/12/2026): app.v39_locais, v39_local_salvar, v39_local_situacao, v39_local_livre,
   v39_kids_sala_local, v39_cal_aprovacoes, v39_cal_decidir, v39_cal_eventos_ministerios. Quem pode o quê vem do banco
   (worship.locations.manage, worship.events.approve); a tela só esconde o que o banco recusaria.
   O choque de local é BLOQUEADO pelo banco (mensagem em details.message); aqui só se avisa antes de salvar.
   API: G2_LOC.carregar(forcar) · G2_LOC.select(id, localId, nomeAtual) · G2_LOC.vigiar(cfg) · G2_LOC.msg(erro)
        G2_LOC.tela() · G2_LOC.cartaoConfig() · G2_LOC.botaoCultos() · G2_LOC.bannerAprovacoes() · G2_LOC.aprovacoes()
        G2_LOC.selectVis(id, valor) · G2_LOC.seloAprovacao(e) · G2_LOC.gravarSalaKids(salaId, localAntes, localDepois)
   Carregar DEPOIS do app.js. Diagnóstico no Console: G2_LOC.versao, G2_LOC._s */
(function () {
  'use strict';
  var VERSAO = 'LOCAIS-2';   // LOCAIS-2 (AGENDA-PERIODO-1): evento de varios dias nao usa a conferencia do dia; o banco confere o periodo ao salvar. Antes: LOCAIS-1
  if (window.G2_LOC) return;
  var L = window.G2_LOC = { versao: VERSAO };
  var S = L._s = { igreja: null, dados: null, prom: null, semServidor: false, aprov: null, aprovProm: null, podeAprovar: false, chk: null, chkT: null, chkSeq: 0 };

  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || {}; }
  function cfg() { var g = G(); try { return (g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function igrejaId() {
    var V = window.G2_V39 || {};
    if (V.churchContext && typeof V.churchContext.ensure === 'function') { try { var c = V.churchContext.ensure(); if (uuid(c)) return c; } catch (e) { /* segue */ } }
    var u = cfg().usuario || {}; return uuid(u.igrejaId) ? u.igrejaId : null;
  }
  function v39() { return cfg().token === 'supabase-v39'; }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () {
      if (!V.client) throw new Error('Sem conexão com o servidor.');
      var b = V.client.schema('app'); args = args || {}; if (!('p_church_id' in args)) args.p_church_id = igrejaId();
      return (b.__rpcOriginal || b.rpc).call(b, nome, args);
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function toast(m, erro) { var g = window.__gc; if (g && g.toast) g.toast(m, erro ? 6000 : 2800); }   // MSG-TELAS-2: window.toast era o elemento #toast, e o aviso se perdia
  function modal(h) { var g = G(); if (g.abrirModal) g.abrirModal(h); }
  function fechar() { var g = G(); if (g.fechar) g.fechar(); }
  function repintar() { var g = G(); try { if (g.render) g.render(); } catch (e) { /* tela sem render */ } }
  function semFuncao(e) { return /PGRST202|find the function|does not exist|Could not find/i.test(String((e && (e.message || e.details || e.code)) || '')); }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function hm(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : pad(d.getHours()) + ':' + pad(d.getMinutes()); }
  function dataBr(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }); }

  /* Mensagens: o banco manda o código em message e o texto em details ({code, message, detail}) */
  var MSG = {
    ACCESS_DENIED: 'Sem acesso ativo a esta igreja.', PERMISSION_DENIED: 'Você não tem permissão para esta ação.',
    LOCATION_NAME_REQUIRED: 'Informe o nome do local.', LOCATION_DUPLICATE: 'Já existe um local ativo com este nome.',
    LOCATION_INVALID: 'O local escolhido não existe mais ou está inativo. Escolha outro.', LOCATION_NOT_FOUND: 'Local não encontrado.',
    REASON_REQUIRED: 'Informe o motivo (pelo menos 3 letras).', EVENT_NOT_PENDING: 'Este evento não está mais aguardando aprovação.',
    VISIBILITY_INVALID: 'Escolha quem vê o evento.'
  };
  L.msg = function (e) {
    var det = e && e.details, txt = '';
    if (det) { try { var d = typeof det === 'string' ? JSON.parse(det) : det; txt = (d && d.message) || ''; } catch (x) { txt = ''; } }
    var cod = String((e && (e.message || e.code)) || e || '');
    if (txt && txt !== cod && !/^[A-Z_]+$/.test(txt)) {   // texto do banco (sem acento em alguns); o do choque já vem pronto
      if (/^LOCATION_CONFLICT/.test(cod)) return txt;
    }
    for (var k in MSG) if (cod.indexOf(k) === 0) return MSG[k];
    if (txt) return txt;
    if (semFuncao(e)) return 'O servidor ainda não tem os Locais (CAL_1B).';
    if (/Failed to fetch|NetworkError/i.test(cod)) return 'Sem conexão. Tente novamente.';
    return cod || 'Não foi possível concluir. Tente novamente.';
  };

  /* ── leitura dos locais (uma vez por igreja) ── */
  function reset() { var ig = igrejaId(); if (S.igreja !== ig) { S.igreja = ig; S.dados = null; S.prom = null; S.aprov = null; S.aprovProm = null; S.podeAprovar = false; } }
  L.carregar = function (forcar) {
    reset();
    if (!v39() || !S.igreja) return Promise.resolve({ podeGerir: false, locais: [] });
    if (forcar) { S.dados = null; S.prom = null; }
    if (S.dados) return Promise.resolve(S.dados);
    if (S.prom) return S.prom;
    S.prom = rpc('v39_locais', {}).then(function (r) { S.dados = r || { podeGerir: false, locais: [] }; S.semServidor = false; return S.dados; })
      .catch(function (e) { S.semServidor = semFuncao(e); S.dados = { podeGerir: false, locais: [], erro: L.msg(e) }; return S.dados; })
      .then(function (d) { S.prom = null; preencherSelects(); return d; });
    return S.prom;
  };
  L.ativos = function () { return ((S.dados && S.dados.locais) || []).filter(function (l) { return l.status === 'active'; }); };
  L.podeGerir = function () { return !!(S.dados && S.dados.podeGerir); };
  L.disponivel = function () { return v39() && !S.semServidor; };

  /* ── campo Local nos formulários ── */
  function opcoes(localId, nomeAtual) {
    var l = L.ativos(), tem = !localId || l.some(function (x) { return x.id === localId; });
    var h = '<option value="">— sem local cadastrado —</option>' + l.map(function (x) {
      return '<option value="' + esc(x.id) + '"' + (x.id === localId ? ' selected' : '') + '>' + esc(x.nome) + (x.capacidade ? ' · ' + x.capacidade + ' lugares' : '') + '</option>'; }).join('');
    if (!tem) h += '<option value="' + esc(localId) + '" selected>' + esc(nomeAtual || 'Local atual') + ' (inativo)</option>';
    return h;
  }
  function preencherSelects() {
    var els = document.querySelectorAll('select[data-loc-sel]');
    for (var i = 0; i < els.length; i++) { var s = els[i]; if (s.getAttribute('data-loc-ok')) continue;
      s.innerHTML = opcoes(s.getAttribute('data-loc-id') || '', s.getAttribute('data-loc-nome') || ''); s.disabled = false; s.setAttribute('data-loc-ok', '1');
      var ajuda = $(s.id + '-ajuda'); if (ajuda) ajuda.innerHTML = ajudaTxt(); }
    checar();
  }
  function ajudaTxt() {
    if (S.dados && S.dados.erro) return esc(S.dados.erro);
    if (!L.ativos().length) return L.podeGerir() ? 'Nenhum local cadastrado. <a href="#" data-loc="tela">Cadastrar locais</a>' : 'A igreja ainda não cadastrou locais.';
    return 'O mesmo local não pode ser reservado em horários que se sobrepõem.' + (L.podeGerir() ? ' <a href="#" data-loc="tela">Locais</a>' : '');
  }
  /* devolve o HTML do campo; sem o CAL_1B no banco devolve '' (o formulário fica como antes) */
  L.select = function (id, localId, nomeAtual, rotulo) {
    if (!L.disponivel()) return '';
    var pronto = !!S.dados; if (!pronto) L.carregar();
    return '<label for="' + esc(id) + '">' + esc(rotulo || 'Local') + '</label><select id="' + esc(id) + '" data-loc-sel="1" data-loc-id="' + esc(localId || '') + '" data-loc-nome="' + esc(nomeAtual || '') + '"' +
      (pronto ? ' data-loc-ok="1"' : ' disabled') + '>' + (pronto ? opcoes(localId || '', nomeAtual) : '<option value="' + esc(localId || '') + '">Carregando locais…</option>') + '</select>' +
      '<div id="' + esc(id) + '-info" class="g-help" role="status" aria-live="polite" style="margin-top:4px"></div>' +
      '<div id="' + esc(id) + '-ajuda" class="g-muted" style="font-size:11px;margin-top:2px;line-height:1.4">' + (pronto ? ajudaTxt() : '') + '</div>';
  };
  L.valor = function (id) { var s = $(id); return s && s.getAttribute('data-loc-sel') ? s.value : undefined; };   // undefined = campo não existe (não mexe no local)
  L.nome = function (localId) { var l = ((S.dados && S.dados.locais) || []).filter(function (x) { return x.id === localId; })[0]; return l ? l.nome : ''; };

  /* aviso antes de salvar: { sel, data, ini, fim, evento, culto, texto } (ids dos campos; evento/culto = ids no banco) */
  L.vigiar = function (c) { S.chk = c || null; setTimeout(checar, 0); };
  function val(id) { var el = id && $(id); return el ? String(el.value || '').trim() : ''; }
  /* LOC-2: com local do cadastro escolhido, a descrição só repetiria o nome: fica escondida (e segue sendo gravada). Texto diferente continua à vista. */
  function descricao(c) {
    var tx = c.texto && $(c.texto), s = $(c.sel); if (!tx || !s) return;
    var v = s.value, n = uuid(v) ? (L.nome(v) || s.getAttribute('data-loc-nome') || '') : '';
    var repete = !!n && (!tx.value.trim() || tx.value.trim() === n), r = tx.previousElementSibling;
    if (repete && !tx.value.trim()) tx.value = n;
    tx.hidden = repete; tx.style.display = repete ? 'none' : '';
    if (r && r.tagName === 'LABEL') r.style.display = repete ? 'none' : '';
  }
  function checar() {
    var c = S.chk; if (!c) return;
    var info = $(c.sel + '-info'); if (!info) { S.chk = null; return; }
    descricao(c);
    var loc = val(c.sel), dt = c.dataFixa || val(c.data);
    if (!loc || !dt || !uuid(loc)) { info.innerHTML = ''; return; }
    var dtFim = c.dataFim ? val(c.dataFim) : '';   // AGENDA-PERIODO-1: período de vários dias, a conferência do dia não serve; o banco confere o período todo ao salvar
    if (dtFim && dtFim > dt) { ++S.chkSeq; info.innerHTML = '<span class="g-muted">Evento de vários dias: o local é conferido para o período todo ao salvar.</span>'; return; }
    var ini = c.iniFixo != null ? c.iniFixo : val(c.ini), fim = c.fimFixo != null ? c.fimFixo : val(c.fim), seq = ++S.chkSeq;
    if (ini && fim && fim < ini) fim = '';   // termina depois da meia-noite: confere até o fim do dia
    info.innerHTML = '<span class="g-muted">Conferindo o local…</span>';
    rpc('v39_local_livre', { p_local_id: loc, p_data: dt, p_ini: ini || null, p_fim: fim || null, p_evento_id: uuid(c.evento) ? c.evento : null, p_culto_id: uuid(c.culto) ? c.culto : null })
      .then(function (r) {
        if (seq !== S.chkSeq || !$(c.sel + '-info')) return;
        if (r && r.livre) { info.innerHTML = '<span style="color:var(--g-success);font-weight:700">✓ Livre neste horário' + (fim ? '' : ' (sem término, a reserva vai até o fim do dia)') + '</span>'; return; }
        info.innerHTML = '<span style="color:var(--g-danger);font-weight:700">Ocupado neste horário — o banco não deixa salvar:</span><br>' + ((r && r.conflitos) || []).map(function (x) {
          return esc(hm(x.inicio) + '–' + hm(x.fim) + ' · ' + (x.calendario || '') + (x.origem === 'kids' ? ' · sala ' + (x.sala || 'do Kids') : '') + ': ' + (x.titulo || '')); }).join('<br>');
      }).catch(function (e) { if (seq === S.chkSeq && $(c.sel + '-info')) info.innerHTML = '<span class="g-muted">' + esc(L.msg(e)) + '</span>'; });
  }
  document.addEventListener('change', function (ev) {
    var t = ev.target; if (!t || !t.id) return;
    if (t.getAttribute && t.getAttribute('data-loc-sel')) {   // texto livre do local acompanha o local escolhido
      var tx = S.chk && S.chk.texto && $(S.chk.texto);
      if (tx) { var ant = tx.getAttribute('data-loc-ult') || t.getAttribute('data-loc-nome') || ''; if (!tx.value.trim() || tx.value.trim() === ant) { var n = L.nome(t.value); tx.value = n; tx.setAttribute('data-loc-ult', n); } }
    }
    var c = S.chk; if (!c) return;
    if ([c.sel, c.data, c.ini, c.fim].indexOf(t.id) >= 0) { clearTimeout(S.chkT); S.chkT = setTimeout(checar, 250); }
  });

  /* ── Quem vê (eventos de ministério) ── */
  var VIS = [['ministry', 'Só o ministério'], ['leadership', 'Liderança da igreja'], ['church', 'Igreja toda (precisa de aprovação)']];
  L.selectVis = function (id, valor) {
    if (!L.disponivel()) return '';
    valor = valor || 'ministry';
    return '<label for="' + esc(id) + '">Quem vê</label><select id="' + esc(id) + '">' + VIS.map(function (o) { return '<option value="' + o[0] + '"' + (o[0] === valor ? ' selected' : '') + '>' + o[1] + '</option>'; }).join('') + '</select>' +
      '<div class="g-muted" style="font-size:11px;margin-top:2px;line-height:1.4">Igreja toda: a secretaria ou o pastor aprova; enquanto isso o local já fica reservado. Mudar data, horário ou local de um evento aprovado pede nova aprovação.</div>';
  };
  L.seloAprovacao = function (e) {
    if (!e) return '';
    var vis = e.visibilidade === 'church' ? 'Igreja toda' : e.visibilidade === 'leadership' ? 'Liderança' : '';
    if (!vis) return '';
    var ap = e.aprovacao === 'pending' ? ' · aguardando aprovação' : e.aprovacao === 'rejected' ? ' · recusado' : e.aprovacao === 'approved' ? ' · aprovado' : '';
    var cls = e.aprovacao === 'pending' ? 'g-badge--warning' : e.aprovacao === 'rejected' ? 'g-badge--danger' : 'g-badge--neutral';
    return '<span class="g-badge ' + cls + '" style="margin-top:4px">' + esc(vis + ap) + '</span>' +
      (e.aprovacao === 'rejected' && e.motivoAprovacao ? '<div class="sb" style="margin-top:2px">Motivo da recusa: ' + esc(e.motivoAprovacao) + '</div>' : '');
  };

  /* ── tela Locais ── */
  L.cartaoConfig = function () {
    if (!L.disponivel()) return '';
    return '<div class="g-card"><h3>Locais</h3><div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin-bottom:8px">Salas e espaços da igreja usados nos cultos e eventos. ' +
      'O mesmo local não pode ser reservado em horários que se sobrepõem; quem tenta reservar vê quem já está usando.</div>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-loc="tela">Abrir locais</button></div>';
  };
  L.botaoCultos = function () {
    if (!L.disponivel()) return '';
    if (!S.dados) { L.carregar().then(function (d) { if (d && d.podeGerir) repintar(); }); return ''; }
    return L.podeGerir() ? '<button type="button" class="g-btn g-btn--outline" data-loc="tela">Locais</button>' : '';
  };
  L.tela = function () {
    modal('<h2 class="g-h2">Locais</h2><div id="loc-corpo"><div class="g-empty">Carregando…</div></div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    L.carregar(true).then(pintarTela);
  };
  function pintarTela() {
    var el = $('loc-corpo'); if (!el) return;
    var d = S.dados || {}, l = d.locais || [], g = !!d.podeGerir;
    if (d.erro) { el.innerHTML = '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>'; return; }
    el.innerHTML = (g ? '<button class="g-btn g-btn--primary" data-loc="novo">+ Novo local</button><div class="gap"></div>' : '<div class="g-muted" style="font-size:12px;margin-bottom:8px">Só a secretaria, o pastor e o master cadastram locais.</div>') +
      (l.length ? '<div class="g-card" style="padding:4px 14px">' + l.map(function (x) {
        var at = x.status === 'active';
        return '<div class="row" style="align-items:flex-start;' + (at ? '' : 'opacity:.65') + '"><div class="info"><div class="nm">' + esc(x.nome) + (at ? '' : ' <span class="g-badge g-badge--neutral">inativo</span>') + '</div>' +
          '<div class="sb">' + [x.capacidade ? x.capacidade + ' lugares' : '', x.reservasFuturas ? x.reservasFuturas + ' reserva(s) futura(s)' : 'sem reservas futuras', x.salasKids ? x.salasKids + ' sala(s) do Kids' : ''].filter(Boolean).join(' · ') + '</div>' +
          (x.obs ? '<div class="sb">' + esc(x.obs) + '</div>' : '') + (!at && x.motivo ? '<div class="sb">Motivo: ' + esc(x.motivo) + '</div>' : '') + '</div>' +
          (g ? '<div style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end">' + (at ? '<button class="g-btn g-btn--outline g-btn--sm" data-loc="editar" data-v="' + esc(x.id) + '">Editar</button>' +
            '<button class="g-btn g-btn--outline g-btn--sm" data-loc="inativar" data-v="' + esc(x.id) + '">Inativar</button>' : '<button class="g-btn g-btn--outline g-btn--sm" data-loc="reativar" data-v="' + esc(x.id) + '">Reativar</button>') + '</div>' : '') + '</div>';
      }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhum local cadastrado.</div></div>');
  }
  function formLocal(x) {
    x = x || {};
    modal('<h2 class="g-h2">' + (x.id ? 'Editar local' : 'Novo local') + '</h2>' +
      '<label for="loc-nome">Nome *</label><input id="loc-nome" maxlength="80" value="' + esc(x.nome) + '" placeholder="Ex.: Templo, Sala 2, Sala Kids">' +
      '<label for="loc-cap">Capacidade (lugares)</label><input id="loc-cap" type="number" min="1" inputmode="numeric" value="' + esc(x.capacidade == null ? '' : x.capacidade) + '">' +
      '<label for="loc-obs">Observação</label><textarea id="loc-obs" rows="2" maxlength="500">' + esc(x.obs) + '</textarea>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-loc="salvar" data-v="' + esc(x.id || '') + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-loc="tela">Voltar</button>');
  }
  function salvarLocal(id) {
    var nome = val('loc-nome'), cap = val('loc-cap'), obs = val('loc-obs');
    if (!nome) return toast('Informe o nome do local.', true);
    if (cap && !(+cap > 0)) return toast('Capacidade deve ser maior que zero.', true);
    rpc('v39_local_salvar', { p: { id: id || null, nome: nome, capacidade: cap || null, obs: obs || null } })
      .then(function () { toast('Local salvo ✓'); L.tela(); }).catch(function (e) { toast(L.msg(e), true); });
  }
  function situacao(id, st) {
    var x = ((S.dados && S.dados.locais) || []).filter(function (l) { return l.id === id; })[0]; if (!x) return;
    var vai = function (motivo) { rpc('v39_local_situacao', { p_id: id, p_status: st, p_motivo: motivo || null }).then(function () { toast(st === 'inactive' ? 'Local inativado' : 'Local reativado ✓'); L.tela(); }).catch(function (e) { toast(L.msg(e), true); }); };
    if (st === 'active') return vai(null);
    if (typeof window.gPedirTexto !== 'function') return toast('Atualize o app para inativar.', true);
    window.gPedirTexto({ titulo: 'Inativar ' + x.nome, texto: 'Motivo (fica registrado):', ok: 'Inativar', erro: function (v) { return String(v || '').trim().length < 3 ? 'Informe o motivo com pelo menos 3 letras.' : ''; } })
      .then(function (m) { if (m != null) vai(String(m).trim()); });
  }

  /* ── aprovação (secretaria, pastor, master: worship.events.approve no banco) ── */
  L.carregarAprovacoes = function (forcar) {
    reset();
    if (!L.disponivel() || !S.igreja) return Promise.resolve(null);
    if (forcar) { S.aprov = null; S.aprovProm = null; }
    if (S.aprov) return Promise.resolve(S.aprov);
    if (S.aprovProm) return S.aprovProm;
    S.aprovProm = rpc('v39_cal_aprovacoes', {}).then(function (r) { S.podeAprovar = true; S.aprov = Array.isArray(r) ? r : []; return S.aprov; })
      .catch(function () { S.podeAprovar = false; S.aprov = []; return S.aprov; })   // sem a função: não mostra a fila (o banco recusa igual)
      .then(function (r) { S.aprovProm = null; return r; });
    return S.aprovProm;
  };
  L.bannerAprovacoes = function () {
    if (!L.disponivel()) return '';
    if (!S.aprov && !S.aprovProm) L.carregarAprovacoes().then(function () { if (S.podeAprovar && S.aprov.length) repintar(); });
    if (!S.podeAprovar || !S.aprov || !S.aprov.length) return '';
    return '<div class="g-alert g-alert--warning" role="button" tabindex="0" data-loc="aprovacoes"><b>' + S.aprov.length + ' evento(s) de ministério para a igreja toda aguardando aprovação.</b> Toque para ver.</div>';
  };
  L.aprovacoes = function () {
    modal('<h2 class="g-h2">Eventos aguardando aprovação</h2><div id="loc-aprov"><div class="g-empty">Carregando…</div></div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    L.carregarAprovacoes(true).then(function (l) {
      var el = $('loc-aprov'); if (!el) return;
      if (!S.podeAprovar) { el.innerHTML = '<div class="g-alert g-alert--danger">Você não tem permissão para aprovar eventos.</div>'; return; }
      el.innerHTML = l.length ? l.map(function (e) {
        return '<div class="g-card" style="padding:12px 14px;margin-bottom:8px"><div class="g-eyebrow">' + esc(String(e.ministerio || '').toUpperCase()) + ' · ' + esc(dataBr(e.inicio)) + ' · ' + esc(hm(e.inicio)) + (e.fim ? '–' + esc(hm(e.fim)) : '') + '</div>' +
          '<div style="font-weight:800;margin:2px 0">' + esc(e.nome) + '</div>' +
          '<div class="sb">' + esc(e.localNome || e.local || 'sem local') + (e.pedidoPor ? ' · pedido por ' + esc(e.pedidoPor) : '') + '</div>' + (e.obs ? '<div class="sb">' + esc(e.obs) + '</div>' : '') +
          '<div style="display:flex;gap:8px;margin-top:10px"><button class="g-btn g-btn--primary g-btn--sm" data-loc="aprovar" data-v="' + esc(e.id) + '">Aprovar</button>' +
          '<button class="g-btn g-btn--outline g-btn--sm" data-loc="recusar" data-v="' + esc(e.id) + '">Recusar</button></div></div>';
      }).join('') : '<div class="g-card"><div class="g-empty">Nenhum evento aguardando aprovação.</div></div>';
    });
  };
  function decidir(id, dec, motivo) {
    rpc('v39_cal_decidir', { p_evento_id: id, p_decisao: dec, p_motivo: motivo || null })
      .then(function () { toast(dec === 'aprovar' ? 'Evento aprovado ✓' : 'Evento recusado'); if (L.onMudou) try { L.onMudou(); } catch (x) { /* segue */ } L.aprovacoes(); repintar(); })
      .catch(function (e) { toast(L.msg(e), true); });
  }

  /* ── sala do Kids ligada a um local (mesma regra do salvar sala: ministries.schedules.manage do Kids) ── */
  L.gravarSalaKids = function (salaId, antes, depois) {
    if (depois === undefined || !uuid(salaId) || String(antes || '') === String(depois || '')) return Promise.resolve(false);
    return rpc('v39_kids_sala_local', { p_sala_id: salaId, p_local_id: depois || null }).then(function () { L.carregar(true); return true; });
  };

  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-loc]'); if (!t) return;
    var a = t.getAttribute('data-loc'), v = t.getAttribute('data-v');
    var acoes = {
      tela: function () { L.tela(); }, novo: function () { formLocal(null); }, salvar: function () { salvarLocal(v); },
      editar: function () { formLocal(((S.dados && S.dados.locais) || []).filter(function (x) { return x.id === v; })[0]); },
      inativar: function () { situacao(v, 'inactive'); }, reativar: function () { situacao(v, 'active'); },
      aprovacoes: function () { L.aprovacoes(); }, aprovar: function () { decidir(v, 'aprovar'); },
      recusar: function () {
        if (typeof window.gPedirTexto !== 'function') return toast('Atualize o app para recusar.', true);
        window.gPedirTexto({ titulo: 'Recusar evento', texto: 'Motivo da recusa (o ministério vê):', ok: 'Recusar', erro: function (x) { return String(x || '').trim().length < 3 ? 'Informe o motivo com pelo menos 3 letras.' : ''; } })
          .then(function (m) { if (m != null) decidir(v, 'recusar', String(m).trim()); });
      }
    };
    if (!acoes[a]) return;
    ev.preventDefault(); ev.stopPropagation();
    try { acoes[a](); } catch (e) { console.warn('[2Gather] locais', e); toast('Não foi possível concluir.', true); }
  });
  document.addEventListener('keydown', function (ev) {
    if (ev.key !== 'Enter' && ev.key !== ' ') return;
    var t = ev.target; if (t && t.getAttribute && t.getAttribute('data-loc') === 'aprovacoes' && t.tagName !== 'BUTTON') { ev.preventDefault(); t.click(); }
  });

  try { console.info('[2Gather] locais ' + VERSAO); } catch (e) { /* sem console */ }
})();
