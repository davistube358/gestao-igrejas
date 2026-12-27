/* Banco SIMULADO do tutorial do Kids (não faz parte do app). Responde às RPCs app.v39_* com dados FICTÍCIOS da
   Igreja Demonstração, no mesmo formato que o banco real devolveu na simulação com rollback de 27/12/2026.
   As regras que aparecem no tutorial (foto, autorização, código, quem pode retirar) repetem as do banco. */
(function () {
  'use strict';
  var CH = 'dec0de00-0000-4000-8000-000000000001', MIN_ID = '118f24b4-3e7e-4b79-be27-0353d541b0c9';
  var seq = 100;
  function U(n) { return '22222222-2222-4222-8222-' + ('000000000000' + n).slice(-12); }
  function novo() { return U(++seq); }
  function pad(n) { return ('0' + n).slice(-2); }
  function ymd(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function dia(mais) { var d = new Date(); d.setDate(d.getDate() + mais); return ymd(d); }
  function ts(mais, h) { return dia(mais) + 'T' + (h || '19:00') + ':00-03:00'; }
  function agora() { var d = new Date(); d.setHours(19, 4, 0, 0); return d.toISOString(); }
  /* câmera simulada: rosto ilustrado num canvas */
  if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = function () {
    var c = document.createElement('canvas'); c.width = 720; c.height = 960; var g = c.getContext('2d');
    function el(x, y, rx, ry, cor) { g.fillStyle = cor; g.beginPath(); g.ellipse(x, y, rx, ry, 0, 0, 7); g.fill(); }
    function pinta() {
      g.fillStyle = 'rgb(226,230,240)'; g.fillRect(0, 0, 720, 960);
      el(360, 420, 235, 270, 'rgb(46,32,28)'); el(360, 960, 290, 240, 'rgb(86,128,110)');
      el(360, 450, 180, 215, 'rgb(172,118,84)'); el(360, 270, 180, 75, 'rgb(46,32,28)');
      el(292, 435, 18, 22, 'rgb(30,28,40)'); el(428, 435, 18, 22, 'rgb(30,28,40)');
      g.strokeStyle = 'rgb(110,50,45)'; g.lineWidth = 12; g.beginPath(); g.arc(360, 515, 62, 0.4, 2.74); g.stroke();
    }
    pinta(); setInterval(pinta, 200); return Promise.resolve(c.captureStream(10));
  };
  function idade(n) { if (!n) return null; var a = new Date(), d = new Date(n + 'T12:00:00'), i = a.getFullYear() - d.getFullYear(); if (a.getMonth() < d.getMonth() || (a.getMonth() === d.getMonth() && a.getDate() < d.getDate())) i--; return i; }

  /* rostos desenhados (ilustração, não são pessoas reais) */
  var PELE = ['#f1c9a5', '#d9a577', '#b47a50', '#f4d3b5', '#8d5a3b'], CAB = ['#3b2a22', '#6b4226', '#1d1a18', '#a5662f', '#4a4a4a'], FUNDO = ['#e8e5de', '#ffe7e1', '#e6e6f6', '#e2efe8', '#fdf0d5'];
  function rosto(i, longo) {
    var s = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" fill="' + FUNDO[i % 5] + '"/>' +
      (longo ? '<path d="M22 46c0-22 12-32 28-32s28 10 28 32v32H22z" fill="' + CAB[i % 5] + '"/>' : '') +
      '<path d="M18 100c2-20 16-26 32-26s30 6 32 26z" fill="' + ['#1b1f3b', '#ff6b4a', '#5a7d6a', '#6c63a8', '#b9381e'][i % 5] + '"/><rect x="43" y="62" width="14" height="14" fill="' + PELE[i % 5] + '"/>' +
      '<circle cx="50" cy="46" r="22" fill="' + PELE[i % 5] + '"/><path d="M28 44c0-18 10-24 22-24s22 6 22 24c-8-2-12-10-14-12-6 8-20 11-30 12z" fill="' + CAB[i % 5] + '"/>' +
      '<circle cx="42" cy="48" r="2.4" fill="#1d1a18"/><circle cx="58" cy="48" r="2.4" fill="#1d1a18"/><path d="M42 57q8 6 16 0" stroke="#1d1a18" stroke-width="2" fill="none" stroke-linecap="round"/></svg>';
    return 'data:image/svg+xml,' + encodeURIComponent(s);
  }

  var D = {};
  D.pessoas = {};
  function pessoa(k, nome, nasc, sexo, fone, o) {
    var id = U(Object.keys(D.pessoas).length + 1);
    D.pessoas[id] = Object.assign({ id: id, k: k, nome: nome, nasc: nasc, sexo: sexo, fone: fone || null, fotoEm: null, consentEm: null, i: Object.keys(D.pessoas).length, cpf: false }, o || {});
    D[k] = id; return id;
  }
  var antigo = new Date(Date.now() - 400 * 864e5).toISOString(), ok = new Date(Date.now() - 30 * 864e5).toISOString();
  pessoa('dani', 'Daniela Barros', '1994-12-01', 'Feminino', '11900000010', { fotoEm: ok });
  pessoa('aline', 'Aline Mendes', '1990-04-04', 'Feminino', '11900000014', { fotoEm: ok });
  pessoa('camila', 'Camila Rocha', '1996-09-14', 'Feminino', '11900000015', { fotoEm: ok });
  pessoa('juliana', 'Juliana Ferreira', '1989-12-29', 'Feminino', '11900000016', { fotoEm: ok });
  pessoa('gustavo', 'Gustavo Ribeiro', '1993-04-19', 'Masculino', '11900000017', { fotoEm: ok });
  pessoa('beatriz', 'Beatriz Lima', '1999-02-11', 'Feminino', '11900000018');
  pessoa('carla', 'Carla Nunes', '1985-11-23', 'Feminino', '11900000032');
  pessoa('elaine', 'Elaine Castro', '1979-02-28', 'Feminino', '11900000033');
  pessoa('henrique', 'Henrique Dias', '1982-09-29', 'Masculino', '11900000034');
  pessoa('marta', 'Marta Demonstração', '1990-05-12', 'Feminino', '11900000001', { fotoEm: antigo, consentEm: antigo });
  pessoa('lucas', 'Lucas Demonstração', '2020-03-10', 'Masculino', null, { fotoEm: antigo, consentEm: antigo });
  pessoa('pedro', 'Pedro Demonstração', (new Date().getFullYear() - 12) + '-01-15', 'Masculino', null, { fotoEm: ok, consentEm: ok });
  function P(id) { return D.pessoas[id]; }
  function pri(id) { return P(id).nome.split(' ')[0]; }

  D.ministerio = { id: MIN_ID, nome: 'Kids', tipo: 'kids', status: 'active', descricao: 'Cuidado das crianças durante os cultos', proposito: null, meuPapel: 'leader', liderId: D.dani, liderNome: 'Daniela Barros', auxiliarId: null, auxiliarNome: null,
    acompanhaCultos: true, idadeMax: 12, funcoes: [], podeDetalhes: true, logo: null, faixa: null };
  D.outros = [{ id: U(900), nome: 'Música', tipo: 'general', status: 'active', meuPapel: null, liderNome: 'Rafael Santos', funcoes: [], logo: null, faixa: null, membrosAtivos: 6 }];
  D.membros = [['dani', 'coordinator'], ['aline', 'volunteer']].map(function (x) { return membro(x[0], x[1]); });
  function membro(k, tipo) { return { id: novo(), pessoaId: D[k], nome: P(D[k]).nome.split(' ')[0] + ' ' + P(D[k]).nome.split(' ')[1], tipo: tipo, status: 'active', desde: ts(-20), funcoes: [], temLogin: k !== 'aline', motivoPausa: null, principalId: null, pausadoEm: null, encerradoEm: null, motivoEncerramento: null }; }
  D.membro = membro;
  D.salas = [];
  D.eventos = [0, 7, 14, 21].map(function (n, i) { return { id: U(500 + i), nome: 'Kids · Culto de Domingo', tipo: 'Kids', data: dia(n), inicio: ts(n), fim: ts(n, '21:00'), status: 'planned', local: 'Templo', obs: null, cultoId: U(600 + i) }; });
  D.salasEvento = {};
  D.familias = [{ id: U(700), nome: 'Família Demonstração', status: 'active', obs: null, motivoInativacao: null, membros: [
    { id: U(701), pessoaId: D.marta, papel: 'responsavel', parentesco: 'Mãe', podeRetirar: true, contatoPrincipal: true },
    { id: U(702), pessoaId: D.lucas, papel: 'crianca', parentesco: 'Filho' }, { id: U(703), pessoaId: D.pedro, papel: 'crianca', parentesco: 'Filho' }] }];
  D.fichas = {};
  D.entradas = [];
  D.indisp = {};
  D.regras = [];
  D.avisos = [];
  D.avisosMin = [];
  D.links = [];
  D.quem = 'dani';

  function sala(s) { return Object.assign({ genero: null, status: 'active', capacidade: null, ordem: 0, localId: null, localNome: null, orientacoes: null, unidade: 'anos', idadeMin: 0 }, s); }
  function salasEv(ev) {
    if (!D.salasEvento[ev]) D.salasEvento[ev] = D.salas.filter(function (s) { return s.status === 'active'; }).map(function (s) { return { id: novo(), salaPadraoId: s.id, nome: s.nome, ordem: s.ordem, genero: s.genero, status: 'open', unidade: s.unidade, idadeMin: s.idadeMin, idadeMax: s.idadeMax, capacidade: s.capacidade, presentes: 0, professores: [], motivoFechamento: null }; });
    D.salasEvento[ev].forEach(function (s) { s.presentes = D.entradas.filter(function (c) { return c.salaId === s.id && c.status === 'present'; }).length; });
    return D.salasEvento[ev];
  }
  function maisAno(t) { var d = new Date(t); d.setFullYear(d.getFullYear() + 1); return d.toISOString(); }
  function valido(t) { return !!t && Date.now() - new Date(t).getTime() < 365 * 864e5; }
  function membroFam(m) {
    var p = P(m.pessoaId), f = D.fichas[m.pessoaId] || {};
    return { id: m.id, pessoaId: p.id, nome: m.papel === 'crianca' ? p.nome : pri(p.id), nomeCompleto: p.nome, papel: m.papel, parentesco: m.parentesco, nascimento: p.nasc, idade: idade(p.nasc), sexo: p.sexo,
      whatsapp: m.papel === 'crianca' ? null : p.fone, podeRetirar: m.papel === 'responsavel' || !!m.podeRetirar, contatoPrincipal: !!m.contatoPrincipal, temFoto: !!p.fotoEm, fotoValida: valido(p.fotoEm), fotoAte: p.fotoEm ? maisAno(p.fotoEm) : null,
      consentimento: valido(p.consentEm), autorizacaoAte: p.consentEm ? maisAno(p.consentEm) : null, temFicha: !!D.fichas[m.pessoaId], temAlergia: !!f.alergias, temRestricao: !!f.restricoes, completouIdade: m.papel === 'crianca' ? idade(p.nasc) >= 12 : idade(p.nasc) >= 13, situacao: 'active', origem: 'kids', temCpf: p.cpf };
  }
  function famJson(f) { return { id: f.id, nome: f.nome, status: f.status, obs: f.obs, motivoInativacao: f.motivoInativacao || null, membros: f.membros.filter(function (m) { return m.status !== 'ended'; }).map(membroFam) }; }
  function famDe(pid, papel) { return D.familias.filter(function (f) { return f.membros.some(function (m) { return m.pessoaId === pid && (!papel || m.papel === papel) && m.status !== 'ended'; }); })[0]; }
  function erro(c) { throw { message: c, code: c }; }
  function ck(c) {
    var p = P(c.criancaId), f = D.fichas[c.criancaId] || {};
    var s = (D.salasEvento[c.eventoId] || []).filter(function (x) { return x.id === c.salaId; })[0];
    return { id: c.id, eventoId: c.eventoId, criancaId: c.criancaId, familiaId: c.familiaId, familia: c.familia, crianca: p.nome, criancaNomeCompleto: p.nome, idade: idade(p.nasc), salaId: c.salaId, sala: s ? s.nome : null, status: c.status, situacao: 'active',
      entrada: c.entrada, retirada: c.retirada || null, trazidoPor: pri(c.trazidoPorId), retiradoPor: c.retiradoPorId ? pri(c.retiradoPorId) : null, metodo: c.metodo || null, motivoFoto: c.motivo || null, temFoto: !!p.fotoEm, temAlergia: !!f.alergias, temRestricao: !!f.restricoes, cancelada: null, motivoCancelamento: null };
  }
  function achar(id) { var c = D.entradas.filter(function (x) { return x.id === id; })[0]; if (!c) erro('KIDS_CHECKIN_NOT_FOUND'); return c; }
  function podemRetirar(c) {
    var f = D.familias.filter(function (x) { return x.id === c.familiaId; })[0];
    return f.membros.filter(function (m) { return m.papel !== 'crianca' && m.status !== 'ended' && (m.papel === 'responsavel' || m.podeRetirar); })
      .map(function (m) { var p = P(m.pessoaId); return { pessoaId: p.id, nome: pri(p.id), papel: m.papel, parentesco: m.parentesco, idade: idade(p.nasc), temFoto: !!p.fotoEm }; });
  }
  function professores(ev) {
    var r = [];
    (D.salasEvento[ev] || []).forEach(function (s) { s.professores.forEach(function (x) { r.push({ pessoaId: x.pessoaId, nome: x.nome, resposta: x.resposta, sala: s.nome, funcao: x.funcao, eu: x.pessoaId === D[D.quem] }); }); });
    return r;
  }
  function minhaEscala() {
    var es = [], paraMim = [], autorizar = [], eu = D[D.quem], lid = D.quem === 'dani';
    D.eventos.forEach(function (e) {
      (D.salasEvento[e.id] || []).forEach(function (s) {
        s.professores.forEach(function (x) {
          var tr = x.transferencia;
          var base = { sala: s.nome, culto: 'Culto de Domingo', evento: e.nome, inicio: e.inicio, eventoId: e.id, ministerioId: MIN_ID };
          if (x.pessoaId === eu) es.push(Object.assign({ staffId: x.staffId, funcao: x.funcao, resposta: x.resposta, motivoRecusa: x.motivoRecusa || null, transferencia: tr || null }, base));
          if (tr && tr.paraId === eu && tr.status === 'pending_target') paraMim.push(Object.assign({ id: tr.id, de: x.nome, motivo: tr.motivo }, base));
          if (tr && lid && tr.status === 'pending_leader') autorizar.push(Object.assign({ id: tr.id, de: x.nome, para: tr.para, motivo: tr.motivo }, base));
        });
      });
    });
    return { escalas: es, paraMim: paraMim, autorizar: autorizar };
  }
  function acharStaff(id) {
    var r = null;
    Object.keys(D.salasEvento).forEach(function (ev) { D.salasEvento[ev].forEach(function (s) { s.professores.forEach(function (x, i) { if (x.staffId === id || (x.transferencia && x.transferencia.id === id)) r = { x: x, s: s, i: i }; }); }); });
    return r;
  }
  function prof(pid, funcao, resposta) { return { staffId: novo(), pessoaId: pid, nome: pri(pid) + ' ' + P(pid).nome.split(' ')[1], funcao: funcao || 'professor', resposta: resposta || 'pending', whatsapp: P(pid).fone, temFoto: !!P(pid).fotoEm, motivoRecusa: null, transferencia: null, semResposta24h: false, whatsappEm: null }; }
  D.prof = prof;

  var R = {
    has_permission: function () { return D.quem === 'dani'; },
    v39_min_list: function () {
      var m = Object.assign({}, D.ministerio, { meuPapel: D.quem === 'dani' ? 'leader' : 'volunteer', podeDetalhes: D.quem === 'dani', membrosAtivos: D.membros.filter(function (x) { return x.status === 'active'; }).length, funcoes: D.ministerio.funcoes });
      return D.quem === 'dani' ? [m].concat(D.outros) : [m];
    },
    v39_min_events: function () { return D.eventos; },
    v39_min_members: function () { return D.membros.filter(function (x) { return x.status !== 'ended'; }); },
    v39_min_people_search: function (a) { return buscar(a.p_q).map(function (p) { return { id: p.id, nome: p.nome, finalFone: (p.fone || '').slice(-4), situacao: 'active', jaNaEquipe: D.membros.some(function (m) { return m.pessoaId === p.id && m.status !== 'ended'; }), temLogin: true, idade: idade(p.nasc) }; }); },
    v39_min_member_set: function (a) {
      var p = a.p, m = D.membros.filter(function (x) { return x.pessoaId === p.pessoaId && x.status !== 'ended'; })[0];
      if (!m) { var k = P(p.pessoaId).k; m = membro(k, p.tipo || 'volunteer'); D.membros.push(m); }
      m.tipo = p.tipo || m.tipo; m.status = p.status || 'active'; m.motivoPausa = m.status === 'paused' ? p.motivo : null;
      m.funcoes = (p.funcoes || []).map(function (id) { return D.ministerio.funcoes.filter(function (f) { return f.id === id; })[0]; }).filter(Boolean);
      return { ok: true, id: m.id, status: m.status };
    },
    v39_min_function_save: function (a) { var p = a.p, f = D.ministerio.funcoes.filter(function (x) { return x.id === p.id; })[0]; if (!f) { f = { id: novo() }; D.ministerio.funcoes.push(f); } Object.assign(f, { nome: p.nome, descricao: p.descricao, lideranca: p.lideranca, ativo: p.ativo, ativa: p.ativo, status: 'active' }); return { ok: true, id: f.id }; },
    v39_min_save: function (a) { var p = a.p; if (p.nome) D.ministerio.nome = p.nome; if (p.descricao !== undefined) D.ministerio.descricao = p.descricao; if (p.idadeMax) D.ministerio.idadeMax = Number(p.idadeMax); return { ok: true, id: MIN_ID }; },
    v39_min_details_save: function () { return { ok: true }; },
    v39_min_music_set: function () { return { ok: true }; },
    v39_min_event_save: function (a) { var p = a.p; if (p.nome) D.eventos.push({ id: novo(), nome: p.nome, tipo: 'Kids', data: p.data, inicio: p.data + 'T' + (p.inicio || '19:00') + ':00-03:00', fim: null, status: 'planned', local: p.local, obs: p.obs, cultoId: null }); return { ok: true, id: p.id || D.eventos[D.eventos.length - 1].id }; },
    v39_kids_rooms: function () { return D.salas; },
    v39_kids_room_save: function (a) { var p = a.p, s = D.salas.filter(function (x) { return x.id === p.id; })[0]; if (!s) { s = sala({ id: novo() }); D.salas.push(s); } Object.assign(s, { nome: p.nome, unidade: p.unidade, genero: p.genero, idadeMin: Number(p.idadeMin), idadeMax: Number(p.idadeMax), capacidade: p.capacidade ? Number(p.capacidade) : null, ordem: Number(p.ordem || 0), status: p.status || 'active' }); D.salasEvento = {}; return { ok: true, id: s.id, status: s.status }; },
    v39_kids_event_rooms: function (a) { return salasEv(a.p_event_id); },
    v39_kids_event_room_staff_set: function (a) {
      var p = a.p; Object.keys(D.salasEvento).forEach(function (ev) { D.salasEvento[ev].forEach(function (s) { if (s.id !== p.salaId) return; s.professores = p.professores.map(function (x) { var a0 = s.professores.filter(function (y) { return y.pessoaId === x.pessoaId; })[0]; if (a0) { a0.funcao = x.funcao; return a0; } return prof(x.pessoaId, x.funcao); }); }); }); return { ok: true };
    },
    v39_kids_event_room_save: function () { return { ok: true }; },
    v39_kids_schedule_summary: function () { return D.eventos.map(function (e) { var l = professores(e.id); return { eventoId: e.id, salas: (D.salasEvento[e.id] || []).length, total: l.length, escalados: l, pendentes: l.filter(function (x) { return x.resposta === 'pending'; }).length, confirmados: l.filter(function (x) { return x.resposta === 'confirmed'; }).length, recusados: l.filter(function (x) { return x.resposta === 'declined'; }).length, trocas: 0, euEscalado: l.some(function (x) { return x.eu; }), semResposta24h: false, salasSemProfessor: (D.salasEvento[e.id] || []).filter(function (s) { return !s.professores.length; }).length }; }); },
    v39_min_schedule_summary: function () { return []; },
    v39_min_schedule_extras: function () { return []; },
    v39_min_event_counts: function () { return []; },
    v39_kids_my_schedule: minhaEscala,
    v39_kids_schedule_respond: function (a) { var r = acharStaff(a.p.staffId); r.x.resposta = a.p.resposta; r.x.motivoRecusa = a.p.motivo || null; return { ok: true, resposta: a.p.resposta }; },
    v39_kids_transfer_request: function (a) { var r = acharStaff(a.p.staffId); r.x.transferencia = { id: novo(), paraId: a.p.paraPessoaId, para: pri(a.p.paraPessoaId), motivo: a.p.motivo, status: 'pending_target' }; return { ok: true, id: r.x.transferencia.id, status: 'pending_target' }; },
    v39_kids_transfer_respond: function (a) { var r = acharStaff(a.p.transferenciaId); r.x.transferencia.status = a.p.aceita ? 'pending_leader' : 'declined'; if (!a.p.aceita) r.x.transferencia = null; return { ok: true }; },
    v39_kids_transfer_decide: function (a) { var r = acharStaff(a.p.transferenciaId), t = r.x.transferencia; if (a.p.aprova) r.s.professores[r.i] = prof(t.paraId, r.x.funcao, 'confirmed'); else r.x.transferencia = null; return { ok: true }; },
    v39_kids_schedule_whatsapp_sent: function () { return { ok: true }; },
    v39_min_my_schedule: function () { return { escalas: [], paraMim: [], autorizar: [] }; },
    v39_min_my_profile: function () { var r = D.regras.filter(function (x) { return x.pessoaId === D[D.quem]; })[0] || null; return { regra: r, funcoes: D.ministerio.funcoes.map(function (f) { return { id: f.id, nome: f.nome, minha: true }; }), colegas: D.membros.filter(function (m) { return m.pessoaId !== D[D.quem] && m.status === 'active'; }).map(function (m) { return { pessoaId: m.pessoaId, nome: m.nome }; }) }; },
    v39_min_my_profile_save: function (a) { var p = Object.assign({ pessoaId: D[D.quem] }, a.p); D.regras = D.regras.filter(function (x) { return x.pessoaId !== D[D.quem]; }).concat([p]); return { ok: true }; },
    v39_min_sched_config: function () {
      D.cfg = D.cfg || {};
      return { salas: D.salas.map(function (s) { var c = D.cfg[s.id] || {}; return { id: s.id, nome: s.nome, professores: c.professores == null ? 1 : c.professores, auxiliares: c.auxiliares == null ? 0 : c.auxiliares }; }), regras: D.regras, funcoes: D.ministerio.funcoes.map(function (f) { return { id: f.id, nome: f.nome, lideranca: false, porEvento: 0 }; }) };
    },
    v39_min_sched_rule_save: function (a) { D.regras = D.regras.filter(function (x) { return x.pessoaId !== a.p.pessoaId; }).concat([a.p]); return { ok: true }; },
    v39_min_sched_need_save: function (a) { D.cfg = D.cfg || {}; (a.p.salas || []).forEach(function (s) { D.cfg[s.id] = s; }); return { ok: true }; },
    v39_min_sched_generate: function (a) {
      var n = a.p_limite || 4, part = {}, ativos = D.membros.filter(function (m) { return m.status === 'active' && m.temLogin && m.tipo !== 'coordinator'; });
      ativos.forEach(function (m) { part[m.pessoaId] = 0; });
      var evs = D.eventos.slice(0, n).map(function (e) {
        var usados = {}, vagas = [];
        var salas = salasEv(e.id);
        var fixos = []; salas.forEach(function (s) { s.professores.forEach(function (x) { usados[x.pessoaId] = true; fixos.push({ pessoaId: x.pessoaId, nome: x.nome, papel: x.funcao, sala: s.nome, salaId: s.id, resposta: x.resposta }); }); });
        var motivo = function (m) { if ((D.indisp[m.pessoaId] || []).some(function (d) { return d.dia === e.data; })) return 'indisponível neste dia'; return ''; };
        salas.forEach(function (s) {
          if (s.professores.length) return;
          var livres = ativos.filter(function (m) { return !usados[m.pessoaId] && !motivo(m); }).filter(function (m) { var r = D.regras.filter(function (x) { return x.pessoaId === m.pessoaId; })[0]; return !(r && (r.nuncaCom || []).some(function (id) { return usados[id]; })); }).sort(function (x, y) { return part[x.pessoaId] - part[y.pessoaId]; });
          var v = livres[0]; if (v) { usados[v.pessoaId] = true; part[v.pessoaId]++; }
          vagas.push({ pessoaId: v ? v.pessoaId : null, nome: v ? v.nome : null, sala: s.nome, salaId: s.id, papel: 'professor' });
        });
        return { eventoId: e.id, nome: e.nome, inicio: e.inicio, fixos: fixos, vagas: vagas, pessoas: ativos.map(function (m) { return { pessoaId: m.pessoaId, nome: m.nome, professor: true, auxiliar: true, motivo: motivo(m) }; }) };
      });
      return { eventos: evs, participacao: ativos.map(function (m) { return { pessoaId: m.pessoaId, nome: m.nome, ano: part[m.pessoaId] + 3, propostas: part[m.pessoaId] }; }) };
    },
    v39_min_unavail_my: function () { return { podeMarcar: true, dias: D.indisp[D[D.quem]] || [] }; },
    v39_min_unavail_set: function (a) { var id = D[D.quem], l = D.indisp[id] || []; (a.p.marcar || []).forEach(function (x) { l = l.filter(function (y) { return y.dia !== x.dia; }).concat([x]); }); (a.p.desmarcar || []).forEach(function (d) { l = l.filter(function (y) { return y.dia !== d; }); }); D.indisp[id] = l; return { ok: true, dias: l, conflitos: [], podeMarcar: true }; },
    v39_min_unavail_team: function () { var r = []; Object.keys(D.indisp).forEach(function (id) { D.indisp[id].forEach(function (d) { r.push({ pessoaId: id, nome: pri(id), dia: d.dia, motivo: d.motivo }); }); }); return r; },
    v39_kids_families: function (a) { var q = (a.p_q || '').toLowerCase(); return D.familias.map(famJson).filter(function (f) { return !q || JSON.stringify(f).toLowerCase().indexOf(q) >= 0; }); },
    v39_kids_people_search: function (a) { return buscar(a.p_q).map(function (p) { return { id: p.id, nome: p.nome, idade: idade(p.nasc), situacao: 'active', emFamilia: !!famDe(p.id), finalFone: (p.fone || '').slice(-4) }; }); },
    v39_kids_child_register: function (a) {
      var p = a.p, c = p.crianca, id = p.criancaId || pessoa('nova' + (++seq), c.nome, c.nascimento, c.sexo);
      var f = famDe(p.responsavelId, 'responsavel');
      if (!f) { f = { id: novo(), nome: 'Família ' + P(p.responsavelId).nome.split(' ').slice(-1)[0], status: 'active', obs: null, membros: [{ id: novo(), pessoaId: p.responsavelId, papel: 'responsavel', parentesco: p.parentescoResponsavel, podeRetirar: true, contatoPrincipal: true }] }; D.familias.push(f); }
      f.membros.push({ id: novo(), pessoaId: id, papel: 'crianca', parentesco: c.parentesco });
      return { ok: true, criancaId: id, familiaId: f.id, situacao: 'active' };
    },
    v39_kids_member_save: function (a) {
      var p = a.p;
      if (p.status === 'ended') { D.familias.forEach(function (f) { f.membros.forEach(function (m) { if (m.id === p.id) m.status = 'ended'; }); }); return { ok: true }; }
      var f = D.familias.filter(function (x) { return x.id === p.familiaId; })[0] || famDe(p.pessoaId);
      var m = f.membros.filter(function (x) { return x.id === p.id; })[0];
      if (!m) { m = { id: novo(), pessoaId: p.pessoaId, papel: p.papel }; f.membros.push(m); }
      if (p.parentesco) m.parentesco = p.parentesco;
      if (p.podeRetirar !== undefined) m.podeRetirar = p.podeRetirar;
      var x = p.pessoa || {}; if (x.nome) P(m.pessoaId).nome = x.nome; if (x.nascimento) P(m.pessoaId).nasc = x.nascimento; if (x.whatsapp) P(m.pessoaId).fone = x.whatsapp;
      return { ok: true };
    },
    v39_kids_family_save: function (a) { return { ok: true, id: a.p.id }; },
    v39_kids_consent_set: function (a) { P(a.p.pessoaId).consentEm = a.p.status === 'granted' ? agora() : null; return { ok: true, status: a.p.status, id: novo() }; },
    v39_kids_child_profile: function (a) { return Object.assign({ pessoaId: a.p_person_id, consentimento: valido(P(a.p_person_id).consentEm), atualizadoEm: agora() }, D.fichas[a.p_person_id] || {}); },
    v39_kids_child_profile_save: function (a) { var p = Object.assign({}, a.p); D.fichas[p.pessoaId] = p; return { ok: true, temAlergia: !!p.alergias, temRestricao: !!p.restricoes }; },
    v39_inst_register_photo: function (a) { P(a.p_person_id).fotoEm = agora(); return { ok: true }; },
    v39_people_photos: function (a) { return (a.p_person_ids || []).filter(function (id) { return P(id) && P(id).fotoEm; }).map(function (id) { return { id: id, path: id }; }); },
    v39_kids_board: function (a) {
      var e = D.eventos.filter(function (x) { return x.id === a.p_event_id; })[0], l = D.entradas.filter(function (c) { return c.eventoId === a.p_event_id && c.status !== 'cancelled'; });
      salasEv(e.id);
      return { evento: { id: e.id, nome: e.nome, inicio: e.inicio, status: e.status, cultoId: e.cultoId, travado: false }, entradas: l.map(ck), presentes: l.filter(function (c) { return c.status === 'present'; }).length, retiradas: l.filter(function (c) { return c.status === 'picked_up'; }).length, visitantes: 0 };
    },
    v39_kids_checkin: function (a) {
      var p = a.p, f = famDe(p.criancaId, 'crianca'), c = P(p.criancaId), by = P(p.trazidoPorId);
      if (!by) erro('KIDS_BROUGHT_BY_REQUIRED');
      if (idade(c.nasc) >= 12) erro('KIDS_AGE_OVER');
      if (!valido(c.fotoEm)) erro('KIDS_PHOTO_REQUIRED');
      if (!valido(c.consentEm) || !valido(by.consentEm)) erro('KIDS_CONSENT_REQUIRED');
      if (!valido(by.fotoEm)) erro('KIDS_ADULT_PHOTO_REQUIRED');
      if (D.entradas.some(function (x) { return x.criancaId === p.criancaId && x.eventoId === p.eventoId && x.status === 'present'; })) erro('KIDS_ALREADY_IN');
      var s = salasEv(p.eventoId), i = idade(c.nasc);
      var sid = p.salaId || (s.filter(function (x) { return i >= x.idadeMin && i <= x.idadeMax; })[0] || s[0] || {}).id;
      var cod = p.codigoFamilia || '4827';
      var n = { id: novo(), eventoId: p.eventoId, criancaId: p.criancaId, familiaId: f.id, familia: f.nome, salaId: sid, trazidoPorId: p.trazidoPorId, entrada: agora(), status: 'present', codigo: cod };
      D.entradas.push(n);
      return Object.assign(ck(n), { ok: true, codigo: cod, evento: 'Kids · Culto de Domingo', inicio: D.eventos[0].inicio, cultoId: D.eventos[0].cultoId, culto: 'Culto de Domingo', igreja: 'Igreja Demonstração 2Gather', responsavelId: p.trazidoPorId, whatsapp: by.fone });
    },
    v39_kids_checkin_find: function (a) {
      var l = D.entradas.filter(function (c) { return c.eventoId === a.p_event_id && c.status === 'present' && c.codigo === a.p_codigo; });
      if (!l.length) erro('KIDS_CODE_INVALID');
      return l.map(function (c) { return Object.assign(ck(c), { podemRetirar: podemRetirar(c) }); });
    },
    v39_kids_checkout: function (a) {
      var p = a.p, c = achar(p.checkinId);
      if (!podemRetirar(c).some(function (x) { return x.pessoaId === p.retiradoPorId; })) erro('KIDS_PICKUP_NOT_AUTHORIZED');
      c.status = 'picked_up'; c.retirada = agora(); c.retiradoPorId = p.retiradoPorId; c.metodo = p.metodo; c.motivo = p.motivo;
      return { ok: true, crianca: P(c.criancaId).nome, retiradoPor: pri(p.retiradoPorId), retirada: c.retirada, whatsapp: P(c.trazidoPorId).fone };
    },
    v39_kids_checkin_move: function (a) { achar(a.p.checkinId).salaId = a.p.salaId; return { ok: true }; },
    v39_kids_message: function (a) {
      var c = achar(a.p.checkinId), by = P(c.trazidoPorId);
      return { canal: true, crianca: pri(c.criancaId), pessoas: [{ pessoaId: by.id, nome: by.nome, fone: by.fone, papel: 'responsavel', trouxe: true, resultado: null }], enviadas: 0 };
    },
    v39_kids_link_list: function () { return D.links; },
    v39_kids_link_create: function (a) { D.links = [{ id: novo(), responsavelId: a.p.responsavelId, status: 'open', token: 'demo-token-ficticio', criadoEm: agora(), expiraEm: maisAno(agora()) }]; return { ok: true, id: D.links[0].id, token: 'demo-token-ficticio', expiraEm: new Date(Date.now() + 3600e3).toISOString() }; },
    v39_kids_link_close: function () { D.links = []; return { ok: true }; },
    v39_kids_culto_counts: function () { return {}; },
    v39_kids_child_graduate: function (a) { D.familias.forEach(function (f) { f.membros.forEach(function (m) { if (m.pessoaId === a.p.pessoaId) m.status = 'ended'; }); }); return { ok: true, pendenciaCpf: !a.p.cpf }; },
    v39_ministry_team_profiles: function () { return { pessoas: {}, disponiveis: [] }; },
    v39_family_links: function () { return []; },
    v39_my_notifications: function () { return { naoLidas: D.avisos.length, itens: D.avisos }; },
    v39_email_pref: function () { return false; },
    /* MIN-INICIO-1: aba Início do ministério */
    v39_min_home: function () {
      var eu = D[D.quem], mes = new Date().getMonth() + 1;
      return { podeAvisar: D.quem === 'dani', avisos: D.avisosMin, maisTocadas: null,
        aniversariantes: D.membros.filter(function (m) { return m.status === 'active' && Number(P(m.pessoaId).nasc.slice(5, 7)) === mes; })
          .map(function (m) { return { pessoaId: m.pessoaId, nome: m.nome, dia: Number(P(m.pessoaId).nasc.slice(8, 10)) }; }).sort(function (a, b) { return a.dia - b.dia; }),
        retro: { ano: new Date().getFullYear(), escalas: eu === D.dani ? 18 : 12, musicas: null } };
    },
    v39_min_notice_set: function (a) {
      if (a.p.id) D.avisosMin = D.avisosMin.filter(function (x) { return x.id !== a.p.id; });
      else D.avisosMin.unshift({ id: novo(), texto: a.p.texto, em: new Date().toISOString(), autor: pri(D[D.quem]) });
      return { ok: true };
    }
  };
  function buscar(q) {
    var t = String(q || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
    return Object.keys(D.pessoas).map(P).filter(function (p) { return t && p.nome.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').indexOf(t) >= 0; });
  }

  window.MOCK = { D: D, R: R, desconhecidas: {}, sala: sala, P: P };
  /* cada RPC roda uma única vez */
  function umaVez(nome, args) {
    return new Promise(function (ok0) {
      if (!R[nome]) { window.MOCK.desconhecidas[nome] = args || true; return ok0({ data: null, error: null }); }
      try { var v = R[nome](args || {}); ok0({ data: v === undefined ? null : JSON.parse(JSON.stringify(v)), error: null }); }
      catch (e) { ok0({ data: null, error: { message: e.message || String(e), code: e.code } }); }
    });
  }
  var client = {
    schema: function () { return { rpc: umaVez }; },
    rpc: umaVez,
    functions: { invoke: function () { return Promise.resolve({ data: null, error: null }); } },
    storage: { from: function () { return {
      createSignedUrl: function (path) { var p = P(path); return Promise.resolve({ data: { signedUrl: p ? rosto(p.i, p.sexo === 'Feminino') : '' } }); },
      upload: function () { return Promise.resolve({ data: {}, error: null }); }
    }; } }
  };
  window.G2_V39 = { client: client, churchContext: { ensure: function () { return CH; } } };
  window.MOCK.rosto = rosto; window.MOCK.CH = CH; window.MOCK.MIN_ID = MIN_ID;
})();
