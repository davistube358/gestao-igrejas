/* GAB-2: Gabinete, agenda pastoral própria (sql/GAB_1; especificação seções 5.2, 5.5 e 5.6).
   O Gabinete só aparece depois que v39_gab_access informa a virada da igreja; antes disso o Instituto segue como era.
   Quem vê o quê é decidido pelo banco (app.v39_gab_*): o que não é permitido não chega ao aparelho.
   Dados só na memória (nada é guardado no aparelho). Carregar DEPOIS do app.js e do app_v39_instituto.js. */
(function () {
  'use strict';
  if (window.G2_GAB) return;
  var P = window.G2_GAB = { versao: 'GAB-7' };
  console.info('[2Gather] gabinete ' + P.versao);

  var DIAS = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];
  var ST = { scheduled: ['warning', 'agendado'], confirmed: ['success', 'confirmado'], completed: ['success', 'atendido ✓'], no_show: ['danger', 'faltou'], cancelled: ['neutral', 'cancelado'] };
  /* os três primeiros são os campos da anotação pastoral; os demais só aparecem quando a anotação migrada já os tem (nada se perde ao salvar) */
  var CAMPOS = [['queixa', 'Assunto', 2, true], ['exame', 'Anotações do atendimento', 5, true], ['conduta', 'Encaminhamentos / próximos passos', 3, true],
    ['anamnese', 'Anamnese', 3], ['avaliacao', 'Avaliação', 2], ['receita', 'Receita / prescrição', 3], ['comentarios', 'Comentários e observações', 2]];
  var ERROS = {
    GAB_NOT_LIVE: 'A agenda do Gabinete ainda não está ativa nesta igreja.', GAB_PASTOR_REQUIRED: 'Só quem tem o nível Pastor tem agenda pastoral. Para ter a sua, peça esse nível ao administrador.',
    GAB_NO_HOURS: 'O pastor ainda não informou os horários.', SLOT_BLOCKED: 'Horário indisponível.', SLOT_TAKEN: 'Este horário já está ocupado.',
    SLOT_OUTSIDE_HOURS: 'Horário fora da agenda do pastor.', DATE_IN_PAST: 'Esse dia e horário já passaram.', CONSENT_REQUIRED: 'Confirme a autorização de uso dos dados (LGPD).',
    CONSENT_REPRESENTATIVE_REQUIRED: 'Menor de 18 anos: informe o nome do responsável que autorizou.', PERSON_NOT_FOUND: 'Pessoa não encontrada nesta igreja.',
    PERSON_CPF_INVALID: 'CPF inválido.', PERSON_CREATE_CONFLICT: 'Não foi possível concluir o cadastro. Procure a secretaria.', PERSON_INVALID_FIELD: 'Data de nascimento inválida.',
    PERSON_REQUIRED_FIELD: 'Informe o nome completo.', REASON_REQUIRED: 'Informe o motivo do cancelamento (mín. 3 letras).', APPOINTMENT_CLOSED: 'Este atendimento já foi cancelado ou remarcado.',
    APPOINTMENT_NOT_FOUND: 'Atendimento não encontrado.', AGENDA_HOURS_INVALID: 'Confira os horários: início antes do fim.', AGENDA_TITLE_REQUIRED: 'Informe o título da agenda.',
    GAB_AGENDA_HAS_APPOINTMENTS: 'Há atendimentos pendentes nesta agenda. Cancele ou remarque antes de excluir.', GAB_EXCLUSION_PENDING: 'A exclusão desta agenda já foi pedida.', GAB_REASON_REQUIRED: 'Informe o motivo (mín. 3 letras).',
    GAB_AGENDA_DUPLICATE: 'Você já tem uma agenda ativa.', GAB_AGENDA_NOT_FOUND: 'Agenda não encontrada ou inativa.', AVAILABILITY_INVALID: 'Confira o período e o horário (não pode ser no passado).',
    RECORD_TOO_LONG: 'Cada campo aceita até 6000 caracteres.', PHOTO_REPOSITORY_MISSING: 'Repositório de fotos indisponível.', PERMISSION_DENIED: 'Seu perfil não permite esta ação.', ACCESS_DENIED: 'Sem acesso ativo a esta igreja.'
  };

  function novo(chave) { return { chave: chave, acc: null, accEm: 0, accLendo: false, d: null, em: 0, lendo: false, erro: '', de: '', ate: '', agenda: '', ini: '', dia: '', aba: 'semana', fotos: {}, fl: null, pr: null,
    vista: '', periodo: 'mes', pn: null, pnEm: 0, pnLendo: false, pnErro: '', pnFalta: false, pd: null, pdEm: 0, pdLendo: false, pdErro: '' }; }
  var VIS = {};   // GAB-4: visitantes de Relatórios, por período
  var S = novo('');

  function G() { return window.__gc || null; }
  function cfg() { var g = G(); return g ? g.cfg() : {}; }
  function uuid(v) { return /^[0-9a-f]{8}-[0-9a-f-]{27}$/i.test(String(v || '')); }
  function igrejaId() { var u = cfg().usuario || {}; return cfg().token === 'supabase-v39' && uuid(u.igrejaId) ? u.igrejaId : null; }
  function igrejaNome() { var g = G(); return (g && g.igreja && g.igreja()) || '2Gather'; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function toast(m, erro) { var g = G(); if (g && g.gMsg) return g.gMsg(m, erro); if (g && g.toast) g.toast(m, erro ? 6000 : 2800); }
  function modal(h) { var g = G(); if (g) g.abrirModal(h); }
  function fechar() { var g = G(); if (g) g.fechar(); }
  function $(id) { return document.getElementById(id); }
  function val(id) { var e = $(id); return e ? e.value.trim() : ''; }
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
    var t = String((e && (e.message || '')) + ' ' + ((e && e.details) || '')), k;
    for (k in ERROS) if (new RegExp('\\b' + k + '\\b').test(t)) return ERROS[k];
    /* GAB-5C: banco fora do ar por instantes ou sem sinal: aviso em português */
    if (/PGRST00[0-3]|Could not query the database|Failed to fetch|NetworkError|Load failed|SEM_RESPOSTA/i.test(t + ' ' + ((e && e.code) || ''))) return 'O servidor não respondeu. Tente de novo em instantes.';
    var d = e && e.details; if (d) { try { var j = JSON.parse(d); if (j && j.message) return j.message; } catch (x) { /* texto puro */ } }
    return (e && e.message) || 'Não foi possível concluir.';
  }
  function falha(e) { toast(msg(e), true); }
  /* GAB-5C: leitura que não volta vira erro com "Tentar de novo" (não usar em gravação) */
  function comPrazo(pr) { return Promise.race([pr, new Promise(function (ok, nao) { setTimeout(function () { nao(new Error('SEM_RESPOSTA')); }, 20000); })]); }

  /* ───── datas ───── */
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function iso(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function pd(s) { var p = String(s || '').split('-'); return new Date(+p[0], +p[1] - 1, +p[2]); }
  function soma(s, n) { var d = pd(s); d.setDate(d.getDate() + n); return iso(d); }
  function semanaDe(s) { return soma(s, -pd(s).getDay()); }
  function br(s) { var p = String(s || '').slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] + '/' + p[0] : ''; }
  function mn(h) { var m = String(h || '').match(/^(\d{1,2}):(\d{2})/); return m ? +m[1] * 60 + +m[2] : null; }
  function hm(m) { return pad(Math.floor(m / 60)) + ':' + pad(m % 60); }
  var MESES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  function hoje() { return (S.d && S.d.hoje) || (S.acc && S.acc.hoje) || iso(new Date()); }
  function agoraMin() { var d = new Date(); return d.getHours() * 60 + d.getMinutes(); }
  function passou(dia, min) { return dia < hoje() || (dia === hoje() && min <= agoraMin()); }
  function quando(dia, hora) { return (dia === hoje() ? 'hoje' : dia === soma(hoje(), 1) ? 'amanhã' : DIAS[pd(dia).getDay()].toLowerCase() + ', ' + br(dia)) + (hora ? ' às ' + hora : ''); }
  function ferCls(d) { return window.G2_FERIADOS ? window.G2_FERIADOS.classe(d) : ''; }
  function ferDica(d) { return window.G2_FERIADOS ? window.G2_FERIADOS.dica(d) : ''; }
  function ferSelo(d) { return window.G2_FERIADOS ? window.G2_FERIADOS.selo(d) : ''; }

  /* ───── acesso (o banco decide; sem a virada o Gabinete não existe) ───── */
  function acesso() {
    var id = igrejaId(); if (!id) return null;
    var chave = id + '|' + ((cfg().usuario || {}).id || '');
    if (S.chave !== chave) S = novo(chave);
    /* confere de novo a cada 5 minutos (1 minuto depois de uma falha): virada ou nível novo valem sem reabrir o app */
    var velho = !S.accLendo && (!S.accEm || Date.now() - S.accEm > (S.erroAcc ? 60000 : 300000));
    if (velho) {
      var eu = S; S.accLendo = true;
      rpc('v39_gab_access').then(function (a) {
        if (eu !== S) return;
        var antes = !!(S.acc && S.acc.virada); S.acc = a || {}; S.erroAcc = false; S.accEm = Date.now(); S.accLendo = false;
        if (S.acc.virada && !antes) { var g = G(); if (g && g.instRecarregar) g.instRecarregar(); if (g && g.render) g.render(); }
      }).catch(function (e) {
        if (eu !== S) return;
        S.erroAcc = true; S.accEm = Date.now(); S.accLendo = false; if (!S.acc) S.acc = { virada: false };
        console.info('[2Gather][gabinete] acesso indisponível', (e && e.message) || e);
      });
    }
    return S.acc;
  }
  P.virou = function () { var a = acesso(); return !!(a && a.virada === true); };
  P.limpar = function () {   // saída da conta ou sessão expirada (a página não recarrega): nada da agenda fica na memória nem na tela
    S = novo(''); VIS = {}; clearTimeout(buscaT);
    var sh = $('modal-sheet');
    if (sh && sh.querySelector && sh.querySelector('[data-gab],[id^="gab-"]')) { if ($('modal').classList.contains('on')) fechar(); sh.innerHTML = ''; }
    Array.prototype.forEach.call(document.querySelectorAll('iframe[data-gab-print]'), function (f) { if (f.parentNode) f.parentNode.removeChild(f); });
  };
  P.pode = function () { var a = acesso(); return !!(a && a.virada === true && (a.agendar || a.atender || a.gabinete)); };
  function podeAgenda() { return !!(S.acc && S.acc.virada === true && (S.acc.agendar || S.acc.atender)); }
  /* GAB-4: quem tem o Gabinete abre na Visão geral; os demais (Secretaria) continuam só na agenda. Sem a função no banco, só a agenda. */
  function temGeral() { return !!(S.acc && S.acc.virada === true && S.acc.gabinete && !S.pnFalta); }
  function vista() { return S.vista === 'calendario' ? 'calendario' : temGeral() && S.vista !== 'agenda' ? 'geral' : 'agenda'; }

  /* ───── GAB-3: tocar no aviso abre o dia do item (ou a aba Remarcar) ───── */
  var alvo = null;
  function irAlvo() {
    if (!alvo) return;
    if (!P.virou()) {   // app recém-aberto: o acesso ainda está sendo conferido
      if (Date.now() - alvo.em < 20000) setTimeout(irAlvo, 500); else { if (alvo.senao) alvo.senao(); alvo = null; }
      return;
    }
    var x = alvo; alvo = null;
    if (!P.pode() || !podeAgenda()) { if (x.senao) x.senao(); return; }
    S.vista = 'agenda';
    var dia = /^\d{4}-\d{2}-\d{2}$/.test(x.data || '') ? x.data : hoje();
    if (x.agendaId) S.agenda = x.agendaId;
    if (x.aba === 'reagendar') { S.aba = 'semana'; var gr = G(); if (gr && gr.irAba) gr.irAba('gabinete'); carregar(true).then(carregarReag).then(function () { pintar(); if (reagLista().length) telaReagendar(); }); return; }
    S.aba = x.aba === 'remarcar' ? 'remarcar' : 'semana'; S.dia = dia; S.ini = semanaDe(dia);
    if (dia < (S.de || soma(hoje(), -365)) || dia > (S.ate || soma(hoje(), 365))) { S.de = soma(dia, -365); S.ate = soma(dia, 365); }
    var g = G(); if (g && g.irAba) g.irAba('gabinete');
    carregar(true).then(pintar);
  }
  /* GAB-4: atalhos da agenda pastoral abrem a aba Agenda, não a Visão geral */
  P.abrirAgenda = function () { S.vista = 'agenda'; setTimeout(function () { if ($('gab-raiz')) { pintar(); P.montar(); } }, 0); };
  document.addEventListener('click', function (ev) { if (ev.target.closest && ev.target.closest('[data-gab-agenda]')) P.abrirAgenda(); }, true);
  P.abrirAviso = function (n, senao) {
    var m = (n && n.meta) || {};
    alvo = { agendaId: m.agendaId, data: String(m.data || '').slice(0, 10), aba: m.aba, senao: senao, em: Date.now() };
    acesso(); irAlvo();
  };

  /* ───── dados ───── */
  function carregar(forcar) {
    if (!P.pode() || !podeAgenda()) return Promise.resolve();
    if (S.lendo) { if (forcar) S.pendente = true; return S.prom; }   // gravou durante uma leitura: lê de novo quando ela terminar
    if (!forcar && S.em && Date.now() - S.em < 45000) return Promise.resolve();
    var eu = S; S.lendo = true;
    if (!S.de) { S.de = soma(hoje(), -365); S.ate = soma(hoje(), 365); }
    S.prom = rpc('v39_gab_agenda', { p_de: S.de, p_ate: S.ate }).then(function (r) { if (eu !== S) return; S.d = r || {}; S.erro = ''; })
      .catch(function (e) { if (eu !== S) return; S.erro = msg(e); })
      .then(function () {
        if (eu !== S) return;
        S.lendo = false;
        if (S.pendente) { S.pendente = false; return carregar(true); }
        S.em = Date.now(); pintar();
        carregarReag();
      });
    return S.prom;
  }
  function agendas() { return (S.d && S.d.agendas) || []; }
  /* GAB-7: pedidos de exclusão e pessoas a reagendar (Secretaria e Master) */
  function cuidaExclusao() { return !!(S.acc && S.acc.cuidar); }
  function carregarReag() {
    if (!cuidaExclusao()) return Promise.resolve();
    var eu = S;
    return rpc('v39_gab_reagendar_list').then(function (r) { if (eu !== S) return; S.rg = r || {}; pintar(); })
      .catch(function (e) { console.info('[2Gather][gabinete] reagendar indisponível', (e && e.message) || e); });
  }
  function reagLista() { return (S.rg && S.rg.reagendar) || []; }
  function reagAvisos() {
    var h = ((S.rg && S.rg.solicitacoes) || []).map(function (x) {
      return cartao('<div class="g-eyebrow">Confirmar exclusão de agenda</div><h2 class="g-card__title">' + esc(x.pastor) + '</h2><p class="g-sm g-muted">Motivo: ' + esc(x.motivo) +
        (x.pendentes ? ' · ' + x.pendentes + ' atendimento(s) a reagendar' : ' · nenhum atendimento pendente') + '</p>' +
        linha(btn('excSim|' + x.id, 'Confirmar exclusão', 'danger-text') + btn('excNao|' + x.id, 'Recusar')));
    }).join('');
    if (reagLista().length) h += grande('reagendarLista|', 'Reagendar atendimentos (' + reagLista().length + ')', 'outline');
    return h ? '<div style="margin-bottom:var(--g-s3)">' + h + '</div>' : '';
  }
  function telaReagendar() {
    var l = reagLista();
    modal('<h2 class="g-h2">Reagendar atendimentos</h2>' + (l.length ? '<p class="g-sm g-muted">Fale com cada pessoa. Ao marcar um novo horário, o nome sai da lista.</p><div class="g-list">' + l.map(function (a) {
      return '<div class="g-list__item" style="flex-wrap:wrap"><div class="g-list__body"><div class="g-list__title">' + esc(a.pessoaNome || 'Pessoa sem cadastro') + '</div><div class="g-list__meta">era ' + br(a.data) + ' às ' + esc(a.inicio) + ' · ' + esc(a.pastor) + '</div></div>' +
        linha((a.fone ? btn('reagZap|' + a.id, 'WhatsApp') : '') + (a.pessoaId && a.pessoaNome ? btn('reagMarcar|' + a.id, 'Remarcar') : '') + btn('reagFeito|' + a.id, 'Resolvido', 'ghost')) + '</div>';
    }).join('') + '</div>' : '<p class="g-muted">Ninguém para reagendar.</p>') + grande('fechar|', 'Fechar', 'ghost'));
  }
  function reagPor(id) { return reagLista().filter(function (a) { return a.id === id; })[0] || null; }
  function atends() { return (S.d && S.d.atendimentos) || []; }
  function excecoes() { return (S.d && S.d.excecoes) || []; }
  function agendaPor(id) { return agendas().filter(function (a) { return a.id === id; })[0] || null; }
  function atendPor(id) { return atends().filter(function (a) { return a.id === id; })[0] || null; }
  function atual() {
    var a = agendaPor(S.agenda);
    if (!a) { var l = agendas(); a = l.filter(function (x) { return x.minha; })[0] || l.filter(function (x) { return x.ativa; })[0] || l[0] || null; S.agenda = a ? a.id : ''; }
    return a;
  }
  /* quem atende só altera a própria agenda; quem marca e não atende (Secretaria) altera qualquer uma (o banco aplica a mesma regra) */
  function marcaDeTodos() { return !!(S.acc && S.acc.agendar && !S.acc.atender); }
  function podeMarcar(ag) { return !!(ag && S.acc && (ag.minha || marcaDeTodos())); }
  function doDia(agId, dia) { return atends().filter(function (a) { return a.agendaId === agId && a.data === dia && a.status !== 'rescheduled'; }); }
  function excDoDia(agId, dia, tipo) { return excecoes().filter(function (v) { return v.agendaId === agId && v.tipo === tipo && dia >= v.de && dia <= v.ate; }); }

  /* ───── grade: semana + extras − indisponibilidades − atendimentos ativos (mesma regra do banco) ───── */
  function grade(ag, dia) {
    var dur = ag.duracao || 30, dow = pd(dia).getDay(), bloq = excDoDia(ag.id, dia, 'unavailable'), out = {}, ativos = doDia(ag.id, dia).filter(function (a) { return a.status !== 'cancelled'; });
    var janelas = (ag.horarios || []).filter(function (h) { return +h.dow === dow; }).map(function (h) { return { a: mn(h.ini), b: mn(h.fim) }; })
      .concat(excDoDia(ag.id, dia, 'extra').map(function (v) { return { a: mn(v.ini), b: mn(v.fim), extra: true }; }));
    janelas.forEach(function (w) {
      if (w.a === null || w.b === null) return;
      for (var m = w.a; m + dur <= w.b; m += dur) {
        if (out[m]) continue;
        var f = m + dur;
        var oc = ativos.filter(function (a) { return mn(a.inicio) < f && mn(a.fim) > m; })[0] || null;
        var b = bloq.filter(function (v) { return !v.ini || (mn(v.ini) < f && mn(v.fim) > m); })[0] || null;
        out[m] = { min: m, hora: hm(m), atend: oc, bloqueio: b, extra: !!w.extra };
      }
    });
    return Object.keys(out).map(Number).sort(function (x, y) { return x - y; }).map(function (m) { return out[m]; });
  }
  function livres(ag, dia) { return ag.ativa ? grade(ag, dia).filter(function (s) { return !s.atend && !s.bloqueio && !passou(dia, s.min); }) : []; }
  function temHorarios(ag) { return (ag.horarios || []).length > 0 || excecoes().some(function (v) { return v.agendaId === ag.id && v.tipo === 'extra' && v.ate >= hoje(); }); }
  P._teste = { grade: grade, livres: livres, estado: function () { return S; } };

  /* ───── desenho ───── */
  function btn(acao, txt, estilo, extra) { return '<button type="button" class="g-btn g-btn--' + (estilo || 'outline') + ' g-btn--sm" data-gab="' + esc(acao) + '"' + (extra || '') + '>' + txt + '</button>'; }
  function grande(acao, txt, estilo) { return '<button type="button" class="g-btn g-btn--' + (estilo || 'primary') + '" data-gab="' + esc(acao) + '" style="width:100%;margin-top:var(--g-s2)">' + txt + '</button>'; }
  function selo(t, c) { return '<span class="g-badge g-badge--' + (c || 'neutral') + '">' + t + '</span>'; }
  function pill(s) { var x = ST[s] || ['neutral', s]; return selo(esc(x[1]), x[0]); }
  function cartao(h) { return '<div class="g-card" style="margin-bottom:var(--g-s3)">' + h + '</div>'; }
  function vazio(t) { return cartao('<div class="g-empty">' + esc(t) + '</div>'); }
  function linha(h) { return '<div style="display:flex;flex-wrap:wrap;gap:var(--g-s2);align-items:center">' + h + '</div>'; }
  function cel() { return !!(window.matchMedia && window.matchMedia('(max-width:767px)').matches); }   // GAB-TELA-1: o computador fica como era
  function iniciais(n) { var p = String(n || '?').trim().split(/\s+/); return esc((p[0].charAt(0) + (p.length > 1 ? p[p.length - 1].charAt(0) : '')).toUpperCase()); }
  function avatar(pid, nome) { var f = pid && S.fotos[pid]; return f ? '<img class="g-avatar" src="' + esc(f) + '" alt="">' : '<span class="g-avatar" aria-hidden="true">' + iniciais(nome) + '</span>'; }
  /* foto: pela regra da agenda pastoral (v39_gab_photo); sem ela, o leitor do Instituto como antes. O banco decide; sem permissão ficam as iniciais */
  function faltaRpc(e) { return /PGRST202|Could not find the function/i.test(String(e && (e.code + ' ' + e.message))); }
  function fotoGab(pid) {
    return rpc('v39_gab_photo', { p_person_id: pid }).then(function (r) {
      if (!r || !r.path) return '';
      return window.G2_V39.client.storage.from('person-photos').download(r.path).then(function (d) {
        if (!d || d.error || !d.data) return '';
        return new Promise(function (ok, er) { var fr = new FileReader(); fr.onload = function () { ok(fr.result); }; fr.onerror = er; fr.readAsDataURL(d.data); });
      });
    });
  }
  function buscarFoto(pid) {
    if (!pid || pid in S.fotos) return;
    var eu = S; S.fotos[pid] = '';
    fotoGab(pid).catch(function () {
      var I = window.G2_INST;
      return I && typeof I.fotoCarregar === 'function' ? I.fotoCarregar(pid) : '';
    }).then(function (u) {
      if (eu !== S || !u) return; S.fotos[pid] = u;
      var el = $('gab-pr-foto'); if (el && S.pr && S.pr.pessoaId === pid) el.innerHTML = avatar(pid, '');
      el = $('gab-ficha-foto'); if (el && el.getAttribute('data-pid') === pid) el.innerHTML = avatar(pid, '');
      pintar();
    }).catch(function () {});
  }

  /* ficha: telefone, idade, sexo, bairro e selo (o banco só entrega a quem pode ver o nome e registra a consulta) */
  function fichaHtml(r) {
    if (!r || r.semCadastro) return '';
    if (r.restrito) return '<p class="g-help">Os dados desta pessoa estão restritos (LGPD).</p>';
    var dig = String(r.fone || '').replace(/\D/g, ''), sexo = /^f/i.test(r.sexo) ? 'Feminino' : /^m/i.test(r.sexo) ? 'Masculino' : r.sexo;
    var info = [r.idade !== null && r.idade !== undefined ? r.idade + ' anos' : '', sexo, r.bairro].filter(Boolean).join(' · ');
    var liga = function (href, txt) { return '<a class="g-btn g-btn--outline g-btn--sm" target="_blank" rel="noopener" href="' + esc(href) + '">' + txt + '</a>'; };
    return (info ? '<div class="g-sm">' + esc(info) + '</div>' : '') + (r.membro ? selo('membro/visitante da igreja', 'success') : '') +
      (dig ? '<div style="margin-top:var(--g-s2)">' + linha(liga('https://wa.me/' + (dig.length <= 11 ? '55' : '') + dig, 'WhatsApp') + liga('tel:' + dig, 'Ligar')) + '</div>' : '<div class="g-help">Sem telefone no cadastro.</div>');
  }
  function carregarFicha(atendId) {
    var eu = S, doEl = function () { var el = $('gab-ficha'); return eu === S && el && el.getAttribute('data-id') === atendId ? el : null; };
    rpc('v39_gab_ficha', { p_appointment_id: atendId }).then(function (r) { var el = doEl(); if (el) el.innerHTML = fichaHtml(r); })
      .catch(function (e) { var el = doEl(); if (el) el.innerHTML = faltaRpc(e) ? '' : '<div class="g-alert g-alert--danger">' + esc(msg(e)) + '</div>'; });
  }
  function abrirFicha(id) {
    var a = atendPor(id); if (!a || !a.pessoaNome) return;
    buscarFoto(a.pessoaId);
    modal('<div style="display:flex;gap:var(--g-s3);align-items:center"><span id="gab-ficha-foto" data-pid="' + esc(a.pessoaId) + '">' + avatar(a.pessoaId, a.pessoaNome) + '</span><div><h2 class="g-h2">' + esc(a.pessoaNome) + '</h2>' +
      '<div class="g-sm g-muted">' + esc([a.pessoaCodigo, br(a.data) + ' às ' + a.inicio, a.protocolo].filter(Boolean).join(' · ')) + '</div>' + pill(a.status) + '</div></div>' +
      '<div id="gab-ficha" data-id="' + esc(a.id) + '" style="margin-top:var(--g-s3)"></div>' + grande('fechar|', 'Fechar', 'ghost'));
    carregarFicha(a.id);
  }

  /* GAB-TELA-1: no celular, Atender/Faltou/Ficha numa linha; confirmar, remarcar e cancelar viram links abaixo */
  function botoesCel(b) {
    var todos = b.match(/<button[\s\S]*?<\/button>/g) || [], sec = /data-gab="(confirmar|remarcar|cancelar)\|/;
    var pri = todos.filter(function (x) { return !sec.test(x); }), lk = todos.filter(function (x) { return sec.test(x); });
    return (pri.length ? (/data-gab="faltou\|/.test(b) ? '<div class="gab-ac">' + pri.join('') + '</div>' : linha(pri.join(''))) : '') +
      (lk.length ? '<div class="gab-lk">' + lk.join('') + '</div>' : '');
  }
  function linhaAtend(a, ag, mostraDia) {
    var pend = a.status === 'scheduled' || a.status === 'confirmed', nome = a.pessoaNome, b = '';
    if (nome) buscarFoto(a.pessoaId);
    if (ag.minha && a.data <= hoje() && pend) b += btn('atender|' + a.id, 'Atender', 'secondary') + btn('faltou|' + a.id, 'Faltou');
    else if (ag.minha && (a.status === 'completed' || a.status === 'no_show')) b += btn('atender|' + a.id, 'Anotações');
    else if (ag.minha && a.temAnotacao) b += btn('atender|' + a.id, 'Anotações');
    if (nome && a.pessoaId && a.status !== 'cancelled' && a.status !== 'rescheduled') b += btn('ficha|' + a.id, 'Ficha');
    if (podeMarcar(ag) && pend) {
      if (a.status === 'scheduled') b += btn('confirmar|' + a.id, 'Confirmar');
      b += btn('remarcar|' + a.id, 'Remarcar') + btn('cancelar|' + a.id, 'Cancelar', 'danger-text');
    }
    return '<div class="g-list__item" style="flex-wrap:wrap">' + avatar(nome ? a.pessoaId : '', nome || a.inicio) +
      '<div class="g-list__body"><div class="g-list__title">' + (nome ? esc(nome) : 'Horário ocupado') + ' · ' + esc((mostraDia ? br(a.data) + ' ' : '') + a.inicio) + '</div>' +
      '<div class="g-list__meta">' + esc(a.protocolo) + (nome && a.pessoaCodigo ? ' · ' + esc(a.pessoaCodigo) : '') + (mostraDia ? ' · ' + esc(ag.pastor) : '') +
      (a.assunto ? '<br><i>' + esc(String(a.assunto).slice(0, 90)) + '</i>' : '') + '</div></div>' +
      linha(pill(a.status) + (a.remarcar ? selo('Remarcar', 'danger') : '')) +
      (b ? '<div style="flex:1 0 100%">' + (cel() ? botoesCel(b) : linha(b)) + '</div>' : '') + '</div>';
  }

  function heroi() {
    var minha = agendas().filter(function (a) { return a.minha; })[0]; if (!minha) return '';
    var l = doDia(minha.id, hoje()).filter(function (a) { return a.status !== 'cancelled'; }).sort(function (a, b) { return a.inicio < b.inicio ? -1 : 1; });
    var pend = l.filter(function (a) { return a.status === 'scheduled' || a.status === 'confirmed'; }), nl = livres(minha, hoje()).length;
    return '<div class="g-card g-card--ink" style="margin-bottom:var(--g-s3)"><div class="g-eyebrow">MINHA AGENDA · HOJE</div><h2 class="g-h2">' +
      (l.length ? l.length + ' atendimento' + (l.length > 1 ? 's' : '') : 'Nenhum atendimento hoje') + '</h2><p>' +
      (pend.length ? 'Próximo: ' + esc(pend[0].inicio) + (pend[0].pessoaNome ? ' · ' + esc(pend[0].pessoaNome) : '') : (l.length ? 'Todos os atendimentos de hoje foram registrados.' : 'Aproveite para revisar sua semana.')) +
      (nl ? ' · ' + nl + ' horário' + (nl > 1 ? 's' : '') + ' livre' + (nl > 1 ? 's' : '') : '') + '</p></div>';
  }

  function semana(ag) {
    if (!S.ini) { S.dia = S.dia || hoje(); S.ini = semanaDe(S.dia); }
    var dias = [], i; for (i = 0; i < 7; i++) dias.push(soma(S.ini, i));
    if (dias.indexOf(S.dia) < 0) S.dia = dias.indexOf(hoje()) >= 0 ? hoje() : dias[0];
    var atualSem = dias.indexOf(hoje()) >= 0;
    var h = '<div class="semnav">' + btn('semana|-1', '‹ Anterior', 'outline', ' aria-label="Semana anterior"') +
      '<div class="semrot"><b>' + br(dias[0]).slice(0, 5) + ' a ' + br(dias[6]) + '</b>' + (atualSem ? '<small>esta semana</small>' : '<a href="#" data-gab="semana|0">voltar para hoje</a>') + '</div>' +
      btn('semana|1', 'Próxima ›', 'outline', ' aria-label="Próxima semana"') + '</div>';
    h += '<div class="dstrip sem">' + dias.map(function (d) {
      var g = grade(ag, d), l = livres(ag, d).length, n = doDia(ag.id, d).filter(function (a) { return a.status !== 'cancelled'; }).length;
      var indisp = excDoDia(ag.id, d, 'unavailable').some(function (v) { return !v.ini; });
      var info = d < hoje() ? (n ? n + ' atend.' : (g.length ? 'passou' : '—')) : indisp ? 'indisp.' : (g.length ? (l ? l + ' livre' + (l > 1 ? 's' : '') : 'lotado') : '—');
      return '<button type="button" class="dch' + (d === S.dia ? ' on' : '') + (g.length || n ? '' : ' off') + (d === hoje() ? ' hj' : '') + ferCls(d) + '" title="' + esc(ferDica(d)) + '" data-gab="dia|' + d + '"><small>' +
        DIAS[pd(d).getDay()].slice(0, 3) + '</small><b>' + pad(pd(d).getDate()) + '</b><i>' + info + '</i></button>';
    }).join('') + '</div>';
    var sel = S.dia, slots = grade(ag, sel), todos = doDia(ag.id, sel), na = {};
    var linhas = slots.map(function (s) {
      if (s.atend) { if (na[s.atend.id]) return ''; na[s.atend.id] = 1; return linhaAtend(s.atend, ag); }
      var pas = passou(sel, s.min);
      var rot = s.bloqueio ? 'Indisponível' + (ag.minha && s.bloqueio.motivo ? ' · ' + esc(s.bloqueio.motivo) : '') : pas ? 'Encerrado' : 'Livre';
      return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + s.hora + '</div><div class="g-list__meta">' + rot + (s.extra ? ' · horário extra' : '') + '</div></div>' +
        (!s.bloqueio && !pas && ag.ativa && podeMarcar(ag) ? btn('agendar|' + ag.id + '|' + sel + '|' + s.hora, 'Agendar', 'secondary') : '') + '</div>';
    }).join('');
    linhas += todos.filter(function (a) { return a.status !== 'cancelled' && !na[a.id]; }).map(function (a) { return linhaAtend(a, ag); }).join('');
    h += '<h2 class="g-section-title">' + DIAS[pd(sel).getDay()] + ', ' + br(sel) + ' ' + ferSelo(sel) + '</h2>';
    var bloqDia = excDoDia(ag.id, sel, 'unavailable').filter(function (v) { return !v.ini; })[0];
    if (bloqDia && !slots.length) h += vazio('Indisponível' + (ag.minha && bloqDia.motivo ? ' · ' + bloqDia.motivo : ''));
    if (linhas) h += '<div class="g-list">' + linhas + '</div>';
    else if (!bloqDia) h += vazio(temHorarios(ag) ? 'Sem atendimento neste dia.' : 'O pastor ainda não informou os horários.');
    var canc = todos.filter(function (a) { return a.status === 'cancelled'; });
    if (canc.length) h += '<p class="g-sm g-muted">' + canc.length + ' atendimento(s) cancelado(s) neste dia: ' + canc.map(function (a) { return esc(a.inicio); }).join(', ') + '</p>';
    var exc = excecoes().filter(function (v) { return v.agendaId === ag.id && v.ate >= hoje(); });
    if (exc.length) h += '<h2 class="g-section-title">Indisponibilidades e horários extras</h2><div class="g-list">' + exc.map(function (v) {
      var extra = v.tipo === 'extra';
      return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + br(v.de) + (v.ate !== v.de ? ' a ' + br(v.ate) : '') + (v.ini ? ' · ' + v.ini + '–' + v.fim : ' · dia inteiro') + '</div>' +
        '<div class="g-list__meta">' + (extra ? 'Horário extra' : 'Indisponível') + (ag.minha && v.motivo ? ' · ' + esc(v.motivo) : '') + '</div></div>' +
        (ag.minha ? btn('tirarExc|' + v.id, 'Cancelar', 'danger-text') : '') + '</div>';
    }).join('') + '</div>';
    return h;
  }

  function corpo() {
    if (!P.pode()) return vazio(S.accEm ? 'Sem acesso.' : 'Carregando…');
    var abas = [];
    if (temGeral()) abas.push(['geral', 'Visão geral']);
    if (podeAgenda()) abas.push(['agenda', 'Agenda']);
    if (window.G2_CAL && window.G2_CAL_IGREJA) abas.push(['calendario', 'Calendário']);
    var tabs = abas.length > 1 ? '<div class="g-tabs" role="tablist">' + abas.map(function (x) {
      return '<button type="button" role="tab" aria-selected="' + (vista() === x[0]) + '" class="g-tab' + (vista() === x[0] ? ' is-active' : '') + '" data-gab="vista|' + x[0] + '">' + x[1] + '</button>'; }).join('') + '</div>' : '';
    if (vista() === 'geral') return tabs + geral();
    if (vista() === 'calendario') return tabs + calendario();
    if (!podeAgenda()) return vazio('A Visão geral ainda não está disponível.');
    return tabs + corpoAgenda();
  }
  /* GAB-5D: calendário único. O atendimento entra sem nome nem assunto e não é exportado; o clique abre a ficha, com as regras de sempre. */
  function calAtendimentos() {
    return atends().filter(function (a) { return a.status !== 'cancelled' && a.status !== 'rescheduled'; }).map(function (a) {
      var ag = agendaPor(a.agendaId);
      return { id: 'atd-' + a.id, titulo: 'Atendimento', data: a.data, ini: a.inicio, fim: a.fim, camada: 'atend', cor: 'var(--g-coral-deep)', tipo: 'Atendimento',
        sub: ag && agendas().length > 1 ? ag.pastor : '', feito: a.status === 'completed', semExport: true,
        attrs: a.pessoaNome ? 'data-gab="ficha|' + esc(a.id) + '"' : 'data-gab="calDia|' + esc(a.agendaId) + '|' + esc(a.data) + '"' };
    });
  }
  function calendario() {
    var C = window.G2_CAL, I = window.G2_CAL_IGREJA;
    if (!C || !I) return vazio('O calendário não carregou. Feche e abra o app.');
    I.preparar();
    return C.html('gabinete', function () {
      var r = I.fonte('gabinete'), meus = podeAgenda() ? [{ id: 'atend', nome: 'Atendimentos', cor: 'var(--g-coral-deep)', rotulo: 'vê' }] : [];
      return { camadas: meus.concat(r.camadas), itens: (podeAgenda() ? calAtendimentos() : []).concat(r.itens) };
    }, { nomeArquivo: 'gabinete', tituloCamadas: 'Mostrar', onCamada: I.onCamada });
  }
  function botoesAgenda(ag) {
    var c = cel(), tres = btn('horarios|' + ag.id, 'Meus horários') + btn('indisp|' + ag.id, 'Ficar indisponível') + btn('extra|' + ag.id, c ? 'Horário extra' : 'Abrir horário extra');
    var exc = S.acc.excluir ? btn('excluirAgenda|' + ag.id, 'Excluir agenda', 'danger-text') : '';
    return c ? '<div class="gab-tres">' + tres + '</div>' + (exc ? '<div class="gab-lk">' + exc + '</div>' : '') : linha(tres + exc);
  }
  function corpoAgenda() {
    if (S.erro && !S.d) return cartao('<div class="g-alert g-alert--danger">' + esc(S.erro) + '</div>' + grande('recarregar|', 'Tentar de novo', 'outline'));
    if (!S.d) return vazio('Carregando agenda…');
    var h = heroi(), l = agendas(), ag = atual(), atende = !!S.acc.atender, minha = l.filter(function (a) { return a.minha; })[0];
    if (S.erro) h += '<div class="g-alert g-alert--danger" style="margin-bottom:var(--g-s3)">' + esc(S.erro) + '</div>';
    h += reagAvisos();
    if (S.acc.excluir) h += '<div style="margin-bottom:var(--g-s3)">' + btn('agendasIgreja|', 'Agendas da igreja') + '</div>';   // GAB-6/7: Pastor Presidente e Master; só nomes, para excluir
    if (atende && !minha) h += cartao('<h2 class="g-card__title">Sua agenda pastoral</h2><p class="g-muted">Informe seus horários para que os atendimentos possam ser marcados.</p>' + grande('horarios|', 'Informar meus horários'));
    if (!ag) return h + (atende ? '' : vazio('Nenhum pastor com agenda ainda.'));
    if (l.length > 1) h += '<div class="g-chips" role="tablist" aria-label="Pastor">' + l.map(function (a) {
      return '<button type="button" role="tab" aria-selected="' + (a.id === ag.id) + '" class="g-chip' + (a.id === ag.id ? ' is-active' : '') + '" data-gab="pastor|' + a.id + '">' + esc(a.pastor) + (cel() && a.ativa ? ' <small>' + (a.proximoLivre ? 'livre ' + esc(quando(a.proximoLivre.data, a.proximoLivre.hora)) : 'sem horários livres') + '</small>' : '') + '</button>'; }).join('') + '</div>' +
      (cel() ? '' : cartao('<div class="g-eyebrow">Próximo horário livre</div>' + l.filter(function (a) { return a.ativa; }).map(function (a) {
        return '<div class="g-sm"><b>' + esc(a.pastor) + ':</b> ' + (a.proximoLivre ? esc(quando(a.proximoLivre.data, a.proximoLivre.hora)) : 'sem horários livres') + '</div>'; }).join('')));
    if (l.some(function (a) { return a.ativa && podeMarcar(a); })) h += (cel() ? '<div class="gab-marcar">' + grande('agendar|', 'Agendar atendimento') + '</div>' : '<div class="gab-marcar-pc">' + grande('agendar|', 'Agendar atendimento') + '</div>');
    h += cartao('<div class="g-eyebrow">AGENDA PASTORAL</div><h2 class="g-card__title">' + esc(ag.pastor) + ' ' + (ag.minha ? selo('minha agenda', 'success') : '') + (ag.ativa ? '' : selo('inativa')) + '</h2>' +
      '<p class="g-sm g-muted">' + esc([ag.titulo, ag.local, (ag.duracao || 30) + ' min por atendimento', !ag.minha && ag.proximoLivre ? 'próximo livre: ' + quando(ag.proximoLivre.data, ag.proximoLivre.hora) : ''].filter(Boolean).join(' · ')) + '</p>' +
      (ag.minha && ag.exclusaoPedida ? '<div class="g-alert g-alert--warning">Exclusão pedida: aguardando a Secretaria confirmar. A agenda não aceita novas marcações.</div>' : ag.minha ? botoesAgenda(ag) : (podeMarcar(ag) ? '' : '<p class="g-help">Agenda de outro pastor: somente consulta.</p>')));
    var remarcar = atends().filter(function (a) { return a.remarcar; }), meus = atends().filter(function (a) { return a.meu && a.pessoaNome && a.status !== 'cancelled' && a.status !== 'rescheduled'; });
    var abas = [['semana', 'Semana']];
    if (remarcar.length) abas.push(['remarcar', 'Remarcar (' + remarcar.length + ')']);
    if (meus.length) abas.push(['atendidos', 'Histórico']);
    if (!abas.some(function (x) { return x[0] === S.aba; })) S.aba = 'semana';
    if (abas.length > 1) h += '<div class="g-tabs" role="tablist">' + abas.map(function (x) { return '<button type="button" role="tab" aria-selected="' + (S.aba === x[0]) + '" class="g-tab' + (S.aba === x[0] ? ' is-active' : '') + '" data-gab="aba|' + x[0] + '">' + x[1] + '</button>'; }).join('') + '</div>';
    if (S.aba === 'remarcar') return h + '<div class="g-list">' + remarcar.map(function (a) { var g = agendaPor(a.agendaId); return g ? linhaAtend(a, g, true) : ''; }).join('') + '</div>';
    if (S.aba === 'atendidos') {
      var vistos = {};
      return h + '<p class="g-sm g-muted">Pessoas das suas agendas. Abra para ler e imprimir as anotações.</p><div class="g-list">' + meus.slice().reverse().filter(function (a) { if (vistos[a.pessoaId]) return false; return (vistos[a.pessoaId] = 1); }).map(function (a) {
        return '<div class="g-list__item">' + avatar(a.pessoaId, a.pessoaNome) + '<div class="g-list__body"><div class="g-list__title">' + esc(a.pessoaNome) + '</div><div class="g-list__meta">' + esc([a.pessoaCodigo, br(a.data) + ' ' + a.inicio].filter(Boolean).join(' · ')) + '</div></div>' + btn('atender|' + a.id, 'Anotações') + '</div>';
      }).join('') + '</div>';
    }
    return h + semana(ag);
  }
  /* ───── GAB-4: Visão geral (só agregados; o banco só manda o que cada um pode ver) ───── */
  var PEND = { eventos: ['evento aguardando aprovação', 'eventos aguardando aprovação'], cadastros: ['cadastro para aprovar', 'cadastros para aprovar'],
    pedidos: ['pedido novo da página pública', 'pedidos novos da página pública'], fila: ['visitante na fila do pastor', 'visitantes na fila do pastor'],
    devolutivas: ['devolutiva do planejamento para avaliar', 'devolutivas do planejamento para avaliar'], despesas: ['despesa para aprovar', 'despesas para aprovar'],
    lv: ['casa do Lar de Vida com visita atrasada', 'casas do Lar de Vida com visita atrasada'], atendimentos: ['atendimento a confirmar ou remarcar', 'atendimentos a confirmar ou remarcar'] };
  function relerPainel() { S.pnEm = 0; carregarPainel(true); }
  function carregarPainel(forcar) {
    if (!temGeral()) return;
    var eu = S;
    if (!S.pnLendo && (forcar || !S.pnEm || Date.now() - S.pnEm > 60000)) {
      var periodo = S.periodo; S.pnLendo = true;
      carregarReag();
      rpc('v39_gab_panel', { p_periodo: periodo }).then(function (d) { if (eu !== S) return; S.pn = d || {}; S.pnErro = ''; if ((S.pn.agenda || []).some(function (x) { return x.tipo === 'atendimento'; })) carregar(); })
        .catch(function (e) { if (eu !== S) return; if (faltaRpc(e)) S.pnFalta = true; else S.pnErro = msg(e); })
        .then(function () {
          if (eu !== S) return;
          S.pnLendo = false; S.pnEm = Date.now();
          if (periodo !== S.periodo) return carregarPainel(true);
          pintar(); if (S.pnFalta) carregar();
        });
    }
    if (!S.pdLendo && (!S.pdEm || Date.now() - S.pdEm > 60000)) {
      S.pdLendo = true;
      rpc('v39_gab_pending').then(function (d) { if (eu !== S) return; S.pd = d || {}; S.pdErro = ''; })
        .catch(function (e) { if (eu !== S) return; S.pdErro = faltaRpc(e) ? 'Não foi possível conferir as pendências.' : msg(e); })
        .then(function () { if (eu !== S) return; S.pdLendo = false; S.pdEm = Date.now(); pintar(); });
    }
  }
  function num(v) { return Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 1 }); }
  function dinheiro(v) { return Number(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }); }
  function vale(v) { return v !== null && v !== undefined; }
  function compara(a, b) {
    if (!vale(a) || !vale(b) || !Number(b)) return '<span class="g-sm g-muted">sem base de comparação</span>';
    var d = Math.round((a - b) / Math.abs(b) * 100);
    return '<span class="g-kpi__delta' + (d < 0 ? ' is-down' : d > 0 ? ' is-up' : ' is-flat') + '">' + (d > 0 ? '+' : '') + d + '%<span class="gab-suf">&nbsp;sobre o período anterior</span></span>';
  }
  function numeros(extras) { return extras.filter(Boolean).map(function (x) { return '<div class="g-sm">' + x + '</div>'; }).join(''); }
  function indicador(titulo, c, fmt, rotulo, extras, como, ir, irTxt) {
    var tem = c && vale(c.valor);
    return '<div class="g-card g-kpi"><div class="g-eyebrow">' + titulo + '</div><div class="g-kpi__value">' + (tem ? fmt(c.valor) : 'Sem dados') + '</div>' +
      '<div class="g-kpi__label">' + rotulo + '</div>' + (tem ? '<div>' + compara(c.valor, c.anterior) + '</div>' : '') +
      (tem && !cel() ? numeros(extras) : '') +
      '<details class="g-sm g-muted"><summary>' + (cel() ? 'Detalhes' : 'Como é calculado') + '</summary>' + (tem && cel() ? numeros(extras) : '') + como + '</details>' + (ir ? linha(btn('ir|' + ir, irTxt)) : '') + '</div>';
  }
  /* GAB-5A: a Palavra do pastor saiu do Início e fica em destaque no topo do Gabinete */
  function palavra(mp) {
    if (!mp) return '';
    var u = mp.ultima, pode = mp.podeEscrever && window.G2_PUBLICO;
    var meta = u ? [u.autor, br(u.publicadoEm)].filter(Boolean).join(' · ') : '';
    var botao = pode ? '<div class="g-actions">' + btn('escrever|', u ? 'Escrever nova' : 'Escrever', 'secondary') + (u && u.id ? btn('editarPalavra|' + u.id, 'Editar', 'outline') + btn('excluirPalavra|' + u.id, 'Excluir', 'danger-text') : '') + '</div>' : '';
    var h = '<div class="g-card g-card--lavender g2-palavra"><div class="g-eyebrow">PALAVRA DO PASTOR</div>' +
      (u ? '<h2 class="g-h2">' + esc(u.titulo) + '</h2><small>' + esc(meta) + '</small><p>' + esc(u.trecho) + (u.mais ? '…' : '') + '</p>' : '<p>Nenhuma mensagem publicada</p>') + botao + '</div>';
    return '<div class="gab-a-pal">' + h + (mp.paginaAtiva ? '' : '<div class="g-alert g-alert--warning">A página pública está desligada: a mensagem não aparece para quem está fora do app.</div>') + '</div>';
  }
  /* VARREDURA-GAB-1: Visão geral em cartões (no computador em colunas, no celular empilhada) */
  function caixa(area, titulo, corpoCx) { return '<section class="g-card gab-box gab-a-' + area + '"><h2 class="g-section-title">' + titulo + '</h2>' + corpoCx + '</section>'; }
  function geral() {
    var d = S.pn;
    if (!d) return S.pnErro ? cartao('<div class="g-alert g-alert--danger">' + esc(S.pnErro) + '</div>' + grande('recarregarPainel|', 'Tentar de novo', 'outline')) : vazio('Carregando…');
    var h = (S.pnErro ? '<div class="g-alert g-alert--danger">' + esc(S.pnErro) + '</div>' : '') + reagAvisos();
    var pal = palavra(d.mensagem);
    h += '<div class="gab-geral' + (pal ? '' : ' sem-pal') + '">' + pal;

    var pend = (S.pd && S.pd.itens) || [], falhas = (S.pd && S.pd.falhas) || [];
    h += caixa('pend', 'Precisa de você', S.pdErro ? '<div class="g-alert g-alert--danger">' + esc(S.pdErro) + '</div>' : !S.pd ? '<p class="g-muted">Conferindo pendências…</p>' :
      (falhas.length ? '<div class="g-alert g-alert--warning">Não foi possível conferir: ' + esc(falhas.map(function (k) { return (PEND[k] || [k, k])[1]; }).join(', ')) + '.</div>' : '') +
      (pend.length ? pend.map(function (x) {
        var t = PEND[x.k] || [x.k, x.k], txt = String(x.n === 1 ? t[0] : t[1]);
        return '<button type="button" class="gab-lin" data-gab="' + esc('pend|' + x.k) + '"><span class="gab-lin__n">' + esc(x.n) + '</span><span class="gab-lin__tx">' + esc(txt.charAt(0).toUpperCase() + txt.slice(1)) + '</span><span class="g-muted" aria-hidden="true">›</span></button>';
      }).join('') : falhas.length ? '' : '<p class="g-muted">Nenhuma pendência agora.</p>'));

    var ag = d.agenda || [];
    h += caixa('hoje', 'Hoje', ag.length ? ag.map(function (x) {
      var acao = x.tipo === 'atendimento' ? 'verDia|' + x.agendaId : x.tipo === 'planejamento' ? 'ir|planejamento' : 'ir|cultos';
      var at = x.tipo === 'atendimento' && atendPor(x.id);   // GAB-5C: situação vem da agenda já carregada
      var tit = String(x.titulo || ''), sub = String(x.sub || '');
      if (sub && tit.indexOf(sub + ' · ') === 0) tit = tit.slice(sub.length + 3);
      return '<button type="button" class="gab-lin" data-gab="' + esc(acao) + '"><span class="gab-lin__h">' + (x.hora ? esc(x.hora) + (x.fim ? '<small>' + esc(x.fim) + '</small>' : '') : '<small>dia todo</small>') +
        '</span><span class="gab-lin__tx">' + esc(tit) + '<small>' + esc(sub) + '</small></span>' + (at ? pill(at.status) : '') + '</button>';
    }).join('') : '<p class="g-muted">Nada marcado para hoje.</p>');

    var c = d.cards || {}, nomes = { mes: 'Mês', tri: 'Trimestre', ano: 'Ano' };
    h += '<section class="g-card gab-box gab-a-ind"><h2 class="g-section-title">Indicadores</h2><div class="g-chips" role="tablist" aria-label="Período">' + ['mes', 'tri', 'ano'].map(function (k) {
      return '<button type="button" role="tab" aria-selected="' + (S.periodo === k) + '" class="g-chip' + (S.periodo === k ? ' is-active' : '') + '" data-gab="periodo|' + k + '">' + nomes[k] + '</button>'; }).join('') + '</div>';
    var datas = br(d.de) + ' a ' + br(d.ate) + ', comparado com ' + br(d.antDe) + ' a ' + br(d.antAte) + ' (os mesmos dias do período anterior).';
    h += '<p class="g-help">' + (d.periodo !== S.periodo ? 'Atualizando…' : datas) + '</p><div class="g-cards gab-kpis">';
    var x = c.pessoas;
    if (x) h += indicador('Pessoas', x, num, 'membros ativos', [vale(x.liquido) ? 'Crescimento líquido no período: ' + num(x.liquido) : '', vale(x.semGc) ? num(x.semGc) + ' sem GC' : ''],
      'Membros ativos na data final, igual ao Planejamento. Crescimento líquido = entradas menos saídas no período. Sem GC: pessoas da igreja sem vínculo ativo em GC.', 'relatorios', 'Ver relatórios');
    x = c.gcs;
    if (x) h += indicador('GCs', x, num, 'pessoas em GCs', [num(x.ativos || 0) + ' GC(s) ativo(s)', vale(x.presencas) ? num(x.presencas) + ' presenças no período' : 'Sem chamada no período',
      x.semChamada ? num(x.semChamada) + ' GC(s) sem chamada há mais de 10 dias' : ''],
      'Vínculos ativos na data final (líderes e participantes), igual ao Planejamento. Sem chamada: mais de 10 dias desde o último encontro com presença, sem contar recesso.', 'gcs', 'Ver GCs');
    x = c.visitantes;
    if (x) h += indicador('Visitantes', x, num, 'presentes como visitante', [num(x.novos || 0) + (x.novos === 1 ? ' novo · ' : ' novos · ') + num(x.voltaram || 0) + (x.voltaram === 1 ? ' voltou' : ' voltaram'), x.fila ? num(x.fila) + ' na fila do pastor, sem GC' : ''],
      'Pessoas marcadas presentes como visitante em culto ou evento da igreja (mesma regra do Planejamento e de Relatórios). Quem estreou e voltou no período conta uma vez no total e aparece em “novos” e em “voltaram”.', 'cultos', 'Ver cultos');
    x = c.cultos;
    if (x) h += indicador('Cultos', x, num, 'presentes em média', [num(x.quantos || 0) + ' culto(s) com presença lançada', x.ultimo ? 'Último: ' + esc(x.ultimo.nome) + ' (' + br(x.ultimo.data) + '): ' + num(x.ultimo.presentes) : ''],
      'Média de presentes nos cultos e eventos da igreja com presença lançada. Eventos de ministério ficam de fora; por isso pode diferir da meta de presença do Planejamento.', 'cultos', 'Ver cultos');
    x = c.financeiro;
    if (x) h += indicador('Financeiro', x, dinheiro, 'resultado do período', [vale(x.entradas) ? 'Receitas ' + dinheiro(x.entradas) + ' · despesas ' + dinheiro(x.saidas) : '',
      vale(x.saldo) ? 'Saldo em contas: ' + dinheiro(x.saldo) : '', vale(x.vencidas) ? (x.vencidas ? num(x.vencidas) + ' conta(s) vencida(s): ' + dinheiro(x.vencidasValor) : 'Nenhuma conta vencida') : ''],
      'Só a entidade Igreja. Receitas menos despesas dos lançamentos efetivados, como no Relatório financeiro; transferências não entram. O painel do Financeiro pode mostrar outro número porque segue o caixa.', 'financeiro', 'Ver Financeiro');
    h += '</div></section>';

    var pl = d.planejamento;
    if (pl) {
      var corpoPl = pl.erro ? '<p class="g-muted">Resumo indisponível agora.</p>' : !pl.plano ? '<p class="g-muted">Sem plano publicado.</p>' :
        '<h2 class="g-card__title">' + esc(pl.plano.titulo) + (pl.plano.situacao === 'draft' ? ' ' + selo('rascunho', 'warning') : '') + '</h2>' +
        '<p class="g-sm g-muted">' + (pl.ciclo ? esc(pl.ciclo.titulo) + ' · ' + br(pl.ciclo.inicio) + ' a ' + br(pl.ciclo.fim) : 'Sem ciclo em andamento') + '</p>' +
        '<p>' + (pl.metas ? num(pl.emRisco) + ' de ' + num(pl.metas) + ' meta(s) em risco · ' : 'Sem metas · ') + num(pl.atrasadas) + ' ação(ões) atrasada(s)</p>' +
        ((pl.risco || []).length ? '<ul class="g-sm">' + pl.risco.map(function (m) { return '<li>' + esc(m.nome) + ': ' + num(m.atingimento) + '%</li>'; }).join('') + '</ul>' : '');
      h += '<div class="g-card gab-box gab-a-plan"><div class="g-eyebrow">Planejamento</div>' + corpoPl + linha(btn('ir|planejamento', 'Abrir planejamento')) + '</div>';
    }

    return h + '</div>';
  }
  var DEST = { cadastros: 'usuarios', fila: 'lv', devolutivas: 'planejamento', despesas: 'financeiro', lv: 'lv', eventos: 'cultos' };
  function ir(aba) { var g = G(); if (g && g.irAba) g.irAba(aba); }

  /* Relatórios usa a mesma regra de visitantes do Gabinete. null = sem a função ou sem permissão: fica a conta antiga. */
  P.visitantes = function (de, ate, antDe, antAte) {
    if (!igrejaId()) return null;
    var k = [igrejaId(), (cfg().usuario || {}).id, de, ate, antDe, antAte].join('|'), c = VIS[k] || (VIS[k] = {});
    if (!c.lendo && (!c.em || Date.now() - c.em > 120000)) {
      c.lendo = true;
      rpc('v39_rel_visitantes', { p_de: de, p_ate: ate, p_ant_de: antDe, p_ant_ate: antAte })
        .then(function (r) { c.v = { n: Number(r.n), ant: Number(r.ant) }; })
        .catch(function (e) { c.v = null; console.info('[2Gather][gabinete] visitantes indisponível', (e && e.message) || e); })
        .then(function () { c.lendo = false; c.em = Date.now(); var g = G(); if (g && g.render && cfg().aba === 'relatorios') g.render(); });
    }
    return c.v === undefined ? { carregando: true } : c.v;
  };

  P.html = function () { return '<div id="gab-raiz">' + corpo() + '</div>'; };
  function pintar() { var el = $('gab-raiz'); if (el) el.innerHTML = corpo(); }
  P.montar = function () { if (vista() === 'geral') carregarPainel(); else carregar(); };   // no calendário, carregar() traz os atendimentos

  /* ───── agendar (e remarcar): pastor › dia › horário › pessoa › confirmar ───── */
  function fluxo() {
    var f = S.fl; if (!f) return;
    var ag = f.agenda ? agendaPor(f.agenda) : null, h = '<h2 class="g-h2">' + (f.id ? 'Remarcar' : 'Agendar atendimento') + '</h2>';
    if (f.fim) return comprovante();
    var lista = agendas().filter(function (a) { return a.ativa && podeMarcar(a); });
    if (!ag && lista.length === 1) { f.agenda = lista[0].id; ag = lista[0]; }
    var chips = [];
    if (ag && lista.length > 1) chips.push(btn('volta|agenda', esc(ag.pastor) + ' ✎'));
    if (f.data) chips.push(btn('volta|data', br(f.data) + ' ✎'));
    if (f.hora) chips.push(btn('volta|hora', esc(f.hora) + ' ✎'));
    if (f.pessoa && !f.id) chips.push(btn('volta|pessoa', esc(f.pessoa.nome) + ' ✎'));
    if (chips.length) h += linha(chips.join(''));
    if (!ag) {
      h += '<p>Com qual pastor(a)?</p><div class="g-list">' + lista.map(function (a) {
        return '<button type="button" class="g-list__item" style="width:100%;border:0;text-align:left;font:inherit;cursor:pointer" data-gab="flAgenda|' + a.id + '"><span class="g-list__body"><span class="g-list__title">' + esc(a.pastor) + '</span><span class="g-list__meta">' +
          esc([a.local, (a.duracao || 30) + ' min'].filter(Boolean).join(' · ')) + (a.proximoLivre ? ' · próximo livre: ' + esc(quando(a.proximoLivre.data, a.proximoLivre.hora)) : ' · sem horários livres') + '</span></span></button>'; }).join('') + '</div>';
      if (!lista.length) h += '<div class="g-empty">Nenhuma agenda disponível para você.</div>';
    } else if (!f.data) {
      var ds = [], i; for (i = 0; i < 90 && ds.length < 28; i++) { var d = soma(hoje(), i); if (livres(ag, d).length) ds.push(d); }
      h += ds.length ? '<p>Qual dia?</p><div class="dstrip" style="flex-wrap:wrap">' + ds.map(function (x) {
        return '<button type="button" class="dch' + ferCls(x) + '" title="' + esc(ferDica(x)) + '" data-gab="flDia|' + x + '"><small>' + DIAS[pd(x).getDay()].slice(0, 3) + '</small><b>' + pad(pd(x).getDate()) + '</b><small>' + MESES[pd(x).getMonth()] + '</small><i>' + livres(ag, x).length + (livres(ag, x).length === 1 ? ' livre' : ' livres') + '</i></button>'; }).join('') + '</div>'
        : '<div class="g-alert g-alert--warning">' + (temHorarios(ag) ? 'Sem horários livres nos próximos 90 dias.' : 'O pastor ainda não informou os horários.') + '</div>';
    } else if (!f.hora) {
      var lv = livres(ag, f.data);
      h += '<p>Qual horário? (' + DIAS[pd(f.data).getDay()] + ') ' + ferSelo(f.data) + '</p>' + (lv.length ? '<div class="hgrid">' + lv.map(function (s) { return '<button type="button" data-gab="flHora|' + s.hora + '">' + s.hora + '</button>'; }).join('') + '</div>' : '<div class="g-empty">Sem horários livres neste dia.</div>');
    } else if (f.id) {
      h += '<p>Remarcar para <b>' + esc(quando(f.data, f.hora)) + '</b> com ' + esc(ag.pastor) + '?</p>' + grande('flRemarcar|', 'Confirmar remarcação');
    } else if (!f.pessoa) {
      h += '<label class="g-field-label" for="gab-busca">Quem será atendido?</label><input class="g-input" id="gab-busca" placeholder="Nome ou telefone (mín. 3 letras)" autocomplete="off" value="' + esc(f.q) + '">' +
        '<div id="gab-res">' + resultados(f) + '</div>' + grande('novaPessoa|', '+ Cadastrar nova pessoa', 'outline');
    } else {
      h += '<label class="g-field-label" for="gab-assunto">Assunto (opcional; só o pastor vê)</label><textarea class="g-textarea" id="gab-assunto" rows="3" maxlength="300">' + esc(f.assunto) + '</textarea>' +
        (f.pessoa.autorizou === false ? '<label class="g-check"><input type="checkbox" id="gab-aut"> <span>Confirmo que a pessoa <b>autorizou o uso dos dados</b> (LGPD) para este atendimento.</span></label>' +
          '<label class="g-field-label" for="gab-resp">Responsável que autorizou (obrigatório para menor de 18 anos)</label><input class="g-input" id="gab-resp">' : '') +
        grande('flConfirmar|', 'Agendar atendimento');
    }
    modal(h + grande('fechar|', 'Cancelar', 'ghost'));
  }
  function resultados(f) {
    if (!f.res) return '<p class="g-help">Digite para buscar. Se a pessoa ainda não tem cadastro, toque em “Cadastrar nova pessoa”.</p>';
    if (!f.res.length) return '<p class="g-help">Ninguém encontrado.</p>';
    return '<div class="g-list">' + f.res.map(function (x) {
      return '<button type="button" class="g-list__item" style="width:100%;border:0;text-align:left;font:inherit;cursor:pointer" data-gab="flPessoa|' + x.id + '"><span class="g-avatar" aria-hidden="true">' + iniciais(x.nome) + '</span><span class="g-list__body"><span class="g-list__title">' + esc(x.nome) + '</span><span class="g-list__meta">' +
        esc([x.codigo, x.bairro, x.fone4 ? 'tel. final ' + x.fone4 : ''].filter(Boolean).join(' · ')) + '</span></span></button>'; }).join('') + '</div>';
  }
  var buscaT = null;
  function buscar(q) {
    var f = S.fl; if (!f) return; f.q = q; clearTimeout(buscaT);
    buscaT = setTimeout(function () {
      if (q.trim().length < 3 && q.replace(/\D/g, '').length < 4) { f.res = null; if ($('gab-res')) $('gab-res').innerHTML = resultados(f); return; }
      rpc('v39_gab_people', { p_q: q.trim() }).then(function (r) { if (S.fl !== f || f.q !== q) return; f.res = (r && r.itens) || []; if ($('gab-res')) $('gab-res').innerHTML = resultados(f); }).catch(falha);
    }, 350);
  }
  function formPessoa() {
    var f = S.fl, g = G();
    modal('<h2 class="g-h2">Cadastrar pessoa</h2><p class="g-muted">Antes, procure pelo nome ou telefone: o cadastro é único.</p>' +
      '<label class="g-field-label" for="gab-nome">Nome completo *</label><input class="g-input" id="gab-nome" autocomplete="off" value="' + esc(/\d/.test(f.q) ? '' : f.q) + '">' +
      '<label class="g-field-label" for="gab-fone">WhatsApp</label><input class="g-input" id="gab-fone" type="tel" inputmode="numeric" placeholder="(16) 99999-0000">' +
      '<label class="g-field-label" for="gab-nasc">Nascimento</label><input class="g-input" id="gab-nasc" type="date">' +
      '<label class="g-field-label" for="gab-sexo">Sexo</label><select class="g-select" id="gab-sexo"><option value="">—</option><option>Feminino</option><option>Masculino</option></select>' +
      '<label class="g-field-label" for="gab-bairro">Bairro</label><input class="g-input" id="gab-bairro" list="gab-bairros" autocomplete="off"><datalist id="gab-bairros">' +
        (g && g.bairros ? g.bairros() : []).map(function (b) { return '<option value="' + esc(b) + '">'; }).join('') + '</datalist>' +
      '<label class="g-field-label" for="gab-cidade">Cidade</label><input class="g-input" id="gab-cidade" value="' + esc(g && g.cidade ? g.cidade() : '') + '">' +
      '<label class="g-field-label" for="gab-foto">Foto (opcional)</label><input class="g-input" id="gab-foto" type="file" accept="image/*">' +
      '<label class="g-field-label" for="gab-resp">Responsável que autorizou (menor de 18 anos)</label><input class="g-input" id="gab-resp">' +
      '<label class="g-check"><input type="checkbox" id="gab-aut"> <span>A pessoa <b>autorizou o uso dos dados e da imagem</b> pela igreja (LGPD) *</span></label>' +
      grande('salvarPessoa|', 'Cadastrar') + grande('volta|pessoa', 'Voltar', 'ghost'));
  }
  function escolher(p) { S.fl.pessoa = { id: p.id, nome: p.nome, codigo: p.codigo, autorizou: p.autorizou }; fluxo(); }
  function salvarPessoa(confirmarNovo, el) {
    var f = S.fl, p;
    if (confirmarNovo) p = Object.assign({}, f.novo, { confirmarNovo: true });
    else {
      if (val('gab-nome').length < 3) return toast('Informe o nome completo.', true);
      if (!$('gab-aut').checked) return toast('Sem a autorização da pessoa não é possível fazer o cadastro (LGPD).', true);
      p = f.novo = { nome: val('gab-nome'), fone: val('gab-fone'), nasc: val('gab-nasc'), sexo: val('gab-sexo'), bairro: val('gab-bairro'), cidade: val('gab-cidade'), responsavel: val('gab-resp'), autorizou: 'Sim' };
      f.foto = $('gab-foto') && $('gab-foto').files && $('gab-foto').files[0] || null;
    }
    ocupar(el, rpc('v39_gab_people_create', { p: p }).then(function (r) {
      if (S.fl !== f) return;   // saiu da conta ou fechou enquanto gravava
      if (r && r.precisaConfirmar) {
        f.cand = r.candidatos || [];
        return modal('<h2 class="g-h2">Já existe alguém com este nome</h2><p>É a mesma pessoa?</p><div class="g-list">' + f.cand.map(function (x) {
          return '<button type="button" class="g-list__item" style="width:100%;border:0;text-align:left;font:inherit;cursor:pointer" data-gab="mesmaPessoa|' + x.id + '"><span class="g-list__body"><span class="g-list__title">' + esc(x.nome) + '</span><span class="g-list__meta">' + esc([x.codigo, x.bairro].filter(Boolean).join(' · ')) + '</span></span></button>'; }).join('') + '</div>' +
          grande('pessoaNova|', 'Não, é outra pessoa: cadastrar', 'outline') + grande('volta|pessoa', 'Voltar', 'ghost'));
      }
      if (r.existente) avisarNaoGravado(f, 'Esta pessoa já estava cadastrada: ' + r.pessoa.codigo + '.'); else toast('Cadastro feito ✓ ' + r.pessoa.codigo);
      if (r.existente || !f.foto) return escolher(r.pessoa);   // foto só entra em cadastro novo: nunca troca a de quem já existe
      return enviarFoto(r.pessoa.id, f.foto).catch(function (e) { toast('O cadastro foi feito, mas a foto não foi salva: ' + msg(e), true); })
        .then(function () { if (S.fl === f) escolher(r.pessoa); });
    }));
  }
  function reduzirFoto(arq) {   // no máximo 800 px, JPEG
    return new Promise(function (ok, er) {
      var u = URL.createObjectURL(arq), im = new Image();
      im.onerror = function () { URL.revokeObjectURL(u); er(new Error('Não foi possível ler a imagem.')); };
      im.onload = function () {
        var k = Math.min(1, 800 / Math.max(im.width, im.height)), c = document.createElement('canvas');
        c.width = Math.round(im.width * k); c.height = Math.round(im.height * k);
        c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); URL.revokeObjectURL(u);
        c.toBlob(function (b) { if (b) ok(b); else er(new Error('Não foi possível preparar a imagem.')); }, 'image/jpeg', 0.82);
      };
      im.src = u;
    });
  }
  function enviarFoto(pid, arq) {
    var id = window.crypto && crypto.randomUUID ? String(crypto.randomUUID()).toLowerCase()
      : 'xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx'.replace(/x/g, function () { return Math.floor(Math.random() * 16).toString(16); });
    var path = igrejaId() + '/people/' + pid + '/' + id + '.jpg';
    return reduzirFoto(arq).then(function (blob) {
      return window.G2_V39.client.storage.from('person-photos').upload(path, blob, { contentType: 'image/jpeg', upsert: false });
    }).then(function (r) {
      if (r.error) throw r.error;
      return rpc('v39_inst_register_photo', { p_person_id: pid, p_storage_path: path, p_original_file_name: 'foto.jpg', p_checksum_sha256: null });
    }).then(function () { delete S.fotos[pid]; });
  }
  function avisarNaoGravado(f, inicio) {   // cadastro que já existe não é alterado: diz o que foi digitado e ficou de fora
    var n = f.novo || {}, fora = [n.bairro && 'bairro', n.cidade && 'cidade', f.foto && 'foto'].filter(Boolean);
    var t = inicio + (fora.length ? ' Não foram gravados (digitados agora): ' + fora.join(', ') + '.' : '');
    if (t) toast(t, fora.length > 0);
  }
  function ocupar(el, pr) {   // evita duplo toque enquanto grava
    if (el) el.disabled = true;
    return pr.catch(falha).then(function () { if (el) el.disabled = false; });
  }
  function confirmarAgendar(el) {
    var f = S.fl; f.assunto = val('gab-assunto');
    var p = { agendaId: f.agenda, data: f.data, hora: f.hora, pessoaId: f.pessoa.id, assunto: f.assunto };
    if (f.pessoa.autorizou === false) {
      if (!$('gab-aut').checked) return toast('Confirme a autorização de uso dos dados.', true);
      p.autorizou = true; p.responsavel = val('gab-resp');
    }
    ocupar(el, rpc('v39_gab_schedule', { p: p }).then(function (r) { f.fim = r; return carregar(true).then(fluxo); })
      .catch(function (e) { falha(e); if (/SLOT_|DATE_IN_PAST/.test(String(e && (e.message + ' ' + e.details)))) { f.hora = ''; return carregar(true).then(fluxo); } }));
  }
  function textoComprovante() {
    var f = S.fl, c = f.fim, ag = agendaPor(f.agenda) || {};
    return '✅ *Atendimento ' + (f.id ? 'remarcado' : 'agendado') + '*\nProtocolo: ' + c.protocolo + '\nAtendimento pastoral — ' + (ag.pastor || '') + '\n📅 ' + DIAS[pd(c.data).getDay()].toLowerCase() + ', ' + br(c.data) + ' às ' + c.inicio +   // ds-exception: texto da mensagem enviada por WhatsApp (o mesmo da agenda atual)
      (ag.local ? '\n📍 ' + ag.local : '') + '\n👤 ' + f.pessoa.nome + (f.pessoa.codigo ? ' (' + f.pessoa.codigo + ')' : '') + '\n\nChegue 10 minutos antes. Se não puder vir, avise com antecedência. 🙏\n' + igrejaNome();   // ds-exception: texto da mensagem enviada por WhatsApp (o mesmo da agenda atual)
  }
  function comprovante() {
    var f = S.fl, c = f.fim, ag = agendaPor(f.agenda) || {}, av = c.avisos || [];
    modal('<h2 class="g-h2">' + (f.id ? 'Remarcado' : 'Agendado') + ' ✓</h2><p>Protocolo <b>' + esc(c.protocolo) + '</b></p>' +
      cartao('<div><b>Com:</b> ' + esc(ag.pastor) + '</div><div><b>Quando:</b> ' + DIAS[pd(c.data).getDay()] + ', ' + br(c.data) + ' · ' + esc(c.inicio) + '</div>' +
        (ag.local ? '<div><b>Local:</b> ' + esc(ag.local) + '</div>' : '') + '<div><b>Pessoa:</b> ' + esc(f.pessoa.nome) + '</div>') +
      (av.length ? '<div class="g-alert g-alert--warning">Atenção: o pastor tem ' + av.map(function (x) { return esc(x.nome); }).join(', ') + ' neste mesmo horário.</div>' : '') +
      (window.G2_AUTO ? window.G2_AUTO.marca('gab_agendamento') : '') +   // etiqueta de envio automático (GAB_3: ação gab_agendamento)
      '<div data-g2-man="gab_agendamento">' + grande('compartilhar|', 'Enviar comprovante (WhatsApp)') + '</div>' + grande('agendar|', 'Novo agendamento', 'outline') + grande('fechar|', 'Concluir', 'ghost'));
  }

  /* ───── situação ───── */
  function situacao(a, status, motivo, el) {
    ocupar(el, rpc('v39_gab_set_status', { p: { id: a.id, status: status, motivo: motivo || '' } }).then(function () {
      toast(status === 'cancelled' ? 'Atendimento cancelado' : status === 'no_show' ? 'Falta registrada' : 'Atualizado ✓'); return carregar(true);
    }));
  }

  /* ───── horários do pastor ───── */
  function formHorarios(id) {
    var a = id ? agendaPor(id) : null, hs = (a && a.horarios) || [];
    var h = '<h2 class="g-h2">Meus horários</h2>' +
      '<label class="g-field-label" for="gab-tit">Título da agenda *</label><input class="g-input" id="gab-tit" value="' + esc(a ? a.titulo : 'Atendimento pastoral') + '">' +
      '<label class="g-field-label" for="gab-local">Local</label><input class="g-input" id="gab-local" value="' + esc(a ? a.local : '') + '">' +
      '<label class="g-field-label" for="gab-dur">Duração de cada atendimento (minutos)</label><input class="g-input" id="gab-dur" type="number" min="10" max="240" step="5" value="' + esc(a ? a.duracao : 30) + '">' +
      (a ? '<label class="g-check"><input type="checkbox" id="gab-ativa"' + (a.ativa ? ' checked' : '') + '> <span>Agenda ativa (aceita marcação)</span></label>' : '') +
      '<h3 class="g-section-title">Semana padrão</h3><p class="g-help">Deixe em branco os dias sem atendimento.</p>';
    /* GAB-5B: todos os dias com a mesma quantidade de linhas, para a cópia da segunda não perder período */
    var n = 2;
    [0, 1, 2, 3, 4, 5, 6].forEach(function (d) { n = Math.max(n, hs.filter(function (x) { return +x.dow === d; }).length); });
    [1, 2, 3, 4, 5, 6, 0].forEach(function (d) {
      var p = hs.filter(function (x) { return +x.dow === d; }).sort(function (x, y) { return x.ini < y.ini ? -1 : 1; }), i;
      h += '<fieldset style="border:0;padding:0;margin:0 0 var(--g-s2)"><legend class="g-field-label">' + DIAS[d] + '</legend>' +
        '<div class="g-help" aria-hidden="true" style="display:flex;gap:var(--g-s2)"><span style="flex:1">Início</span><span style="flex:1">Fim</span></div>';
      for (i = 0; i < n; i++) h += '<div style="display:flex;gap:var(--g-s2);margin-bottom:var(--g-s1)"><input class="g-input" type="time" data-gab-h="' + d + '-' + i + '-ini" aria-label="' + DIAS[d] + ', início" value="' + esc(p[i] ? p[i].ini : '') + '" style="min-width:0;flex:1">' +
        '<input class="g-input" type="time" data-gab-h="' + d + '-' + i + '-fim" aria-label="' + DIAS[d] + ', fim" value="' + esc(p[i] ? p[i].fim : '') + '" style="min-width:0;flex:1"></div>';
      h += '</fieldset>';
      if (d === 1) h += '<p>' + btn('copiarSegunda|', 'Copiar segunda para terça a sexta') + '</p>';
    });
    modal(h + grande('salvarHorarios|' + (id || ''), 'Salvar horários') + grande('fechar|', 'Cancelar', 'ghost'));
  }
  function copiarSegunda() {
    Array.prototype.forEach.call(document.querySelectorAll('[data-gab-h^="1-"]'), function (e) {
      var resto = e.getAttribute('data-gab-h').slice(1);
      [2, 3, 4, 5].forEach(function (d) { var alvo = document.querySelector('[data-gab-h="' + d + resto + '"]'); if (alvo) alvo.value = e.value; });
    });
    toast('Copiado para terça a sexta. Confira e salve.');
  }
  function salvarHorarios(id, el) {
    var m = {}, hs = [], ruim = false;
    Array.prototype.forEach.call(document.querySelectorAll('[data-gab-h]'), function (e) { var k = e.getAttribute('data-gab-h').split('-'), c = k[0] + '-' + k[1]; (m[c] = m[c] || { dow: +k[0], ini: '', fim: '' })[k[2]] = e.value; });
    Object.keys(m).forEach(function (k) { var x = m[k]; if (!x.ini && !x.fim) return; if (!x.ini || !x.fim || x.ini >= x.fim) ruim = true; hs.push(x); });
    if (ruim) return toast('Preencha início e fim de cada período (início antes do fim).', true);
    var p = { id: id || '', titulo: val('gab-tit'), local: val('gab-local'), duracao: +val('gab-dur') || 30, horarios: hs };
    if ($('gab-ativa')) p.ativa = $('gab-ativa').checked;
    ocupar(el, rpc('v39_gab_agenda_save', { p: p }).then(function (r) { S.agenda = (r && r.id) || S.agenda; fechar(); toast('Horários salvos ✓'); return carregar(true); }));
  }
  function formExcecao(tipo, agId) {
    var indisp = tipo === 'unavailable';
    S.exc = { tipo: tipo, agendaId: agId };
    modal('<h2 class="g-h2">' + (indisp ? 'Ficar indisponível' : 'Abrir horário extra') + '</h2>' +
      '<label class="g-field-label" for="gab-de">' + (indisp ? 'De' : 'Data') + '</label><input class="g-input" type="date" id="gab-de" min="' + hoje() + '" value="' + esc(S.dia >= hoje() ? S.dia : hoje()) + '">' +
      (indisp ? '<label class="g-field-label" for="gab-ate">Até (vazio = só este dia)</label><input class="g-input" type="date" id="gab-ate" min="' + hoje() + '">' +
        '<label class="g-check"><input type="checkbox" id="gab-dia" checked> <span>Dia inteiro</span></label>' : '') +
      '<div id="gab-horas"' + (indisp ? ' class="hide"' : '') + '><label class="g-field-label" for="gab-ini">Das</label><input class="g-input" type="time" id="gab-ini"><label class="g-field-label" for="gab-fim">Até</label><input class="g-input" type="time" id="gab-fim"></div>' +
      (indisp ? '<label class="g-field-label" for="gab-mot">Motivo (só você vê)</label><input class="g-input" id="gab-mot" maxlength="200">' : '') +
      grande('salvarExc|', indisp ? 'Bloquear' : 'Abrir horário') + grande('fechar|', 'Cancelar', 'ghost'));
  }
  function salvarExcecao(confirmar, el) {
    var x = S.exc; if (!x) return;
    var p = x.p;
    if (!confirmar) {
      var inteiro = $('gab-dia') && $('gab-dia').checked;
      p = { agendaId: x.agendaId, tipo: x.tipo, de: val('gab-de'), ate: val('gab-ate'), ini: inteiro ? '' : val('gab-ini'), fim: inteiro ? '' : val('gab-fim'), motivo: val('gab-mot') };
      if (!p.de) return toast('Informe a data.', true);
      if (!inteiro && (!p.ini || !p.fim || p.ini >= p.fim)) return toast('Informe o horário (início antes do fim).', true);
      x.p = p;
    } else p = Object.assign({}, p, { confirmar: true });
    ocupar(el, rpc('v39_gab_availability_save', { p: p }).then(function (r) {
      if (r && r.precisaConfirmar) return S.exc !== x ? null : modal('<h2 class="g-h2">Há atendimentos neste período</h2><p>Eles <b>continuam marcados</b>, com o selo “Remarcar”. Nada é cancelado.</p><div class="g-list">' +
        (r.atendimentos || []).map(function (a) { return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + esc(a.pessoaNome) + '</div><div class="g-list__meta">' + br(a.data) + ' às ' + esc(a.inicio) + '</div></div></div>'; }).join('') + '</div>' +
        grande('confirmarExc|', 'Bloquear mesmo assim') + grande('fechar|', 'Cancelar', 'ghost'));
      fechar(); toast(x.tipo === 'extra' ? 'Horário extra aberto ✓' : 'Período bloqueado ✓'); return carregar(true);
    }));
  }

  /* ───── atender: anotação reservada (cifrada no banco, só o dono) ───── */
  function cartaoNota(e, i) {
    return cartao('<div class="g-eyebrow">' + br(e.data) + ' · ' + esc(e.hora || '') + '</div>' + CAMPOS.map(function (c) { return e[c[0]] ? '<div class="g-sm" style="white-space:pre-line"><b>' + c[1] + ':</b> ' + esc(e[c[0]]) + '</div>' : ''; }).join('') +
      (e.retorno ? '<div class="g-sm g-muted">Retorno sugerido: ' + br(e.retorno) + '</div>' : '') + btn('imprimir|' + i, 'Imprimir / PDF'));
  }
  function atender(id) {
    var a = atendPor(id), ag = a && agendaPor(a.agendaId);
    if (!a || !ag || !ag.minha) return toast('Somente quem atende abre este atendimento.', true);
    var pr = S.pr = { id: a.id, pessoaId: a.pessoaId, itens: [], atual: {}, a: a };
    buscarFoto(a.pessoaId);
    modal('<div style="display:flex;gap:var(--g-s3);align-items:center"><span id="gab-pr-foto">' + avatar(a.pessoaId, a.pessoaNome) + '</span><div><h2 class="g-h2">' + esc(a.pessoaNome || 'Atendimento') + '</h2>' +
      '<div class="g-sm g-muted">' + esc([a.pessoaCodigo, br(a.data) + ' às ' + a.inicio, a.protocolo].filter(Boolean).join(' · ')) + '</div>' + pill(a.status) + '</div></div>' +
      '<div id="gab-ficha" data-id="' + esc(a.id) + '" style="margin-top:var(--g-s2)"></div>' +
      '<div class="g-alert g-alert--warning" style="margin-top:var(--g-s3)">Anotações <b>cifradas</b>: ficam somente com você.</div>' +
      (a.assunto ? '<p><b>Assunto informado no agendamento:</b><br>' + esc(a.assunto) + '</p>' : '') +
      '<div id="gab-pr"><div class="g-empty">Abrindo as anotações…</div></div>');
    carregarFicha(a.id);
    comPrazo(rpc('v39_gab_note_list', { p_person_id: a.pessoaId })).then(function (r) {
      if (S.pr !== pr || !$('gab-pr')) return;
      var itens = (r && r.itens) || [];
      pr.atual = itens.filter(function (e) { return e.atendimentoId === a.id; })[0] || {};
      pr.itens = itens.filter(function (e) { return e.atendimentoId !== a.id; });
      if (r && r.invalidos) toast(r.invalidos + ' anotação(ões) não puderam ser abertas (integridade). Avise o administrador.', true);
      var pend = a.status === 'scheduled' || a.status === 'confirmed', fechado = a.status === 'cancelled' || a.status === 'rescheduled';
      $('gab-pr').innerHTML = (fechado ? '' : CAMPOS.filter(function (c) { return c[3] || pr.atual[c[0]]; }).map(function (c) {
        return '<label class="g-field-label" for="gab-n-' + c[0] + '">' + c[1] + '</label><textarea class="g-textarea" id="gab-n-' + c[0] + '" rows="' + c[2] + '" maxlength="6000">' + esc(pr.atual[c[0]] || '') + '</textarea>'; }).join('') +
        '<label class="g-field-label" for="gab-n-retorno">Retorno sugerido em</label><input class="g-input" type="date" id="gab-n-retorno" value="' + esc(pr.atual.retorno || '') + '">' +
        (pend && a.data <= hoje() ? grande('salvarNota|1', 'Salvar e marcar como atendido') : '') + grande('salvarNota|0', 'Salvar anotações', pend ? 'outline' : 'primary') +
        (pend && a.data <= hoje() ? grande('faltou|' + a.id, 'Registrar falta', 'danger-text') : '') + grande('imprimir|atual', 'Imprimir / PDF do atendimento', 'outline')) +
        '<h3 class="g-section-title">Histórico · ' + pr.itens.length + '</h3>' + (pr.itens.length ? grande('imprimir|tudo', 'Imprimir / salvar PDF de todo o histórico', 'outline') + pr.itens.map(cartaoNota).join('') : '<div class="g-empty">Nenhuma anotação anterior.</div>') +
        grande('fechar|', 'Fechar', 'ghost');
    }).catch(function (e) { if (S.pr === pr && $('gab-pr')) $('gab-pr').innerHTML = '<div class="g-alert g-alert--danger">' + esc(msg(e)) + '</div>' + grande('atender|' + a.id, 'Tentar de novo', 'outline') + grande('fechar|', 'Fechar', 'ghost'); });
  }
  function lerNota() {
    var p = {};
    CAMPOS.forEach(function (c) { var e = $('gab-n-' + c[0]); p[c[0]] = e ? e.value : (S.pr.atual[c[0]] || ''); });
    p.retorno = val('gab-n-retorno');
    return p;
  }
  function salvarNota(marcar, el) {
    var pr = S.pr, p = lerNota(), tem = p.retorno || CAMPOS.some(function (c) { return String(p[c[0]]).trim(); });
    p.atendimentoId = pr.id;
    if (!tem && !marcar) return toast('Escreva alguma anotação antes de salvar.', true);
    ocupar(el, (tem ? rpc('v39_gab_note_save', { p: p }) : Promise.resolve())
      .then(function () { return marcar ? rpc('v39_gab_set_status', { p: { id: pr.id, status: 'completed' } }) : null; })
      .then(function () { fechar(); toast(marcar ? 'Atendimento registrado ✓' : 'Anotações salvas ✓'); return carregar(true); }));
  }
  function documento(notas, lg) {
    var via = Number(lg.via) || 1, marca = via > 1 ? via + 'ª via' : '';
    var a = S.pr.a, ag = agendaPor(a.agendaId) || {};
    var css = 'body{font:13px/1.5 Arial,Helvetica,sans-serif;padding:22px}h1{font-size:18px;margin:0}h2{font-size:14px;margin:14px 0 4px;border-bottom:1px solid}p{white-space:pre-wrap;margin:4px 0}small{font-size:11px}@page{margin:12mm}';   // ds-exception: documento impresso, fora do app
    return '<!doctype html><html><head><meta charset="utf-8"><title>' + esc('Anotações pastorais · ' + a.pessoaNome) + '</title><style>' + css + '</style></head><body><h1>' + esc(igrejaNome()) + '</h1><small>Anotações pastorais · ' + esc(ag.pastor || '') + '</small>' +
      (marca ? '<p><b>' + marca + ' · reimpressa em ' + br(hoje()) + '</b></p>' : '') +
      '<p><b>' + esc(a.pessoaNome) + '</b>' + (a.pessoaCodigo ? ' · Cód. ' + esc(a.pessoaCodigo) : '') + '</p>' + notas.map(function (e) {
        return '<h2>Atendimento de ' + br(e.data) + ' às ' + esc(e.hora || '') + '</h2>' + CAMPOS.map(function (c) { return String(e[c[0]] || '').trim() ? '<p><b>' + c[1] + ':</b> ' + esc(e[c[0]]) + '</p>' : ''; }).join('') + (e.retorno ? '<p><b>Retorno sugerido em:</b> ' + br(e.retorno) + '</p>' : '');
      }).join('') + '<p><small>Documento confidencial, protegido pela LGPD. Impresso' + (lg.impressoPor ? ' por ' + esc(lg.impressoPor) : '') + ' em ' + br(hoje()) + (marca ? ' (' + marca + ')' : '') + '. Não compartilhe.</small></p></body></html>';
  }
  function imprimir(v, b, c, el) {
    var pr = S.pr; if (!pr) return;
    var a = pr.a, form = Object.assign({ data: a.data, hora: a.inicio }, $('gab-n-queixa') ? lerNota() : pr.atual);
    var tem = function (e) { return e.retorno || CAMPOS.some(function (c) { return String(e[c[0]] || '').trim(); }); };
    var notas = v === 'atual' ? [form] : v === 'tudo' ? [form].concat(pr.itens) : [pr.itens[+v]];
    notas = notas.filter(function (e) { return e && tem(e); });
    if (!notas.length) return toast('Não há anotações para imprimir.', true);
    var tipo = v === 'tudo' ? 'historico' : 'atendimento';
    var p = { tipo: tipo, pessoaId: pr.pessoaId, atendimentoId: tipo === 'historico' ? null : v === 'atual' ? pr.id : notas[0].atendimentoId };
    /* primeiro registra quem imprimiu (e recebe o nº da via); sem registro não imprime */
    ocupar(el, rpc('v39_gab_print_log', { p: p }).catch(function (e) { if (faltaRpc(e)) return { via: 1 }; throw e; })
      .then(function (lg) { if (S.pr !== pr) return; abrirImpressao(documento(notas, lg || {})); if (lg && lg.via > 1) toast(lg.via + 'ª via: a reimpressão ficou registrada.'); }));
  }
  function abrirImpressao(html) {
    try {
      var f = document.createElement('iframe'); f.setAttribute('aria-hidden', 'true'); f.setAttribute('data-gab-print', '1'); f.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0';
      document.body.appendChild(f);
      var d = f.contentWindow.document; d.open(); d.write(html); d.close();
      setTimeout(function () { if (!f.parentNode) return; try { f.contentWindow.focus(); f.contentWindow.print(); } catch (e) { toast('Não foi possível abrir a impressão neste aparelho.', true); } setTimeout(function () { if (f.parentNode) f.parentNode.removeChild(f); }, 90000); }, 600);
    } catch (e) { toast('Não foi possível abrir a impressão neste aparelho.', true); }
  }

  /* ───── ações ───── */
  function irSemana(v) {
    var n = +v, ini = n === 0 ? semanaDe(hoje()) : soma(S.ini || semanaDe(hoje()), 7 * n);
    S.ini = ini; S.dia = n === 0 ? hoje() : ini;
    if (ini < S.de || soma(ini, 6) > S.ate) { S.de = soma(ini, -365); S.ate = soma(ini, 365); carregar(true); }
    pintar();
  }
  var A = {
    vista: function (v) { S.vista = v; pintar(); P.montar(); },
    calDia: function (agId, dia) { S.vista = 'agenda'; S.agenda = agId; S.aba = 'semana'; S.dia = dia; S.ini = semanaDe(dia); pintar(); carregar(); },
    periodo: function (v) { S.periodo = v; pintar(); carregarPainel(true); },
    recarregarPainel: function () { S.pnErro = ''; S.pdEm = 0; carregarPainel(true); pintar(); },
    ir: ir,
    verDia: function (agId) { S.vista = 'agenda'; S.agenda = agId; S.aba = 'semana'; S.dia = hoje(); S.ini = semanaDe(S.dia); pintar(); carregar(true); },
    pend: function (k) {
      if (k === 'pedidos' && window.G2_PUBLICO) return window.G2_PUBLICO.pedidos();
      if (k === 'eventos' && window.G2_LOC && window.G2_LOC.aprovacoes) { S.pdEm = 0; return window.G2_LOC.aprovacoes(); }
      if (k === 'atendimentos') { S.vista = 'agenda'; pintar(); return carregar(true); }
      S.pdEm = 0; ir(DEST[k]);
    },
    escrever: function () { window.G2_PUBLICO.palavra({ depois: relerPainel }); },
    editarPalavra: function (id) { window.G2_PUBLICO.palavra({ editar: id, depois: relerPainel }); },
    excluirPalavra: function (id) { window.G2_PUBLICO.excluirPalavra(id, relerPainel); },
    recarregar: function () { carregar(true); }, fechar: function () { S.fl = null; S.pr = null; S.exc = null; fechar(); },
    pastor: function (id) { S.agenda = id; S.aba = 'semana'; pintar(); }, aba: function (v) { S.aba = v; pintar(); },
    semana: irSemana, dia: function (d) { S.dia = d; pintar(); },
    agendar: function (agId, data, hora) { S.fl = { agenda: agId || '', data: data || '', hora: hora || '', q: '', res: null, pessoa: null, assunto: '', fim: null }; fluxo(); },
    remarcar: function (id) { var a = atendPor(id); if (!a) return; S.fl = { id: a.id, agenda: (agendaPor(a.agendaId) || {}).ativa ? a.agendaId : '', data: '', hora: '', pessoa: { id: a.pessoaId, nome: a.pessoaNome, codigo: a.pessoaCodigo }, fim: null }; if (!marcaDeTodos()) S.fl.agenda = a.agendaId; fluxo(); },
    volta: function (p) { var f = S.fl; if (!f) return; if (p === 'agenda') { f.agenda = ''; f.data = ''; f.hora = ''; } else if (p === 'data') { f.data = ''; f.hora = ''; } else if (p === 'hora') f.hora = ''; if (!f.id && p !== 'hora') f.pessoa = null; if (p === 'pessoa') f.pessoa = null; fluxo(); },
    flAgenda: function (id) { S.fl.agenda = id; fluxo(); }, flDia: function (d) { S.fl.data = d; fluxo(); }, flHora: function (h) { S.fl.hora = h; fluxo(); },
    flPessoa: function (id) { var x = (S.fl.res || []).filter(function (r) { return r.id === id; })[0]; if (x) escolher(x); },
    novaPessoa: formPessoa, salvarPessoa: function (a, b, c, el) { salvarPessoa(false, el); }, pessoaNova: function (a, b, c, el) { salvarPessoa(true, el); },
    mesmaPessoa: function (id) { var x = (S.fl.cand || []).filter(function (r) { return r.id === id; })[0]; if (x) { avisarNaoGravado(S.fl, ''); escolher({ id: x.id, nome: x.nome, codigo: x.codigo, autorizou: false }); } },
    flConfirmar: function (a, b, c, el) { confirmarAgendar(el); },
    flRemarcar: function (a, b, c, el) {
      var f = S.fl;
      ocupar(el, rpc('v39_gab_reschedule', { p: { id: f.id, agendaId: f.agenda, data: f.data, hora: f.hora } }).then(function (r) { f.fim = r; return carregar(true).then(fluxo); })
        .catch(function (e) { falha(e); f.hora = ''; return carregar(true).then(fluxo); }));
    },
    compartilhar: function () { var t = textoComprovante(); if (navigator.share) navigator.share({ text: t }).catch(function () {}); else window.open('https://wa.me/?text=' + encodeURIComponent(t), '_blank'); },
    confirmar: function (id, b, c, el) { var a = atendPor(id); if (a) situacao(a, 'confirmed', '', el); },
    faltou: function (id, b, c, el) { var a = atendPor(id); if (!a) return; G().gConfirmar('Registrar falta?', a.protocolo || '', 'Sim, registrar', function () { if ($('gab-pr')) fechar(); situacao(a, 'no_show', '', el); }); },
    cancelar: function (id) {
      var a = atendPor(id); if (!a) return;
      window.gPedirTexto({ texto: 'Cancelar o atendimento ' + a.protocolo + '? O horário volta a ficar livre.\nInforme o motivo (mín. 3 letras):', valor: '',
        erro: function (v) { return v.trim().length < 3 ? 'Informe o motivo do cancelamento (mín. 3 letras).' : ''; } }).then(function (m) { if (m !== null) situacao(a, 'cancelled', m.trim()); });
    },
    /* GAB-6/7: excluir agenda (Pastor Presidente ou Master; o banco confere). Só marca, com motivo; nada é apagado. */
    excluirAgenda: function (id) {
      window.gPedirTexto({ texto: 'Pedir a exclusão desta agenda? Ela para de aceitar marcações e a Secretaria confirma. Os atendimentos pendentes serão cancelados para reagendar; o histórico fica guardado.\nInforme o motivo (mín. 3 letras):', valor: '',
        erro: function (v) { return v.trim().length < 3 ? 'Informe o motivo (mín. 3 letras).' : ''; } }).then(function (m) {
        if (m === null) return;
        rpc('v39_gab_agenda_delete', { p_id: id, p_motivo: m.trim() }).then(function () { toast('Pedido enviado à Secretaria ✓'); S.pnEm = 0; fechar(); carregar(true).then(carregarReag); P.montar(); }).catch(falha);
      });
    },
    agendasIgreja: function () {
      modal('<h2 class="g-h2">Agendas da igreja</h2><div id="gab-agendas"><p class="g-muted">Carregando…</p></div>' + grande('fechar|', 'Fechar', 'ghost'));
      comPrazo(rpc('v39_gab_agenda_list')).then(function (l) {
        var el = $('gab-agendas'); if (!el) return;
        el.innerHTML = l && l.length ? '<div class="g-list">' + l.map(function (a) {
          return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + esc(a.pastor) + '</div><div class="g-list__meta">' + (a.ativa ? 'ativa' : 'inativa') +
            (a.pendentes ? ' · ' + a.pendentes + ' pendente(s)' : '') + '</div></div>' + (a.pedida ? selo('aguardando confirmação', 'warning') : btn('excluirAgenda|' + a.id, 'Excluir', 'danger-text')) + '</div>'; }).join('') + '</div>'
          : '<p class="g-muted">Nenhuma agenda.</p>';
      }).catch(function (e) { var el = $('gab-agendas'); if (el) el.innerHTML = '<div class="g-alert g-alert--danger">' + esc(msg(e)) + '</div>'; });
    },
    excSim: function (id, b, c, el) {
      G().gConfirmar('Confirmar a exclusão?', 'Os atendimentos pendentes serão cancelados e entram na lista para reagendar.', 'Sim, excluir', function () {
        ocupar(el, rpc('v39_gab_agenda_confirm', { p_id: id, p_confirmar: true }).then(function (r) {
          toast('Agenda excluída ✓'); S.agenda = ''; S.pnEm = 0;
          return carregar(true).then(carregarReag).then(function () { if (r && r.reagendar) telaReagendar(); });
        }));
      });
    },
    excNao: function (id, b, c, el) {
      G().gConfirmar('Recusar o pedido?', 'A agenda continua ativa.', 'Sim, recusar', function () {
        ocupar(el, rpc('v39_gab_agenda_confirm', { p_id: id, p_confirmar: false }).then(function () { toast('Pedido recusado ✓'); return carregar(true); }));
      });
    },
    reagendarLista: telaReagendar,
    reagZap: function (id) {
      var a = reagPor(id); if (!a) return;
      var n = String(a.fone).replace(/\D/g, ''); if (n.length <= 11) n = '55' + n;
      window.open('https://wa.me/' + n + '?text=' + encodeURIComponent('Olá, ' + String(a.pessoaNome).split(' ')[0] + '! O atendimento de ' + br(a.data) + ' às ' + a.inicio + ' precisa ser reagendado. Qual o melhor dia para você?'), '_blank');
    },
    reagMarcar: function (id) { var a = reagPor(id); if (!a) return; S.fl = { agenda: '', data: '', hora: '', q: '', res: null, pessoa: { id: a.pessoaId, nome: a.pessoaNome, codigo: a.pessoaCodigo }, assunto: '', fim: null }; fluxo(); },
    reagFeito: function (id, b, c, el) {
      G().gConfirmar('Tirar da lista?', 'Use quando a pessoa já foi atendida por outro caminho ou não quer remarcar.', 'Sim, tirar', function () {
        ocupar(el, rpc('v39_gab_reagendar_feito', { p_appointment_id: id }).then(function () { return carregarReag().then(telaReagendar); }));
      });
    },
    horarios: formHorarios, copiarSegunda: copiarSegunda, salvarHorarios: function (id, b, c, el) { salvarHorarios(id, el); },
    indisp: function (id) { formExcecao('unavailable', id); }, extra: function (id) { formExcecao('extra', id); },
    salvarExc: function (a, b, c, el) { salvarExcecao(false, el); }, confirmarExc: function (a, b, c, el) { salvarExcecao(true, el); },
    tirarExc: function (id, b, c, el) { G().gConfirmar('Cancelar este registro?', 'Os horários voltam ao padrão.', 'Sim, cancelar', function () { ocupar(el, rpc('v39_gab_availability_cancel', { p_id: id }).then(function () { toast('Cancelado ✓'); return carregar(true); })); }); },
    ficha: abrirFicha, atender: atender, salvarNota: function (m, b, c, el) { salvarNota(m === '1', el); }, imprimir: imprimir
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-gab]'); if (!t) return;
    ev.preventDefault(); ev.stopPropagation();
    var p = t.getAttribute('data-gab').split('|'); if (A[p[0]]) A[p[0]](p[1], p[2], p[3], t);
  }, true);
  document.addEventListener('input', function (ev) { if (ev.target && ev.target.id === 'gab-busca') buscar(ev.target.value); });
  document.addEventListener('change', function (ev) { if (ev.target && ev.target.id === 'gab-dia' && $('gab-horas')) $('gab-horas').classList.toggle('hide', ev.target.checked); });

  /* a primeira tela pode ter sido desenhada antes deste módulo: redesenha para perguntar o acesso */
  if (G() && cfg().token) { try { G().render(); } catch (e) { /* segue */ } }
})();
