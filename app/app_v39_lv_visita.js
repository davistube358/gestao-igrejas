/* 2Gather v39 · Lar de Vida: visita conferida · LV-VISITA-1 (SQL LV_VISITA_1 + Edge auth "geoLV")
   Pedido do Diogo (03/12/2026): o discípulo podia marcar todas as visitas no mesmo dia ou com datas futuras.
   - Registrar visita: a data é a de hoje no fuso de São Paulo, decidida pelo banco (o campo de data saiu); uma visita por dia.
   - Celular: pega o GPS e o banco compara com o endereço da pessoa (raio de 300 m + precisão até 100 m):
     "no local", "fora do local" (pede motivo, só marca), "GPS impreciso", "sem GPS" (negou ou indisponível), "sem referência".
     Antes do 1º registro a Edge acha a posição da casa no OpenStreetMap (só o endereço vai ao OSM, nunca o nome).
   - Computador: sem GPS (marcado "sem GPS"); a data continua conferida.
   - Combinar visita: quem está com a casa informa a data/horário do próximo encontro ou o dia/horário de toda semana;
     vira a data prevista. Visita em data diferente da prevista pede o motivo.
   - Histórico mostra a conferência de cada visita; relatório "Conferência das visitas" no Lar de Vida (líder e gestor) e em
     Relatórios: visitas, inconsistências e não executadas (o banco avisa o líder e, depois, o supervisor).
   - Sem o SQL no servidor, tudo continua como antes (fluxo antigo de registro).
   LV-VISITA-2 (SQL LV_VISITA_2, 04/12/2026): o combinado fica editável até a visita; ao registrar, data, horário e observação do
     combinado vão para o histórico da visita e o campo fica livre para o próximo (o "toda semana" continua). Depois de registrar,
     a tela de Combinar abre para a próxima. Data combinada até 7 dias depois da última visita (lvPrevista.combinarAte).
     Histórico (tocar na casa) mostra combinado x realizado: data, horário, local, diferenças, motivos e comentários.
   LV-VISITA-2B: Combinar mais simples (dias para tocar até o limite, horário, observação; padrão semanal recolhido); a data
     só vem preenchida se o combinado ainda vale (lvPrevista.fonte = combinado). Tocar na casa mostra foto e dados do cadastro
     (telefone, endereço, idade, GC) e o botão Ver cadastro completo (a ficha de sempre, com as permissões de sempre).
     WhatsApp para a família: "cheguei" (casa e Registrar visita) e o combinado da próxima visita (Combinar e casa).
   LV-DECISAO-1 (SQL LV_DECISAO_1): o discípulo conclui as visitas (sugestão + observação) e o líder do GC decide o próximo
     passo (Ficou → etapa da jornada, visitante passa a Ativo; Não ficou / Mudou-se / Desistiu com motivo). O banco conclui
     sozinho no fim do prazo e avisa o líder. "Aguardando sua decisão" no topo do Lar de Vida. Histórico da casa unificado
     (cada visita com conferência, diferenças e comentários juntos; não executadas; conclusão e decisão). No Lar de Vida, a
     conferência vira painel (indicadores + casas com atenção); a lista completa continua em Relatórios.
   Carregar DEPOIS do app.js. Não altera rLar: só acrescenta blocos ao que ele devolve (PR #82 mexe no rLar).
   O app.js roda fechado numa função: as funções e dados que este módulo usa vêm da ponte window.__gcLV (app.js). */
(function () {
  'use strict';
  var VERSAO = 'LV-EXCECAO-1';   // LV-EXCECAO-1: casa visitada por líder (exceção) é decidida pelo supervisor/pastor. LV-ALERTA-1: casa encerrada sai de "Casas com atenção"; aviso quando o cadastro não está no aparelho. LV-DECISAO-1: fim do Lar de Vida com decisão do líder; histórico unificado; painel do Lar de Vida. 2B: 2B: Combinar com dias para tocar, combinado em branco depois da visita; casa com foto e cadastro; WhatsApp: cheguei / próxima visita. 2: 2: combinado até 7 dias, vai para o histórico e reabre após a visita. 1C: 1C: opts pela ponte (Registrar visita quebrava). 1B: usa a ponte window.__gcLV (a 1 não instalava: o app.js roda fechado numa função)
  if (window.G2_LV_VISITA) return;
  /* o app.js roda fechado numa função: o que ele expõe para este módulo vem da ponte window.__gcLV */
  var A = window.__gcLV;
  if (!A || typeof A.trocar !== 'function' || typeof A.ACOES !== 'object' || typeof A.opts !== 'function') { console.warn('[2Gather] lv-visita: app.js sem a ponte do Lar de Vida'); return; }
  console.info('[2Gather] lar de vida ' + VERSAO);
  var ACOES = A.ACOES, LV_CAMPOS = A.LV_CAMPOS, LV_SEMANAS = A.LV_SEMANAS, $ = A.$, abrirModal = A.abrirModal, br = A.br,
      diasEntre = A.diasEntre, esc = A.esc, fechar = A.fechar, gcA = A.gcA, hoje = A.hoje, isoData = A.isoData, kpi = A.kpi,
      lvEncerrar = A.lvEncerrar, lvVis = A.lvVis, opts = A.opts, parseData = A.parseData, periodoBI = A.periodoBI, pessoaPor = A.pessoaPor,
      pode = A.pode, render = A.render, salvarDB = A.salvarDB, separarBairroCidade = A.separarBairroCidade, toast = A.toast,
      v39RpcApp = A.v39RpcApp;
  function CFG() { return A.cfg() || {}; }
  /* LV-VISITA-2B: o app.js antigo (cache) não passa estas; sem elas a tela usa as iniciais e menos dados */
  function opc(n) { return typeof A[n] === 'function' ? A[n] : null; }
  var etapasDe = opc('etapas');
  var avatarP = opc('avatarP'), enderecoTexto = opc('enderecoTexto'), idadeDe = opc('idadeDe'), gcNome = opc('gcNome'), foneDe = opc('fone'), brCompleto = opc('brCompleto');
  (function () {
    if (document.getElementById('lv2-css')) return;
    var st = document.createElement('style'); st.id = 'lv2-css';
    st.textContent = '.lv2-dias{display:flex;flex-wrap:wrap;gap:6px;margin:6px 0 2px}' +
      '.lv2-dia{border:1px solid var(--ln);background:var(--g-surface);border-radius:12px;padding:7px 10px;min-width:62px;text-align:center;font-size:12px;line-height:1.25;color:var(--tx);cursor:pointer}' +
      '.lv2-dia b{display:block;font-size:14px}.lv2-dia.on{background:var(--pri);border-color:var(--pri);color:var(--g-on-ink)}' +
      '.lv2-dia.sem{min-width:auto;font-weight:600}.lv2-ctx{background:var(--bg);border-radius:12px;padding:9px 12px;font-size:12.5px;color:var(--tx2);line-height:1.55;margin:10px 0 4px}' +
      '.lv2-sec{font-size:13px;font-weight:700;margin:14px 0 2px;color:var(--tx)}.lv2-dica{font-size:11.5px;color:var(--tx3);margin-top:3px}' +
      '.lv2-sem summary{cursor:pointer;font-size:12.5px;color:var(--tx2);margin-top:14px}' +
      '.lv2-pes{display:flex;gap:12px;align-items:center;margin:2px 0 10px}.lv2-pes .av{width:64px;height:64px;border-radius:50%;flex:0 0 64px;font-size:22px;font-weight:800;display:flex;align-items:center;justify-content:center;object-fit:cover}' +
      '.lv2-pes h2{margin:0;font-size:19px}.lv2-pes .sb{font-size:12.5px;color:var(--tx2)}' +
      '.lv2-cad{border:1px solid var(--ln);border-radius:12px;padding:2px 12px;margin-bottom:10px}.lv2-cad .kv{padding:8px 0;font-size:13px}.lv2-cad .kv b{text-align:right;font-weight:600}';
    document.head.appendChild(st);
  })();

  var S = { semServidor: false, gps: null, gpsPromessa: null, rel: {}, relCarregando: {}, tentativa: null };
  var orig = {
    lvPrazo: A.orig.lvPrazo, lvPrazoPill: A.orig.lvPrazoPill, lvCard: A.orig.lvCard, rLar: A.orig.rLar, rLVGer: A.orig.rLVGer,
    rRelatorios: A.orig.rRelatorios, registrar: ACOES.lvRegistrar, salvar: ACOES.lvSalvarVisita, historico: ACOES.lvHistorico
  };
  if (Array.isArray(LV_CAMPOS)) ['lvPrevista', 'lvCombinado', 'lvConclusao', 'lvEtapaDecidida'].forEach(function (k) { if (LV_CAMPOS.indexOf(k) < 0) LV_CAMPOS.push(k); });

  function v39() { return CFG() && CFG().token === 'supabase-v39'; }
  function ativo() { return v39() && !S.semServidor; }
  function igreja() { return CFG().usuario && CFG().usuario.igrejaId; }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function semFuncao(e) { return /PGRST202|find the function|does not exist/i.test(String((e && (e.message || e.code)) || '') + ' ' + String((e && e.hint) || '')); }
  function erroInfo(e) {
    var code = String((e && e.message) || ''), msg = '', det = {};
    try { var d = JSON.parse((e && e.details) || '{}'); code = d.code || code; msg = d.message || ''; det = d.detail || {}; } catch (x) { /* sem detalhe */ }
    return { code: code, msg: msg, det: det };
  }
  function celular() {
    var ua = navigator.userAgent || '';
    return /Android|iPhone|iPad|iPod|Mobile/i.test(ua) || (navigator.maxTouchPoints > 1 && window.matchMedia && matchMedia('(pointer: coarse)').matches);
  }
  function hm(t) { return t ? String(t).slice(0, 5) : ''; }
  var DIAS_SEM = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
  function previstaTexto(pv) {
    if (!pv || !pv.ini) return '';
    if (pv.fonte === 'combinado') return 'combinada para ' + br(pv.ini) + (pv.hora ? ' às ' + pv.hora : '');
    if (pv.fonte === 'semanal') return 'toda semana: ' + br(pv.ini) + (pv.hora ? ' às ' + pv.hora : '');
    return pv.ini === pv.fim ? 'prevista para ' + br(pv.ini) : 'prevista entre ' + br(pv.ini) + ' e ' + br(pv.fim);
  }
  var LOCAL = {
    no_local: ['p-verde', 'no local'], fora_do_local: ['p-vermelho', 'fora do local'], gps_impreciso: ['p-amarelo', 'GPS impreciso'],
    sem_gps: ['p-amarelo', 'sem GPS'], sem_referencia: ['p-cinza', 'endereço sem posição'], nao_se_aplica: ['p-cinza', 'não realizada']
  };
  function pillLocal(x) {
    if (!x) return '';
    if (!x.conferida) return '<span class="g-badge g-badge--neutral">registro antigo</span>';
    var l = LOCAL[x.local]; return l ? '<span class="pill ' + l[0] + '">' + l[1] + (x.distancia != null && x.local !== 'no_local' ? ' · ' + metros(x.distancia) : '') + '</span>' : '';
  }
  function metros(m) { m = +m; return isNaN(m) ? '' : m >= 1000 ? (Math.round(m / 100) / 10).toString().replace('.', ',') + ' km' : m + ' m'; }
  var INC = { fora_do_local: 'fora do local', gps_impreciso: 'GPS impreciso', sem_gps: 'sem GPS', data_diferente: 'data diferente da prevista',
              sem_conferencia: 'registro antigo, sem conferência', data_fora_do_registro: 'data diferente do dia do registro', horario_diferente: 'horário diferente do previsto' };
  function difHora(m) {
    m = +m; if (isNaN(m) || !m) return '';
    var a = Math.abs(m), h = Math.floor(a / 60), mi = a % 60;
    return (h ? h + ' h' + (mi ? ' ' + (mi < 10 ? '0' : '') + mi : '') : mi + ' min') + (m > 0 ? ' depois' : ' antes');
  }
  function addDias(iso, n) { var d = parseData(iso); d.setDate(d.getDate() + n); return isoData(d); }
  function combinarAte(p) { var pv = p && p.lvPrevista; return (pv && pv.combinarAte) || addDias(hoje(), 7); }

  /* ---------- prazo e pill: data prevista vinda do banco ---------- */
  function pendente(p) { return !!(p && p.lvStatus === 'acompanhando' && p.lvConclusao && p.lvConclusao.pendente); }
  var SUG = { 'Ficou': 'ficar no GC / igreja', 'Não ficou': 'não ficou', 'Mudou-se': 'mudou-se', 'Desistiu': 'pediu para não receber mais visitas' };
  var lvPrazoNovo = function (p) {
    if (pendente(p)) return '';
    if (p && p.lvStatus === 'acompanhando' && p.lvPrevista && p.lvPrevista.fim) return p.lvPrevista.fim;
    return orig.lvPrazo(p);
  };
  var lvPrazoPillNovo = function (p) {
    var pv = p && p.lvPrevista;
    if (!pv || !pv.ini || pv.fonte === 'prazo') return orig.lvPrazoPill(p);
    var dias = diasEntre(parseData(hoje()), parseData(pv.fim));
    if (dias < 0) return '<span class="g-badge g-badge--danger">visita atrasada ' + (-dias) + ' dia(s)</span>';
    var t = (dias === 0 ? 'visita hoje' : 'visita ' + br(pv.ini)) + (pv.hora ? ' · ' + pv.hora : '');
    return '<span class="pill ' + (dias <= 1 ? 'p-amarelo' : 'p-cinza') + '">' + t + '</span>';
  };

  /* ---------- card: conferência da última visita + botão Combinar visita ---------- */
  var lvCardNovo = function (p, podeRegistrar, gere) {
    var h = orig.lvCard(p, podeRegistrar, gere);
    if (p && p.id) h = h.replace('<div class="row" style="padding:0;border:none">',
      '<div class="row" data-a="lvHistorico" data-v="' + esc(p.id) + '" title="Ver o histórico da casa" style="padding:0;border:none;cursor:pointer">');
    if (!v39() || !p || p.lvStatus !== 'acompanhando') return h;
    if (pendente(p)) return cardPendente(p, h, gere);
    if (!gere && ativo()) h = h.replace('data-a="lvEncerrar" data-v="' + esc(p.id) + '">Encerrar acompanhamento</button>', 'data-a="lvEncerrar" data-v="' + esc(p.id) + '">Concluir visitas</button>');
    var v = lvVis(p), ult = v.length ? v[v.length - 1] : null, extra = '';
    if (p.lvPrevista && p.lvPrevista.ini) extra += '<div style="font-size:12px;color:var(--g-muted);margin-top:6px"><b>Próxima visita:</b> ' + esc(previstaTexto(p.lvPrevista)) +
      (p.lvCombinado && p.lvCombinado.obs ? ' · <i>' + esc(p.lvCombinado.obs) + '</i>' : '') + '</div>';
    if (ult && ult.conferida) extra += '<div style="margin-top:5px">' + pillLocal(ult) +
      (ult.difDias ? ' <span class="g-badge g-badge--warning">' + (ult.difDias > 0 ? ult.difDias + ' dia(s) depois' : (-ult.difDias) + ' dia(s) antes') + ' do previsto</span>' : '') + '</div>';
    var ancora = '<div style="display:flex;flex-wrap:wrap;gap:7px;margin-top:10px">';
    if (extra && h.indexOf(ancora) >= 0) h = h.replace(ancora, extra + ancora);
    var hist = '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvHistorico" data-v="' + esc(p.id) + '">';
    if (podeRegistrar && v.length < LV_SEMANAS && ativo() && h.indexOf(hist) >= 0)
      h = h.replace(hist, '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvCombinar" data-v="' + esc(p.id) + '">Combinar visita</button>' + hist);
    return h;
  };

  function podeDecidir(p) { var f = window.__gcLV.lvPodeDecidir; return f ? f(p) : true; }   // LV-EXCECAO-1

  /* LV-DECISAO-1: casa com visitas concluídas: sem registrar/combinar/encerrar; o líder decide */
  function conclusaoTexto(c) {
    if (!c) return '';
    return 'Visitas concluídas em ' + br(String(c.data || '')) + (c.automatico ? ' (fim do prazo)' : c.por ? ' por ' + c.por : '') +
      (c.sugestao ? ' · sugestão: ' + (SUG[c.sugestao] || c.sugestao) : '');
  }
  function cardPendente(p, h, gere) {
    var exc = !!(window.__gcLV.lvPorExcecao && window.__gcLV.lvPorExcecao(p)), quem = exc ? 'o supervisor' : 'o líder';
    if (gere && !podeDecidir(p)) gere = false;
    h = h.replace(/<button class="btn[^"]*" data-a="(lvRegistrar|lvEncerrar|lvCombinar)" data-v="[^"]*">[^<]*<\/button>/g, '');
    h = h.replace(/<span class="pill [^"]*">[^<]*<\/span>/, '<span class="g-badge g-badge--warning">' + (gere ? 'decidir próximo passo' : 'aguardando ' + quem) + '</span>');
    var c = p.lvConclusao, info = '<div style="font-size:12px;color:var(--g-muted);margin-top:6px;line-height:1.5"><b>' + esc(conclusaoTexto(c)) + '</b>' +
      (c.obs && !c.automatico ? '<br><i>' + esc(c.obs) + '</i>' : '') + (gere ? '' : '<br>' + (exc ? 'O supervisor ou o pastor' : 'O líder do GC') + ' vai decidir o próximo passo da jornada.') + '</div>';
    var ancora = '<div style="display:flex;flex-wrap:wrap;gap:7px;margin-top:10px">';
    if (h.indexOf(ancora) >= 0) h = h.replace(ancora, info + ancora + (gere ? '<button class="g-btn g-btn--primary g-btn--sm" data-a="lvDecidir" data-v="' + esc(p.id) + '">Decidir próximo passo</button>' : ''));
    return h;
  }

  /* ---------- GPS e posição da casa ---------- */
  function pedirGps() {
    S.gps = { estado: 'buscando' };
    S.gpsPromessa = new Promise(function (res) {
      if (!navigator.geolocation) { S.gps = { estado: 'erro', erro: 'indisponivel' }; return res(S.gps); }
      navigator.geolocation.getCurrentPosition(function (pos) {
        S.gps = { estado: 'ok', lat: pos.coords.latitude, lng: pos.coords.longitude, precisao: Math.round(pos.coords.accuracy || 0) }; res(S.gps);
      }, function (err) {
        S.gps = { estado: 'erro', erro: err && err.code === 1 ? 'negado' : err && err.code === 3 ? 'tempo' : 'indisponivel' }; res(S.gps);
      }, { enableHighAccuracy: true, timeout: 20000, maximumAge: 0 });
    }).then(function (g) { pintarGps(); return g; });
    return S.gpsPromessa;
  }
  function pintarGps() {
    var el = $('lv1-gps'); if (!el || !S.gps) return;
    var g = S.gps;
    el.innerHTML = g.estado === 'buscando' ? '📍 Obtendo a localização do celular…'
      : g.estado === 'ok' ? '📍 Localização obtida (precisão de ' + metros(g.precisao) + '). O servidor confere a distância até a casa.'
      : g.erro === 'negado' ? '📍 A localização foi negada. A visita será registrada como <b>sem GPS</b> e aparecerá para o líder. Para liberar, permita a localização para o app nas configurações do navegador.'
      : '📍 Não foi possível obter a localização. A visita será registrada como <b>sem GPS</b>.';
    el.style.color = g.estado === 'erro' ? 'var(--g-warning-ink)' : 'var(--g-muted)';
  }
  function edgeGeo(pid) {
    var V = window.G2_V39 || {}, C = window.V39_CONFIG || window.APP_CONFIG || {};
    var base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
    if (!V.client || !base || !anon) return Promise.resolve(null);
    return V.client.auth.getSession().then(function (r) {
      var tk = r && r.data && r.data.session && r.data.session.access_token; if (!tk) return null;
      return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
        headers: { 'Content-Type': 'application/json', apikey: anon, Authorization: 'Bearer ' + tk },
        body: JSON.stringify({ acao: 'geoLV', igrejaId: igreja(), pessoaId: pid }) }).then(function (x) { return x.ok ? x.json() : null; });
    }).catch(function () { return null; });
  }

  /* ---------- registrar visita ---------- */
  function lvRegistrar(pid) {
    var p = pessoaPor(pid); if (!p) return;
    if (!ativo()) return orig.registrar(pid);
    if (!uuid(p.id) || p._pend) return toast('Sincronize antes de registrar a visita desta casa.', 4000);
    if (navigator.onLine === false) return toast('Sem internet. A visita precisa ser registrada com conexão: a data é conferida pelo servidor.', 5000);
    var n = lvVis(p).length + 1, pv = p.lvPrevista, cel = celular(), hj = hoje();
    var fora = pv && pv.ini && (hj < pv.ini || hj > pv.fim);
    S.tentativa = { pid: pid, cel: cel }; S.gps = null; S.gpsPromessa = null;
    abrirModal('<h2 class="g-h2">Visita ' + n + ' de ' + LV_SEMANAS + '</h2><div class="sb" style="font-size:12.5px;color:var(--g-muted)">' + esc(p.nome) + ' · ' + esc(separarBairroCidade(p.bairro, p.cidade).bairro) + '</div>' +
      '<div class="g-alert g-alert--warning" style="margin-top:10px">Data da visita: <b>hoje, ' + br(hj) + '</b>. A data é conferida pelo servidor; se a visita aconteceu em outro dia, registre no dia em que ela acontecer.' +
      (pv && pv.ini ? '<br>Visita ' + esc(previstaTexto(pv)) + '.' : '') + '</div>' +
      (waNum(p) ? '<div style="margin-top:10px">' + botaoWa(waUrl(p, msgCheguei(p)), 'Avisar que cheguei') + '</div>' : '') +
      '<label>A visita foi realizada?</label><select id="v-real">' + opts([['Sim', 'Sim'], ['Não', 'Não']], 'Sim') + '</select>' +
      '<div id="lv-estavawrap"><label>A pessoa estava em casa?</label><select id="lv-estava">' + opts([['Sim', 'Sim'], ['Não', 'Não']], 'Sim') + '</select></div>' +
      '<div id="lv1-mdatawrap" class="' + (fora ? '' : 'hide') + '"><label>Motivo da data diferente da prevista</label>' +
      '<div id="lv1-mdatainfo" style="font-size:11.5px;color:var(--g-warning-ink);margin-bottom:4px">' + (fora ? 'A visita estava ' + esc(previstaTexto(pv)) + '.' : '') + '</div>' +
      '<textarea id="lv1-mdata" rows="2" placeholder="Ex.: a família pediu para mudar o dia; viagem; doença..."></textarea></div>' +
      '<div id="lv1-mlocalwrap" class="hide"><label>Motivo de registrar fora do endereço</label><div id="lv1-mlocalinfo" style="font-size:11.5px;color:var(--g-warning-ink);margin-bottom:4px"></div>' +
      '<textarea id="lv1-mlocal" rows="2" placeholder="Ex.: encontro em outro lugar combinado com a família; registrei depois de sair da casa..."></textarea></div>' +
      '<label>Observações</label><textarea id="lv-obs" rows="3" placeholder="Como foi a conversa, pedidos de oração, motivo de não ter acontecido, próximos passos..."></textarea>' +
      '<div id="lv1-gps" style="font-size:11.5px;color:var(--g-muted);margin-top:8px;line-height:1.45">' + (cel ? '📍 Obtendo a localização do celular…' :
        '💻 Registro pelo computador: sem GPS (a visita fica marcada "sem GPS"). No celular, a localização é conferida com o endereço.') + '</div>' +
      '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="lvSalvarVisita" data-v="' + esc(pid) + '">Registrar visita</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    if (cel) { pedirGps(); edgeGeo(pid); }
  }
  function lvSalvarVisita(pid, btn) {
    if (!ativo()) return orig.salvar(pid, btn);
    var p = pessoaPor(pid); if (!p) return;
    var real = $('v-real').value, cel = S.tentativa && S.tentativa.pid === pid ? S.tentativa.cel : celular();
    var dados = { realizada: real, estava: real === 'Sim' ? $('lv-estava').value : '', obs: $('lv-obs').value.trim(),
                  motivoData: ($('lv1-mdata') && $('lv1-mdata').value.trim()) || '', motivoLocal: ($('lv1-mlocal') && $('lv1-mlocal').value.trim()) || '',
                  dispositivo: cel ? 'celular' : 'computador' };
    if (!$('lv1-mdatawrap').classList.contains('hide') && !dados.motivoData) { toast('Informe o motivo da data diferente da prevista.', 4000); $('lv1-mdata').focus(); return; }
    if (btn) { btn.disabled = true; btn.textContent = 'Registrando…'; }
    var gpsP = real !== 'Sim' ? Promise.resolve(null) : cel ? (S.gpsPromessa || pedirGps()) : Promise.resolve({ estado: 'erro', erro: 'computador' });
    gpsP.then(function (g) {
      if (g && g.estado === 'ok') dados.gps = { lat: g.lat, lng: g.lng, precisao: g.precisao };
      else if (g) dados.gpsErro = g.erro;
      return v39RpcApp('v39_lv_registrar_visita', { p_church_id: igreja(), p_person_id: pid, p_dados: dados });
    }).then(function (r) {
      var vis = lvVis(p).filter(function (x) { return +x.sem !== +r.visita.sem; }).concat([r.visita]).sort(function (a, b) { return a.sem - b.sem; });
      p.lvVisitas = vis; p.lvPrevista = r.lvPrevista || null;
      if (r && Object.prototype.hasOwnProperty.call(r, 'lvCombinado')) p.lvCombinado = r.lvCombinado || null;   // LV_VISITA_2: o combinado foi para a visita
      else if (p.lvCombinado) p.lvCombinado = Object.assign({}, p.lvCombinado, { data: null, hora: null, obs: null });
      salvarDB(); fechar();
      var l = LOCAL[r.visita.local];
      if (vis.length >= LV_SEMANAS) { render(); toast(LV_SEMANAS + 'ª visita registrada.', 3500); lvEncerrarNovo(pid); }
      else {
        render(); toast('Visita ' + vis.length + ' de ' + LV_SEMANAS + ' registrada ✓' + (l && r.visita.local !== 'nao_se_aplica' ? ' · ' + l[1] : ''), 3500);
        lvCombinar(pid, true);   // LV-VISITA-2: já combina a próxima
      }
    }).catch(function (e) {
      if (btn) { btn.disabled = false; btn.textContent = 'Registrar visita'; }
      if (semFuncao(e)) {   // servidor sem o LV_VISITA_1: registra como antes (o fluxo antigo lê o campo de data)
        S.semServidor = true; toast('O servidor ainda não tem a conferência da visita: registrando como antes.', 4000);
        if (!$('lv-data')) $('modal-sheet').insertAdjacentHTML('beforeend', '<input type="hidden" id="lv-data" value="' + hoje() + '">');
        return orig.salvar(pid, btn);
      }
      var i = erroInfo(e);
      if (i.code === 'LV_MOTIVO_DATA') {
        $('lv1-mdatawrap').classList.remove('hide');
        $('lv1-mdatainfo').textContent = 'A visita estava ' + previstaTexto({ ini: i.det.previstaIni, fim: i.det.previstaFim, fonte: i.det.fonte }) + '; hoje é ' + br(i.det.hoje) + '.';
        $('lv1-mdata').focus(); return toast('Informe o motivo da data diferente da prevista.', 4500);
      }
      if (i.code === 'LV_MOTIVO_LOCAL') {
        $('lv1-mlocalwrap').classList.remove('hide');
        $('lv1-mlocalinfo').textContent = 'O celular está a ' + metros(i.det.distancia) + ' do endereço da pessoa (precisão ' + metros(i.det.precisao) + ', tolerância ' + metros(i.det.raio) + '). A visita será marcada "fora do local".';
        $('lv1-mlocal').focus(); return toast('O celular está longe do endereço. Informe o motivo.', 4500);
      }
      var M = { LV_VISITA_MESMO_DIA: 'Já existe uma visita registrada hoje para esta casa.', LV_SEMANAS_COMPLETAS: 'Todas as visitas já foram registradas. Encerre o acompanhamento.',
                LV_FORA_DO_LOCAL: 'O registro precisa ser feito na casa da pessoa.', PERMISSION_DENIED: 'Sem permissão para registrar visitas desta casa.',
                LV_SEM_ACOMPANHAMENTO: 'Esta casa não está em acompanhamento. Sincronize.', LV_SEM_RESPONSAVEL: 'Libere a casa para um discípulo antes.' };
      toast(M[i.code] || i.msg || (/Failed to fetch|NetworkError/i.test(String(e && e.message)) ? 'Sem conexão. Tente de novo.' : 'Não foi possível registrar. Tente de novo.'), 5000);
    });
  }

  /* ---------- combinar visita ---------- */
  var DIAS_CURTO = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
  function lvCombinar(pid, posVisita) {
    var p = pessoaPor(pid); if (!p || !ativo()) return;
    var c = p.lvCombinado || {}, pv = p.lvPrevista || {}, hj = hoje(), ate = combinarAte(p), v = lvVis(p), n = v.length, ult = n ? v[n - 1] : null;
    /* o combinado só vem preenchido enquanto vale (ainda não houve a visita dele); depois da visita, em branco */
    var vale = !posVisita && pv.fonte === 'combinado' && c.data && c.data >= hj && c.data <= ate;
    var d = vale ? c.data : '', hr = vale ? hm(c.hora) : '', ob = vale ? (c.obs || '') : '';
    var dias = [], k = 0, x = hj;
    while (x <= ate && k < 31) { dias.push(x); x = addDias(x, 1); k++; }
    var botaoDia = function (iso, i) {
      var dt = parseData(iso), rot = i === 0 ? 'hoje' : i === 1 ? 'amanhã' : DIAS_CURTO[dt.getDay()];
      return '<button type="button" class="lv2-dia' + (iso === d ? ' on' : '') + '" data-a="lvCombDia" data-v="' + iso + '">' + rot + '<b>' + br(iso) + '</b></button>';
    };
    var padrao = c.diaSemana !== null && c.diaSemana !== undefined && String(c.diaSemana) !== '' ? 'toda ' + DIAS_SEM[+c.diaSemana] + (c.horaSemanal ? ' às ' + hm(c.horaSemanal) : '') : '';
    abrirModal('<h2 class="g-h2">' + (posVisita ? 'Combinar a ' + (n + 1) + 'ª visita' : 'Próxima visita') + '</h2><div class="sb" style="font-size:12.5px;color:var(--g-muted)">' + esc(p.nome) + '</div>' +
      (posVisita ? '<div class="g-alert g-alert--warning" style="margin-top:10px">✓ Visita ' + n + ' registrada. Combinou com a família o próximo encontro? Escolha o dia abaixo.</div>' : '') +
      '<div class="lv2-ctx">' + (ult ? 'Última visita: <b>' + br(ult.data) + '</b>' : 'Ainda sem visitas') + ' · ' + n + ' de ' + LV_SEMANAS +
        (padrao ? '<br>Padrão: <b>' + esc(padrao) + '</b>' : '') + (vale ? '<br>Combinado agora: <b>' + br(c.data) + (c.hora ? ' às ' + hm(c.hora) : '') + '</b> (pode mudar até a visita)' : '') + '</div>' +
      '<div class="lv2-sec">Dia combinado com a família</div>' +
      '<div class="lv2-dias" id="lv2-dias">' + dias.map(botaoDia).join('') +
        (padrao ? '<button type="button" class="lv2-dia sem' + (!d ? ' on' : '') + '" data-a="lvCombDia" data-v="">Seguir o padrão</button>' : '') + '</div>' +
      '<input type="hidden" id="lv1-cdata" value="' + esc(d) + '">' +
      '<div class="lv2-dica">Até ' + br(ate) + ' (7 dias depois da última visita).' + (padrao ? ' Sem dia marcado, vale o padrão.' : '') + '</div>' +
      '<div class="g2" style="margin-top:6px"><div><label>Horário combinado</label><input type="time" id="lv1-chora" value="' + esc(hr) + '"></div><div></div></div>' +
      '<label>Observação</label><input id="lv1-cobs" maxlength="300" value="' + esc(ob) + '" placeholder="Ex.: depois do trabalho; tocar a campainha do fundo">' +
      '<details class="lv2-sem"' + (padrao ? '' : ' open') + '><summary>' + (padrao ? 'Mudar o padrão de toda semana' : 'Definir um padrão de toda semana (opcional)') + '</summary>' +
        '<div class="g2"><div><label>Toda semana (dia)</label><select id="lv1-cdow"><option value="">—</option>' +
        DIAS_SEM.map(function (nm, i) { return '<option value="' + i + '"' + (String(c.diaSemana) === String(i) ? ' selected' : '') + '>' + nm + '</option>'; }).join('') + '</select></div>' +
        '<div><label>Horário semanal</label><input type="time" id="lv1-chsem" value="' + esc(hm(c.horaSemanal)) + '"></div></div>' +
        '<div class="lv2-dica">Vale quando não há um dia combinado.</div></details>' +
      (waNum(p) ? '<div style="margin-top:12px"><button type="button" class="wa" style="border:none;cursor:pointer" data-a="lvWaProxima" data-v="' + esc(pid) + '">Enviar o combinado pelo WhatsApp</button></div>' +
        '<div class="lv2-dica">Abre o WhatsApp com o dia e o horário escolhidos acima. Depois volte e toque em Salvar combinado.</div>' : '') +
      '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="lvCombinarSalvar" data-v="' + esc(pid) + '">Salvar combinado</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-a="fechar">' + (posVisita ? 'Agora não' : 'Cancelar') + '</button>');
  }
  function lvCombDia(iso) {
    var el = $('lv1-cdata'); if (!el) return;
    el.value = iso || '';
    var bs = document.querySelectorAll('#lv2-dias .lv2-dia');
    for (var i = 0; i < bs.length; i++) bs[i].classList.toggle('on', bs[i].getAttribute('data-v') === (iso || ''));
    if (iso && $('lv1-chora') && !$('lv1-chora').value) $('lv1-chora').focus();
  }
  function lvCombinarSalvar(pid, btn) {
    var p = pessoaPor(pid); if (!p) return;
    var dados = { data: $('lv1-cdata').value || '', hora: $('lv1-chora').value || '', diaSemana: $('lv1-cdow').value, horaSemanal: $('lv1-chsem').value || '', obs: $('lv1-cobs').value.trim() };
    if (!dados.data && dados.diaSemana === '') return toast('Escolha o dia combinado ou defina o padrão de toda semana.', 4000);
    if (dados.data && dados.data < hoje()) return toast('A data combinada não pode ser no passado.', 4000);
    if (dados.data && dados.data > combinarAte(p)) return toast('A data combinada pode ser até ' + br(combinarAte(p)) + ' (7 dias depois da última visita).', 5000);
    if (btn) btn.disabled = true;
    v39RpcApp('v39_lv_combinar', { p_church_id: igreja(), p_person_id: pid, p_dados: dados }).then(function (r) {
      p.lvPrevista = r.lvPrevista || null; p.lvCombinado = r.lvCombinado || null; salvarDB(); fechar(); render();
      toast('Visita combinada ✓' + (p.lvPrevista ? ' · ' + previstaTexto(p.lvPrevista) : ''), 3500);
    }).catch(function (e) {
      if (btn) btn.disabled = false;
      var i = erroInfo(e);
      toast(i.code === 'LV_DATA_COMBINADA' ? (i.det && i.det.ate ? 'A data combinada pode ser de hoje até ' + br(String(i.det.ate)) + '.' : 'Data combinada fora do prazo permitido.') : i.code === 'PERMISSION_DENIED' ? 'Sem permissão para combinar visitas desta casa.' : (i.msg || 'Não foi possível salvar. Tente de novo.'), 5000);
    });
  }

  /* ---------- WhatsApp para a família (LV-VISITA-2B) ---------- */
  function primeiro(n) { return String(n || '').trim().split(' ')[0]; }
  function waNum(p) { var f = foneDe ? foneDe(p && p.fone) : String((p && p.fone) || '').replace(/\D/g, ''); return f ? (f.length <= 11 ? '55' : '') + f : ''; }
  function waUrl(p, msg) { var n = waNum(p); return n ? 'https://wa.me/' + n + '?text=' + encodeURIComponent(msg) : ''; }
  function saudacao(p) {
    var eu = primeiro((CFG().usuario || {}).nome);
    return 'Oi, ' + (String(p.apelido || '').trim() || primeiro(p.nome)) + '! ' + (eu ? 'Aqui é ' + eu + ', do Lar de Vida. ' : '');
  }
  function msgCheguei(p) { return saudacao(p) + 'Já cheguei aí para a nossa visita. 😊'; }
  function quandoTexto(data, hora) {
    var dt = parseData(data);
    return DIAS_SEM[dt.getDay()] + ', ' + br(data) + (hora ? ' às ' + hm(hora) : '');
  }
  function msgProxima(p, data, hora, obs, dow, hsem) {
    var obg = lvVis(p).length ? 'Obrigado pela visita! ' : '';
    var q = data ? quandoTexto(data, hora) : (dow !== '' && dow != null ? 'toda ' + DIAS_SEM[+dow] + (hsem ? ' às ' + hm(hsem) : '') : '');
    if (!q) return saudacao(p) + obg + 'Qual dia e horário ficam bons para a próxima?';
    return saudacao(p) + obg + 'Combinado: a próxima fica para ' + q + '.' + (obs ? ' ' + obs : '') + ' Até lá!';
  }
  function botaoWa(url, rot, ponto) { return url ? '<a class="wa"' + (ponto ? ' data-g2-man="' + ponto + '"' : '') + ' href="' + esc(url) + '" target="_blank" rel="noopener">' + rot + '</a>' : ''; }
  /* o envio do combinado lê o que está na tela de Combinar na hora do toque */
  function lvWaProxima(pid) {
    var p = pessoaPor(pid); if (!p) return;
    var url = waUrl(p, msgProxima(p, ($('lv1-cdata') || {}).value || '', ($('lv1-chora') || {}).value || '', (($('lv1-cobs') || {}).value || '').trim(),
                                   ($('lv1-cdow') || {}).value, ($('lv1-chsem') || {}).value || ''));
    if (!url) return toast('Esta pessoa não tem telefone no cadastro.', 4000);
    window.open(url, '_blank', 'noopener');
  }

  /* ---------- casa: foto e dados do cadastro (LV-VISITA-2B) ---------- */
  function cabecalhoPessoa(p, sh) {
    var h2 = sh.querySelector('h2'); if (!h2) return;
    var f = foneDe ? foneDe(p.fone) : String(p.fone || '').replace(/\D/g, ''), idade = idadeDe ? idadeDe(p) : null;
    var bc = separarBairroCidade(p.bairro, p.cidade), end = enderecoTexto ? enderecoTexto(p) : [p.endereco, p.numero].filter(Boolean).join(', ');
    var endTudo = [end, bc.cidade].filter(Boolean).join(' · ');
    var mapa = endTudo ? 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent([[p.endereco, p.numero].filter(Boolean).join(', '), bc.bairro, bc.cidade].filter(Boolean).join(', ')) : '';
    var av = avatarP ? avatarP(p) : '<div class="av" style="background:var(--pri-s);color:var(--pri)">' + esc(String(p.nome || '?').trim().charAt(0).toUpperCase()) + '</div>';
    var kv = function (r, v) { return v ? '<div class="kv"><span>' + r + '</span><b>' + v + '</b></div>' : ''; };
    var cad = kv('Telefone', f ? '<a href="tel:' + esc(f) + '">' + esc(p.fone || f) + '</a>' : '') +
      kv('Endereço', endTudo ? (mapa ? '<a href="' + mapa + '" target="_blank" rel="noopener">' + esc(endTudo) + '</a>' : esc(endTudo)) : '<span style="color:var(--g-danger)">não informado</span>') +
      kv('Idade', idade != null ? idade + ' anos' + (p.nasc && brCompleto ? ' · ' + esc(brCompleto(p.nasc)) : '') : '') +
      kv('Sexo', esc(p.sexo || '')) + kv('E-mail', esc(p.email || '')) +
      kv('GC', p.gcId && gcNome ? esc(gcNome(p.gcId)) : '') + kv('Origem', esc(p.origem || '')) +
      kv('Situação', esc(p.status === 'Em visita' ? 'Visitante' : p.status || ''));
    var verFicha = typeof ACOES.fichaPessoa === 'function' ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="fichaPessoa" data-v="' + esc(p.id) + '">Ver cadastro completo</button>' : '';
    if (p.lvStatus === 'acompanhando' && waNum(p)) {
      var pv = p.lvPrevista || {}, c = p.lvCombinado || {}, vale = pv.fonte === 'combinado' && c.data;
      verFicha = botaoWa(waUrl(p, msgCheguei(p)), 'Avisar que cheguei') +
        botaoWa(waUrl(p, vale ? msgProxima(p, c.data, c.hora, c.obs || '') : msgProxima(p, '', '', '', c.diaSemana, c.horaSemanal)), vale ? 'Lembrar o combinado' : 'Combinar a próxima', vale ? 'lv_visita_combinada' : '') + verFicha;
    }
    var bloco = document.createElement('div');
    bloco.innerHTML = '<div class="lv2-pes">' + av + '<div><h2 class="g-h2">' + esc(p.nome) + '</h2>' + (p.apelido ? '<div class="sb">“' + esc(p.apelido) + '”</div>' : '') +
      '<div class="sb">Lar de Vida · ' + lvVis(p).length + ' de ' + LV_SEMANAS + ' visitas</div></div></div>' +
      (cad ? '<div class="lv2-cad">' + cad + '</div>' : '') + (verFicha ? '<div style="display:flex;flex-wrap:wrap;gap:7px;margin:-2px 0 10px">' + verFicha + '</div>' : '') +
      (p.lvStatus === 'acompanhando' && waNum(p) ? (window.G2_AUTO ? G2_AUTO.marca('lv_visita_combinada') : '') : '');
    h2.style.display = 'none';   // o nome passa para o cabeçalho com a foto; o resto do histórico continua igual
    h2.parentNode.insertBefore(bloco, h2);
  }

  /* ---------- histórico: conferência de cada visita ---------- */
  function linhaVisita(x) {
    var inc = (x.inconsistencias || []).map(function (k) { return INC[k] || k; });
    var linhas = [];
    if (x.obs) linhas.push(esc(x.obs));
    if (x.fontePrevista === 'combinado' && x.previstaIni) linhas.push('Combinado: ' + br(String(x.previstaIni)) + (x.horaPrevista ? ' às ' + esc(x.horaPrevista) : '') +
      (x.combinadoObs ? ' · <i>' + esc(x.combinadoObs) + '</i>' : ''));
    else if (x.conferida && x.previstaIni) linhas.push('Previsto: ' + esc(previstaTexto({ ini: x.previstaIni, fim: x.previstaFim, fonte: x.fontePrevista })));
    if (x.horaRegistro && x.realizada === 'Sim') linhas.push('Registrada às ' + esc(x.horaRegistro) +
      (x.horaPrevista && x.difMinutos && !x.difDias ? ' (' + esc(difHora(x.difMinutos)) + ' do previsto ' + esc(x.horaPrevista) + ')' : '') +
      (x.dispositivo ? ' · ' + esc(x.dispositivo) : '') + (x.precisao != null && x.local !== 'sem_gps' ? ' · precisão ' + metros(x.precisao) : ''));
    if (x.difDias) linhas.push('Dia: ' + (x.difDias > 0 ? x.difDias + ' dia(s) depois' : (-x.difDias) + ' dia(s) antes') + ' do previsto');
    if (x.motivoData) linhas.push('Motivo da data: <i>' + esc(x.motivoData) + '</i>');
    if (x.motivoLocal) linhas.push('Motivo do local: <i>' + esc(x.motivoLocal) + '</i>');
    if (inc.length) linhas.push('<span style="color:var(--g-danger)">⚠ ' + esc(inc.join(' · ')) + '</span>');
    linhas.push('por ' + esc(x.por || ''));
    return '<div class="row" style="align-items:flex-start"><div class="av" style="font-size:12px">' + x.sem + 'ª</div><div class="info">' +
      '<div class="nm" style="white-space:normal">' + br(x.data) + ' — ' + (x.realizada === 'Sim' ? 'realizada' + (x.estava === 'Sim' ? ', em casa' : ', não estava') : 'não realizada') +
      ' ' + pillLocal(x) + '</div><div class="sb" style="line-height:1.55">' + linhas.join('<br>') + '</div></div></div>';
  }
  function naoExecutadasDe(pid) {
    var out = [], vistos = {};
    Object.keys(S.rel).forEach(function (k) {
      ((S.rel[k] && S.rel[k].naoExecutadas) || []).forEach(function (x) {
        if (x.personId !== pid || vistos[x.semana]) return; vistos[x.semana] = 1; out.push(x);
      });
    });
    return out.sort(function (a, b) { return a.semana - b.semana; });
  }
  function lvHistorico(pid) {
    var p = pessoaPor(pid);
    if (!p) return toast('O cadastro desta casa não está disponível neste aparelho. Atualize o app; a visita continua listada em Relatórios.', 5000);
    orig.historico(pid);
    var sh = $('modal-sheet'); if (!sh) return;
    cabecalhoPessoa(p, sh);
    if (!v39()) return;
    /* LV-DECISAO-1: um histórico só: cada visita com a conferência, as diferenças e os comentários juntos */
    var card = sh.querySelector('.g-card, .card'), v = lvVis(p), nao = naoExecutadasDe(pid), c = p.lvConclusao;
    if (!card) return;
    var topo = '';
    if (p.lvPrevista && p.lvPrevista.ini) topo += '<div style="font-size:12px;color:var(--g-muted);padding:4px 0 8px"><b>Próxima:</b> ' + esc(previstaTexto(p.lvPrevista)) +
      (p.lvCombinado && p.lvCombinado.obs ? ' · <i>' + esc(p.lvCombinado.obs) + '</i>' : '') + '</div>';
    var fim = '';
    if (c) fim += '<div style="font-size:12px;color:var(--g-muted);padding:8px 0 4px;border-top:1px solid var(--g-line);line-height:1.55"><b>' + esc(conclusaoTexto(c)) + '</b>' +
      (c.obs ? '<br><i>' + esc(c.obs) + '</i>' : '') +
      (c.pendente ? '<br><span style="color:var(--g-warning-ink)">Aguardando a decisão do líder.</span>' : '') +
      (c.decididoEm ? '<br>Decisão: <b>' + esc(p.lvResultado || '') + '</b>' + (p.lvEtapaDecidida ? ' · etapa ' + esc(p.lvEtapaDecidida) : '') +
        (c.decididoPor ? ' · por ' + esc(c.decididoPor) : '') + ' em ' + br(String(c.decididoEm).slice(0, 10)) : '') + '</div>';
    if (!v.length && !nao.length && !topo && !fim) return;
    card.innerHTML = topo + (v.length ? v.map(linhaVisita).join('') : '<div class="g-empty">Nenhuma visita registrada ainda.</div>') +
      nao.map(function (x) {
        return '<div class="row" style="align-items:flex-start"><div class="av" style="font-size:12px;background:var(--g-cloud);color:var(--g-danger)">' + x.semana + 'ª</div><div class="info">' +
          '<div class="nm" style="white-space:normal">Visita não executada</div><div class="sb">prevista até ' + br(String(x.previstaFim || '')) +
          (x.resolvidaEm ? ' · feita depois, em ' + br(String(x.feitaEm || '')) : encerradaTxt(x) ? ' · acompanhamento ' + encerradaTxt(x) : ' · em aberto') + (x.avisoLider ? ' · líder avisado' : '') +
          (x.avisoSupervisor ? ' · supervisor avisado' : '') + '</div></div></div>';
      }).join('') + fim;
    if (pendente(p) && pode('lvLiberar') && podeDecidir(p)) card.insertAdjacentHTML('afterend', '<button class="g-btn g-btn--primary" data-a="lvDecidir" data-v="' + esc(pid) + '">Decidir próximo passo</button><div class="gap"></div>');
  }

  /* ---------- concluir (discípulo) e decidir (líder) · LV-DECISAO-1 ---------- */
  function resumoVisitas(p) {
    var v = lvVis(p), real = v.filter(function (x) { return x.realizada === 'Sim'; }).length, estava = v.filter(function (x) { return x.estava === 'Sim'; }).length;
    var inc = v.filter(function (x) { return (x.inconsistencias || []).length; }).length;
    return '<div class="mini"><div><b>' + v.length + '</b><span>registros</span></div><div><b>' + real + '</b><span>realizadas</span></div>' +
      '<div><b>' + estava + '</b><span>em casa</span></div><div><b>' + inc + '</b><span>com atenção</span></div></div>';
  }
  function lvEncerrarNovo(pid) {
    var p = pessoaPor(pid); if (!p) return;
    if (!ativo()) return lvEncerrar(pid);
    if (pode('lvLiberar') && podeDecidir(p)) return lvDecidir(pid);
    var v = lvVis(p), quem = window.__gcLV.lvPorExcecao && window.__gcLV.lvPorExcecao(p) ? 'o supervisor ou o pastor' : 'o líder do GC';
    abrirModal('<h2 class="g-h2">Concluir as visitas</h2><div class="sb" style="font-size:12.5px;color:var(--g-muted)">' + esc(p.nome) + '</div>' + resumoVisitas(p) +
      (v.length < LV_SEMANAS ? '<div class="g-alert g-alert--warning">Foram ' + v.length + ' de ' + LV_SEMANAS + ' visitas. Conclua antes só se o acompanhamento não puder continuar.</div>' : '') +
      '<div class="lv2-ctx">Você conta como foi e dá a sua sugestão. Quem decide o próximo passo da jornada é ' + quem + ', que recebe um aviso agora.</div>' +
      '<label>Sua sugestão</label><select id="lv3-sug">' + opts([['Ficou', 'Ficar no GC / igreja'], ['Não ficou', 'Não ficou'], ['Mudou-se', 'Mudou-se'],
        ['Desistiu', 'Pediu para não receber mais visitas']], 'Ficou') + '</select>' +
      '<label>Como foi o Lar de Vida</label><textarea id="lv3-obs" rows="3" placeholder="Como a pessoa está, pedidos de oração, próximos passos..."></textarea>' +
      '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="lvConcluirSalvar" data-v="' + esc(pid) + '">Concluir e avisar</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function lvConcluirSalvar(pid, btn) {
    var p = pessoaPor(pid); if (!p) return;
    if (btn) btn.disabled = true;
    v39RpcApp('v39_lv_concluir', { p_church_id: igreja(), p_person_id: pid, p_dados: { sugestao: $('lv3-sug').value, obs: $('lv3-obs').value.trim() } }).then(function (r) {
      p.lvConclusao = r.lvConclusao || null; p.lvPrevista = null; salvarDB(); fechar(); render();
      toast('Visitas concluídas ✓ Quem decide o próximo passo foi avisado.', 4500);
    }).catch(function (e) {
      if (btn) btn.disabled = false;
      if (semFuncao(e)) { fechar(); return lvEncerrar(pid); }   // servidor sem o LV_DECISAO_1: fluxo antigo
      var i = erroInfo(e);
      toast(i.code === 'PERMISSION_DENIED' ? 'Sem permissão para concluir as visitas desta casa.' : (i.msg || 'Não foi possível concluir. Tente de novo.'), 5000);
    });
  }
  function lvDecidir(pid) {
    var p = pessoaPor(pid); if (!p || !ativo()) return;
    if (!podeDecidir(p)) return toast('Esta casa foi visitada por líder: quem decide é o supervisor ou o pastor.', 5000);
    var c = p.lvConclusao || null, et = (etapasDe ? etapasDe() : []) || [];
    var atual = et.indexOf(p.jornada), pad = atual >= 1 ? p.jornada : (et[1] || et[0] || '');
    var res = c && c.sugestao ? c.sugestao : 'Ficou';
    abrirModal('<h2 class="g-h2">Próximo passo</h2><div class="sb" style="font-size:12.5px;color:var(--g-muted)">' + esc(p.nome) + ' · Lar de Vida com ' + esc(p.lvDiscipuloNome || '—') + '</div>' +
      resumoVisitas(p) +
      (c ? '<div class="lv2-ctx"><b>' + esc(conclusaoTexto(c)) + '</b>' + (c.obs ? '<br><i>' + esc(c.obs) + '</i>' : '') + '</div>'
         : '<div class="g-alert g-alert--warning">As visitas ainda não foram concluídas (' + lvVis(p).length + ' de ' + LV_SEMANAS + '). Decida antes só se o acompanhamento não puder continuar.</div>') +
      '<label>A pessoa ficou no GC / na igreja?</label><select id="lv3-res">' + opts([['Ficou', 'Sim, ficou'], ['Não ficou', 'Não ficou'], ['Mudou-se', 'Mudou-se'],
        ['Desistiu', 'Pediu para não receber mais visitas']], res) + '</select>' +
      '<div id="lv3-etwrap"' + (res === 'Ficou' ? '' : ' class="hide"') + '><label>Etapa da jornada</label><select id="lv3-et">' +
        opts(et.map(function (x) { return [x, x.replace(/^\d+\.\s*/, '')]; }), pad) + '</select>' +
        '<div class="lv2-dica">Se a pessoa está como visitante, passa a Ativo.</div></div>' +
      '<label id="lv3-obslbl">' + (res === 'Ficou' ? 'Observação' : 'Motivo') + '</label><textarea id="lv3-obs" rows="2"></textarea>' +
      '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="lvDecidirSalvar" data-v="' + esc(pid) + '">Salvar decisão</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  document.addEventListener('change', function (ev) {
    if (!ev.target || ev.target.id !== 'lv3-res') return;
    var ficou = ev.target.value === 'Ficou';
    if ($('lv3-etwrap')) $('lv3-etwrap').classList.toggle('hide', !ficou);
    if ($('lv3-obslbl')) $('lv3-obslbl').textContent = ficou ? 'Observação' : 'Motivo';
  });
  function lvDecidirSalvar(pid, btn) {
    var p = pessoaPor(pid); if (!p) return;
    var dados = { resultado: $('lv3-res').value, etapa: $('lv3-et') ? $('lv3-et').value : '', obs: $('lv3-obs').value.trim() };
    if (dados.resultado !== 'Ficou' && !dados.obs) { toast('Informe o motivo.', 4000); $('lv3-obs').focus(); return; }
    if (btn) btn.disabled = true;
    v39RpcApp('v39_lv_decidir', { p_church_id: igreja(), p_person_id: pid, p_dados: dados }).then(function (r) {
      p.lvStatus = 'encerrado'; p.lvResultado = r.lvResultado || dados.resultado; p.lvObsFinal = r.lvObsFinal || '';
      p.lvEncerradoEm = r.lvEncerradoEm || hoje(); p.lvConclusao = r.lvConclusao || null; p.lvEtapaDecidida = r.lvEtapaDecidida || ''; p.lvPrevista = null;
      if (r.status) p.status = r.status;
      if (r.jornada) p.jornada = r.jornada;
      salvarDB(); fechar(); render();
      toast(p.lvResultado === 'Ficou' ? 'Decisão salva ✓ ' + (p.apelido || String(p.nome || '').split(' ')[0]) + ' · ' + String(r.jornada || '').replace(/^\d+\.\s*/, '') : 'Decisão salva ✓ Lar de Vida encerrado.', 4500);
    }).catch(function (e) {
      if (btn) btn.disabled = false;
      if (semFuncao(e)) { fechar(); return lvEncerrar(pid); }
      var i = erroInfo(e);
      var M = { LV_DECIDE_SUPERVISOR: 'Esta casa foi visitada por líder: quem decide é o supervisor ou o pastor.', LV_ETAPA_INVALIDA: 'Escolha a etapa da jornada.', LV_MOTIVO: 'Informe o motivo.', PERMISSION_DENIED: 'Somente o líder do GC, o supervisor ou o pastor decide o próximo passo.',
                LV_SEM_ACOMPANHAMENTO: 'Esta casa não está mais em acompanhamento. Sincronize.' };
      toast(M[i.code] || i.msg || 'Não foi possível salvar. Tente de novo.', 5000);
    });
  }
  /* "Aguardando sua decisão": casas concluídas que o líder (ou gestor) ainda não decidiu */
  function pessoasTodas() { var G = window.__gc; try { return (G && typeof G.pessoas === 'function' && G.pessoas()) || []; } catch (e) { return []; } }
  function blocoDecisao(gcId) {
    if (!ativo() || !pode('lvLiberar')) return '';
    var lst = pessoasTodas().filter(function (p) { return pendente(p) && (!gcId || p.gcId === gcId) && podeDecidir(p); });
    if (!lst.length) return '';
    return '<h2 class="g-section-title">Aguardando sua decisão (' + lst.length + ')</h2><div class="g-card">' + lst.map(function (p) {
      var c = p.lvConclusao;
      return '<div class="row cl" data-a="lvDecidir" data-v="' + esc(p.id) + '">' + (avatarP ? avatarP(p) : '') + '<div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
        '<div class="sb">' + esc(conclusaoTexto(c)) + ' · ' + lvVis(p).length + ' de ' + LV_SEMANAS + ' visitas</div></div><span class="g-badge g-badge--warning">decidir</span></div>';
    }).join('') + '</div>';
  }

  /* ---------- relatório: conferência das visitas ---------- */
  function carregarRel(de, ate) {
    var k = de + '|' + ate;
    if (S.rel[k] || S.relCarregando[k] || !ativo() || !igreja()) return S.rel[k] || null;
    S.relCarregando[k] = true;
    v39RpcApp('v39_lv_relatorio', { p_church_id: igreja(), p_de: de, p_ate: ate }).then(function (r) { S.rel[k] = r || {}; S.rel[k]._em = Date.now(); })
      .catch(function (e) { if (semFuncao(e)) S.semServidor = true; S.rel[k] = { erro: true, _em: Date.now() }; })
      .then(function () { S.relCarregando[k] = false; if (['relatorios', 'lv', 'lar'].indexOf(CFG().aba) >= 0) render(); });
    return null;
  }
  function relPeriodo(de, ate) {
    var k = de + '|' + ate, r = S.rel[k];
    if (r && Date.now() - r._em > 120000) { delete S.rel[k]; r = null; }   // 2 min: recarrega na próxima tela
    return r || carregarRel(de, ate);
  }
  function encerradaTxt(x) { return x.situacao === 'cancelled' ? 'cancelado' : x.situacao === 'completed' ? 'concluído' : ''; }
  function gcDe(x) { var p = pessoaPor(x.personId); return (p && p.gcId) || x.gcId || ''; }
  function blocoRel(de, ate, titulo, gcId, compacto) {
    if (!ativo()) return '';
    var r = relPeriodo(de, ate), h = '<h2 class="g-section-title">' + titulo + '</h2>';
    if (!r) return h + '<div class="g-card"><div class="g-empty">Carregando a conferência das visitas…</div></div>';
    if (r.erro) return S.semServidor ? '' : h + '<div class="g-card"><div class="g-empty">Não foi possível carregar a conferência das visitas.</div></div>';
    var vis = (r.visitas || []).filter(function (x) { return !gcId || gcDe(x) === gcId; });
    var nao = (r.naoExecutadas || []).filter(function (x) { return !gcId || gcDe(x) === gcId; });
    var conta = function (f) { return vis.filter(f).length; };
    var inc = vis.filter(function (x) { return (x.inconsistencias || []).length; });
    var abertas = nao.filter(function (x) { return !x.resolvidaEm && !encerradaTxt(x); });   /* LV-ALERTA-1: casa encerrada não pede atenção */
    h += '<div class="kpis">' + kpi(vis.length, 'Visitas registradas', 'dk') + kpi(conta(function (x) { return x.local === 'no_local'; }), 'No local (GPS)') +
      kpi(conta(function (x) { return x.local === 'fora_do_local'; }), 'Fora do local', conta(function (x) { return x.local === 'fora_do_local'; }) ? 'al' : '') +
      kpi(conta(function (x) { return x.local === 'sem_gps' || x.local === 'gps_impreciso'; }), 'Sem GPS / impreciso') +
      kpi(conta(function (x) { return (x.inconsistencias || []).indexOf('data_diferente') >= 0; }), 'Data diferente da prevista') +
      kpi(conta(function (x) { return (x.inconsistencias || []).indexOf('horario_diferente') >= 0; }), 'Horário diferente (+2 h)') +
      kpi(abertas.length, 'Não executadas (em aberto)', abertas.length ? 'al' : '') + '</div>';
    if (compacto) {   /* LV-DECISAO-1: no Lar de Vida, painel + casas com atenção; o detalhe fica no histórico da casa */
      var casas = {}, ordem = [];
      var soma = function (x, k) { if (!casas[x.personId]) { casas[x.personId] = { pid: x.personId, nome: x.pessoa, inc: 0, nao: 0, tipos: {} }; ordem.push(x.personId); } casas[x.personId][k]++; return casas[x.personId]; };
      inc.forEach(function (x) { var c = soma(x, 'inc'); (x.inconsistencias || []).forEach(function (k) { c.tipos[k] = 1; }); });
      abertas.forEach(function (x) { soma(x, 'nao'); });
      h += '<div class="g-card" style="padding:8px 12px"><div style="font-size:12px;font-weight:700;margin:4px 0 6px">Casas com atenção (' + ordem.length + ')</div>' +
        (ordem.length ? ordem.map(function (id) {
          var c = casas[id], pp = pessoaPor(id) || { nome: c.nome };
          return '<div class="row cl" data-a="lvHistorico" data-v="' + esc(id) + '" style="align-items:flex-start">' + (avatarP && pp.id ? avatarP(pp) : '') + '<div class="info"><div class="nm" style="white-space:normal">' + esc(pp.nome || c.nome || '') + '</div>' +
            '<div class="sb">' + [c.nao ? c.nao + ' visita(s) não executada(s)' : '', c.inc ? c.inc + ' visita(s) com inconsistência: ' + Object.keys(c.tipos).map(function (k) { return INC[k] || k; }).join(', ') : ''].filter(Boolean).join(' · ') + '</div></div>' +
            '<span class="pill ' + (c.nao ? 'p-vermelho' : 'p-amarelo') + '">ver</span></div>';
        }).join('') : '<div class="g-empty" style="padding:8px">Nenhuma casa com atenção no período.</div>') + '</div>' +
        '<div class="meta">Período ' + br(r.de) + ' a ' + br(r.ate) + '. Toque na casa para ver o histórico com cada visita, as diferenças e os comentários. A lista completa está em Relatórios.</div>';
      return h;
    }
    h += '<div class="g-card" style="padding:8px 12px"><div style="font-size:12px;font-weight:700;margin:4px 0 6px">Visitas não executadas (' + nao.length + ')</div>' +
      (nao.length ? nao.map(function (x) {
        return '<div class="row cl" data-a="lvHistorico" data-v="' + esc(x.personId) + '" style="align-items:flex-start"><div class="info"><div class="nm" style="white-space:normal">' + esc(x.pessoa) + ' · visita ' + x.semana + '</div>' +
          '<div class="sb">prevista até ' + br(String(x.previstaFim || '')) + ' · ' + esc(x.responsavel || 'sem responsável') +
          (x.avisoLider ? ' · líder avisado' : ' · aviso pendente') + (x.avisoSupervisor ? ' · supervisor avisado' : '') + '</div></div>' +
          (x.resolvidaEm ? '<span class="g-badge g-badge--neutral">feita ' + br(String(x.feitaEm || '')) + '</span>' : encerradaTxt(x) ? '<span class="g-badge g-badge--neutral">' + encerradaTxt(x) + '</span>' : '<span class="g-badge g-badge--danger">em aberto</span>') + '</div>';
      }).join('') : '<div class="g-empty" style="padding:8px">Nenhuma visita deixou de ser feita no período.</div>') + '</div>';
    h += '<div class="g-card" style="padding:8px 12px"><div style="font-size:12px;font-weight:700;margin:4px 0 6px">Inconsistências (' + inc.length + ' de ' + vis.length + ' visitas)</div>' +
      (inc.length ? inc.slice(0, 40).map(function (x) {
        return '<div class="row cl" data-a="lvHistorico" data-v="' + esc(x.personId) + '" style="align-items:flex-start"><div class="info"><div class="nm" style="white-space:normal">' + esc(x.pessoa) + ' · ' + x.sem + 'ª visita · ' + br(String(x.data || '')) + '</div>' +
          '<div class="sb">' + esc(x.responsavel || x.por || '') + ' · ' + esc((x.inconsistencias || []).map(function (k) { return INC[k] || k; }).join(' · ')) +
          (x.motivoData ? ' · data: “' + esc(x.motivoData) + '”' : '') + (x.motivoLocal ? ' · local: “' + esc(x.motivoLocal) + '”' : '') + '</div></div>' + pillLocal(x) + '</div>';
      }).join('') + (inc.length > 40 ? '<div style="font-size:11px;color:var(--g-muted)">+ ' + (inc.length - 40) + ' outra(s)</div>' : '')
      : '<div class="g-empty" style="padding:8px">Nenhuma inconsistência no período.</div>') + '</div>' +
      '<div class="meta">Período ' + br(r.de) + ' a ' + br(r.ate) + '. No local = GPS do celular dentro da tolerância do endereço (padrão 300 m, mais a precisão do GPS até 100 m). Visita não executada: passou a data prevista sem registro; o líder do GC é avisado e, depois de 7 dias, o supervisor.</div>';
    return h;
  }
  function ultimos30() { var d = parseData(hoje()); d.setDate(d.getDate() - 30); return isoData(d); }
  var rLarNovo = function () {
    var h = orig.rLar();
    return pode('lvLiberar') ? blocoDecisao(gcA()) + h + blocoRel(ultimos30(), hoje(), 'Lar de Vida · painel dos últimos 30 dias', gcA(), true) : h;
  };
  var rLVGerNovo = function () { return blocoDecisao('') + orig.rLVGer() + blocoRel(ultimos30(), hoje(), 'Lar de Vida · painel dos últimos 30 dias', '', true); };
  var rRelatoriosNovo = function () {
    var h = orig.rRelatorios(), P = periodoBI();
      if (h.indexOf('<!--rel-lv-off-->') >= 0) return h;   // RELAT-ABAS-1: a conferência fica na aba Pessoas
    var b = blocoRel(P.de, P.ate > hoje() ? hoje() : P.ate, 'Lar de Vida · conferência das visitas', '');
      return h.indexOf('<!--rel-lv-->') >= 0 ? h.replace('<!--rel-lv-->', function () { return b; }) : h + b;
  };

  ACOES.lvRegistrar = lvRegistrar;
  ACOES.lvSalvarVisita = lvSalvarVisita;
  ACOES.lvHistorico = lvHistorico;
  ACOES.lvCombinar = lvCombinar;
  ACOES.lvCombinarSalvar = lvCombinarSalvar;
  ACOES.lvCombDia = lvCombDia;
  ACOES.lvWaProxima = lvWaProxima;
  ACOES.lvEncerrar = lvEncerrarNovo;
  ACOES.lvConcluirSalvar = lvConcluirSalvar;
  ACOES.lvDecidir = lvDecidir;
  ACOES.lvDecidirSalvar = lvDecidirSalvar;
  A.trocar({ lvPrazo: lvPrazoNovo, lvPrazoPill: lvPrazoPillNovo, lvCard: lvCardNovo, rLar: rLarNovo, rLVGer: rLVGerNovo, rRelatorios: rRelatoriosNovo });
  window.G2_LV_VISITA = { versao: VERSAO, _s: S, recarregarRelatorio: function () { S.rel = {}; } };
})();
