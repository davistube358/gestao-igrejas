/* Banco SIMULADO do tutorial do GC (não faz parte do app). Toma o lugar da biblioteca do Supabase e deixa o aparelho já
   "sincronizado" com dados FICTÍCIOS. ?quem=lider|disc escolhe de quem é a tela. */
(function () {
  'use strict';
  var quem = new URLSearchParams(location.search).get('quem') || 'lider';
  /* relógio da prévia: hoje às 20:10, para o encontro estar com a chamada aberta */
  var RD = Date, fixo = new RD(); fixo.setHours(20, 10, 0, 0); var off = fixo.getTime() - RD.now();
  window.Date = class extends RD { constructor() { if (arguments.length) super(...arguments); else super(RD.now() + off); } static now() { return RD.now() + off; } };
  var CH = 'dec0de00-0000-4000-8000-000000000001';
  function U(n) { return '22222222-2222-4222-8222-' + ('000000000000' + n).slice(-12); }
  function pad(n) { return ('0' + n).slice(-2); }
  function ymd(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function dia(mais) { var d = new Date(); d.setDate(d.getDate() + mais); return ymd(d); }
  var agora = new Date(), hAgora = '20:00';
  var GC = U(900), GC2 = U(901);
  var P = [];
  function pessoa(n, nome, sexo, nasc, fone, bairro, o) {
    var p = Object.assign({ id: U(n), nome: nome, apelido: '', sexo: sexo, nasc: nasc, fone: fone, bairro: bairro, cidade: 'Matão', endereco: 'Rua das Acácias, ' + (n * 12),
      tipo: 'Membro', status: 'Ativo', gcId: GC, cadastro: dia(-200), jornada: '', _pend: false }, o || {});
    P.push(p); return p;
  }
  pessoa(1, 'Rafael Moreira', 'Masculino', '1988-03-10', '16990000001', 'Centro');
  pessoa(2, 'Daniel Souza', 'Masculino', '1995-07-22', '16990000002', 'Jardim Bela Vista');
  pessoa(3, 'Bruno Lima', 'Masculino', '1991-' + dia(1).slice(5), '16990000003', 'Centro');
  pessoa(4, 'Carlos Nunes', 'Masculino', '1984-05-02', '16990000004', 'Vila Nova');
  pessoa(5, 'Eduardo Alves', 'Masculino', '1999-09-15', '16990000005', 'Centro');
  pessoa(6, 'Felipe Castro', 'Masculino', '1993-01-30', '16990000006', 'Jardim Bela Vista');
  pessoa(7, 'Gustavo Dias', 'Masculino', '1987-10-08', '16990000007', 'Vila Nova');
  pessoa(8, 'Henrique Prado', 'Masculino', '1996-04-19', '16990000008', 'Centro', { tipo: 'Visitante', status: 'Em visita', cadastro: dia(-7) });
  var LIDER = U(1), DISC = U(2), UL = U(501), UD = U(502);
  var G = { id: GC, nome: 'GC Esperança', status: 'Ativo', tipoGC: 'Homens', publico: '', idadeMin: 18, idadeMax: 60, fone: '16990000001', telefone: '16990000001',
    cep: '15990-000', endereco: 'Rua das Palmeiras, 120', bairro: 'Centro', cidade: 'Matão', uf: 'SP', referencia: 'Ao lado da praça', inicio: dia(-400), obs: '',
    lat: -21.603, lng: -48.366, diaSemana: String(agora.getDay()), horario: hAgora, frequencia: 'Semanal', liderId: UL, liderNome: 'Rafael Moreira',
    supervisorId: U(503), supervisorNome: 'Marcos Teixeira', coLider: '', anfitriao: 'Carlos Nunes', discipulos: UD, discipulosNomes: 'Daniel Souza', setorId: U(700), setorNome: 'Setor Centro', _supabase: true };
  G.lvResp = [{ id: UL, nome: 'Rafael Moreira' }, { id: UD, nome: 'Daniel Souza' }]; G.lvExc = [];
  var equipe = [{ id: UL, nome: 'Rafael Moreira', papel: 'lider', pessoaId: LIDER, gcId: GC }, { id: UD, nome: 'Daniel Souza', papel: 'discipulo', pessoaId: DISC, gcId: GC },
    { id: U(503), nome: 'Marcos Teixeira', papel: 'supervisor', pessoaId: U(20) }];
  function enc(n, mais, tema, pres, o) {
    return Object.assign({ id: U(n), meetingId: U(n), gcId: GC, data: dia(mais), horario: hAgora, fim: '', tema: tema, recados: '', obs: '', status: mais < 0 ? 'completed' : 'planned',
      deleted: false, presencas: pres || {}, justif: {}, lista: { add: [], rem: [] }, tipo: 'encontro', titulo: '', tipoEvento: '', local: 'Casa do Carlos',
      escala: {}, _supabase: true, _pend: false }, o || {});
  }
  function pr(s) { var r = {}; s.split('').forEach(function (x, i) { if (x !== '-') r[U(i + 1)] = x; }); return r; }
  var encontros = [
    enc(601, -21, 'Fé que persevera', pr('PPPPPPP-')), enc(602, -14, 'O bom samaritano', pr('PPFPPJP-')),
    enc(603, -7, 'Servir uns aos outros', pr('PPFPPPPP')),
    enc(604, 0, 'Firmes na esperança', {}, { recados: 'Levar um prato para o lanche.', preg: 'Rafael Moreira', escala: { louvor: UD, dinamica: UL } }),
    enc(605, 7, 'Amizade que edifica', {}, { escala: { recados: UD } })];
  Object.assign(P[7], { aceitaVisita: 'Sim', lvStatus: 'aguardando' });
  /* envios como na Viver: lembrete de escala e boas-vindas automáticos, aniversário agendado; falta e Lar de Vida manuais */
  var MODOS = { escala_lembrete: 'automatic', visitante_boas_vindas: 'automatic', aniversario: 'scheduled', gc_falta_ausente: 'manual', lv_visita_combinada: 'manual', lv_convite_visita: 'manual' };
  var eu = quem === 'disc' ? { id: UD, usuario: 'daniel.souza', nome: 'Daniel Souza', papel: 'discipulo', pessoaId: DISC }
    : { id: UL, usuario: 'rafael.moreira', nome: 'Rafael Moreira', papel: 'lider', pessoaId: LIDER };
  var menu = quem === 'disc' ? { gc: true, lvVisitas: true, visitantes: true } : { gc: true, gcEvento: true, lvLiberar: true, visitantes: true };
  Object.assign(eu, { perfil: quem === 'disc' ? 'disciple' : 'leader', igrejaId: CH, gcId: GC, perms: menu, menuBanco: menu, permissoes: [], consent: true, trocarSenha: false });
  var cfg = { token: 'supabase-v39', usuario: eu, modo: 'gc', gcAtual: GC, aba: '', ultima: new Date().toISOString() };
  var db = { pessoas: P, gcs: [G], encontros: encontros, equipe: equipe, eventos: [], pendentes: 0 };
  /* pastor: vê a rede de GCs (usado só para mostrar como o GC nasce) */
  if (quem === 'pastor') {
    menu = { gc: true, gcEvento: true, rede: true, visitantes: true, lvDirecionar: true, lvLiberar: true, usuarios: true, consulta: true };
    Object.assign(eu, { id: U(504), usuario: 'ana.pastora', nome: 'Ana Ribeiro', papel: 'pastor', perfil: 'pastor', pessoaId: U(21), gcId: '', perms: menu, menuBanco: menu });
    cfg.modo = 'ger'; cfg.gcAtual = '';
  }
  /* uma casa em acompanhamento com o discípulo (ponte para o Lar de Vida) */
  pessoa(9, 'Vitor Ramos', 'Masculino', '1990-02-14', '16990000009', 'Vila Nova', { tipo: 'Visitante', status: 'Em visita', lvStatus: 'acompanhando', lvDiscipuloId: UD, lvDiscipuloNome: 'Daniel Souza', lvInicio: dia(-7), aceitaVisita: 'Sim' });
  localStorage.clear();
  if (quem === 'fora') { cfg = {}; db = { pessoas: [], gcs: [], encontros: [], equipe: [], pendentes: 0 }; }
  localStorage.setItem('gcbv5_cfg', JSON.stringify(cfg));
  localStorage.setItem('gcbv5_db', JSON.stringify(db));

  var lider = quem !== 'disc';
  var perm = { 'gcs.view': true, 'gcs.meetings.view': true, 'gcs.attendance.manage': true, 'gcs.meetings.update': true, 'gcs.meetings.create': lider,
    'gcs.manage_memberships': lider, 'gcs.financial.report': lider, 'gcs.update': lider };
  var R = {
    v39_gc_my_access: function () { return { papel: lider ? 'leader' : 'participant', permissoes: perm }; },
    v39_gc_team: function () { return { equipe: equipe, gcs: [{ gcId: GC, liderId: UL, supervisorId: U(503), discipulos: [UD] }] }; },
    v39_gc_discipulos: function () { return { gcs: { [GC]: G.lvResp }, membros: { [GC]: [{ id: UD, nome: 'Daniel Souza' }] } }; },
    v39_my_menu: function () { return { chaves: menu }; },
    v39_my_functions: function () { return null; },
    v39_registro_travas: function (a) { var m = {}; (a.p_ids || []).forEach(function (id) {
      var e = encontros.filter(function (x) { return x.id === id; })[0]; if (!e) return;
      var velho = e.data < dia(-1), em = new Date(e.data + 'T20:00:00');
      m[id] = velho ? { status: 'completed', travado: true, encerradoEm: new Date(+em + 72e5).toISOString(), travaEm: new Date(+em + 72e5 + 1728e5).toISOString(), podeReabrir: quem === 'pastor' }
        : { status: 'planned', travado: false, travaEm: new Date(+em + 1872e5).toISOString() };
    }); return m; },
    v39_save_gc_meeting: function (a) { return { id: a.p_meeting_id || U(604) }; },
    save_gc_attendance: function () { return {}; },
    atend_points_mode: function () { return { pausada: false, pontos: MODOS, canal: { filaLigada: true, numeroConectado: true, pausada: false } }; },
    v39_gc_absence_list: function () { return []; },
    v39_gc_member_access_get: function () { return { papel: lider ? 'lider' : 'participante',
      pessoas: [{ pessoaId: DISC, userAccountId: UD, nome: 'Daniel Souza', temAcesso: true, excecoes: {}, travadas: [] }],
      permissoes: [{ code: 'gcs.meetings.create', nome: 'Abrir encontro', padrao: false }, { code: 'gcs.attendance.manage', nome: 'Fazer a chamada', padrao: true }] }; },
    v39_my_notifications: function () { return []; },
    v39_privacy_my_status: function () { return { consented: true }; },
    v39_tela_registrar: function () { return {}; }, v39_uso_registrar: function () { return {}; }
  };
  var faltam = {};
  function resp(d) { return Promise.resolve({ data: d, error: null }); }
  function erro(n) { return Promise.resolve({ data: null, error: { code: 'MOCK', message: 'simulado: ' + n } }); }
  function rpc(n, a) { if (R[n]) return resp(R[n](a || {})); faltam[n] = 1; return erro(n); }
  function from(t) {
    var q = new Proxy(function () {}, { get: function (_, k) {
      if (k === 'then') return function (ok, no) { faltam['from:' + t] = 1; return erro(t).then(ok, no); };
      return function () { return q; };
    } });
    return q;
  }
  var sessao = quem === 'fora' ? null : { access_token: 'x', refresh_token: 'x', expires_at: Math.floor(Date.now() / 1000) + 3600, user: { id: U(800), email: 'demo@exemplo.com' } };
  var cliente = {
    schema: function () { return { rpc: rpc, from: from }; }, rpc: rpc, from: from,
    auth: { getSession: function () { return resp({ session: sessao }); }, getUser: function () { return resp({ user: sessao.user }); },
      refreshSession: function () { return resp({ session: sessao }); }, onAuthStateChange: function () { return { data: { subscription: { unsubscribe: function () {} } } }; },
      signOut: function () { return resp(null); } },
    functions: { invoke: function () { return erro('edge'); } },
    storage: { from: function () { return { download: function () { return erro('storage'); }, createSignedUrls: function () { return resp([]); }, createSignedUrl: function () { return erro('storage'); } }; } },
    channel: function () { var c = { on: function () { return c; }, subscribe: function () { return c; } }; return c; }, removeChannel: function () {}
  };
  window.supabase = { createClient: function () { return cliente; } };
  window.MOCK = { R: R, P: P, G: G, encontros: encontros, faltam: faltam, U: U, GC: GC };
  window.fetch = (function (f) { return function (u, o) { return /supabase\.co|viacep|openstreetmap/.test(String(u)) ? Promise.reject(new Error('sem rede na prévia')) : f(u, o); }; })(window.fetch);
  try { Object.defineProperty(window, 'Notification', { value: { permission: 'granted', requestPermission: function () { return Promise.resolve('granted'); } } }); } catch (e) {}
  if (navigator.serviceWorker) navigator.serviceWorker.register = function () { return Promise.reject(new Error('sem sw na prévia')); };
})();
