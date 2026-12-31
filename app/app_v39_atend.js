/* 2Gather v39 · Atendimento WhatsApp + IA e Mensagens · ATEND-2
   Carregar DEPOIS do app.js. Requer no Supabase: ATEND_WA_1, 1B e 1C aplicados e a Edge "atend" publicada.
   Dois módulos no mesmo arquivo (estado e número da igreja compartilhados):
   - Atendimento (aba "atendimento", G2_ATEND): Conversas, Conexão, Informações para a IA e Ajustes da IA (como no atendente-ia).
   - Mensagens (aba "mensagens", G2_MSGS, só atend.manage): Envios por módulo (manual/automático/agendado + chave geral da igreja),
     Comunicados e Regras de envio (proteção do número). Disparo pelos módulos e chave geral: ATEND_WA_2 e ATEND_WA_3.
   - Aba "atendimento" (Início › Atendimento) para quem tem atend.conversations.view (o banco decide: app.atend_channel_status).
   - Conversas: caixa de entrada (aguardando equipe, com a equipe, com a IA, encerradas), conversa com responder, nota interna,
     devolver à IA, marcar como sensível (motivo) e encerrar (motivo). Vincular a uma pessoa / cadastrar como visitante aparece
     quando o banco devolve o contatoId na caixa (ATEND_WA_1D).
   - Conexão, Informações para a IA, Mensagens automáticas e Ajustes: só para quem tem atend.manage (app.atend_channel_manage).
   - Conectar o número (QR ou código de pareamento), desconectar e encerrar o canal vão pela Edge "atend" com a sessão do usuário;
     o token da Zapster e a chave da Anthropic ficam só na Edge.
   - Nada é apagado: encerrar canal/conversa pede motivo; informações da IA são desativadas, não excluídas.
   - Travas contra bloqueio do número vêm do banco: intervalo mínimo de 3 s, piso de intervalo por ação, limite diário, janela de horário.
   Diagnóstico no Console: G2_ATEND.versao, G2_ATEND._s */
(function () {
  'use strict';
  var VERSAO = 'COM-MULTI-1';   // COM-MULTI-1: várias formas no mesmo envio e mensagem a partir do evento. Antes: COM-UX-1: cartão enxuto, Visualizar, Editar e Replanejar, mensagem de culto/evento escrita na Comunicação. Antes: AUTO-TRAVA-3: botão volta na hora ao mudar o ponto para manual. Antes: AUTO-TRAVA-2: vale também para os pontos agendados. Antes: AUTO-TRAVA-1: com o envio automático operando, o botão manual do mesmo aviso some. Antes: WA-GRUPOS-3: WA-GRUPOS-3: G2_AUTO.sozinho(ponto), para o módulo esconder o botão manual. Antes: WA-GRUPOS-2: comunicado para grupos do WhatsApp (WA_GRUPOS_2). Antes: ENVIO-24H-1: fim da janela de envio até 24h (ENVIO_24H_1). Antes: ENVIO-VOL-1: volume por dia na Agenda de envios, limite alterado só para um dia e aviso ao programar acima dele (ENVIO_VOL_1). Antes: WA-GRUPOS-1: aba Grupos do WhatsApp (buscar os grupos do número pela Zapster, liberar só para envio, inativar e reativar com motivo; WA_GRUPOS_1). Antes: ATEND-LIMPAR-2: escolher quais conversas com a equipe encerrar ou todas (ATEND_LIMPAR_EQUIPE_2). Antes: ATEND-LIMPAR-1: botão Limpar conversas com a equipe (só Master e Pastor; ATEND_LIMPAR_EQUIPE_1). Antes: ENVIOS-LAYOUT-1: Agenda de envios no mesmo calendário da agenda de Cultos e eventos (mini calendário, Mostrar por status, Hoje, Buscar, Mês/Semana/Dia/Agenda); tocar no envio abre o cartão com as ações. Antes: CANAIS-1: comunicado escolhe por onde vai: WhatsApp e/ou aviso no app (sino de Avisos); prévia mostra quem tem o app; cartão mostra canais e avisos criados (CANAIS_1). Antes: GRUPOS-1: aba Grupos de envio (por nível na igreja ou pessoas escolhidas, prévia, editar, inativar com motivo) e público Grupo nos comunicados; "Salvar como grupo" nas Pessoas escolhidas (GRUPOS_1). Antes: AGENDA-1: Agenda de envios (calendário do mês com comunicados e mensagens de eventos) e Pausar/Retomar um envio sem cancelar (AGENDA_1). Antes: ATEND-FILA-1: comunicado para Pessoas escolhidas, barra de andamento (% concluído, enviadas x faltam), Cancelar com mensagens ainda na fila e Cancelar todos os envios na fila (ATEND_FILA_1). Antes: ATEND-IA-2: perfil da atendente nos Ajustes (nome, saudação, emojis, tamanho, horário da equipe, orientações) + Sugestões para revisar em Informações para a IA (base inicial e o que a IA aprende com as respostas da equipe; ATEND_IA_2). Antes: ATEND-IA-1: barra Ligar/Desligar IA em Conversas (app.atend_ai_toggle). Antes: ATEND-PODE-1 · LOG-1D: pergunta app.atend_pode_ver antes de atend_channel_status (sem PERMISSION_DENIED a cada abertura; ATEND_PODE_1). Antes: ATEND-ETQ-1: etiqueta "Envio automático ligado" nos módulos (G2_AUTO). Antes: ATEND-2
  if (window.G2_ATEND) return;
  var A = window.G2_ATEND = { versao: VERSAO };
  console.info('[2Gather] atendimento ' + VERSAO);

  var TERMO = 'zapster-qr-2026-12';
  var QR_LIB = 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.js';

  /* ───────── utilidades ───────── */
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || null; }
  function cfg() { var g = G(); try { return (g && g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function v39() { return cfg().token === 'supabase-v39'; }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function igrejaId() { var u = cfg().usuario || {}; return uuid(u.igrejaId) ? u.igrejaId : null; }
  function naAba() { var a = cfg().aba; return a === 'atendimento' || a === 'mensagens'; }
  function modulo() { return cfg().aba === 'mensagens' ? 'mensagens' : 'atendimento'; }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () {
      if (!V.client) throw new Error('SEM_SERVIDOR');
      var b = V.client.schema('app'); return (b.__rpcOriginal || b.rpc).call(b, nome, args || {});
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  /** Ações que falam com a Zapster: Edge "atend" com a sessão do usuário (a permissão é conferida pelas RPCs no banco). */
  function edge(acao, extra) {
    var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
    var V = window.G2_V39 || {};
    if (!base || !anon || !V.client || !V.client.auth) return Promise.reject(new Error('SESSAO'));
    return V.client.auth.getSession().then(function (r) {
      var tk = r && r.data && r.data.session && r.data.session.access_token;
      if (!tk) throw new Error('SESSAO');
      var corpo = { acao: acao, igrejaId: igrejaId() }; for (var k in (extra || {})) corpo[k] = extra[k];
      return fetch(base + '/functions/v1/atend', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
        headers: { 'Content-Type': 'application/json', 'apikey': anon, 'Authorization': 'Bearer ' + tk }, body: JSON.stringify(corpo) });
    }).then(function (res) {
      return res.text().then(function (t) {
        var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (_) {}
        if (!res.ok || j.ok === false) throw new Error(j.erro || ('HTTP_' + res.status));
        return j;
      });
    });
  }
  var MSG = {
    PERMISSION_DENIED: 'Você não tem permissão para esta ação no Atendimento.',
    REASON_REQUIRED: 'Informe o motivo (pelo menos 3 letras).',
    NOT_FOUND: 'Não encontrado. Atualize a tela.',
    ALREADY_CLOSED: 'Esta conversa já foi encerrada.',
    CONVERSATION_CLOSED: 'Esta conversa está encerrada.',
    TEXT_INVALID: 'Escreva a mensagem (até 4.000 caracteres).',
    SENSITIVE_STAYS_HUMAN: 'Conversa sensível fica com a equipe (a IA não atende assuntos sensíveis nos Ajustes).',
    TOPIC_INVALID: 'Escolha o assunto.',
    TERMS_REQUIRED: 'Marque que leu e aceita o aviso da conexão não oficial.',
    RHYTHM_TOO_FAST: 'O intervalo mínimo entre mensagens é de 3 segundos (protege o número contra bloqueio).',
    INTERVAL_TOO_SHORT: 'O intervalo está abaixo do mínimo desta mensagem (protege o número contra bloqueio).',
    FREQUENCY_INVALID: 'Frequência inválida.',
    LEAD_INVALID: 'Antecedência entre 0 e 336 horas.',
    REQUIRED_FIELD: 'Preencha a pergunta e a resposta.',
    ANSWER_INCOMPLETE: 'Complete a resposta (tire o "(preencher…" e o [CONFIRMAR]) antes de aceitar.',
    ALREADY_DECIDED: 'Esta sugestão já foi revisada. Atualize a tela.',
    INVALID_VALUE: 'Valor inválido. Confira os campos.',
    PERSON_NOT_IN_CHURCH: 'Esta pessoa não está ativa nesta igreja.',
    CONTACT_ALREADY_LINKED: 'Este contato já está ligado a uma pessoa.',
    ACTION_NOT_FOUND: 'Ponto de envio não encontrado.',
    MODE_NOT_ALLOWED: 'Este ponto não aceita esse modo de envio.',
    HOUR_INVALID: 'Hora do envio entre 0 e 23.',
    AUDIENCE_INVALID: 'Escolha para quem enviar (o GC, ministério ou grupo de envio precisa estar ativo).',
    GROUP_INVALID: 'Confira o grupo: nome de 1 a 80 letras e pelo menos um nível.',
    GROUP_DUPLICATE: 'Já existe um grupo de envio com esse nome.',
    CHANNELS_INVALID: 'Escolha por onde enviar: WhatsApp, app ou os dois.',
    GROUP_IN_USE: 'Este grupo está num envio agendado/em andamento ou na mensagem de um culto/evento. Troque o público ou cancele o envio antes.',
    WHEN_INVALID: 'Escolha um dia e hora no futuro.',
    MEDIA_TOO_BIG: 'O anexo passa do limite definido em Regras de envio. Escolha um arquivo menor.',
    MEDIA_INVALID: 'O anexo não é válido. Tire e anexe de novo.',
    RECUR_INVALID: 'Confira a repetição: a data final precisa ser depois do primeiro envio (até 2 anos) e a quantidade fica entre 2 e 200.',
    RECUR_END_REQUIRED: 'Diga até quando o comunicado repete: uma data final ou a quantidade de envios.',
    NOT_SERIES: 'Este comunicado não é recorrente.',
    BROADCAST_LOCKED: 'Este envio já saiu todo, foi cancelado ou mudou de situação. Atualize a lista.',
    PEOPLE_INVALID: 'Escolha de 1 a 500 pessoas desta igreja.',
    WA_GROUP_INVALID: 'Grupo do WhatsApp: escolha de 1 a 20 grupos liberados, só pelo WhatsApp e sem {nome} na mensagem.',
    WINDOW_INVALID: 'Horário de envio: início entre 6h e 12h e fim entre 14h e 24h.',
    SESSAO: 'Sessão expirada. Entre novamente.',
    SEM_SERVIDOR: 'Sem conexão com o servidor.',
    SEM_CANAL: 'Ainda não há número conectado.',
    CANAL_SEM_INSTANCIA: 'O número ainda não foi preparado. Toque em Conectar WhatsApp.',
    NUMERO_INVALIDO: 'Digite o número com DDD (ex.: 11 91234-5678).',
    ZAPSTER_token_ausente: 'O serviço do WhatsApp não está configurado no servidor (falta o token da Zapster).',
    ZAPSTER_instance_disconnected: 'O número está desconectado. Gere um QR novo.',
    ZAPSTER_not_allowed: 'O plano da Zapster não libera a API de grupos.',   // WA-GRUPOS-1
    GRUPOS_VAZIO: 'Escolha pelo menos um grupo.',
    GRUPO_NAO_ENCONTRADO: 'Grupo não encontrado no WhatsApp. Busque de novo.'
  };
  function traduz(e) {
    var t = String((e && (e.message || e.code || e.details)) || e || '');
    if (MSG[t]) return MSG[t];
    for (var k in MSG) if (t.indexOf(k) === 0) return MSG[k];
    if (/^ZAPSTER_/.test(t)) return 'O serviço do WhatsApp recusou o pedido (' + t.replace('ZAPSTER_', '') + '). Tente de novo em instantes.';
    if (/PGRST202|find the function/i.test(t)) return 'O servidor ainda não tem o módulo de Atendimento.';
    if (/Failed to fetch|NetworkError|Load failed/i.test(t)) return 'Sem conexão. Tente novamente.';
    return 'Não foi possível concluir. Tente novamente.';
  }
  function negado(e) { return /PERMISSION_DENIED/.test(String((e && (e.message || e.code)) || '')); }
  function semFuncao(e) { return /PGRST202|find the function/i.test(String((e && (e.message || e.code)) || '')); }
  function toast(msg, erro) {
    var gm = G(); if (gm && gm.gMsg) return gm.gMsg(msg, erro);   // MSG-TELAS-1
    var d = document.createElement('div');
    d.textContent = msg; d.setAttribute('role', 'status');
    d.style.cssText = 'position:fixed;left:50%;bottom:84px;transform:translateX(-50%);z-index:9999;max-width:90vw;padding:10px 16px;border-radius:12px;font-size:13.5px;font-weight:600;color:var(--g-on-ink);box-shadow:var(--g-shadow-lg);background:' + (erro ? 'var(--g-danger)' : 'var(--g-ink)');
    document.body.appendChild(d); setTimeout(function () { d.remove(); }, erro ? 4200 : 2600);
  }
  function modal(html) { var g = G(); if (g && g.abrirModal) g.abrirModal('<div id="g2atd-m">' + html + '</div>'); }
  function fecharModal() { var g = G(); if (g && g.fechar) g.fechar(); }
  function badge(txt, tipo) { return '<span class="g-badge g-badge--' + tipo + '">' + esc(txt) + '</span>'; }
  function quando(iso) {
    if (!iso) return ''; var d = new Date(iso); if (isNaN(d)) return '';
    var h = new Date(), mesmoDia = d.toDateString() === h.toDateString();
    return mesmoDia ? d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })
      : d.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' }) + ' ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  }
  function fone(d) {
    d = String(d || '').replace(/\D/g, '');
    var m = /^55(\d{2})(\d{4,5})(\d{4})$/.exec(d);
    return m ? '(' + m[1] + ') ' + m[2] + '-' + m[3] : (d ? '+' + d : '');
  }
  function iniciais(n) { var p = String(n || '?').trim().split(/\s+/); return esc(((p[0] || '?')[0] + (p.length > 1 ? p[p.length - 1][0] : '')).toUpperCase()); }
  function num(id, padrao) { var e = $(id); if (!e) return padrao; var v = String(e.value || '').trim(); return v === '' || isNaN(+v) ? padrao : +v; }

  /* ───────── estado ───────── */
  var S = { igreja: null, ver: null, gerir: null, aba: 'caixa', filtro: 'waiting', status: null,
            lista: null, selModo: false, sel: {}, carregandoLista: false, conv: null, msgs: null, rascunho: '', interna: false,
            canal: undefined, codigo: '', ajustes: null, base: null, autos: null, resumo: undefined, erro: '',
            abaMod: { atendimento: 'caixa', mensagens: 'auto' } };
  A._s = S;
  function reiniciarSeTrocouIgreja() {
    var ig = igrejaId();
    if (ig !== S.igreja) {
      S.igreja = ig; S.ver = null; S.gerir = null; S.status = null; S.lista = null; S.conv = null; S.msgs = null; S.limpar = undefined; S.selModo = false; S.sel = {};
      S.canal = undefined; S.ajustes = null; S.base = null; S.autos = null; S.coms = null; S.publicos = null; S.comEd = null; S.grupos = null; S.waGrupos = null; S.grpEd = null; S.aba = 'caixa'; S.erro = '';
      S.resumo = undefined; S.abaMod = { atendimento: 'caixa', mensagens: 'auto' };
    }
  }

  /* ───────── permissão (o banco decide) ───────── */
  var conferindo = null;
  function conferirAcesso() {
    reiniciarSeTrocouIgreja();
    if (!v39() || !S.igreja) return Promise.resolve(false);
    if (conferindo) return conferindo;
    var antes = S.ver;
    /* LOG-1D: antes pergunta ao banco se pode ver (app.atend_pode_ver, mesma regra, sem erro). Sem a permissão não chama
       atend_channel_status, que respondia PERMISSION_DENIED a cada abertura do app. Banco sem ATEND_PODE_1 ou falha: como antes. */
    conferindo = rpc('atend_pode_ver', { p_church_id: S.igreja }).then(function (p) { return p !== false; }, function () { return true; })
      .then(function (pode) {
        if (!pode) throw new Error('PERMISSION_DENIED');   // cai no mesmo tratamento de "sem acesso", sem chamar o banco
        return rpc('atend_channel_status', { p_church_id: S.igreja });
      }).then(function (st) {
      S.ver = true; S.status = st || null;
      return rpc('atend_channel_manage', { p_church_id: S.igreja }).then(function (c) { S.gerir = true; S.canal = c || null; },
        function (e) { S.gerir = false; if (!negado(e)) console.warn('[2Gather][atendimento] canal', e); });
    }, function (e) {
      S.ver = false; S.gerir = false;
      if (!negado(e) && !semFuncao(e)) console.warn('[2Gather][atendimento] acesso', e);
    }).then(function () {
      conferindo = null;
      var g = G(); if (antes !== S.ver && g && g.render && !document.querySelector('#modal.on')) g.render();   // tile no Início aparece/some
      return S.ver;
    });
    return conferindo;
  }
  A.pode = function () { reiniciarSeTrocouIgreja(); return S.ver === true; };
  A.aguardando = function () { return (S.status && S.status.aguardando) || 0; };

  /* ───────── leituras ───────── */
  function carregarLista() {
    if (!S.igreja || S.carregandoLista) return Promise.resolve();
    S.carregandoLista = true;
    return rpc('atend_inbox', { p_church_id: S.igreja, p_status: null }).then(function (l) {
      S.lista = Array.isArray(l) ? l : []; S.erro = '';
      if (S.conv) { var x = S.lista.filter(function (c) { return c.id === S.conv.id; })[0]; if (x) S.conv = x; }
    }, function (e) { S.erro = traduz(e); if (S.lista == null) S.lista = []; })
      .then(function () { S.carregandoLista = false; if (naAba() && S.aba === 'caixa') pintarCaixa(); });
  }
  function carregarStatus() {
    return rpc('atend_channel_status', { p_church_id: S.igreja }).then(function (st) { S.status = st || null; }, function () {});
  }
  function carregarMsgs() {
    if (!S.conv) return Promise.resolve();
    var id = S.conv.id;
    return rpc('atend_conversation_messages', { p_church_id: S.igreja, p_conversation_id: id, p_limit: 200 }).then(function (l) {
      if (!S.conv || S.conv.id !== id) return;
      var novo = Array.isArray(l) ? l : [], mudou = !S.msgs || JSON.stringify(novo) !== JSON.stringify(S.msgs);
      S.msgs = novo; if (mudou) pintarMsgs(true);
    }, function (e) { if (S.conv && S.conv.id === id) { S.msgs = S.msgs || []; toast(traduz(e), true); } });
  }
  function carregarCanal() {
    return rpc('atend_channel_manage', { p_church_id: S.igreja }).then(function (c) {
      var antes = JSON.stringify(S.canal); S.canal = c || null;
      if (antes !== JSON.stringify(S.canal) && naAba() && S.aba === 'conexao') pintarConexao();
    }, function (e) { if (S.canal === undefined) S.canal = null; if (naAba() && S.aba === 'conexao') toast(traduz(e), true); });
  }
  function carregarAjustes() {
    return rpc('atend_settings_get', { p_church_id: S.igreja }).then(function (s) { S.ajustes = s || {}; }, function (e) { S.ajustes = { _erro: traduz(e) }; });
  }
  function carregarBase() {
    return Promise.all([
      rpc('atend_knowledge_list', { p_church_id: S.igreja }).then(function (l) { S.base = Array.isArray(l) ? l : []; }, function (e) { S.base = { _erro: traduz(e) }; }),
      carregarSugestoes()
    ]);
  }
  /** ATEND_IA_2: sugestões para a base (inicial + aprendidas das respostas da equipe). Sem a função no servidor: lista vazia. */
  function carregarSugestoes() {
    return rpc('atend_suggestions_list', { p_church_id: S.igreja }).then(function (l) { S.sugs = Array.isArray(l) ? l : []; },
      function (e) { S.sugs = semFuncao(e) ? [] : { _erro: traduz(e) }; });
  }
  function carregarAutos() {
    return Promise.all([
      rpc('atend_automations_list', { p_church_id: S.igreja }).then(function (l) { S.autos = Array.isArray(l) ? l : []; }, function (e) { S.autos = { _erro: traduz(e) }; }),
      S.ajustes ? Promise.resolve() : carregarAjustes(),
      carregarResumo()
    ]);
  }
  /** Chave geral e o que saiu / não saiu por ponto (ATEND_WA_3). Sem a função no servidor: null (a tela avisa). */
  function carregarResumo() {
    return rpc('atend_dispatch_summary', { p_church_id: S.igreja }).then(function (r) { S.resumo = r || null; },
      function (e) { S.resumo = semFuncao(e) ? null : { _erro: traduz(e) }; });
  }

  /* ───────── tela ───────── */
  var ABAS = {
    atendimento: [{ id: 'caixa', nome: 'Conversas' }, { id: 'conexao', nome: 'Conexão', gerir: true },
                  { id: 'base', nome: 'Informações para a IA', gerir: true }, { id: 'ajustes', nome: 'Ajustes da IA', gerir: true }],
    mensagens: [{ id: 'auto', nome: 'Envios por módulo', gerir: true }, { id: 'com', nome: 'Comunicados e agenda', gerir: true },
                { id: 'grupos', nome: 'Grupos de envio', gerir: true }, { id: 'wagrupos', nome: 'Grupos do WhatsApp', gerir: true },
                { id: 'regras', nome: 'Regras de envio', gerir: true }]
  };
  function abasDoModulo() { return ABAS[modulo()].filter(function (a) { return !a.gerir || S.gerir; }); }
  /* ATEND-PISCA-1: o app redesenha a tela inteira a cada sincronização (2 min, ao voltar à aba, ao reconectar). Antes o módulo
     voltava a "Carregando…" e buscava tudo de novo (a piscada). Agora o último desenho fica guardado (S.snap) e é devolvido na hora;
     os dados são renovados em silêncio por cima. */
  function snapHtml(txt) {
    var sn = S.snap;
    if (sn && sn.mod === modulo() && sn.ig === S.igreja && S.ver) return '<div id="g2atd" data-snap="1">' + sn.html + '</div>';
    return '<div id="g2atd"><div class="g-empty">' + txt + '</div></div>';
  }
  function html() { return snapHtml('Carregando atendimento…'); }
  function htmlMsgs() { return snapHtml('Carregando mensagens…'); }
  function carreg() { if (!S.silencioso) corpo('<div class="g-empty">Carregando…</div>'); }
  function montar() {
    reiniciarSeTrocouIgreja();
    if (S.ver === null) { conferirAcesso().then(function () { if (naAba()) montar(); }); return; }
    var r = $('g2atd');
    if (modulo() === 'mensagens' && !S.gerir) { if (r) r.innerHTML = '<div class="g-empty">As Mensagens ficam com quem configura o WhatsApp da igreja (permissão Atendimento › Configurar).</div>'; return; }
    if (!S.ver) { if (r) r.innerHTML = '<div class="g-empty">Você não tem acesso ao Atendimento desta igreja.</div>'; return; }
    S.aba = S.abaMod[modulo()];
    var quieto = !!(r && r.getAttribute('data-snap') === '1' && S.snap && S.snap.aba === S.aba && $('atd-corpo'));
    if (r) r.removeAttribute('data-snap');
    if (quieto) S.silencioso = true; else pintar();
    try { abrirAba(S.aba, true); } finally { S.silencioso = false; }
  }
  function pintar() {
    var r = $('g2atd'); if (!r) return;
    var abas = abasDoModulo();
    var chave = S.gerir && S.ver ? '<div class="g-chips" style="margin-bottom:12px">' + [['atendimento', 'Atendimento'], ['mensagens', 'Envios']].map(function (m) {
      return '<button type="button" class="g-chip' + (modulo() === m[0] ? ' is-active' : '') + '" aria-pressed="' + (modulo() === m[0]) + '" data-a="aba" data-v="' + m[0] + '">' + m[1] + '</button>';
    }).join('') + '</div>' : '';   // MSG-UNICO-1
    r.innerHTML = chave + (abas.length > 1 ? '<div class="g-tabs g-tabs--page" role="tablist">' + abas.map(function (a) {
      return '<button type="button" role="tab" class="g-tab' + (S.aba === a.id ? ' is-active' : '') + '" aria-selected="' + (S.aba === a.id) + '" data-at="aba" data-v="' + a.id + '">' + esc(a.nome) + '</button>';
    }).join('') + '</div>' : '') + '<div id="atd-corpo"></div>';
  }
  function corpo(h) {
    var c = $('atd-corpo'); if (!c) return;
    c.innerHTML = h;
    var g = $('g2atd');
    if (g && String(h).indexOf('>Carregando') < 0) S.snap = { mod: modulo(), ig: S.igreja, aba: S.aba, html: g.innerHTML };
  }
  function abrirAba(id, inicio) {
    var abas = abasDoModulo();
    if (!abas.some(function (a) { return a.id === id; })) id = abas.length ? abas[0].id : 'caixa';
    S.aba = id; S.abaMod[modulo()] = id; if (!inicio) pintar();
    if (id === 'caixa') { pintarCaixa(); carregarStatus(); carregarLista(); if (S.conv) carregarMsgs(); }
    else if (id === 'conexao') { pintarConexao(); carregarCanal(); }
    else if (id === 'base') { carreg(); carregarBase().then(pintarBase); }
    else if (id === 'auto') { carreg(); carregarAutos().then(pintarAutos); }
    else if (id === 'com') { carreg(); carregarComs().then(pintarComs).then(abrirPendente); }
    else if (id === 'grupos') { carreg(); carregarGrupos().then(pintarGrupos); }
    else if (id === 'wagrupos') { carreg(); carregarWaGrupos().then(pintarWaGrupos); }
    else if (id === 'ajustes') { carreg(); Promise.all([carregarAjustes(), S.canal === undefined ? carregarCanal() : null]).then(pintarAjustes); }
    else if (id === 'regras') { carreg(); Promise.all([carregarAjustes(), carregarCanal(), carregarResumo()]).then(pintarRegras); }
  }

  /* COM-UX-1: mensagem pedida por outra tela (culto/evento), aberta quando a lista de comunicados carregar */
  function abrirPendente() {
    var p = S.compor; if (!p || S.aba !== 'com') return;
    S.compor = null; formCom(p.dados, p.evento ? { evento: p.evento } : {});
    if (p.imagem || p.imagemPath) anexarDoEvento(p);
    if (p.aviso && $('atd-caviso')) toast(p.aviso, true);
  }

  /* ── Conversas ── */
  var FILTROS = [
    { id: 'waiting', nome: 'Aguardando equipe' }, { id: 'human', nome: 'Com a equipe' },
    { id: 'ai', nome: 'Com a IA' }, { id: 'closed', nome: 'Encerradas' }
  ];
  var ST_CONV = { ai: ['Com a IA', 'lavender'], waiting: ['Aguardando equipe', 'warning'], human: ['Com a equipe', 'success'], closed: ['Encerrada', 'neutral'] };
  var TEMA = { general: 'Geral', visitor: 'Visitante', event: 'Evento', gc: 'GC', prayer: 'Oração', counseling: 'Aconselhamento', other_sensitive: 'Sensível', other: 'Outro' };
  function avisoCanal() {
    var st = S.status;
    if (!st) return '';
    if (!st.existe) return '<div class="g-alert g-alert--info" style="margin-bottom:12px"><b>Nenhum número conectado.</b> ' +
      (S.gerir ? 'Conecte o WhatsApp da igreja na aba <a href="#" data-at="aba" data-v="conexao">Conexão</a>.' : 'Peça ao pastor para conectar o WhatsApp da igreja.') + '</div>';
    if (st.status !== 'connected') return '<div class="g-alert g-alert--warning" style="margin-bottom:12px"><b>O WhatsApp está ' + esc(nomeConexao(st.status).toLowerCase()) + '.</b> As mensagens ficam na fila até reconectar.' +
      (S.gerir ? ' <a href="#" data-at="aba" data-v="conexao">Ver conexão</a>' : '') + '</div>' + barraIa();
    if (S.gerir) return barraIa();   // ATEND-IA-1: quem gerencia vê a chave; os demais continuam com o aviso
    return st.iaLigada ? '' : '<div class="g-alert g-alert--info" style="margin-bottom:12px">A IA está desligada: todas as mensagens esperam a equipe.</div>';
  }
  /* ATEND-IA-1: chave da IA dos atendimentos (só atend.manage; o banco confere). Desligar pede motivo e passa para a equipe
     as conversas que estavam com a IA. Avisa quando a franquia mensal está zerada ou acabou (a IA não responde nesses casos). */
  function barraIa() {
    var st = S.status; if (!S.gerir || !st || !st.existe) return '';
    var a = S.ajustes;
    if (!a && !S.ajCarregando) { S.ajCarregando = true; carregarAjustes().then(function () { S.ajCarregando = false; pintarCaixa(); }); }
    var on = !!st.iaLigada, ok = a && !a._erro, fr = ok ? Number(a.franquiaUsd || 0) : null, pct = ok && a.uso && a.uso.pct != null ? Number(a.uso.pct) : null, aviso = '';
    if (on && ok) {
      if (!(fr > 0)) aviso = 'A franquia mensal da IA está em zero: até definir um valor, as mensagens vão para a equipe.';
      else if (pct != null && pct >= 100) aviso = 'A franquia do mês acabou: as mensagens vão para a equipe até o próximo mês ou até aumentar a franquia.';
    }
    return '<div class="g-card" style="display:flex;align-items:center;justify-content:space-between;gap:10px;padding:10px 14px;margin-bottom:12px">' +
      '<div style="min-width:0"><b>Atendente IA: ' + (on ? 'ligada' : 'desligada') + '</b><div class="g-xs g-muted">' +
      (on ? 'A IA responde primeiro; pedidos delicados vão para a equipe.' : 'Todas as mensagens esperam a equipe.') + '</div></div>' +
      '<button type="button" class="g-btn g-btn--' + (on ? 'outline' : 'primary') + ' g-btn--sm" style="flex:0 0 auto" data-at="' + (on ? 'iaDesligar' : 'iaLigar') + '">' + (on ? 'Desligar IA' : 'Ligar IA') + '</button></div>' +
      (aviso ? '<div class="g-alert g-alert--warning" style="margin:-4px 0 12px">' + esc(aviso) + ' <a href="#" data-at="aba" data-v="ajustes">Ajustes da IA</a></div>' : '');
  }
  function depoisIa(r, t) {
    fecharModal();
    if (r) S.ajustes = r;
    toast(r && r.iaLigada ? 'IA ligada ✓' : 'IA desligada ✓' + (r && r.conversasParaEquipe ? ' ' + r.conversasParaEquipe + ' conversa(s) passaram para a equipe.' : ''));
    return Promise.all([carregarStatus(), carregarLista()]).then(pintarCaixa);
  }
  function pintarCaixa() {
    if (!$('atd-corpo') || S.aba !== 'caixa') return;
    if (S.conv) return pintarConversa();
    var l = S.lista;
    if (l == null) return corpo(avisoCanal() + '<div class="g-empty">Carregando conversas…</div>');
    var cont = {}; l.forEach(function (c) { cont[c.status] = (cont[c.status] || 0) + 1; });
    var vis = l.filter(function (c) { return c.status === S.filtro; });
    var h = avisoCanal() + '<div class="g-chips" style="margin-bottom:12px">' + FILTROS.map(function (f) {
      return '<button type="button" class="g-chip' + (S.filtro === f.id ? ' is-active' : '') + '" data-at="filtro" data-v="' + f.id + '">' + esc(f.nome) +
        (f.id !== 'closed' && cont[f.id] ? ' <span class="g-chip__n">' + cont[f.id] + '</span>' : '') + '</button>';
    }).join('') + '</div>';
    if (S.erro) h += '<div class="g-alert g-alert--danger" style="margin-bottom:12px">' + esc(S.erro) + '</div>';
    /* ATEND-LIMPAR-1: encerrar em lote as conversas "Com a equipe" (só Master e Pastor; o banco confere de novo). */
    if (S.limpar === undefined && !S.limparCarregando) {
      S.limparCarregando = true;
      rpc('atend_pode_limpar_equipe', { p_church_id: S.igreja }).then(function (p) { return p === true; }, function () { return false; })
        .then(function (p) { S.limparCarregando = false; S.limpar = p; if (p) pintarCaixa(); });
    }
    var selOn = S.filtro === 'human' && S.limpar && S.selModo && vis.length;
    if (S.filtro === 'human' && S.limpar && vis.length) {
      var nSel = vis.filter(function (c) { return S.sel[c.id]; }).length;
      h += '<div style="display:flex;justify-content:flex-end;gap:8px;flex-wrap:wrap;margin-bottom:12px">' + (selOn
        ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="selTodas">' + (nSel === vis.length ? 'Desmarcar todas' : 'Selecionar todas') + '</button>' +
          '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="selSair">Cancelar</button>' +
          '<button type="button" class="g-btn g-btn--outline g-btn--sm"' + (nSel ? '' : ' disabled') + ' data-at="limparSel">Encerrar selecionadas (' + nSel + ')</button>'
        : '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="selEntrar">Selecionar conversas</button>' +
          '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="limparEquipe">Limpar todas com a equipe</button>') + '</div>';
    }
    if (!vis.length) h += '<div class="g-empty">' + (S.filtro === 'waiting' ? 'Ninguém esperando a equipe agora.' : 'Nenhuma conversa aqui.') + '</div>';
    else if (selOn) h += '<div class="g-card"><div class="g-list">' + vis.map(function (c) {
      return '<div style="display:flex;align-items:center;gap:8px;padding-left:12px"><input type="checkbox" aria-label="Selecionar conversa" data-at="selConv" data-v="' + c.id + '"' + (S.sel[c.id] ? ' checked' : '') + '>' +
        '<div style="flex:1;min-width:0">' + itemConversa(c).replace('data-at="abrirConv"', 'data-at="selConv"') + '</div></div>';
    }).join('') + '</div></div>';
    else h += '<div class="g-card"><div class="g-list">' + vis.map(itemConversa).join('') + '</div></div>';
    corpo(h);
  }
  function itemConversa(c) {
    var nome = c.nome || fone(c.telefone) || 'Contato';
    var pre = c.sensivel ? '🔒 Conversa sensível' : (c.previa || '');
    var marcas = (c.sensivel ? badge(TEMA[c.tema] || 'Sensível', 'danger') + ' ' : '') + (c.precisaHumano && c.status !== 'closed' ? badge('Pediu a equipe', 'warning') + ' ' : '') +
      (c.vinculo !== 'linked' ? badge(c.vinculo === 'ambiguous' ? 'Telefone em mais de uma pessoa' : 'Sem cadastro', 'neutral') : '');
    return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="abrirConv" data-v="' + c.id + '">' +
      '<span class="g-avatar g-avatar--sm" aria-hidden="true">' + iniciais(nome) + '</span>' +
      '<span class="g-list__body"><span class="g-list__title">' + esc(nome) + '</span>' +
      '<span class="g-list__meta">' + esc(pre).slice(0, 140) + '</span>' + (marcas ? '<span style="display:flex;gap:4px;flex-wrap:wrap;margin-top:4px">' + marcas + '</span>' : '') + '</span>' +
      '<span style="display:flex;flex-direction:column;align-items:flex-end;gap:4px"><span class="g-xs g-muted">' + esc(quando(c.ultimaEm)) + '</span>' +
      (c.naoLidas ? '<span class="g-count" aria-label="' + c.naoLidas + ' não lidas">' + c.naoLidas + '</span>' : '') + '</span></button>';
  }
  function pintarConversa() {
    var c = S.conv, nome = c.nome || fone(c.telefone) || 'Contato', st = ST_CONV[c.status] || [c.status, 'neutral'], aberta = c.status !== 'closed';
    var acoes = [];
    if (aberta && c.status !== 'ai') acoes.push('<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="iaRetomar">Devolver à IA</button>');
    if (aberta && !c.sensivel) acoes.push('<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="sensivel">Marcar como sensível</button>');
    if (c.contatoId && c.vinculo !== 'linked') {
      acoes.push('<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="vincular">Ligar a uma pessoa</button>');
      acoes.push('<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="visitante">Cadastrar como visitante</button>');
    }
    if (aberta) acoes.push('<button type="button" class="g-btn g-btn--danger-text g-btn--sm" data-at="encerrar">Encerrar</button>');
    var h = '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="voltarLista" style="margin-bottom:8px">← Conversas</button>' +
      '<div class="g-card"><div class="g-card__head" style="display:flex;gap:12px;align-items:center;flex-wrap:wrap">' +
      '<span class="g-avatar" aria-hidden="true">' + iniciais(nome) + '</span><div style="flex:1;min-width:160px"><div class="g-card__title">' + esc(nome) + '</div>' +
      '<div class="g-xs g-muted">' + esc(fone(c.telefone)) + (c.vinculo === 'linked' ? ' · cadastro ligado' : '') + '</div></div>' +
      badge(st[0], st[1]) + (c.sensivel ? ' ' + badge(TEMA[c.tema] || 'Sensível', 'danger') : '') + '</div>' +
      (acoes.length ? '<div style="display:flex;gap:8px;flex-wrap:wrap;padding:0 16px 12px">' + acoes.join('') + '</div>' : '') +
      '<div id="atd-msgs" style="max-height:55vh;overflow-y:auto;padding:12px 16px;background:var(--g-canvas);display:flex;flex-direction:column;gap:8px"></div>' +
      (aberta ? '<div style="padding:12px 16px;border-top:var(--g-border)">' +
        '<label class="g-label" for="atd-txt">' + (S.interna ? 'Nota interna (só a equipe vê)' : 'Responder pelo WhatsApp') + '</label>' +
        '<textarea id="atd-txt" class="g-textarea" rows="3" maxlength="4000" placeholder="' + (S.interna ? 'Anotação para a equipe…' : 'Escreva a resposta…') + '">' + esc(S.rascunho) + '</textarea>' +
        '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-top:8px;flex-wrap:wrap">' +
        '<label class="g-check"><input type="checkbox" id="atd-int"' + (S.interna ? ' checked' : '') + '> Nota interna</label>' +
        '<button type="button" class="g-btn g-btn--primary" data-at="enviar">' + (S.interna ? 'Salvar nota' : 'Enviar') + '</button></div>' +
        (S.interna ? '' : '<p class="g-hint" style="margin-top:6px">Ao responder, a IA pausa nesta conversa e ela fica com você.</p>') + '</div>'
        : '<div class="g-note" style="padding:12px 16px">Conversa encerrada. Se a pessoa escrever de novo, abre uma conversa nova.</div>') +
      '</div>';
    corpo(h); pintarMsgs(true);
  }
  var AUTOR = { contact: '', ai: 'IA', human: 'Equipe', system: 'Automática' };
  var ENTREGA = { pending: 'na fila', sending: 'enviando', sent: '✓', delivered: '✓✓', read: '✓✓ lida', failed: 'não enviada', cancelled: 'cancelada' };
  function pintarMsgs(rolar) {
    var box = $('atd-msgs'); if (!box) return;
    var l = S.msgs;
    if (l == null) { box.innerHTML = '<div class="g-empty">Carregando mensagens…</div>'; return; }
    if (!l.length) { box.innerHTML = '<div class="g-empty">Sem mensagens.</div>'; return; }
    var perto = box.scrollHeight - box.scrollTop - box.clientHeight < 80;
    box.innerHTML = l.map(function (m) {
      var sai = m.direcao === 'out', interna = m.interna;
      var fundo = interna ? 'var(--g-lavender-soft)' : sai ? 'var(--g-surface)' : 'var(--g-cloud)';
      var txt = m.removida ? '<i class="g-muted">mensagem removida</i>' : m.texto ? esc(m.texto).replace(/\n/g, '<br>') : '<i class="g-muted">[' + esc(m.tipo || 'mídia') + ']</i>';
      var rod = [interna ? 'nota interna' : AUTOR[m.autor] || '', quando(m.em), sai && !interna ? (ENTREGA[m.status] || '') : ''].filter(Boolean).join(' · ');
      return '<div style="align-self:' + (sai ? 'flex-end' : 'flex-start') + ';max-width:82%;background:' + fundo + ';border:var(--g-border);border-radius:var(--g-r-md);padding:8px 12px">' +
        '<div style="white-space:normal;word-wrap:break-word;font-size:14px">' + txt + '</div>' +
        '<div class="g-xs" style="margin-top:4px;color:' + (m.status === 'failed' ? 'var(--g-danger)' : 'var(--g-muted)') + ';text-align:right">' + esc(rod) + '</div></div>';
    }).join('');
    if (rolar || perto) box.scrollTop = box.scrollHeight;
  }
  function enviar() {
    var t = $('atd-txt'), txt = t ? t.value.trim() : '', interna = !!($('atd-int') && $('atd-int').checked);
    if (!txt) return toast('Escreva a mensagem.', true);
    var b = document.querySelector('[data-at="enviar"]'); if (b) b.disabled = true;
    rpc('atend_reply', { p_church_id: S.igreja, p_conversation_id: S.conv.id, p_text: txt, p_internal: interna }).then(function () {
      S.rascunho = ''; if (t) t.value = '';
      if (!interna) edge('empurrarFila').catch(function () {});   // envia já; sem isso, o agendador manda no próximo minuto
      toast(interna ? 'Nota salva ✓' : 'Mensagem na fila de envio ✓');
      return Promise.all([carregarMsgs(), carregarLista()]);
    }, function (e) { toast(traduz(e), true); }).then(function () { if (b) b.disabled = false; if (S.conv) pintarConversa(); });
  }
  function formMotivo(titulo, texto, acao, extra) {
    modal('<h2 class="g-h2">' + esc(titulo) + '</h2><p class="g-muted" style="margin:6px 0 12px">' + texto + '</p>' + (extra || '') +
      '<label class="g-label" for="atd-mot">Motivo</label><textarea id="atd-mot" class="g-textarea" rows="2" maxlength="300"></textarea>' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
      '<button type="button" class="g-btn g-btn--primary" data-at="' + acao + '">Confirmar</button></div>');
  }
  function motivo() { var m = $('atd-mot'); var v = m ? m.value.trim() : ''; if (v.length < 3) { toast(MSG.REASON_REQUIRED, true); return null; } return v; }
  function depoisDeMudar(msg) { fecharModal(); toast(msg); return Promise.all([carregarLista(), carregarMsgs(), carregarStatus()]).then(function () { if (S.conv) pintarConversa(); }); }

  /* vincular a uma pessoa da base (lista já carregada pelo app) */
  function formVincular() {
    modal('<h2 class="g-h2">Ligar a uma pessoa</h2><p class="g-muted" style="margin:6px 0 12px">Escolha a pessoa do cadastro da igreja que está falando neste WhatsApp.</p>' +
      '<label class="g-label" for="atd-pq">Buscar pelo nome</label><input id="atd-pq" class="g-input" autocomplete="off" data-atd-busca="1">' +
      '<div id="atd-pres" class="g-list" style="margin-top:8px"></div><input type="hidden" id="atd-pid">' +
      '<div id="atd-psel" class="g-hint" style="margin-top:8px">Nenhuma pessoa escolhida</div>' +
      '<label class="g-label" for="atd-mot" style="margin-top:12px">Motivo</label><input id="atd-mot" class="g-input" maxlength="300" value="Conferido pela equipe no atendimento">' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
      '<button type="button" class="g-btn g-btn--primary" data-at="confVincular">Ligar</button></div>');
    setTimeout(function () { if ($('atd-pq')) $('atd-pq').focus(); }, 50);
  }
  function buscarPessoa(q) {
    var res = $('atd-pres'); if (!res) return;
    q = String(q || '').trim().toLowerCase(); if (q.length < 2) { res.innerHTML = ''; return; }
    var g = G(), l = []; try { l = (g && g.pessoas && g.pessoas()) || []; } catch (e) { l = []; }
    var achou = l.filter(function (p) { return p && p.id && String(p.nome || '').toLowerCase().indexOf(q) >= 0; }).slice(0, 8);
    res.innerHTML = achou.length ? achou.map(function (p) {
      return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="escolherPessoa" data-v="' + esc(p.id) + '" data-nome="' + esc(p.nome) + '">' +
        '<span class="g-list__body"><span class="g-list__title">' + esc(p.nome) + '</span></span></button>';
    }).join('') : '<div class="g-hint">Ninguém com esse nome na lista carregada.</div>';
  }

  /* ── Conexão ── */
  function nomeConexao(s) { return { waiting: 'Aguardando conexão', connecting: 'Conectando', connected: 'Conectado', disconnected: 'Desconectado', blocked: 'Bloqueado', restricted: 'Restrito' }[s] || 'Desconhecido'; }
  function pintarConexao() {
    if (S.aba !== 'conexao' || !$('atd-corpo')) return;
    var k = S.canal;
    if (k === undefined) return corpo('<div class="g-empty">Carregando…</div>');
    if (!k) return corpo(
      '<div class="g-card"><div class="g-card__body"><h3 class="g-card__title">Conectar o WhatsApp da igreja</h3>' +
      '<p class="g-muted" style="margin:6px 0 12px">As mensagens que chegam nesse número aparecem em Conversas. A IA responde o que estiver em "Informações para a IA" e chama a equipe quando precisa.</p>' +
      '<div class="g-alert g-alert--warning" style="margin-bottom:12px"><b>Conexão não oficial.</b> O número é ligado pela leitura do QR, como no WhatsApp Web, sem a API oficial do WhatsApp. ' +
      'Se o WhatsApp entender que o número manda mensagens em excesso, ele pode ser restringido ou bloqueado. Para reduzir esse risco o 2Gather espera pelo menos 3 segundos entre mensagens, ' +
      'respeita limites diários e de horário e atende o pedido de "SAIR". Use um número da igreja, não um número pessoal.</div>' +
      '<label class="g-label" for="atd-cnome">Nome do canal</label><input id="atd-cnome" class="g-input" maxlength="80" value="WhatsApp da igreja">' +
      '<label class="g-check" style="margin-top:12px"><input type="checkbox" id="atd-termo"> Li e aceito o aviso acima sobre a conexão não oficial.</label>' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--primary" data-at="conectar">Conectar WhatsApp</button></div></div></div>');
    var h = '<div class="g-card"><div class="g-card__body"><div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
      '<h3 class="g-card__title">' + esc(k.nome || 'WhatsApp da igreja') + '</h3>' + badge(nomeConexao(k.status), k.status === 'connected' ? 'success' : k.status === 'blocked' ? 'danger' : 'warning') + '</div>';
    if (k.status === 'connected') {
      h += '<p style="margin:8px 0">Número conectado: <b>' + esc(fone(k.numero) || '—') + '</b></p>' +
        '<p class="g-hint">IA ' + (k.iaLigada ? 'ligada' : 'desligada') + ' · intervalo entre mensagens ' + Math.round((k.ritmoMs || 3000) / 1000) + ' s · até ' + esc(k.limiteDiario) + ' mensagens automáticas por dia</p>' +
        '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--outline" data-at="desconectar">Desconectar o número</button>' +
        '<button type="button" class="g-btn g-btn--danger-text" data-at="encerrarCanal">Encerrar o canal</button></div>';
    } else {
      if (k.status === 'blocked') h += '<div class="g-alert g-alert--danger" style="margin:8px 0">O WhatsApp bloqueou este número. Fale com o suporte antes de conectar outro.</div>';
      if (k.status === 'restricted') h += '<div class="g-alert g-alert--warning" style="margin:8px 0">O WhatsApp restringiu o envio' + (k.restritoAte ? ' até ' + esc(quando(k.restritoAte)) : '') + '. As mensagens ficam na fila.</div>';
      if (k.status !== 'blocked') {
        h += '<p class="g-muted" style="margin:8px 0">No celular da igreja: WhatsApp › <b>Aparelhos conectados</b> › <b>Conectar um aparelho</b> e leia o QR abaixo.</p>' +
          '<div id="atd-qr" style="display:flex;justify-content:center;align-items:center;min-height:240px;background:#fff;border:var(--g-border);border-radius:var(--g-r-md);padding:12px">' +
          (k.qrcode ? '<span class="g-muted">Montando o QR…</span>' : '<span class="g-muted">Toque em "Gerar QR".</span>') + '</div>' +
          '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--primary" data-at="gerarQr">' + (k.qrcode ? 'Gerar QR de novo' : 'Gerar QR') + '</button></div>' +
          '<details style="margin-top:12px"><summary class="g-link-ink" style="cursor:pointer">Prefiro um código (sem ler QR)</summary>' +
          '<p class="g-hint" style="margin:8px 0">No celular da igreja: Aparelhos conectados › Conectar um aparelho › <b>Conectar com número de telefone</b> e digite o código.</p>' +
          '<label class="g-label" for="atd-cnum">Número do WhatsApp da igreja (com DDD)</label><input id="atd-cnum" class="g-input" inputmode="tel" placeholder="11 91234-5678">' +
          '<div class="g-actions" style="margin-top:8px"><button type="button" class="g-btn g-btn--outline" data-at="gerarCodigo">Gerar código</button></div>' +
          (S.codigo ? '<p style="margin-top:8px;font:700 24px/1.2 var(--g-font-display);letter-spacing:3px;text-align:center">' + esc(S.codigo) + '</p>' : '') + '</details>';
      }
      h += '<div class="g-actions" style="margin-top:16px"><button type="button" class="g-btn g-btn--danger-text" data-at="encerrarCanal">Encerrar o canal</button></div>';
    }
    corpo(h + '</div></div>');
    if (k.qrcode && k.status !== 'connected') desenharQr(k.qrcode);
  }
  var qrLib = null;
  function carregarQrLib() {
    if (window.qrcode) return Promise.resolve(window.qrcode);
    if (qrLib) return qrLib;
    qrLib = new Promise(function (ok, falha) {
      var s = document.createElement('script'); s.src = QR_LIB; s.async = true; s.crossOrigin = 'anonymous';
      s.onload = function () { window.qrcode ? ok(window.qrcode) : falha(new Error('qr')); };
      s.onerror = function () { qrLib = null; falha(new Error('qr')); };
      document.head.appendChild(s);
    });
    return qrLib;
  }
  function desenharQr(conteudo) {
    var box = $('atd-qr'); if (!box) return;
    if (/^data:image\//.test(conteudo)) { box.innerHTML = '<img alt="QR code para conectar o WhatsApp" style="width:240px;height:240px" src="' + esc(conteudo) + '">'; return; }
    carregarQrLib().then(function (qrcode) {
      var q = qrcode(0, 'L'); q.addData(conteudo); q.make();
      var b = $('atd-qr'); if (b) b.innerHTML = '<img alt="QR code para conectar o WhatsApp" style="width:240px;height:240px;image-rendering:pixelated" src="' + q.createDataURL(6, 2) + '">';
    }, function () { var b = $('atd-qr'); if (b) b.innerHTML = '<span class="g-muted">Não foi possível montar o QR. Use a opção do código.</span>'; });
  }
  function acaoCanal(acao, extra, botao, depois) {
    if (botao) botao.disabled = true;
    return edge(acao, extra).then(function (r) { if (depois) depois(r); return carregarCanal(); }, function (e) { toast(traduz(e), true); })
      .then(function () { if (botao) botao.disabled = false; pintarConexao(); carregarStatus(); });
  }

  /* ── Informações para a IA ── */
  function pintarBase() {
    if (S.aba !== 'base') return;
    var l = S.base;
    if (l && l._erro) return corpo('<div class="g-alert g-alert--danger">' + esc(l._erro) + '</div>');
    var ativos = (l || []).filter(function (k) { return k.ativo; }), inativos = (l || []).filter(function (k) { return !k.ativo; });
    var item = function (k) {
      return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="editarBase" data-v="' + k.id + '">' +
        '<span class="g-list__body"><span class="g-list__title">' + esc(k.pergunta) + '</span><span class="g-list__meta">' + esc(k.resposta).slice(0, 160) + '</span></span>' +
        (k.tema ? badge(k.tema, 'neutral') : '') + (k.ativo ? '' : ' ' + badge('Desativada', 'neutral')) + '</button>';
    };
    corpo('<div class="g-alert g-alert--info" style="margin-bottom:12px">A IA só responde com o que está aqui (horários, endereço, eventos, como entrar num GC…). O que não estiver aqui, ela passa para a equipe.</div>' +
      cardSugestoes() +
      '<div class="g-actions" style="margin-bottom:12px"><button type="button" class="g-btn g-btn--primary" data-at="novaBase">+ Nova informação</button></div>' +
      (ativos.length ? '<div class="g-card"><div class="g-list">' + ativos.map(item).join('') + '</div></div>' : '<div class="g-empty">Nenhuma informação ainda. Comece pelos horários dos cultos e o endereço.</div>') +
      (inativos.length ? '<h3 class="g-section-title" style="margin-top:16px">Desativadas</h3><div class="g-card"><div class="g-list">' + inativos.map(item).join('') + '</div></div>' : ''));
  }
  /** ATEND_IA_2: nada entra sozinho na base; cada sugestão é aceita (dá para editar) ou descartada com motivo. */
  var INCOMPLETA = /\(preencher|\[CONFIRMAR\]/i;
  function cardSugestoes() {
    var l = S.sugs;
    if (l && l._erro) return '<div class="g-alert g-alert--warning" style="margin-bottom:12px">Sugestões: ' + esc(l._erro) + '</div>';
    if (!l || !l.length) return '';
    var it = function (g) {
      var falta = INCOMPLETA.test(g.resposta || '');
      return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="revisarSug" data-v="' + g.id + '">' +
        '<span class="g-list__body"><span class="g-list__title">' + esc(g.pergunta) + '</span><span class="g-list__meta">' + esc(g.resposta).slice(0, 160) + '</span></span>' +
        (g.origem === 'equipe' ? badge('Da conversa com a equipe', 'lavender') : badge('Base inicial', 'neutral')) + (falta ? ' ' + badge('Completar', 'warning') : '') + '</button>';
    };
    return '<h3 class="g-section-title">Sugestões para revisar (' + l.length + ')</h3>' +
      '<p class="g-hint" style="margin:0 0 8px">A IA só usa depois que alguém aceita. Toque para conferir, completar e aceitar ou descartar.</p>' +
      '<div class="g-card" style="margin-bottom:16px"><div class="g-list">' + l.map(it).join('') + '</div></div>';
  }
  function formSugestao(g) {
    S.sugId = g.id;
    modal('<h2 class="g-h2">Revisar sugestão</h2>' +
      '<p class="g-muted" style="margin:4px 0 8px">' + (g.origem === 'equipe' ? 'Montada a partir do que a equipe respondeu numa conversa. Confira se serve para qualquer pessoa.' : 'Sugestão da base inicial. Complete o que estiver marcado antes de aceitar.') + '</p>' +
      (g.nota ? '<div class="g-alert g-alert--warning" style="margin-bottom:8px">' + esc(g.nota) + '</div>' : '') +
      '<label class="g-label" for="atd-gtema">Assunto (opcional)</label><input id="atd-gtema" class="g-input" maxlength="60" value="' + esc(g.tema || '') + '">' +
      '<label class="g-label" for="atd-gperg" style="margin-top:8px">Pergunta</label><input id="atd-gperg" class="g-input" maxlength="300" value="' + esc(g.pergunta || '') + '">' +
      '<label class="g-label" for="atd-gresp" style="margin-top:8px">Resposta</label><textarea id="atd-gresp" class="g-textarea" rows="6" maxlength="3000">' + esc(g.resposta || '') + '</textarea>' +
      '<label class="g-label" for="atd-mot" style="margin-top:8px">Motivo (só para descartar)</label><input id="atd-mot" class="g-input" maxlength="500" placeholder="Ex.: informação pessoal, não vale para todos">' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Fechar</button>' +
      '<button type="button" class="g-btn g-btn--ghost" data-at="descartarSug">Descartar</button>' +
      '<button type="button" class="g-btn g-btn--primary" data-at="aceitarSug">Aceitar</button></div>');
  }
  function decidirSug(aceitar, t) {
    var p = { aceitar: aceitar };
    if (aceitar) {
      p.pergunta = $('atd-gperg').value; p.resposta = $('atd-gresp').value; p.tema = $('atd-gtema').value;
      if (!p.pergunta.trim() || !p.resposta.trim()) return toast(MSG.REQUIRED_FIELD, true);
      if (INCOMPLETA.test(p.resposta)) return toast(MSG.ANSWER_INCOMPLETE, true);
    } else {
      var m = motivo(); if (!m) return; p.motivo = m;
    }
    if (t) t.disabled = true;
    rpc('atend_suggestion_decide', { p_church_id: S.igreja, p_id: S.sugId, p: p }).then(function () {
      fecharModal(); toast(aceitar ? 'Informação aceita ✓ A IA já pode usar.' : 'Sugestão descartada ✓'); return carregarBase();
    }, function (e) { if (t) t.disabled = false; toast(traduz(e), true); }).then(pintarBase);
  }
  function formBase(k) {
    k = k || {};
    modal('<h2 class="g-h2">' + (k.id ? 'Editar informação' : 'Nova informação') + '</h2>' +
      '<input type="hidden" id="atd-bid" value="' + esc(k.id || '') + '">' +
      '<label class="g-label" for="atd-btema" style="margin-top:8px">Assunto (opcional)</label><input id="atd-btema" class="g-input" maxlength="60" placeholder="Cultos, GC, Kids…" value="' + esc(k.tema || '') + '">' +
      '<label class="g-label" for="atd-bperg" style="margin-top:8px">Pergunta</label><input id="atd-bperg" class="g-input" maxlength="300" placeholder="Qual o horário do culto de domingo?" value="' + esc(k.pergunta || '') + '">' +
      '<label class="g-label" for="atd-bresp" style="margin-top:8px">Resposta</label><textarea id="atd-bresp" class="g-textarea" rows="5" maxlength="3000">' + esc(k.resposta || '') + '</textarea>' +
      (k.id ? '<label class="g-check" style="margin-top:8px"><input type="checkbox" id="atd-bativo"' + (k.ativo ? ' checked' : '') + '> Ativa (a IA usa esta informação)</label>' : '') +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
      '<button type="button" class="g-btn g-btn--primary" data-at="salvarBase">Salvar</button></div>');
  }
  function salvarBase() {
    var p = { id: $('atd-bid').value || null, tema: $('atd-btema').value, pergunta: $('atd-bperg').value, resposta: $('atd-bresp').value };
    if (!p.pergunta.trim() || !p.resposta.trim()) return toast(MSG.REQUIRED_FIELD, true);
    if ($('atd-bativo')) p.ativo = $('atd-bativo').checked;
    rpc('atend_knowledge_save', { p_church_id: S.igreja, p: p }).then(function () { fecharModal(); toast('Informação salva ✓'); return carregarBase(); }, function (e) { toast(traduz(e), true); })
      .then(pintarBase);
  }

  /* ── Envios por módulo ── */
  var FREQ = { once: 'Uma vez', daily: 'Diária', weekly: 'Semanal', monthly: 'Mensal' };
  var MODOS = { manual: ['Manual', 'neutral', 'A equipe envia pelo botão de WhatsApp na tela do módulo.'],
    automatic: ['Automático', 'success', 'Sai sozinho quando o fato acontece no módulo (conferido a cada 5 minutos). Fatos de antes de ligar não disparam.'],
    scheduled: ['Agendado', 'lavender', 'Sai sozinho antes da data, conforme a antecedência (ou na hora escolhida, para aniversário e financeiro).'] };
  var MOTIVO_NAO = { duplicada: 'repetidas', frequencia: 'dentro do intervalo mínimo', sem_telefone: 'sem WhatsApp no cadastro',
    sem_permissao: 'sem permissão de contato', recusou: 'responderam SAIR', pessoa_fora: 'fora da igreja' };
  /** Cartão da chave geral da igreja (ATEND_WA_3): ligar/pausar todos os envios automáticos, agendados e comunicados. */
  function cardChave() {
    var r = S.resumo;
    if (r === null) return '<div class="g-alert g-alert--warning" style="margin-bottom:12px">O disparo pelos módulos e a chave geral ainda não estão no servidor (ATEND_WA_3). O modo escolhido em cada ponto fica gravado; até lá, os botões manuais continuam funcionando normalmente.</div>';
    if (!r) return '';
    if (r._erro) return '<div class="g-alert g-alert--danger" style="margin-bottom:12px">' + esc(r._erro) + '</div>';
    var h = '<div class="g-card" style="margin-bottom:12px"><div class="g-card__body">' +
      '<div style="display:flex;justify-content:space-between;gap:8px;align-items:center;flex-wrap:wrap"><h3 class="g-card__title" style="margin:0">Envios automáticos da igreja</h3>' +
      (r.pausada ? badge('Pausados', 'warning') : badge('Ligados', 'success')) + '</div>';
    if (r.pausada) h += '<p class="g-muted" style="margin:6px 0">Pausados' + (r.pausadaEm ? ' em ' + esc(dataHora(r.pausadaEm)) : '') + (r.pausadaPor ? ' por ' + esc(r.pausadaPor) : '') +
      '. Motivo: ' + esc(r.motivoPausa || '') + '. Nada sai pelos pontos automáticos, agendados e comunicados; o que já está na fila espera. Os botões manuais continuam.</p>' +
      '<div class="g-actions" style="justify-content:flex-start"><button type="button" class="g-btn g-btn--primary g-btn--sm" data-at="religarEnvios">Religar envios</button></div>';
    else h += '<p class="g-muted" style="margin:6px 0">Os pontos em Automático ou Agendado saem sozinhos, com as regras de envio. Use a pausa se o número tiver problema ou numa emergência.</p>' +
      '<div class="g-actions" style="justify-content:flex-start"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="pausarEnvios">Pausar todos</button></div>';
    if (!r.numeroConectado) h += '<div class="g-alert g-alert--warning" style="margin-top:8px">Sem número conectado, nada sai. <a href="#" data-at="irConexao">Ver conexão</a></div>';
    else if (!r.filaLigada) h += '<div class="g-alert g-alert--warning" style="margin-top:8px">A fila de envio do servidor ainda está desligada: nada sai até ela ser ligada.</div>';
    if (r.naFila) h += '<p class="g-hint" style="margin:8px 0 0">' + esc(r.naFila) + ' mensagem(ns) automática(s) na fila agora.</p>';
    return h + '</div></div>';
  }
  function linhaResumo(acao) {
    var p = S.resumo && S.resumo.pontos && S.resumo.pontos[acao];
    if (!p || !p.naoEnviadas) return '';
    var m = p.motivos || {};
    return '<span class="g-hint" style="display:block">' + esc(p.naoEnviadas) + ' não enviada(s) em 30 dias: ' +
      esc(Object.keys(m).map(function (k) { return m[k] + ' ' + (MOTIVO_NAO[k] || k); }).join(', ')) + '</span>';
  }
  var MODULOS = { pessoas: 'Pessoas', gcs: 'GCs', lar_de_vida: 'Lar de Vida', escala: 'Escala', eventos: 'Cultos e eventos', kids: 'Kids',
    treinamentos: 'Treinamentos', financeiro: 'Financeiro', instituto: 'Instituto, Mercado e Farmácia', gabinete: 'Gabinete', atendimento: 'Atendimento' };
  var GATILHO = { event: 'Quando acontece', date: 'Antes de uma data', manual_only: 'Só manual' };
  function pintarAutos() {
    if (S.aba !== 'auto') return;
    var l = S.autos;
    if (l && l._erro) return corpo('<div class="g-alert g-alert--danger">' + esc(l._erro) + '</div>');
    l = l || [];
    var a = S.ajustes || {}, cont = { manual: 0, automatic: 0, scheduled: 0 };
    l.forEach(function (x) { cont[x.modo || 'manual'] = (cont[x.modo || 'manual'] || 0) + 1; });
    var h = cardChave() + '<div class="g-alert g-alert--info" style="margin-bottom:12px">Todos os pontos do 2Gather que mandam mensagem pelo WhatsApp, por módulo. ' +
      'Escolha em cada um se fica <b>manual</b> (a equipe toca no botão), <b>automático</b> ou <b>agendado</b>. Em automático ou agendado, o módulo informa o fato e a mensagem entra na fila com as regras de envio: ' +
      'só entre ' + esc(a.janelaInicio != null ? a.janelaInicio : 8) + 'h e ' + esc(a.janelaFim != null ? a.janelaFim : 21) + 'h, no máximo ' +
      esc(a.maxAutoPessoaDia || 2) + ' por pessoa por dia, intervalo mínimo por ponto e limite diário do número (em <a href="#" data-at="aba" data-v="regras">Regras de envio</a>). ' +
      'Só recebe quem tem WhatsApp no cadastro e permitiu contato; quem responder SAIR não recebe mais. O botão manual de cada tela continua funcionando. Para avisos à igreja, use <a href="#" data-at="aba" data-v="com">Comunicados</a>.</div>' +
      '<div class="g-chips" style="margin-bottom:12px">' + ['manual', 'automatic', 'scheduled'].map(function (m) {
        return '<span class="g-chip">' + esc(MODOS[m][0]) + ': ' + cont[m] + '</span>'; }).join('') + '</div>';
    var grupo = null;
    l.forEach(function (x, i) {
      if (x.modulo !== grupo) { grupo = x.modulo; h += '<h3 class="g-h3" style="margin:18px 0 8px">' + esc(MODULOS[grupo] || grupo) + '</h3>'; }
      h += cardAuto(x, i);
    });
    corpo(h);
  }
  function cardAuto(x, i) {
    var modo = x.modo || 'manual', pm = x.modosPermitidos || ['manual'], so = pm.length === 1;
    var id = 'atd-a' + i;
    return '<div class="g-card" style="margin-bottom:10px"><div class="g-card__body">' +
      '<div style="display:flex;justify-content:space-between;gap:8px;align-items:center;flex-wrap:wrap"><h4 class="g-card__title" style="margin:0">' + esc(x.nome) + '</h4>' +
      '<span>' + badge(GATILHO[x.gatilho] || '', 'neutral') + ' ' + badge(MODOS[modo][0], MODOS[modo][1]) + '</span></div>' +
      (x.descricao ? '<p class="g-muted" style="margin:4px 0 6px">' + esc(x.descricao) + '</p>' : '') +
      (x.ondeManual ? '<p class="g-hint" style="margin:0 0 8px">Botão manual: ' + esc(x.ondeManual) + '</p>' : '') +
      (so ? '<p class="g-hint" style="margin:0">Este ponto fica só manual' + (x.acao === 'inst_acesso_profissional' ? ' porque leva dados de acesso.' : '.') + '</p></div></div>' :
      '<div role="radiogroup" aria-label="Modo de envio" style="display:flex;gap:12px;flex-wrap:wrap;margin-bottom:6px">' + pm.map(function (m) {
        return '<label class="g-check"><input type="radio" name="' + id + '-modo" value="' + m + '" data-atd-modo="' + i + '"' + (modo === m ? ' checked' : '') + '> ' + esc(MODOS[m][0]) + '</label>';
      }).join('') + '</div><p class="g-hint" id="' + id + '-dica" style="margin:0 0 8px">' + esc(MODOS[modo][2]) + '</p>' +
      '<div id="' + id + '-cfg"' + (modo === 'manual' ? ' hidden' : '') + '>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:8px">' +
      '<div><label class="g-label" for="' + id + '-f">Frequência</label><select id="' + id + '-f" class="g-select">' +
      Object.keys(FREQ).map(function (f) { return '<option value="' + f + '"' + (x.frequencia === f ? ' selected' : '') + '>' + FREQ[f] + '</option>'; }).join('') + '</select></div>' +
      '<div><label class="g-label" for="' + id + '-i">Intervalo mínimo (h)</label><input id="' + id + '-i" class="g-input" type="number" min="' + esc(x.pisoIntervaloHoras) + '" value="' + esc(x.intervaloMinimoHoras) + '"><div class="g-hint">mínimo ' + esc(x.pisoIntervaloHoras) + ' h</div></div>' +
      '<div data-atd-ag="' + i + '"' + (modo === 'scheduled' ? '' : ' hidden') + '><label class="g-label" for="' + id + '-l">Antecedência (h)</label><input id="' + id + '-l" class="g-input" type="number" min="0" max="336" value="' + esc(x.antecedenciaHoras) + '"></div>' +
      '<div data-atd-ag="' + i + '"' + (modo === 'scheduled' ? '' : ' hidden') + '><label class="g-label" for="' + id + '-h">Hora do envio</label><input id="' + id + '-h" class="g-input" type="number" min="0" max="23" placeholder="livre" value="' + esc(x.horaEnvio == null ? '' : x.horaEnvio) + '"><div class="g-hint">aniversário e financeiro; vazio = 9 h</div></div></div>' +
      '<label class="g-label" for="' + id + '-m" style="margin-top:8px">Mensagem</label><textarea id="' + id + '-m" class="g-textarea" rows="3" maxlength="1000">' + esc(x.mensagem || '') + '</textarea>' +
      '<div class="g-hint">Pode usar: ' + esc((x.variaveis || ['nome']).map(function (v) { return '{' + v + '}'; }).join(' ')) + ' ({nome} = primeiro nome da pessoa).</div></div>' +
      '<div style="display:flex;justify-content:space-between;align-items:center;margin-top:8px;gap:8px;flex-wrap:wrap"><span><span class="g-hint" style="display:block">' + esc(x.enviadas30d || 0) + ' enviadas automaticamente nos últimos 30 dias</span>' + linhaResumo(x.acao) + '</span>' +
      '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="salvarAuto" data-v="' + i + '">Salvar</button></div></div></div>');
  }
  function modoMarcado(i) { var r = document.querySelector('input[name="atd-a' + i + '-modo"]:checked'); return r ? r.value : 'manual'; }
  function trocarModo(i) {
    var m = modoMarcado(i), c = $('atd-a' + i + '-cfg'), d = $('atd-a' + i + '-dica');
    if (c) c.hidden = m === 'manual';
    if (d) d.textContent = MODOS[m][2];
    document.querySelectorAll('[data-atd-ag="' + i + '"]').forEach(function (e) { e.hidden = m !== 'scheduled'; });
  }
  function salvarAuto(i) {
    var x = (S.autos || [])[+i]; if (!x) return;
    var modo = modoMarcado(i), p = { acao: x.acao, modo: modo };
    if (modo !== 'manual') {
      p.frequencia = $('atd-a' + i + '-f').value;
      p.intervaloMinimoHoras = num('atd-a' + i + '-i', x.intervaloMinimoHoras);
      p.mensagem = $('atd-a' + i + '-m').value;
      if (p.intervaloMinimoHoras < x.pisoIntervaloHoras) return toast('Intervalo mínimo deste ponto: ' + x.pisoIntervaloHoras + ' h (protege o número contra bloqueio).', true);
      if (!p.mensagem.trim()) return toast('Escreva a mensagem.', true);
    }
    if (modo === 'scheduled') {
      p.antecedenciaHoras = num('atd-a' + i + '-l', x.antecedenciaHoras);
      var hv = String(($('atd-a' + i + '-h') || {}).value || '').trim();
      p.horaEnvio = hv === '' ? '' : +hv;
      if (p.antecedenciaHoras < 0 || p.antecedenciaHoras > 336) return toast(MSG.LEAD_INVALID, true);
      if (hv !== '' && !(+hv >= 0 && +hv <= 23 && Math.floor(+hv) === +hv)) return toast(MSG.HOUR_INVALID, true);
    }
    var b = document.querySelector('[data-at="salvarAuto"][data-v="' + i + '"]'); if (b) b.disabled = true;
    rpc('atend_automation_save', { p_church_id: S.igreja, p: p }).then(function () { autoCarregar(true); toast(modo === 'manual' ? 'Ponto salvo como manual ✓' : 'Ponto salvo ✓ Vale para os próximos fatos do módulo.'); autoCarregar(true); return carregarAutos(); }, function (e) { toast(traduz(e), true); })
      .then(function () { if (b) b.disabled = false; pintarAutos(); });
  }

  /* ── Comunicados ── */
  var PUBLICO = { all: 'Toda a igreja (membros e visitantes)', members: 'Membros', visitors: 'Visitantes', gc: 'Um GC', ministry: 'Um ministério', people: 'Pessoas escolhidas', wa_group: 'Grupo do WhatsApp', group: 'Um grupo de envio' };
  var ST_COM = { scheduled: ['Agendado', 'lavender'], sending: ['Enviando', 'warning'], sent: ['Enviado', 'success'], cancelled: ['Cancelado', 'neutral'], paused: ['Pausado', 'coral'] };
  function carregarComs() {
    return Promise.all([
      rpc('atend_broadcast_list', { p_church_id: S.igreja }).then(function (l) { S.coms = Array.isArray(l) ? l : []; }, function (e) { S.coms = { _erro: traduz(e) }; }),
      S.publicos ? null : rpc('atend_broadcast_audiences', { p_church_id: S.igreja }).then(function (p) { S.publicos = p || { gcs: [], ministerios: [] }; }, function () { S.publicos = { gcs: [], ministerios: [] }; }),
      S.ajustes ? null : carregarAjustes(),
      S.canal === undefined ? carregarCanal() : null,
      S.resumo === undefined ? carregarResumo() : null,
      window.__gComResp ? window.__gComResp.carregar(S.igreja) : null,   // COM-RESP-1
      S.grupos && !S.grupos._erro ? null : carregarGrupos(),
      S.waGrupos && !S.waGrupos._erro ? null : carregarWaGrupos()   // WA_GRUPOS_2
    ]).then(carregarVolume);
  }
  function pintarComs() {
    if (S.aba !== 'com') return;
    var l = S.coms; S.comVista = S.comVista || 'lista';
    if (l && l._erro) return corpo('<div class="g-alert g-alert--danger">' + esc(l._erro) + '</div>');
    var a = S.ajustes || {}, k = S.canal || {};
    var avisos = (!S.canal || S.canal.status !== 'connected' ? '<div class="g-alert g-alert--warning cm-al">Sem número conectado, os comunicados ficam esperando. <a href="#" data-at="irConexao">Ver conexão</a></div>' : '') +
      (S.resumo && S.resumo.pausada ? '<div class="g-alert g-alert--warning cm-al">Os envios automáticos estão pausados: os comunicados esperam até religar (aba <a href="#" data-at="aba" data-v="auto">Envios por módulo</a>).</div>' : '');
    var h = '<div class="cm-topo"><button type="button" class="g-btn g-btn--primary cm-novo" data-at="novoCom">' + ic('mais') + ' Novo comunicado</button>' +
      '<div class="cm-vista" role="tablist">' + [['lista', 'Lista', 'lista'], ['agenda', 'Agenda de envios', 'agenda']].map(function (x) {
        return '<button type="button" role="tab" class="' + (S.comVista === x[0] ? 'on' : '') + '" aria-selected="' + (S.comVista === x[0]) + '" data-at="comVista" data-v="' + x[0] + '">' + ic(x[2]) + '<span>' + x[1] + '</span></button>'; }).join('') + '</div></div>' + avisos;
    var rodape = (temFila(l) ? '<div class="cm-rodape"><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="limparFila">Cancelar todos os envios na fila</button></div>' : '') +
      '<details class="cm-ajuda"><summary>' + ic('ajuda') + ' Como funciona o envio</summary><p>Programe avisos para a igreja pelo WhatsApp e/ou pelo app (sino de Avisos de quem tem usuário). Pelo app, o aviso chega na hora marcada para todos de uma vez. Pelo WhatsApp, o envio começa na data e hora marcadas, só entre ' +
      esc(a.janelaInicio != null ? a.janelaInicio : 8) + 'h e ' + esc(a.janelaFim != null ? a.janelaFim : 21) + 'h, respeitando o limite diário do número' +
      (k.limiteDiario ? ' (' + esc(k.limiteDiario) + ' por dia)' : '') + ': listas grandes saem ao longo de alguns dias. Só recebe quem tem WhatsApp no cadastro e permitiu contato; quem respondeu SAIR fica de fora.</p></details>';
    if (S.comVista === 'agenda') return corpo(h + agendaEnvios(Array.isArray(l) ? l : []) + rodape);
    if (!l || !l.length) h += '<div class="g-empty">Nenhum comunicado ainda. Toque em “Novo comunicado” para começar.</div>';
    else h += listaSeparada(l);
    corpo(h + rodape);
  }
  /* ENVIOS-ABAS-1: Lista separada em Programadas (em destaque, do envio mais próximo ao mais distante), Enviadas e Canceladas.
     Programadas = agendado, enviando, pausado ou enviado com fila pendente (ainda têm ação). */
  function quandoMs(c) { var t = new Date(c.quando).getTime(); return isNaN(t) ? Infinity : t; }
  function ehProg(c) { return c.status === 'scheduled' || c.status === 'sending' || c.status === 'paused' || (c.status === 'sent' && +c.pendentes > 0); }
  function listaSeparada(l) {
    var prog = l.filter(ehProg).sort(function (a, b) { return quandoMs(a) - quandoMs(b); }),
      env = l.filter(function (c) { return c.status === 'sent' && !ehProg(c); }).sort(function (a, b) { return quandoMs(b) - quandoMs(a); }),
      canc = l.filter(function (c) { return c.status === 'cancelled'; }).sort(function (a, b) { return quandoMs(b) - quandoMs(a); }),
      sub = S.comSub || 'prog', grupos = { prog: prog, env: env, canc: canc };
    if (!grupos[sub]) sub = 'prog';
    var abas = [['prog', 'Programadas', prog.length], ['env', 'Enviadas', env.length], ['canc', 'Canceladas', canc.length]];
    var h = '<div class="cm-seg" role="tablist">' + abas.map(function (x) {
      return '<button type="button" role="tab" class="' + (sub === x[0] ? 'on' : '') + '" aria-selected="' + (sub === x[0]) + '" data-at="comSub" data-v="' + x[0] + '">' + x[1] + ' <i>' + x[2] + '</i></button>'; }).join('') + '</div>';
    var it = grupos[sub];
    if (!it.length) return h + '<div class="g-empty">' + (sub === 'prog' ? 'Nenhum envio programado.' : sub === 'env' ? 'Nenhum envio concluído ainda.' : 'Nenhum envio cancelado.') + '</div>';
    return h + '<div class="cm-lista">' + it.map(function (c, i) { return cardCom(c, sub === 'prog' && i === 0); }).join('') + '</div>';
  }

  /* CANAIS-1: por onde o envio vai (sem a informação = WhatsApp, como antes do CANAIS_1) */
  function canaisDe(c) { return c && Array.isArray(c.canais) && c.canais.length ? c.canais : ['whatsapp']; }
  function temZap(c) { return canaisDe(c).indexOf('whatsapp') >= 0; }
  function nomeCanais(l) { l = canaisDe({ canais: l }); return l.map(function (x) { return x === 'app' ? 'App' : 'WhatsApp'; }).join(' + '); }
  function canaisForm() { return ['whatsapp', 'app'].filter(function (x) { var el = $('atd-ccan-' + x); return el && el.checked; }); }
  /* COM-UX-1: cartão enxuto (o essencial + ações). Os detalhes e a mensagem inteira ficam em Visualizar. */
  function achaCom(id) { return (S.coms && S.coms.length ? S.coms : []).concat(S.agLista || []).filter(function (x) { return x.id === id; })[0]; }
  function publicoCom(c) {
    return (c.publicoNome ? (c.publico === 'gc' ? (/^gc/i.test(c.publicoNome) ? '' : 'GC ') : c.publico === 'ministry' ? 'Ministério ' : '') + c.publicoNome : PUBLICO[c.publico] || c.publico) +
      (c.publico !== 'people' && c.pessoas && c.pessoas.length ? ' + ' + c.pessoas.length + ' pessoa(s)' : '');
  }
  function eventosOk() { var g = G(); return !!(g && g.pode && g.pode('eventos')); }
  function podeEditar(c) {
    if (c.origem && !eventosOk()) return false;
    return c.status === 'scheduled' || c.status === 'cancelled' || (c.status === 'sent' && !+c.pendentes);
  }
  /* pausado só replaneja se nada saiu: o envio antigo é cancelado depois de criar o novo, sem mandar duas vezes */
  function podeReplanejar(c) { return podeEditar(c) || (c.status === 'paused' && !c.origem && !+c.enviadas && !c.appEm); }
  var IC = {
    mais: 'M12 5v14M5 12h14', lista: 'M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01', agenda: 'M5 5h14v15H5zM5 10h14M9 3v4M15 3v4',
    ajuda: 'M12 17h.01M9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.4-1 .9-1 1.7M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18', relogio: 'M12 7v5l3 2M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18',
    gente: 'M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7M3 20c.6-3.6 3-5.5 6-5.5s5.4 1.9 6 5.5M16 4.5a3.5 3.5 0 0 1 0 6.3M18 14.9c1.7.9 2.7 2.7 3 5.1', envio: 'M21 3 10 14M21 3l-7 18-4-7-7-4z',
    clipe: 'M20 11.5 12 19.5a5 5 0 0 1-7-7l8.5-8.5a3.3 3.3 0 0 1 4.7 4.7L9.7 17.2a1.7 1.7 0 0 1-2.4-2.4L15 7', repete: 'M17 3l4 4-4 4M21 7H8a5 5 0 0 0-5 5M7 21l-4-4 4-4M3 17h13a5 5 0 0 0 5-5',
    editar: 'M4 20h4L19 9l-4-4L4 16zM13 7l4 4', replan: 'M5 5h14v15H5zM5 10h14M9 3v4M15 3v4M9.5 15l2 2 3.5-3.5'
  };
  function ic(n) { return '<svg class="cm-svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="' + IC[n] + '"/></svg>'; }
  var MES_CM = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
  function quadroData(c) {
    var d = new Date(c.quando); if (isNaN(d)) return '';
    return '<div class="cm-data"><b>' + d.getDate() + '</b><span>' + MES_CM[d.getMonth()] + '</span><small>' + dois(d.getHours()) + ':' + dois(d.getMinutes()) + '</small></div>';
  }
  function bt(c, estilo, acao, rotulo, icone) { return '<button type="button" class="g-btn g-btn--' + estilo + ' g-btn--sm" data-at="' + acao + '" data-v="' + esc(c.id) + '">' + (icone ? ic(icone) + ' ' : '') + rotulo + '</button>'; }
  function temFilaCom(c) { return c.status === 'scheduled' || c.status === 'sending' || c.status === 'paused' || (c.status === 'sent' && +c.pendentes > 0); }
  /* ações da visualização: as principais em botões grandes; cancelar fica discreto no fim */
  function acoesCom(c) {
    var fila = temFilaCom(c);
    var principais = (c.status === 'paused' ? bt(c, 'primary', 'retomarCom', 'Retomar') : '') +
      (podeEditar(c) ? bt(c, 'outline', 'editarCom', 'Editar', 'editar') : '') +
      (podeReplanejar(c) ? bt(c, c.status === 'paused' ? 'outline' : 'primary', 'replanejarCom', 'Replanejar', 'replan') : '') +
      (fila && c.status !== 'paused' ? bt(c, 'outline', 'pausarCom', 'Pausar') : '') +
      (c.origem && eventosOk() ? bt(c, 'outline', 'verEvento', 'Outras formas de enviar') : '');
    var fim = (c.serie && !c.serie.parada && (c.status === 'scheduled' || c.status === 'paused') ? bt(c, 'ghost', 'cancelarSerie', 'Cancelar a série') : '') +
      (fila ? bt(c, 'ghost', 'cancelarCom', c.status === 'sent' ? 'Cancelar o que falta' : 'Cancelar envio') :
        c.status === 'sent' && c.appEm && +c.appQtd > 0 ? bt(c, 'ghost', 'cancelarCom', 'Recolher aviso do app') : '');
    return (principais ? '<div class="cm-acoes">' + principais + '</div>' : '') + (fim ? '<div class="cm-perigo">' + fim + '</div>' : '');
  }
  function detalhesCom(c) {
    function li(icone, rotulo, valor) { return '<div class="cm-kv">' + '<span class="cm-ic">' + ic(icone) + '</span><div><small>' + rotulo + '</small><b>' + valor + '</b></div></div>'; }
    return '<div class="cm-kvs">' +
      li('relogio', 'Quando', esc(dataHora(c.quando))) +
      li('gente', 'Para quem', esc(publicoCom(c))) +
      li('envio', 'Enviar por', esc(nomeCanais(c.canais))) +
      (c.midia ? li('clipe', 'Anexo', esc(TIPO_MID[c.midia.tipo] || '') + (c.midia.nome ? ' · ' + esc(c.midia.nome) : '')) : '') +
      (c.serie ? li('repete', 'Repetição', esc(descRep(c.serie)) + ' · envio ' + esc((+c.serie.indice || 0) + 1) + (c.serie.qtd ? ' de ' + esc(c.serie.qtd) : '') + (c.serie.parada ? ' · série encerrada' : '')) : '') +
      '</div>' +
      (c.appEm ? '<p class="g-hint cm-nota">Aviso no app: ' + esc(c.appQtd || 0) + ' pessoa(s) em ' + esc(dataHora(c.appEm)) + (c.status === 'cancelled' ? ' (recolhido ao cancelar)' : '') + '</p>' : '') +
      (c.publico === 'wa_group' && (c.enfileiradas || c.status === 'sent') ? '<p class="g-hint cm-nota">Grupos na fila: ' + esc(c.enfileiradas) + ' · enviadas: ' + esc(c.enviadas) + ' · falhas: ' + esc(c.falhas) + ' · canceladas: ' + esc(c.canceladas) + '</p>' : '') +
      (c.publico !== 'wa_group' && temZap(c) && (c.status !== 'scheduled' && c.status !== 'cancelled' || c.enfileiradas) ? '<p class="g-hint cm-nota">Na fila: ' + esc(c.enfileiradas) + ' · enviadas: ' + esc(c.enviadas) + ' · entregues: ' + esc(c.entregues) +
        ' · falhas: ' + esc(c.falhas) + ' · fora (sem WhatsApp, sem permissão, SAIR ou limite): ' + esc(c.puladas) + '</p>' : '');
  }
  function situacaoCom(c) {
    return (c.status === 'cancelled' ? '<p class="g-hint cm-nota">Motivo do cancelamento: ' + esc(c.motivoCancelamento || '') + '</p>' : '') +
      (c.status === 'paused' ? '<p class="g-hint cm-nota">Pausado' + (c.pausadoEm ? ' em ' + esc(dataHora(c.pausadoEm)) : '') + '. Nada deste envio sai até retomar.</p>' : '');
  }
  /* cartão da lista: toca para visualizar; só os atalhos mais usados ficam à vista */
  function cardCom(c, proximo) {
    var st = ST_COM[c.status] || ['', 'neutral'], msg = String(c.mensagem || '');
    var atalhos = (c.status === 'paused' ? bt(c, 'secondary', 'retomarCom', 'Retomar') : '') +
      (podeEditar(c) ? bt(c, 'outline', 'editarCom', 'Editar', 'editar') : '') +
      (podeReplanejar(c) ? bt(c, 'outline', 'replanejarCom', 'Replanejar', 'replan') : '');
    return '<article class="cm-card' + (proximo === true ? ' cm-card--prox' : '') + '">' +
      (proximo === true ? '<div class="cm-prox">Próximo envio</div>' : '') +
      '<div class="cm-card__corpo" role="button" tabindex="0" data-at="verCom" data-v="' + esc(c.id) + '" aria-label="Visualizar ' + esc(c.titulo) + '">' + quadroData(c) +
      '<div class="cm-card__t"><div class="cm-card__h"><h4>' + esc(c.titulo) + '</h4>' + badge(st[0], st[1]) + '</div>' +
      '<p class="cm-msg">' + esc(msg.slice(0, 90)) + (msg.length > 90 ? '…' : '') + '</p>' +
      '<p class="cm-meta">' + ic('gente') + '<span>' + esc(publicoCom(c)) + ' · ' + esc(nomeCanais(c.canais)) + '</span></p>' +
      (c.origem ? '<p class="cm-meta">' + ic('agenda') + '<span>' + (c.origem.tipo === 'worship_service' ? 'Do culto' : 'Do evento') + ' (Cultos e eventos)' + (c.imagem ? ' · com imagem' : '') + '</span></p>' : '') +
      '</div></div>' +
      (temZap(c) ? andamento(c) : '') +
      (+c.falhas > 0 ? '<p class="g-hint cm-nota cm-falha">' + esc(c.falhas) + ' falha(s) no envio</p>' : '') +
      (window.__gComResp ? window.__gComResp.cartao(c) : '') +   // COM-RESP-1
      situacaoCom(c) +
      (atalhos ? '<div class="cm-atalhos">' + atalhos + '</div>' : '') + '</article>';
  }
  function vistaCom(c) {
    var st = ST_COM[c.status] || ['', 'neutral'];
    return '<div class="cm-vh"><h2 class="g-h2">' + esc(c.titulo) + '</h2>' + badge(st[0], st[1]) + '</div>' +
      (c.origem ? '<p class="g-hint cm-nota">' + (c.origem.tipo === 'worship_service' ? 'Do culto' : 'Do evento') + ' (Cultos e eventos)' + (c.imagem ? ' · com imagem' : '') + '</p>' : '') +
      (c.mensagem ? '<div class="cm-balao">' + esc(c.mensagem) + '</div>' : '') +
      detalhesCom(c) + (temZap(c) ? andamento(c) : '') +
      (window.__gComResp ? window.__gComResp.cartao(c) : '') +   // COM-RESP-1
      situacaoCom(c) + acoesCom(c);
  }
  function verCom(id) {
    var c = achaCom(id); if (!c) return toast('Envio não encontrado. Atualize a tela.', true);
    modal('<div id="g2atd-agcard" class="cm-vista-envio">' + vistaCom(c) + '<div class="cm-fechar"><button type="button" class="g-btn g-btn--ghost" data-at="agFechar">Fechar</button></div></div>');
  }
  /* Editar / Replanejar. Agendado muda o próprio envio; enviado ou cancelado cria um novo igual (o que saiu não muda). */
  function abrirEdicao(id, replanejar) {
    var c = achaCom(id); if (!c) return toast('Envio não encontrado. Atualize a tela.', true);
    var copia = c.status !== 'scheduled';
    if (c.origem) return formCom(c, { evento: { origem: c.origem.tipo, id: c.origem.id, temImg: !!c.imagem, programado: copia ? null : c.id }, replanejar: replanejar, copia: copia });
    formCom(c, { copia: copia, replanejar: replanejar });
  }
  /* data sugerida para um novo envio: o mesmo horário, hoje se ainda não passou, senão amanhã */
  function proximoHorario(iso) {
    var o = new Date(iso), d = new Date();
    if (!isNaN(o) && o.getTime() > Date.now()) return o;
    if (!isNaN(o)) d.setHours(o.getHours(), o.getMinutes(), 0, 0);
    if (d.getTime() < Date.now() + 5 * 60000) d.setDate(d.getDate() + 1);
    return d;
  }
  /* AGENDA-1: agenda de envios. Calendário do mês com comunicados e mensagens de eventos pelo dia marcado; toque no dia mostra os cartões
     com andamento e as ações (Pausar, Retomar, Cancelar, Editar). Pausar um envio é diferente da pausa geral do módulo. */
  var MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  var COR_ST = { scheduled: 'var(--g-lavender,#7c6cf0)', sending: 'var(--g-warning,#f59e0b)', sent: 'var(--g-success,#16a34a)', cancelled: 'var(--g-muted,#9aa0aa)', paused: 'var(--g-coral,#f97362)' };
  /* ENVIOS-LAYOUT-1: a Agenda de envios usa o mesmo calendário da agenda de Cultos e eventos (G2_CAL: mini calendário, filtros,
     Hoje, Buscar, Mês / Semana / Dia / Agenda). Os filtros da lateral são os status do envio. Tocar no envio abre o cartão com
     andamento e as mesmas ações de antes (Pausar, Retomar, Editar, Cancelar, Recolher aviso do app). Sem o G2_CAL fica a grade antiga. */
  var COR_CAL = { scheduled: 'var(--g-lavender)', sending: 'var(--g-warning)', sent: 'var(--g-success)', cancelled: 'var(--g-muted)', paused: 'var(--g-coral)' };
  function agendaEnvios(l) {
    if (!window.G2_CAL) return agendaGrade(l);
    S.agLista = l;
    return window.G2_CAL.html('envios', function () {
      var cont = {}, itens = (S.agLista || []).map(function (c) {
        var d = new Date(c.quando); if (isNaN(d)) return null;
        cont[c.status] = (cont[c.status] || 0) + 1;
        return { id: c.id, titulo: c.titulo || 'Envio', data: chaveDia(d), ini: dois(d.getHours()) + ':' + dois(d.getMinutes()), fim: '',
          cor: COR_CAL[c.status] || 'var(--g-muted)', camada: ST_COM[c.status] ? c.status : 'scheduled', cancelado: c.status === 'cancelled',
          sub: (ST_COM[c.status] || [c.status])[0] + ' · ' + nomeCanais(c.canais), tipo: c.origem ? (c.origem.tipo === 'worship_service' ? 'Culto' : 'Evento') : 'Comunicado',
          attrs: 'data-at="agItem" data-v="' + esc(c.id) + '"' };
      }).filter(Boolean);
      return { itens: itens, camadas: Object.keys(ST_COM).map(function (k) { return { id: k, nome: ST_COM[k][0] + (cont[k] ? ' (' + cont[k] + ')' : ''), cor: COR_CAL[k] }; }) };
    }, { exportar: false, tituloCamadas: 'Mostrar', diaExtra: barraDia, topoDia: painelDia,
      legenda: '<span>Toque no envio para ver, editar, replanejar, pausar ou cancelar. Para criar, use “Novo comunicado” (ou a tela do evento).</span>' });
  }
  /* ENVIO-VOL-1: volume de mensagens por dia na agenda, contra o limite do dia (ENVIO_VOL_1). Sem a RPC no servidor,
     a agenda fica como antes. */
  function carregarVolume() {
    return rpc('atend_volume', { p_church_id: S.igreja }).then(function (v) { S.vol = v || null; }, function () { S.vol = null; });
  }
  function volDia(k) {
    var v = S.vol; if (!v || !v.limite) return null;
    var d = (v.dias || {})[k] || {}, env = +d.enviadas || 0, prog = +d.programadas || 0, lim = +d.limite || +v.limite;
    return { env: env, prog: prog, total: env + prog, lim: lim, ajustado: !!d.ajustado, hoje: v.hoje };
  }
  function corVol(t, l) { return t > l ? 'var(--g-danger)' : t > l * 0.8 ? 'var(--g-warning)' : 'var(--g-success)'; }
  function trilho(x, alt) {
    var pct = Math.min(100, Math.round(x.total * 100 / x.lim));
    return '<div role="progressbar" aria-valuemin="0" aria-valuemax="' + x.lim + '" aria-valuenow="' + x.total + '" aria-label="' + x.total + ' de ' + x.lim + ' mensagens no dia" style="height:' + alt + 'px;border-radius:999px;background:var(--g-cloud);overflow:hidden">' +
      '<div style="height:100%;width:' + pct + '%;background:' + corVol(x.total, x.lim) + '"></div></div>';
  }
  function barraDia(k) {
    var x = volDia(k); if (!x || (!x.total && !x.ajustado)) return '';
    return '<div title="' + x.env + ' enviada(s) e ' + x.prog + ' programada(s); limite ' + x.lim + '" style="margin:1px 0 3px;font-size:10px;line-height:1.3;color:var(--g-muted)">' +
      trilho(x, 5) + '<span' + (x.total > x.lim ? ' style="color:var(--g-danger-ink);font-weight:800"' : '') + '>' + x.total + '/' + x.lim + '</span></div>';
  }
  function painelDia(k) {
    var x = volDia(k); if (!x) return '';
    var acima = x.total - x.lim, futuro = k >= x.hoje;
    return '<div class="g-card" style="padding:10px 12px;margin:0 0 8px">' +
      '<div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;font-size:13px;margin-bottom:6px"><b>' + x.total + ' de ' + x.lim + ' mensagens no dia' + (x.ajustado ? ' (limite alterado)' : '') + '</b>' +
      '<span class="g-muted">' + x.env + ' enviada(s) · ' + x.prog + ' programada(s)</span></div>' + trilho(x, 8) +
      (acima > 0 ? '<p class="g-hint" style="margin:6px 0 0;color:var(--g-danger-ink)">' + acima + ' acima do limite: o excedente sai nos dias seguintes.</p>' : '') +
      (futuro ? '<div style="margin-top:8px"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="limDia" data-v="' + k + '">Mudar o limite deste dia</button></div>' : '') + '</div>';
  }
  var RISCO_VOL = 'O número está ligado por QR Code: muitas mensagens no mesmo dia podem fazer o WhatsApp restringir ou bloquear o número.';
  function formLimiteDia(k) {
    var x = volDia(k); if (!x) return;
    modal('<h3 class="g-h3">Limite de ' + esc(k.split('-').reverse().join('/')) + '</h3><p class="g-hint">Vale só para este dia; o padrão do número continua ' + esc(S.vol.limite) + '. ' + RISCO_VOL + '</p>' +
      campo('atd-ldia', 'Mensagens neste dia (1 a 1000)', Math.min(1000, Math.max(x.lim, x.total)), 'number', ' min="1" max="1000"') +
      campo('atd-lmot', 'Motivo', '', 'text', ' maxlength="200"') +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
      (x.ajustado ? '<button type="button" class="g-btn g-btn--outline" data-at="limDiaPadrao" data-v="' + k + '">Voltar ao padrão</button>' : '') +
      '<button type="button" class="g-btn g-btn--primary" data-at="limDiaSalvar" data-v="' + k + '">Salvar</button></div>');
  }
  function salvarLimiteDia(k, padrao) {
    var n = padrao ? null : parseInt(($('atd-ldia') || {}).value, 10), m = (($('atd-lmot') || {}).value || '').trim();
    if (!padrao && !(n >= 1 && n <= 1000)) return toast('O limite vai de 1 a 1000.', true);
    if (m.length < 3) return toast('Informe o motivo.', true);
    rpc('atend_day_limit_set', { p_church_id: S.igreja, p_day: k, p_limit: n, p_reason: m }).then(function () {
      fecharModal(); toast(padrao ? 'Dia voltou ao limite padrão ✓' : 'Limite do dia salvo ✓'); return carregarVolume().then(pintarComs);
    }, function (e) { toast(traduz(e), true); });
  }
  /* Antes de gravar um comunicado por WhatsApp: soma o dia e, se passar do limite, mostra o aviso no próprio formulário. */
  /* COM-MULTI-1: soma todas as formas por dia. Grupo do WhatsApp conta 1 disparo por grupo (inclusive os já agendados,
     que o atend_volume só conta depois que entram na fila). */
  function diaLocal(iso) { var d = new Date(iso); return isNaN(d) ? '' : d.getFullYear() + '-' + dois(d.getMonth() + 1) + '-' + dois(d.getDate()); }
  function gruposAgendados(k, hoje, ignora) {
    return (Array.isArray(S.coms) ? S.coms : []).reduce(function (t, c) {
      if (c.status !== 'scheduled' || c.publico !== 'wa_group' || ignora.indexOf(c.id) >= 0) return t;
      var d = diaLocal(c.quando); if (d < hoje) d = hoje;
      return d === k ? t + Math.max(1, (c.gruposWa || []).length) : t;
    }, 0);
  }
  function conferirVolume(lista, seguir) {
    var envios = lista.filter(function (p) { return p.canais.indexOf('whatsapp') >= 0; });
    var marca = JSON.stringify(envios.map(function (p) { return [diaLocal(p.quando), p.publico, p.publicoRef, p.pessoas, p.gruposWa]; }));
    if (!envios.length || S.volOk === marca) { S.volOk = null; return seguir(); }
    var bt = document.querySelector('[data-at="salvarCom"]'); if (bt) bt.disabled = true;
    var id = lista[0].id, pv = { p_church_id: S.igreja }; if (id) pv.p_ignore = id;
    var quantos = envios.map(function (p) {
      if (p.publico === 'wa_group') return Promise.resolve(p.gruposWa.length);
      var pp = { p_church_id: S.igreja, p_audience: p.publico, p_ref: p.publicoRef }; if (p.pessoas) pp.p_people = p.pessoas;
      return rpc('atend_broadcast_preview', pp).then(function (r) { return +(r || {}).alcancaveis || 0; });
    });
    Promise.all([rpc('atend_volume', pv), Promise.all(quantos)]).then(function (r) {
      var v = r[0] || {}, novos = {};
      envios.forEach(function (p, i) { var k = diaLocal(p.quando); if (k < v.hoje) k = v.hoje; novos[k] = (novos[k] || 0) + r[1][i]; });
      var passou = Object.keys(novos).sort().map(function (k) {
        var d = (v.dias || {})[k] || {}, ja = (+d.enviadas || 0) + (+d.programadas || 0) + gruposAgendados(k, v.hoje, [id, S.comTrocar]), lim = +d.limite || +v.limite;
        return { dia: k, ja: ja, novo: novos[k], total: ja + novos[k], lim: lim };
      }).filter(function (x) { return x.lim && x.novo && x.total > x.lim; });
      var w = $('atd-caviso');
      if (!passou.length || !w) return seguir();
      S.comSeguir = { dias: passou.map(function (x) { return { dia: x.dia, limite: Math.min(1000, x.total) }; }), titulo: lista[0].titulo, marca: marca };
      if (bt) bt.disabled = false;
      w.innerHTML = '<div class="g-alert g-alert--warning" style="display:block;margin-top:8px">' + passou.map(function (x) {
        return '<div><b>Passa do limite do dia ' + esc(x.dia.split('-').reverse().join('/')) + '.</b> Já há ' + x.ja + ' mensagem(ns) nesse dia; com ' + (lista.length > 1 ? 'estes envios' : 'este comunicado') + ' são ' + x.total + ' e o limite é ' + x.lim + '.</div>';
      }).join('') + '<div style="margin-top:4px">' + (envios.some(function (p) { return p.publico === 'wa_group'; }) ? 'Cada grupo do WhatsApp conta como 1 disparo. ' : '') + RISCO_VOL + '</div>' +
        '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:8px"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="comForcar">Agendar sem aumentar (o excedente sai depois)</button>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="comAumentar">' + (passou.length > 1 ? 'Aumentar o limite desses dias e agendar' : 'Aumentar o limite do dia para ' + S.comSeguir.dias[0].limite + ' e agendar') + '</button></div></div>';
      if (w.scrollIntoView) w.scrollIntoView({ block: 'nearest' });
    }, function () { seguir(); });
  }
  function aumentarESeguir() {
    var x = S.comSeguir; if (!x) return;
    x.dias.reduce(function (pr, d) {
      return pr.then(function () { return rpc('atend_day_limit_set', { p_church_id: S.igreja, p_day: d.dia, p_limit: d.limite, p_reason: 'Aumentado ao programar: ' + x.titulo }); });
    }, Promise.resolve()).then(function () { S.comSeguir = null; salvarCom(); }, function (e) { toast(traduz(e), true); });
  }
  function agendaCartao(v) { verCom(v); }
  function chaveDia(d) { return d.getFullYear() + '-' + dois(d.getMonth() + 1) + '-' + dois(d.getDate()); }
  function agendaGrade(l) {   // AGENDA-1 (grade antiga, só quando o G2_CAL não carregou)
    var hoje = new Date(), m = S.agMes || (S.agMes = new Date(hoje.getFullYear(), hoje.getMonth(), 1));
    var porDia = {};
    l.forEach(function (c) { var d = new Date(c.quando); if (!isNaN(d)) (porDia[chaveDia(d)] = porDia[chaveDia(d)] || []).push(c); });
    var ini = new Date(m.getFullYear(), m.getMonth(), 1 - m.getDay()), cel = [], hk = chaveDia(hoje);
    for (var i = 0; i < 42; i++) {
      var d = new Date(ini.getFullYear(), ini.getMonth(), ini.getDate() + i), k = chaveDia(d), itens = porDia[k] || [], fora = d.getMonth() !== m.getMonth();
      if (i >= 35 && fora && d.getDate() > 7) break;
      cel.push('<button type="button" data-at="agDia" data-v="' + k + '" aria-label="' + d.getDate() + ' de ' + MESES[d.getMonth()] + ': ' + itens.length + ' envio(s)"' +
        ' style="min-height:64px;text-align:left;padding:4px;border:1px solid var(--g-line,#e5e7eb);border-radius:8px;background:' + (S.agDia === k ? 'var(--g-cloud,#f1f5f9)' : 'transparent') + ';opacity:' + (fora ? '.45' : '1') + ';cursor:pointer;min-width:0">' +
        '<div style="font-size:12px;font-weight:' + (k === hk ? '800' : '600') + ';' + (k === hk ? 'color:var(--g-primary,#16a34a)' : '') + '">' + d.getDate() + '</div>' +
        itens.slice(0, 3).map(function (c) {
          return '<div style="font-size:10.5px;line-height:1.25;margin-top:2px;padding:1px 4px;border-radius:4px;border-left:3px solid ' + (COR_ST[c.status] || '#999') +
            ';background:var(--g-surface-2,#f6f7f9);white-space:nowrap;overflow:hidden;text-overflow:ellipsis">' + esc(c.titulo) + '</div>'; }).join('') +
        (itens.length > 3 ? '<div style="font-size:10.5px;color:var(--g-muted)">+' + (itens.length - 3) + '</div>' : '') + '</button>');
    }
    var doDia = S.agDia ? (porDia[S.agDia] || []).slice().sort(function (a, b) { return a.quando < b.quando ? -1 : 1; }) : [];
    var noMes = l.filter(function (c) { var d = new Date(c.quando); return d.getFullYear() === m.getFullYear() && d.getMonth() === m.getMonth(); });
    var cont = {}; noMes.forEach(function (c) { cont[c.status] = (cont[c.status] || 0) + 1; });
    return '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:8px">' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="agMes" data-v="-1" aria-label="Mês anterior">‹</button>' +
        '<b style="text-transform:capitalize">' + MESES[m.getMonth()] + ' de ' + m.getFullYear() + '</b>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-at="agMes" data-v="1" aria-label="Próximo mês">›</button></div>' +
      '<div style="display:flex;flex-wrap:wrap;gap:6px 12px;font-size:12px;margin-bottom:8px">' + Object.keys(ST_COM).map(function (k) {
        return '<span style="display:inline-flex;align-items:center;gap:4px"><i style="width:10px;height:10px;border-radius:3px;background:' + COR_ST[k] + ';display:inline-block"></i>' + ST_COM[k][0] + (cont[k] ? ' (' + cont[k] + ')' : '') + '</span>'; }).join('') + '</div>' +
      '<div style="display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:4px;font-size:11px;color:var(--g-muted);text-align:center;margin-bottom:4px">' +
        ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'].map(function (x) { return '<div>' + x + '</div>'; }).join('') + '</div>' +
      '<div style="display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:4px">' + cel.join('') + '</div>' +
      '<p class="g-hint" style="margin:8px 0 12px">Comunicados e mensagens de cultos/eventos pela data marcada. Toque no dia para ver, pausar, retomar ou cancelar. Para criar, use “Novo comunicado” (ou a tela do evento).</p>' +
      (S.agDia ? '<h3 class="g-h3" style="margin:4px 0 8px">' + esc(S.agDia.split('-').reverse().join('/')) + '</h3>' + (doDia.length ? '<div class="cm-lista">' + doDia.map(function (c) { return cardCom(c); }).join('') + '</div>' : '<div class="g-empty">Nenhum envio neste dia.</div>') : '');
  }
  /* ATEND-FILA-1: andamento do envio. Concluído = enviadas + falhas; falta = esperando na fila + ainda não entrou na fila. */
  function temFila(l) { return Array.isArray(l) && l.some(function (c) { return c.status === 'scheduled' || c.status === 'sending' || c.status === 'paused' || +c.pendentes > 0; }); }
  function andamento(c) {
    if (c.status === 'scheduled' && !+c.enfileiradas) return +c.aEnfileirar ? '<p class="g-hint" style="margin:0 0 6px">Público estimado: ' + esc(c.aEnfileirar) + ' pessoa(s)</p>' : '';
    var env = +c.enviadas || 0, fal = +c.falhas || 0, pend = +c.pendentes || 0, aen = +c.aEnfileirar || 0, canc = +c.canceladas || 0;
    var feito = env + fal, total = feito + pend + aen;
    if (!total) return canc ? '<p class="g-hint" style="margin:0 0 6px">' + esc(canc) + ' cancelada(s) antes de sair.</p>' : '';
    var pct = Math.round(feito * 100 / total);
    return '<div style="margin:6px 0 8px"><div style="display:flex;justify-content:space-between;gap:8px;font-size:13px;margin-bottom:4px"><b>' + pct + '% concluído</b>' +
      '<span class="g-muted">' + esc(env) + ' enviada(s) de ' + esc(total) + (pend + aen ? ' · faltam ' + esc(pend + aen) : '') + (canc ? ' · ' + esc(canc) + ' cancelada(s)' : '') + '</span></div>' +
      '<div role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-valuenow="' + pct + '" style="height:8px;border-radius:999px;background:var(--g-cloud);overflow:hidden">' +
      '<div style="height:100%;width:' + pct + '%;background:var(--g-success);transition:width .3s"></div></div></div>';
  }
  function dataHora(iso) { var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR') + ' às ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function dois(n) { return (n < 10 ? '0' : '') + n; }
  function formCom(c, op) {
    op = op || {};
    var ev = op.evento || null, copia = !!op.copia, rp = !!op.replanejar;
    var d = !c || !c.quando ? new Date(Date.now() + 2 * 3600 * 1000) : copia ? proximoHorario(c.quando) : new Date(c.quando);
    if (!c || !c.quando) d.setMinutes(0, 0, 0);
    var dia = d.getFullYear() + '-' + dois(d.getMonth() + 1) + '-' + dois(d.getDate()), hora = dois(d.getHours()) + ':' + dois(d.getMinutes());
    var p = S.publicos || { gcs: [], ministerios: [] }, pub = c ? c.publico : 'members';
    S.comEd = c && c.id && !copia && !ev ? c.id : null; S.formasN = 0;
    S.comEv = ev; S.comTrocar = copia && !ev && c.status === 'paused' ? c.id : null;
    var semAnexo = !!(copia && c.midia && !c.midia.caminho);
    S.comMid = !c || !c.midia || semAnexo ? null : copia ? { tipo: c.midia.tipo, nome: c.midia.nome || '', caminho: c.midia.caminho, novo: true } : { tipo: c.midia.tipo, nome: c.midia.nome || '', mantem: true };
    S.comMidOrig = !!(!copia && c && c.midia); descartarVid(); S.comMidBusy = false;
    var tituloForm = rp ? 'Replanejar envio' : ev ? 'Mensagem do ' + (ev.origem === 'worship_service' ? 'culto' : 'evento') : !c || !c.id ? 'Novo comunicado' : copia ? 'Editar e enviar de novo' : 'Editar comunicado';
    var quandoHtml = '<section class="cm-bloco"><h3>Quando</h3><div class="cm-chips">' +
      [['1h', 'Daqui a 1 hora'], ['hoje19', 'Hoje às 19h'], ['amanha9', 'Amanhã às 9h']].map(function (x) { return '<button type="button" data-at="quandoRapido" data-v="' + x[0] + '">' + x[1] + '</button>'; }).join('') +
      '</div><div class="cm-2"><div><label class="g-label" for="atd-cdia">Dia</label><input id="atd-cdia" class="g-input" type="date" value="' + dia + '"></div>' +
      '<div><label class="g-label" for="atd-chora">Hora</label><input id="atd-chora" class="g-input" type="time" value="' + hora + '"></div></div></section>';
    var avisoForm = (copia && c.status === 'sent' ? 'Este envio já saiu e não muda no WhatsApp. Salvar cria um novo envio: quem já recebeu vai receber de novo.' :
      copia && c.status === 'cancelled' ? 'O envio cancelado continua no histórico. Salvar cria um novo envio.' :
      copia && c.status === 'paused' ? 'Salvar cria o novo envio e cancela este, que está pausado.' : '') +
      (semAnexo ? ' O anexo não é copiado: anexe de novo.' : '');
    S.comPes = c && Array.isArray(c.pessoas) ? c.pessoas.map(function (x) { return { id: x.id, nome: x.nome }; }) : [];
    modal('<div class="cm-form"><h2 class="g-h2">' + tituloForm + '</h2>' +
      (avisoForm ? '<div class="g-alert g-alert--warning" style="margin-top:8px">' + esc(avisoForm) + '</div>' : '') +
      (ev ? '<div class="g-alert g-alert--info" style="margin-top:8px">Esta mensagem fica ligada ao ' + (ev.origem === 'worship_service' ? 'culto' : 'evento') + (ev.temImg ? ' e a imagem dele vai junto' : '') + '.</div>' : '') +
      (rp ? quandoHtml : '') +
      '<section class="cm-bloco"><h3>Mensagem</h3><label class="g-label" for="atd-ctit">Título (só para a equipe)</label><input id="atd-ctit" class="g-input" maxlength="120" value="' + esc(c ? c.titulo : '') + '"' + (ev ? ' readonly' : '') + '>' +
      '<label class="g-label" for="atd-cmsg" style="margin-top:8px">Mensagem (pode ficar vazia se houver ' + (ev ? 'imagem' : 'anexo') + ')</label><textarea id="atd-cmsg" class="g-textarea" rows="5" maxlength="1000">' + esc(c ? c.mensagem : 'Olá, {nome}! ') + '</textarea>' +
      '<div class="cm-sob"><div class="cm-chips"><button type="button" data-at="inserirNome">+ Nome da pessoa</button></div><span id="atd-ccont" class="g-hint"></span></div>' +
      '<div class="cm-previa"><small>Como a pessoa vai ver</small><div id="atd-cbalao" class="cm-balao"></div></div>' +
      (ev ? '' : '<label class="g-label" for="atd-cfile" style="margin-top:8px">Anexo (imagem, vídeo, áudio ou documento)</label>' +
      '<input id="atd-cfile" class="g-input" type="file" accept="image/*,video/*,audio/*,.pdf,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.txt,.csv,.mp4,.mov,.m4v,.3gp,.3g2,.avi,.mkv,.webm,.mpg,.mpeg,.wmv,.m4a,.wav,.caf,.flac,.amr,.opus,.heic,.heif">' +
      '<div id="atd-cmid" class="g-hint" style="margin-top:6px"></div>' +
      '<div class="g-hint"><b>Limite: ' + limiteMb() + ' MB por arquivo</b> (ajuste em Regras de envio). Foto é reduzida sozinha; vídeo de até ' + segundosMax(limiteMb()) + ' s pode ser compactado. O anexo vai só pelo WhatsApp; o aviso no app leva só o texto.</div>') +
      '</section><section class="cm-bloco"><h3>Para quem</h3>' +
      '<fieldset style="border:0;padding:0;margin:0"><legend class="g-label">Enviar por</legend><div class="cm-marcas">' +
      [['whatsapp', 'WhatsApp'], ['app', 'Aviso no app']].map(function (x) {
        return '<label><input type="checkbox" id="atd-ccan-' + x[0] + '"' + (canaisDe(c).indexOf(x[0]) >= 0 ? ' checked' : '') + '><span>' + x[1] + '</span></label>'; }).join('') +
      '</div><div class="g-hint">Aviso no app: aparece no sino de Avisos de quem tem usuário no app, na hora marcada.</div></fieldset>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:8px"><div>' +
      '<label class="g-label" for="atd-cpub" style="margin-top:8px">Para quem</label><select id="atd-cpub" class="g-select">' +
      Object.keys(PUBLICO).filter(function (x) { return !ev || x !== 'wa_group'; }).map(function (x) { return '<option value="' + x + '"' + (pub === x ? ' selected' : '') + '>' + PUBLICO[x] + '</option>'; }).join('') + '</select></div>' +
      '<div id="atd-cgcw"' + (pub === 'gc' ? '' : ' hidden') + '><label class="g-label" for="atd-cgc" style="margin-top:8px">GC</label><select id="atd-cgc" class="g-select"><option value="">Escolha…</option>' +
      (p.gcs || []).map(function (g) { return '<option value="' + esc(g.id) + '"' + (c && c.publicoRef === g.id ? ' selected' : '') + '>' + esc(g.nome) + '</option>'; }).join('') + '</select></div>' +
      '<div id="atd-cgrpw"' + (pub === 'group' ? '' : ' hidden') + '><label class="g-label" for="atd-cgrp" style="margin-top:8px">Grupo de envio</label><select id="atd-cgrp" class="g-select">' +
      opcoesGrupo(c && c.publico === 'group' ? c.publicoRef : '') + '</select>' +
      '<div class="g-hint">Os grupos ficam em Mensagens › Grupos de envio. Grupo por nível é recalculado na hora do envio.</div></div>' +
      '<div id="atd-cwaw"' + (pub === 'wa_group' ? '' : ' hidden') + '>' + opcoesWaGrupos(c) + '</div>' +
      '<div id="atd-cminw"' + (pub === 'ministry' ? '' : ' hidden') + '><label class="g-label" for="atd-cmin" style="margin-top:8px">Ministério</label><select id="atd-cmin" class="g-select"><option value="">Escolha…</option>' +
      (p.ministerios || []).map(function (g) { return '<option value="' + esc(g.id) + '"' + (c && c.publicoRef === g.id ? ' selected' : '') + '>' + esc(g.nome) + '</option>'; }).join('') + '</select></div>' +
      '</div>' +
      '<div class="g-actions" style="margin-top:8px"><button type="button" class="g-btn g-btn--outline g-btn--sm" id="atd-calc" data-at="previaCom">Ver alcance</button>' +
      '<button type="button" class="g-btn g-btn--outline g-btn--sm" id="atd-cmais" data-at="maisPesCom"' + (pub === 'people' ? ' hidden' : '') + '>+ Pessoa</button></div>' +
      '<div id="atd-cprev" class="g-hint" style="margin-top:8px"></div>' +
      '<div id="atd-cpesw"' + (pub === 'people' || S.comPes.length ? '' : ' hidden') + '><label class="g-label" for="atd-cpq" style="margin-top:8px">Buscar pessoa pelo nome</label>' +
      '<input id="atd-cpq" class="g-input" autocomplete="off" placeholder="Digite 2 letras do nome" data-atd-cbusca="1"><div id="atd-cpres" class="g-list" style="margin-top:6px"></div>' +
      '<div id="atd-cpsel" style="display:flex;flex-wrap:wrap;gap:6px;margin-top:8px"></div>' +
      '<div id="atd-cpgw"' + (pub === 'people' ? '' : ' hidden') + '><div style="display:flex;gap:6px;align-items:flex-end;margin-top:8px"><div style="flex:1"><label class="g-label" for="atd-cpgn">Guardar estas pessoas como grupo (opcional)</label>' +
      '<input id="atd-cpgn" class="g-input" maxlength="80" placeholder="Nome do grupo"></div><button type="button" class="g-btn g-btn--ghost" data-at="pesComoGrupo">Salvar grupo</button></div></div></div>' +
      '</section>' +
      (window.__gComResp && !ev ? window.__gComResp.formHtml(c, S.status ? !!S.status.iaLigada : undefined) : '') +   // COM-RESP-1/2
      (rp ? '' : quandoHtml) +
      (ev ? '' : S.comEd ? (c.serie ? '<div class="g-hint" style="margin-top:8px">Este envio faz parte de uma repetição (' + esc(descRep(c.serie)) + '). Editar muda só este envio; para parar a série, use “Cancelar a série” no cartão.</div>' : '') : formRecorrencia(dia)) +
      (ev || S.comEd ? '' : '<div id="atd-formas"></div><button type="button" class="cm-add" data-at="addForma">+ Enviar também de outra forma<small>Outro público, canal, dia ou repetição, com a mesma mensagem</small></button>') +
      '<div id="atd-caviso" aria-live="polite"></div>' +
      (ev ? '<div class="cm-outras"><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="verEvento" data-ev="' + esc(ev.id) + '">Outras formas de enviar</button></div>' : '') +
      '<div class="cm-pe">' +
      '<button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-at="salvarCom">' + (rp ? 'Replanejar' : S.comEd ? 'Salvar' : 'Agendar') + '</button></div></div>');
    pintarPes(); pintarMid();
    var tx = $('atd-cmsg'); if (tx) tx.addEventListener('input', pintarPrevia); pintarPrevia();
    if (window.__gComResp) window.__gComResp.resumir();   // COM-RESP-2
    if (pub === 'wa_group') trocarPublico();   // WA_GRUPOS_2
    if (rp && $('atd-cdia')) $('atd-cdia').focus();
  }
  /* COM-UX-2: prévia da mensagem, atalho do nome e horários rápidos */
  function pintarPrevia() {
    var t = $('atd-cmsg'), b = $('atd-cbalao'), n = $('atd-ccont'); if (!t) return;
    if (b) b.textContent = t.value.replace(/\{nome\}/g, 'Maria') || 'Sua mensagem aparece aqui.';
    if (n) n.textContent = t.value.length + ' de 1.000';
  }
  function inserirNome() {
    var t = $('atd-cmsg'); if (!t) return;
    var i = t.selectionStart, f = t.selectionEnd;
    if (t.value.length - (f - i) + 6 > 1000) return;
    t.value = t.value.slice(0, i) + '{nome}' + t.value.slice(f); t.focus(); t.selectionStart = t.selectionEnd = i + 6; pintarPrevia();
  }
  function quandoRapido(v) {
    var d = new Date();
    if (v === '1h') d.setTime(d.getTime() + 3600000);
    else if (v === 'hoje19') d.setHours(19, 0, 0, 0);
    else { d.setDate(d.getDate() + 1); d.setHours(9, 0, 0, 0); }
    if (d.getTime() < Date.now()) return toast('Esse horário já passou. Escolha outro.', true);
    $('atd-cdia').value = d.getFullYear() + '-' + dois(d.getMonth() + 1) + '-' + dois(d.getDate());
    $('atd-chora').value = dois(d.getHours()) + ':' + dois(d.getMinutes());
  }
  /* COM-MULTI-1: outras formas no mesmo envio (público, canais, quando e repetição próprios; mesma mensagem) */
  var NOME_PUB = { all: 'Toda a igreja', members: 'Membros', visitors: 'Visitantes', gc: 'GC', ministry: 'Ministério', wa_group: 'Grupo do WhatsApp', group: 'Grupo de envio' };
  function opcoesLista(l) { return '<option value="">Escolha…</option>' + (l || []).map(function (g) { return '<option value="' + esc(g.id) + '">' + esc(g.nome) + '</option>'; }).join(''); }
  function addForma() {
    var cx = $('atd-formas'); if (!cx) return;
    if (cx.children.length >= 4) return toast('Até 5 formas por vez.', true);
    var n = ++S.formasN, temWa = ((S.waGrupos && S.waGrupos.grupos) || []).some(function (g) { return g.status === 'active'; });
    var usados = [($('atd-cpub') || {}).value].concat(Array.prototype.map.call(cx.querySelectorAll('.cm-f-pub'), function (x) { return x.value; }));
    var pub = temWa && usados.indexOf('wa_group') < 0 ? 'wa_group' : usados.indexOf('visitors') < 0 ? 'visitors' : 'members';
    var sec = document.createElement('section'); sec.className = 'cm-bloco cm-forma';
    sec.innerHTML = '<div class="cm-forma__h"><h3>Forma ' + (cx.children.length + 2) + '</h3><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-at="tirarForma" data-v="' + n + '">Tirar</button></div>' +
      '<label class="g-label">Para quem<select class="g-select cm-f-pub">' + Object.keys(NOME_PUB).map(function (k) { return '<option value="' + k + '"' + (k === pub ? ' selected' : '') + '>' + esc(PUBLICO[k]) + '</option>'; }).join('') + '</select></label>' +
      '<label class="g-label cm-f-gcw">GC<select class="g-select cm-f-gc">' + opcoesLista((S.publicos || {}).gcs) + '</select></label>' +
      '<label class="g-label cm-f-minw">Ministério<select class="g-select cm-f-min">' + opcoesLista((S.publicos || {}).ministerios) + '</select></label>' +
      '<label class="g-label cm-f-grpw">Grupo de envio<select class="g-select cm-f-grp">' + opcoesGrupo('') + '</select></label>' +
      '<div class="cm-f-waw">' + opcoesWaGrupos(null).replace(/name="atd-cwa"/g, 'class="cm-f-wa"') + '</div>' +
      '<div class="cm-f-canw"><span class="g-label">Enviar por</span><div class="cm-marcas">' +
      '<label><input type="checkbox" class="cm-f-zap" checked><span>WhatsApp</span></label><label><input type="checkbox" class="cm-f-app"><span>Aviso no app</span></label></div></div>' +
      '<div class="cm-2"><label class="g-label">Dia<input class="g-input cm-f-dia" type="date" value="' + esc($('atd-cdia').value) + '"></label>' +
      '<label class="g-label">Hora<input class="g-input cm-f-hora" type="time" value="' + esc($('atd-chora').value) + '"></label></div>' +
      '<div class="cm-2"><label class="g-label">Repetir<select class="g-select cm-f-rep"><option value="">Não repete</option><option value="daily">Todo dia</option><option value="weekly">Toda semana</option><option value="monthly">Todo mês</option></select></label>' +
      '<label class="g-label cm-f-atew">Até<input class="g-input cm-f-ate" type="date"></label></div>' +
      '<details class="cm-f-txtw"><summary>Usar outro texto nesta forma</summary><textarea class="g-textarea cm-f-txt" rows="3" maxlength="1000" placeholder="Vazio = mesma mensagem"></textarea></details>' +
      '<div class="g-hint cm-f-dica"></div>';
    cx.appendChild(sec); trocarForma(sec); atualizarBotao();
    if (sec.scrollIntoView) sec.scrollIntoView({ block: 'nearest' });
  }
  function tirarForma(v) {
    var b = document.querySelector('[data-at="tirarForma"][data-v="' + v + '"]'); if (b) b.closest('.cm-forma').remove();
    Array.prototype.forEach.call(document.querySelectorAll('.cm-forma h3'), function (h, i) { h.textContent = 'Forma ' + (i + 2); });
    atualizarBotao();
  }
  function atualizarBotao() {
    var b = document.querySelector('[data-at="salvarCom"]'), n = document.querySelectorAll('.cm-forma').length;
    if (b && !S.comEd) b.textContent = n ? 'Agendar ' + (n + 1) + ' envios' : 'Agendar';
  }
  function trocarForma(sec) {
    var q = function (c) { return sec.querySelector('.' + c); }, pub = q('cm-f-pub').value, wa = pub === 'wa_group';
    q('cm-f-gcw').hidden = pub !== 'gc'; q('cm-f-minw').hidden = pub !== 'ministry'; q('cm-f-grpw').hidden = pub !== 'group';
    q('cm-f-waw').hidden = !wa; q('cm-f-canw').hidden = wa; q('cm-f-atew').hidden = !q('cm-f-rep').value;
    if (q('cm-f-rep').value && !q('cm-f-ate').value) { var f = new Date((q('cm-f-dia').value || $('atd-cdia').value) + 'T12:00:00'); if (!isNaN(f)) { f.setDate(f.getDate() + 30); q('cm-f-ate').value = f.getFullYear() + '-' + dois(f.getMonth() + 1) + '-' + dois(f.getDate()); } }
    q('cm-f-dica').textContent = wa ? 'No grupo vai só pelo WhatsApp, e o {nome} é retirado do texto.' : 'Quem estiver em mais de um público recebe mais de uma vez.';
  }
  function coletarFormas(base, msg) {
    var secs = document.querySelectorAll('.cm-forma'), lista = [];
    for (var i = 0; i < secs.length; i++) {
      var sec = secs[i], q = function (c) { return sec.querySelector('.' + c); }, rot = 'Forma ' + (i + 2) + ': ', pub = q('cm-f-pub').value;
      var txt = q('cm-f-txt').value.trim() || msg, ref = pub === 'gc' ? q('cm-f-gc').value : pub === 'ministry' ? q('cm-f-min').value : pub === 'group' ? q('cm-f-grp').value : null;
      if ((pub === 'gc' || pub === 'ministry' || pub === 'group') && !uuid(ref)) return { erro: rot + 'escolha o ' + (pub === 'gc' ? 'GC.' : pub === 'group' ? 'grupo de envio.' : 'ministério.') };
      var cn = ['whatsapp'], grupos = null;
      if (pub === 'wa_group') {
        grupos = Array.prototype.map.call(sec.querySelectorAll('.cm-f-wa:checked'), function (x) { return x.value; });
        if (!grupos.length || grupos.length > 20) return { erro: rot + 'escolha de 1 a 20 grupos.' };
        txt = txt.replace(/[ \t]*,?[ \t]*\{nome\}/gi, '').trim();
      } else {
        cn = []; if (q('cm-f-zap').checked) cn.push('whatsapp'); if (q('cm-f-app').checked) cn.push('app');
        if (!cn.length) return { erro: rot + 'escolha WhatsApp e/ou aviso no app.' };
      }
      if (!txt && !base.midia) return { erro: rot + 'escreva a mensagem.' };
      if (!txt && cn.indexOf('app') >= 0) return { erro: rot + 'o aviso no app precisa de texto.' };
      var dia = q('cm-f-dia').value, d = new Date(dia + 'T' + (q('cm-f-hora').value || '00:00'));
      if (!dia || isNaN(d)) return { erro: rot + 'informe o dia e a hora.' };
      if (d.getTime() < Date.now() - 60000) return { erro: rot + MSG.WHEN_INVALID };
      var nome = NOME_PUB[pub], p = { titulo: (base.titulo.slice(0, 119 - nome.length - 2) + ' · ' + nome), mensagem: txt, publico: pub, publicoRef: ref, quando: d.toISOString(), canais: cn };
      if (grupos) p.gruposWa = grupos;
      if (base.midia) p.midia = base.midia;
      var fr = q('cm-f-rep').value;
      if (fr) { var ate = q('cm-f-ate').value; if (!ate || ate < dia) return { erro: rot + 'a data final precisa ser depois do primeiro envio.' }; p.recorrencia = { freq: fr, ate: ate }; if (fr === 'weekly') p.recorrencia.dias = [d.getDay()]; }
      lista.push({ p: p, el: sec, nome: nome });
    }
    return { lista: lista };
  }
  /* COM-MULTI-1: a imagem do culto/evento entra como anexo do comunicado (passa pela mesma redução e envio) */
  function anexarDoEvento(p) {
    var pr = p.imagem ? fetch(p.imagem).then(function (r) { return r.blob(); }) :
      cliente().then(function (c) { return c.storage.from('2gather-media').download(p.imagemPath); }).then(function (r) { if (!r || r.error || !r.data) throw new Error('IMG'); return r.data; });
    pr.then(function (b) { anexarMidia(new File([b], 'imagem-do-evento.jpg', { type: b.type || 'image/jpeg' })); })
      .catch(function () { toast('Não consegui trazer a imagem do evento. Anexe pela janela.', true); });
  }
  /* COM-REC-1: repetição do comunicado (ao criar) e anexo (imagem, vídeo, PDF) */
  var DIAS_SEM = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
  var TIPO_MID = { image: 'Imagem', video: 'Vídeo', document: 'Arquivo' };
  function fmtData(iso) { var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || '')); return m ? m[3] + '/' + m[2] + '/' + m[1] : ''; }
  function descRep(r) {
    var t = r.freq === 'daily' ? 'todo dia' : r.freq === 'monthly' ? 'todo mês' : 'toda semana' + (Array.isArray(r.dias) && r.dias.length ? ' (' + r.dias.map(function (d) { return DIAS_SEM[d]; }).join(', ') + ')' : '');
    return t + (r.ate ? ' até ' + fmtData(r.ate) : '') + (r.qtd ? ' · ' + r.qtd + ' envios' : '');
  }
  function formRecorrencia(dia) {
    var f = new Date(dia + 'T12:00:00'); f.setDate(f.getDate() + 30);
    var fim = f.getFullYear() + '-' + dois(f.getMonth() + 1) + '-' + dois(f.getDate());
    return '<div style="margin-top:8px"><label class="g-label" for="atd-crep">Repetir</label><select id="atd-crep" class="g-select">' +
      '<option value="">Não repete</option><option value="daily">Todo dia</option><option value="weekly">Toda semana</option><option value="monthly">Todo mês</option></select></div>' +
      '<div id="atd-crepw" hidden>' +
      '<fieldset id="atd-cdiasw" style="border:0;padding:0;margin:8px 0 0" hidden><legend class="g-label">Nos dias</legend><div style="display:flex;gap:10px;flex-wrap:wrap">' +
      DIAS_SEM.map(function (n, i) { return '<label style="display:inline-flex;gap:4px;align-items:center"><input type="checkbox" id="atd-cdsem-' + i + '"> ' + n + '</label>'; }).join('') + '</div></fieldset>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:8px"><div><label class="g-label" for="atd-cfim" style="margin-top:8px">Até quando</label><select id="atd-cfim" class="g-select">' +
      '<option value="data">Até uma data</option><option value="qtd">Depois de quantos envios</option></select></div>' +
      '<div id="atd-cfimdw"><label class="g-label" for="atd-cate" style="margin-top:8px">Data final</label><input id="atd-cate" class="g-input" type="date" value="' + fim + '"></div>' +
      '<div id="atd-cfimqw" hidden><label class="g-label" for="atd-cqtd" style="margin-top:8px">Quantos envios (2 a 200)</label><input id="atd-cqtd" class="g-input" type="number" min="2" max="200" value="4"></div></div>' +
      '<div class="g-hint">Cada repetição vira um envio próprio na Agenda de envios (dá para pausar ou cancelar um só). Os próximos aparecem até 60 dias à frente; os demais são criados sozinhos.</div></div>';
  }
  function trocarRep() {
    var v = ($('atd-crep') || {}).value;
    $('atd-crepw').hidden = !v; $('atd-cdiasw').hidden = v !== 'weekly';
    if (v === 'weekly') {
      var algum = false; for (var i = 0; i < 7; i++) { var c = $('atd-cdsem-' + i); if (c && c.checked) algum = true; }
      if (!algum) { var d = new Date(($('atd-cdia').value || '') + 'T12:00:00'); var k = $('atd-cdsem-' + (isNaN(d) ? 0 : d.getDay())); if (k) k.checked = true; }
    }
  }
  function recorrenciaForm() {
    var v = ($('atd-crep') || {}).value; if (!v) return null;
    var r = { freq: v };
    if (v === 'weekly') { r.dias = []; for (var i = 0; i < 7; i++) { var c = $('atd-cdsem-' + i); if (c && c.checked) r.dias.push(i); } }
    if ($('atd-cfim').value === 'qtd') r.qtd = parseInt($('atd-cqtd').value, 10); else r.ate = $('atd-cate').value;
    return r;
  }
  function cliente() {
    var V = window.G2_V39 || {}, pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () { if (!V.client) throw new Error('SEM_SERVIDOR'); return V.client; });
  }
  function novoUuid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (c) { var r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3 | 8)).toString(16); });
  }
  function nomeSeguro(nome, ext) {
    var b = String(nome || 'anexo').replace(/\.[^.]*$/, '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z0-9_-]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 60);
    return (b || 'anexo') + '.' + ext;
  }
  function comprimirImagem(f) {
    return new Promise(function (ok, er) {
      var url = URL.createObjectURL(f), im = new Image(), passos = [[1600, 0.85], [1280, 0.8], [1024, 0.75], [800, 0.7]];
      function tentar(i) {
        var m = passos[i][0], k = Math.min(1, m / Math.max(im.width, im.height)), cv = document.createElement('canvas');
        cv.width = Math.max(1, Math.round(im.width * k)); cv.height = Math.max(1, Math.round(im.height * k));
        var cx = cv.getContext('2d'); cx.fillStyle = '#ffffff'; cx.fillRect(0, 0, cv.width, cv.height); cx.drawImage(im, 0, 0, cv.width, cv.height);   // ds-exception: fundo do JPEG (imagem enviada), não é interface
        cv.toBlob(function (b) {
          if (b && passaDoLimite(b.size) && i < passos.length - 1) return tentar(i + 1);
          URL.revokeObjectURL(url); b ? ok(b) : er(new Error('IMG'));
        }, 'image/jpeg', passos[i][1]);
      }
      im.onload = function () { tentar(0); };
      im.onerror = function () { URL.revokeObjectURL(url); er(new Error('IMG')); };
      im.src = url;
    });
  }
  function pintarMid() {
    var w = $('atd-cmid'); if (!w) return;
    if (S.comMidBusy && !S.comVid) { w.textContent = 'Enviando o anexo…'; return; }
    var x = S.comVid;
    if (x) {
      var tam = (Math.ceil(x.f.size / 100000) / 10).toString().replace('.', ',');
      w.innerHTML = x.rodando ? 'Compactando o vídeo… <b id="atd-vprog">0%</b> (deixe esta tela aberta) <button type="button" class="g-btn g-btn--ghost" data-at="tirarMid">Cancelar</button>'
        : esc(x.f.name || 'Vídeo') + ': ' + tam + ' MB, ' + Math.round(x.v.dur) + ' s. Passa do limite de ' + limiteMb() + ' MB.<br><button type="button" class="g-btn g-btn--primary" data-at="compactarVid">Compactar e anexar</button> <button type="button" class="g-btn g-btn--ghost" data-at="tirarMid">Tirar</button>';
      return;
    }
    var m = S.comMid;
    w.innerHTML = m ? '<span class="g-badge g-badge--lavender" style="display:inline-flex;gap:6px;align-items:center">' + esc(TIPO_MID[m.tipo] || 'Anexo') + ': ' + esc(m.nome || '') +
      ' <button type="button" aria-label="Tirar o anexo" data-at="tirarMid" style="border:0;background:none;cursor:pointer;padding:0 2px">×</button></span>' : 'Nenhum anexo.';
  }
  // extensão -> tipo do comunicado e MIME (o iPhone entrega MIME vazio; vale a extensão). Tudo que não é imagem/vídeo vai como "document".
  var EXT_MID = {
    jpg: ['image', 'image/jpeg'], jpeg: ['image', 'image/jpeg'], png: ['image', 'image/png'], webp: ['image', 'image/webp'], heic: ['image', 'image/heic'], heif: ['image', 'image/heif'], gif: ['image', 'image/gif'],
    mp4: ['video', 'video/mp4'], m4v: ['video', 'video/x-m4v'], mov: ['video', 'video/quicktime'], '3gp': ['video', 'video/3gpp'], '3g2': ['video', 'video/3gpp2'],
    avi: ['video', 'video/x-msvideo'], mkv: ['video', 'video/x-matroska'], webm: ['video', 'video/webm'], mpg: ['video', 'video/mpeg'], mpeg: ['video', 'video/mpeg'], wmv: ['video', 'video/x-ms-wmv'],
    wav: ['document', 'audio/wav'], caf: ['document', 'audio/x-caf'], flac: ['document', 'audio/flac'],
    bmp: ['image', 'image/bmp'], avif: ['image', 'image/avif'],
    mp3: ['document', 'audio/mpeg'], m4a: ['document', 'audio/x-m4a'], aac: ['document', 'audio/aac'], ogg: ['document', 'audio/ogg'], opus: ['document', 'audio/ogg'], amr: ['document', 'audio/amr'],
    pdf: ['document', 'application/pdf'], doc: ['document', 'application/msword'], docx: ['document', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
    xls: ['document', 'application/vnd.ms-excel'], xlsx: ['document', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
    ppt: ['document', 'application/vnd.ms-powerpoint'], pptx: ['document', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'], txt: ['document', 'text/plain'], csv: ['document', 'text/csv']
  };
  var MIME_EXT = { 'audio/mp4': 'm4a', 'audio/x-m4a': 'm4a', 'audio/mpeg': 'mp3', 'video/quicktime': 'mov', 'video/mp4': 'mp4', 'video/3gpp': '3gp', 'video/webm': 'webm', 'audio/wav': 'wav', 'audio/ogg': 'ogg', 'application/pdf': 'pdf' };
  // COM-REC-1D: limite por arquivo vem das Regras de envio (padrão 1 MB, o do plano da Zapster)
  function limiteMb() { return Number((S.ajustes || {}).midiaMaxMb) || 1; }
  function passaDoLimite(n) { return n > limiteMb() * 1000000; }
  function msgLimite(n) { return 'Esse arquivo tem ' + (Math.ceil(n / 100000) / 10).toString().replace('.', ',') + ' MB e o limite é ' + limiteMb() + ' MB.'; }
  function anexarMidia(f) {
    var inp = $('atd-cfile'); if (!f) return;
    var ext = (/\.([A-Za-z0-9]{2,5})$/.exec(String(f.name || '')) || [])[1]; ext = ext ? ext.toLowerCase() : '';
    var info = EXT_MID[ext];
    if (!info) { var mt = String(f.type || '').toLowerCase(), e2 = MIME_EXT[mt] || (/^image\//.test(mt) ? 'jpg' : ''); info = EXT_MID[e2]; if (info) ext = e2; }
    var limpa = function () { if (inp) inp.value = ''; };
    if (!info) { limpa(); return toast('Formato não aceito' + (ext ? ' (.' + ext + ')' : '') + '. Use imagem, vídeo, áudio, PDF, Word, Excel, PowerPoint ou TXT.', true); }
    var tipo = info[0], mime = info[1], eGif = ext === 'gif';
    if (tipo === 'video' && passaDoLimite(f.size)) { descartarVid(); return prepararVideo(f); }
    descartarVid();
    if ((tipo !== 'image' || eGif) && passaDoLimite(f.size)) { limpa(); return toast(msgLimite(f.size), true); }
    if (!igrejaId()) { limpa(); return toast(MSG.SESSAO, true); }
    var pr = tipo === 'image' && !eGif ? comprimirImagem(f).then(function (b) { return { blob: b, ext: 'jpg', type: 'image/jpeg' }; }) : Promise.resolve({ blob: f, ext: ext, type: mime });
    enviarMid(pr, f.name, tipo);
  }
  function enviarMid(pr, nomeOrig, tipo) {
    S.comMidBusy = true; pintarMid();
    pr.then(function (a) {
      if (passaDoLimite(a.blob.size)) throw new Error('LIM' + a.blob.size);
      var caminho = igrejaId() + '/' + novoUuid() + '/' + nomeSeguro(nomeOrig, a.ext);
      return cliente().then(function (c) { return c.storage.from('2gather-comunicados').upload(caminho, a.blob, { contentType: a.type, upsert: false }); }).then(function (r) {
        if (r && r.error) throw r.error;
        S.comMid = { caminho: caminho, tipo: tipo, nome: String(nomeOrig || '').slice(0, 120), novo: true };
      });
    }).catch(function (e) {
      S.comMid = S.comMidOrig && S.comMid && S.comMid.mantem ? S.comMid : null;
      var lim = /^LIM(\d+)$/.exec(String(e && e.message));
      toast(lim ? msgLimite(Number(lim[1])) : 'Não foi possível enviar o anexo. ' + (/size|too large|exceed/i.test(String(e && e.message)) ? 'Arquivo grande demais.' : (e && e.message === 'IMG' ? 'Não consegui abrir essa imagem; tente outra foto.' : 'Tente de novo.')), true);
    }).then(function () { S.comMidBusy = false; var i = $('atd-cfile'); if (i) i.value = ''; pintarMid(); });
  }
  // COM-REC-1E:início — vídeo acima do limite é compactado no próprio aparelho (MP4), antes de enviar
  function segundosMax(mb) { return Math.min(180, mb * 20); }
  function tipoGravacao() {
    if (!window.MediaRecorder || !window.HTMLCanvasElement || !HTMLCanvasElement.prototype.captureStream || !(window.AudioContext || window.webkitAudioContext)) return '';
    return ['video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'video/mp4'].filter(function (t) { return MediaRecorder.isTypeSupported(t); })[0] || '';
  }
  function abrirVideo(f) {
    return new Promise(function (ok, er) {
      var el = document.createElement('video'), url = URL.createObjectURL(f), t = setTimeout(falha, 15000);
      function falha() { clearTimeout(t); URL.revokeObjectURL(url); er(new Error('VID')); }
      el.preload = 'auto'; el.playsInline = true; el.setAttribute('playsinline', '');
      el.onloadedmetadata = function () {
        if (!el.videoWidth || !isFinite(el.duration) || el.duration <= 0) return falha();
        clearTimeout(t); ok({ el: el, url: url, dur: el.duration });
      };
      el.onerror = falha; el.src = url;
    });
  }
  // Precisa ser chamada dentro do toque no botão (o iPhone só toca vídeo com som a partir de um toque).
  function gravarVideo(v, limite, fator, cancelado, progresso) {
    var el = v.el;
    if (!v.ctx) { v.ctx = new (window.AudioContext || window.webkitAudioContext)(); v.dest = v.ctx.createMediaStreamDestination(); v.ctx.createMediaElementSource(el).connect(v.dest); }
    if (v.ctx.state !== 'running') v.ctx.resume();
    var audio = 48000, video = Math.max(80000, Math.min(2500000, (limite * 8 * 0.85 * fator) / v.dur - audio));
    var lado = video < 500000 ? 640 : (video < 1000000 ? 854 : 1280), k = Math.min(1, lado / Math.max(el.videoWidth, el.videoHeight));
    var cv = document.createElement('canvas'); cv.width = Math.max(2, Math.round(el.videoWidth * k / 2) * 2); cv.height = Math.max(2, Math.round(el.videoHeight * k / 2) * 2);
    var cx = cv.getContext('2d'), fluxo = cv.captureStream(24);
    v.dest.stream.getAudioTracks().forEach(function (a) { fluxo.addTrack(a); });
    var rec = new MediaRecorder(fluxo, { mimeType: tipoGravacao(), videoBitsPerSecond: Math.round(video), audioBitsPerSecond: audio });
    return new Promise(function (ok, er) {
      var partes = [], quadro = null, guarda = null, fim = false;
      function encerrar(erro) {
        if (fim) return; fim = true; clearInterval(quadro); clearTimeout(guarda); document.removeEventListener('visibilitychange', escondeu); el.onended = null; el.pause();
        rec.onstop = function () { fluxo.getVideoTracks().forEach(function (t) { t.stop(); }); erro ? er(new Error(erro)) : ok(new Blob(partes, { type: 'video/mp4' })); };
        if (rec.state === 'inactive') rec.onstop(); else rec.stop();
      }
      function escondeu() { if (document.hidden) encerrar('OCULTO'); }
      function desenhar() {
        if (cancelado()) return encerrar('CANCELADO');
        cx.drawImage(el, 0, 0, cv.width, cv.height); progresso(Math.min(99, Math.round(el.currentTime / v.dur * 100)));
      }
      rec.ondataavailable = function (e) { if (e.data && e.data.size) partes.push(e.data); };
      rec.onerror = function () { encerrar('VID'); };
      document.addEventListener('visibilitychange', escondeu);
      el.onended = function () { encerrar(); };
      guarda = setTimeout(function () { encerrar('VID'); }, (v.dur * 2 + 15) * 1000);
      el.currentTime = 0;
      el.play().then(function () { if (fim) return; desenhar(); rec.start(1000); quadro = setInterval(desenhar, 1000 / 24); }, function () { encerrar('TOQUE'); });
    });
  }
  // COM-REC-1E:fim
  function descartarVid() {
    var x = S.comVid; S.comVid = null;
    if (!x) return;
    if (x.rodando) S.comMidBusy = false;
    x.v.el.pause(); URL.revokeObjectURL(x.v.url); if (x.v.ctx) x.v.ctx.close();
  }
  function prepararVideo(f) {
    var limpa = function () { var i = $('atd-cfile'); if (i) i.value = ''; };
    if (!tipoGravacao()) { limpa(); return toast(msgLimite(f.size) + ' Este aparelho não consegue compactar o vídeo.', true); }
    S.comMidBusy = true; pintarMid();
    var campo = $('atd-cmid');
    abrirVideo(f).then(function (v) {
      S.comMidBusy = false; limpa();
      if ($('atd-cmid') !== campo) return URL.revokeObjectURL(v.url);
      var max = segundosMax(limiteMb());
      if (v.dur > max + 0.5) { URL.revokeObjectURL(v.url); pintarMid(); return toast('Vídeo de ' + Math.round(v.dur) + ' s é longo demais para ' + limiteMb() + ' MB. Corte para até ' + max + ' s.', true); }
      S.comVid = { v: v, f: f, fator: 1, rodando: false }; pintarMid();
    }, function () { S.comMidBusy = false; limpa(); pintarMid(); toast(msgLimite(f.size) + ' Não consegui abrir este vídeo para compactar.', true); });
  }
  function compactarVid() {
    var x = S.comVid; if (!x || x.rodando) return;
    var campo = $('atd-cmid'), limite = limiteMb() * 1000000;
    x.rodando = true; S.comMidBusy = true; pintarMid();
    var cancelado = function () { return S.comVid !== x || $('atd-cmid') !== campo; };
    var p;
    try { p = gravarVideo(x.v, limite, x.fator, cancelado, function (n) { var t = $('atd-vprog'); if (t) t.textContent = n + '%'; }); }
    catch (e) { p = Promise.reject(e); }
    p.then(function (b) {
      if (cancelado()) return;
      if (b.size < 10000) throw new Error('VID');
      if (b.size > limite) { x.fator *= 0.7; x.rodando = false; S.comMidBusy = false; pintarMid(); return toast('Ainda ficou grande. Toque em Compactar de novo para reduzir mais.', true); }
      var nome = x.f.name; descartarVid(); enviarMid(Promise.resolve({ blob: b, ext: 'mp4', type: 'video/mp4' }), nome, 'video');
    }).catch(function (e) {
      if (S.comVid !== x) return;
      x.rodando = false; S.comMidBusy = false; pintarMid();
      toast(e && e.message === 'OCULTO' ? 'A compactação parou porque a tela saiu da frente. Deixe aberta e toque de novo.' : (e && e.message === 'TOQUE' ? 'Toque em Compactar novamente.' : 'Não consegui compactar este vídeo. Envie um menor.'), true);
    });
  }
  function pintarPes() {
    var w = $('atd-cpsel'); if (!w) return;
    w.innerHTML = S.comPes.length ? S.comPes.map(function (x) {
      return '<span class="g-badge g-badge--lavender" style="display:inline-flex;gap:4px;align-items:center">' + esc(x.nome) +
        ' <button type="button" aria-label="Tirar ' + esc(x.nome) + '" data-at="tirarPesCom" data-v="' + esc(x.id) + '" style="border:0;background:none;cursor:pointer;padding:0 2px">×</button></span>';
    }).join('') + '<span class="g-hint" style="width:100%">' + S.comPes.length + ' pessoa(s) ' + (($('atd-cpub') || {}).value === 'people' ? 'escolhida(s)' : 'além do público') + '</span>' : '<span class="g-hint">Nenhuma pessoa escolhida ainda.</span>';
  }
  function buscarPesCom(q) {
    var res = $('atd-cpres'); if (!res) return;
    q = String(q || '').trim().toLowerCase(); if (q.length < 2) { res.innerHTML = ''; return; }
    var g = G(), l = []; try { l = (g && g.pessoas && g.pessoas()) || []; } catch (e) { l = []; }
    var ja = {}; S.comPes.forEach(function (x) { ja[x.id] = 1; });
    var achou = l.filter(function (p) { return p && p.id && !ja[p.id] && String(p.nome || '').toLowerCase().indexOf(q) >= 0; }).slice(0, 8);
    res.innerHTML = achou.length ? achou.map(function (p) {
      return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="addPesCom" data-v="' + esc(p.id) + '" data-nome="' + esc(p.nome) + '">' +
        '<span class="g-list__body"><span class="g-list__title">' + esc(p.nome) + '</span></span></button>';
    }).join('') : '<div class="g-hint">Ninguém com esse nome na lista carregada.</div>';
  }
  /* WA_GRUPOS_2: comunicado a grupos do WhatsApp (só envio). Lista os grupos liberados. */
  function opcoesWaGrupos(c) {
    var l = ((S.waGrupos && S.waGrupos.grupos) || []).filter(function (g) { return g.status === 'active'; }), ja = {};
    ((c && c.gruposWa) || []).forEach(function (g) { ja[g.id] = 1; });
    return '<fieldset style="border:0;padding:0;margin:8px 0 0"><legend class="g-label">Grupos liberados (até 20)</legend>' +
      (l.length ? l.map(function (g) {
        return '<label class="g-check" style="display:flex;gap:6px;align-items:center;margin-top:4px"><input type="checkbox" name="atd-cwa" value="' + esc(g.id) + '"' + (ja[g.id] ? ' checked' : '') + '> ' +
          esc(g.nome || 'Grupo sem nome') + (g.total != null ? ' · ' + esc(g.total) + ' participantes' : '') + (g.avisos ? ' · só admins enviam' : '') + '</label>';
      }).join('') : '<div class="g-hint">Nenhum grupo liberado. Libere em Mensagens › Grupos do WhatsApp.</div>') +
      '<div class="g-hint" style="margin-top:6px">Vai só pelo WhatsApp: a mensagem e o anexo, sem nome e sem “responda SAIR”. Se só admins enviam, o número da igreja precisa ser admin do grupo.</div></fieldset>';
  }
  function publicoForm() {
    var pub = $('atd-cpub').value;
    if (pub === 'wa_group') return { publico: pub, publicoRef: null, pessoas: null,
      gruposWa: Array.prototype.map.call(document.querySelectorAll('input[name="atd-cwa"]:checked'), function (x) { return x.value; }) };
    var ref = pub === 'gc' ? $('atd-cgc').value : pub === 'ministry' ? $('atd-cmin').value : pub === 'group' ? $('atd-cgrp').value : null;
    return { publico: pub, publicoRef: ref, pessoas: pub === 'people' || S.comPes.length ? S.comPes.map(function (x) { return x.id; }) : null };
  }
  function trocarPublico() {
    var pub = $('atd-cpub').value;
    $('atd-cgcw').hidden = pub !== 'gc'; $('atd-cminw').hidden = pub !== 'ministry'; $('atd-cpesw').hidden = !(pub === 'people' || S.comPes.length); $('atd-cpgw').hidden = pub !== 'people'; $('atd-cmais').hidden = pub === 'people'; pintarPes(); $('atd-cgrpw').hidden = pub !== 'group';
    var wa = pub === 'wa_group', app = $('atd-ccan-app'), zap = $('atd-ccan-whatsapp'), msg = $('atd-cmsg');
    $('atd-cwaw').hidden = !wa; $('atd-calc').hidden = wa;
    if (app) { app.disabled = wa; if (wa) app.checked = false; }
    if (zap) { zap.disabled = wa; if (wa) zap.checked = true; }
    if (wa) { $('atd-cpesw').hidden = true; $('atd-cmais').hidden = true; if (msg && msg.value === 'Olá, {nome}! ') msg.value = ''; }
    var pv = $('atd-cprev'); if (pv) pv.innerHTML = '';
  }
  function previaCom() {
    var f = publicoForm(), pv = $('atd-cprev');
    if ((f.publico === 'gc' || f.publico === 'ministry' || f.publico === 'group') && !uuid(f.publicoRef)) return toast(f.publico === 'gc' ? 'Escolha o GC.' : f.publico === 'group' ? 'Escolha o grupo de envio.' : 'Escolha o ministério.', true);
    if (f.publico === 'people' && !f.pessoas.length) return toast('Escolha pelo menos uma pessoa.', true);
    pv.textContent = 'Calculando…';
    var pp = { p_church_id: S.igreja, p_audience: f.publico, p_ref: f.publicoRef }; if (f.pessoas) pp.p_people = f.pessoas;
    rpc('atend_broadcast_preview', pp).then(function (r) {
      r = r || {};
      var cn = canaisForm(), zap = cn.indexOf('whatsapp') >= 0, app = cn.indexOf('app') >= 0;
      pv.innerHTML = (app ? '🔔 <b>' + esc(r.comApp != null ? r.comApp : '?') + '</b> de ' + esc(r.pessoas || 0) + ' pessoas têm o app e recebem o aviso.' + (zap ? '<br>' : '') : '') + (!zap ? '' : 'WhatsApp: ') +
        (!zap ? '' : '<b>' + esc(r.alcancaveis || 0) + '</b> de ' + esc(r.pessoas || 0) + ' pessoas vão receber. Ficam de fora: ' + esc(r.semTelefone || 0) + ' sem WhatsApp no cadastro, ' +
        esc(r.semPermissao || 0) + ' sem permissão de contato, ' + esc(r.recusaram || 0) + ' que responderam SAIR.' +
        (r.limiteDiario ? ' Com o limite de ' + esc(r.limiteDiario) + ' mensagens automáticas por dia, leva cerca de ' + esc(r.dias || 0) + ' dia(s) (se não houver outros envios automáticos).' : ' Ainda não há número conectado.'));
    }, function (e) { pv.textContent = ''; toast(traduz(e), true); });
  }
  function salvarCom() {
    var f = publicoForm(), tit = $('atd-ctit').value.trim(), msg = $('atd-cmsg').value.trim(), dia = $('atd-cdia').value, hora = $('atd-chora').value;
    if (S.comVid) return toast(S.comVid.rodando ? 'Aguarde a compactação terminar.' : 'Toque em Compactar e anexar, ou tire o vídeo.', true);
    if (S.comMidBusy) return toast('Aguarde o anexo terminar de enviar.', true);
    if (!tit || (!msg && !S.comMid && !(S.comEv && S.comEv.temImg))) return toast('Preencha o título e a mensagem (ou anexe uma mídia).', true);
    var cn = canaisForm(); if (!cn.length) return toast(MSG.CHANNELS_INVALID, true);
    if (!msg && cn.indexOf('app') >= 0) return toast('O aviso no app precisa de texto. Escreva a mensagem ou desmarque o aviso no app.', true);
    if ((f.publico === 'gc' || f.publico === 'ministry' || f.publico === 'group') && !uuid(f.publicoRef)) return toast(f.publico === 'gc' ? 'Escolha o GC.' : f.publico === 'group' ? 'Escolha o grupo de envio.' : 'Escolha o ministério.', true);
    if (f.publico === 'people' && !f.pessoas.length) return toast('Escolha pelo menos uma pessoa.', true);
    if (f.publico === 'wa_group') {
      if (!f.gruposWa.length || f.gruposWa.length > 20) return toast('Escolha de 1 a 20 grupos.', true);
      if (/\{nome\}/i.test(msg)) return toast('Mensagem para grupo não aceita {nome}.', true);
    }
    var d = new Date(dia + 'T' + (hora || '00:00'));
    if (!dia || isNaN(d)) return toast('Informe o dia e a hora.', true);
    if (d.getTime() < Date.now() - 60000) return toast(MSG.WHEN_INVALID, true);
    var p = { titulo: tit, mensagem: msg, publico: f.publico, publicoRef: f.publicoRef, quando: d.toISOString(), canais: cn };
    if (f.pessoas) p.pessoas = f.pessoas;
    if (f.gruposWa) p.gruposWa = f.gruposWa;
    if (S.comEd) p.id = S.comEd;
    else if (S.comEv && S.comEv.programado) p.id = S.comEv.programado;   // só para a conta do volume do dia
    if (S.comMid && S.comMid.novo) p.midia = { caminho: S.comMid.caminho, tipo: S.comMid.tipo, nome: S.comMid.nome };
    else if (!S.comMid && S.comMidOrig) p.midia = null;   // tirou o anexo que já existia (ausente = mantém)
    if (!S.comEd && !S.comEv) {
      var rc = recorrenciaForm();
      if (rc) {
        if (rc.qtd != null && !(rc.qtd >= 2 && rc.qtd <= 200)) return toast('A quantidade de envios vai de 2 a 200.', true);
        if (rc.ate != null && (!rc.ate || rc.ate < dia)) return toast('A data final precisa ser depois do primeiro envio.', true);
        if (rc.freq === 'weekly' && !rc.dias.length) return toast('Marque pelo menos um dia da semana.', true);
        p.recorrencia = rc;
      }
    }
    var resp = window.__gComResp ? window.__gComResp.coletar() : null;   // COM-RESP-1
    if (resp && resp.erro) return toast(resp.erro, true);
    if (resp && resp.p && resp.p.ativo && p.publico === 'wa_group') return toast('Grupo do WhatsApp não tem resposta individual. Desmarque o pedido de resposta.', true);
    var extras = coletarFormas(p, msg);
    if (extras.erro) return toast(extras.erro, true);
    conferirVolume([p].concat(extras.lista.map(function (x) { return x.p; })), function () {
      var b = document.querySelector('[data-at="salvarCom"]'); if (b) b.disabled = true;
      if (S.comEv) return salvarEvento(p, b);
      rpc('atend_broadcast_save', { p_church_id: S.igreja, p: p }).then(function (salvo) {
        if (!resp) return outras();
        return window.__gComResp.salvar(S.igreja, salvo.id, resp.p).then(outras, function (e) {
          // o comunicado já existe: salvar de novo passa a editar este mesmo envio
          S.comEd = salvo.id; if (b) b.disabled = false;
          toast('Comunicado agendado, mas o pedido de resposta não foi gravado: ' + window.__gComResp.erro(e) + ' Corrija e toque em Salvar.', true);
          return carregarComs().then(pintarComs);
        });
      /* COM-MULTI-1: cada forma vira um comunicado próprio; se uma falhar, o que já foi agendado sai da janela */
      function outras() {
        var fila = extras.lista.slice(), feitas = 1;
        function prox() {
          var x = fila.shift(); if (!x) return pronto(feitas);
          return rpc('atend_broadcast_save', { p_church_id: S.igreja, p: x.p }).then(function () { feitas++; x.el.remove(); return prox(); }, function (e) {
            S.comEd = salvo.id; if (b) { b.disabled = false; b.textContent = 'Agendar o que falta'; }
            var add = document.querySelector('.cm-add'); if (add) add.hidden = true;
            toast(feitas + ' envio(s) agendado(s). Falhou "' + x.nome + '": ' + traduz(e) + ' Corrija e toque em Agendar o que falta.', true);
            return carregarComs().then(pintarComs);
          });
        }
        return prox();
      }
      function pronto(qtd) {
        var fim = qtd > 1 ? qtd + ' envios agendados ✓' : S.comEd ? 'Comunicado salvo ✓' : (p.recorrencia ? 'Comunicado agendado com repetição ✓' : 'Comunicado agendado ✓'), antigo = S.comTrocar;
        S.comTrocar = null; fecharModal(); S.comSub = 'prog';
        var troca = !antigo ? Promise.resolve() : rpc('atend_broadcast_cancel', { p_church_id: S.igreja, p_id: antigo, p_reason: 'Replanejado para ' + dataHora(p.quando) });
        return troca.then(function () { toast(fim); }, function (e) { toast('O novo envio foi agendado, mas o antigo (pausado) não foi cancelado: ' + traduz(e) + ' Cancele pelo cartão.', true); })
          .then(carregarComs).then(pintarComs);
      }
      }, function (e) {
        if (b) b.disabled = false;
        var t = String((e && (e.message || e.code)) || '');
        toast(/REQUIRED_FIELD/.test(t) ? 'Preencha o título e a mensagem (ou anexe uma mídia).' : /TEXT_INVALID/.test(t) ? 'Mensagem até 1.000 caracteres e título até 120.' : traduz(e), true);
      });
    });
  }

  /* COM-UX-1: mensagem de culto/evento escrita aqui, gravada no mesmo lugar da tela do evento (mantém a ligação e a imagem) */
  function salvarEvento(p, b) {
    var ev = S.comEv, q = { origem: ev.origem, id: ev.id, texto: p.mensagem, publico: p.publico, publicoRef: p.publicoRef, pessoas: p.pessoas || null, canais: p.canais, programar: true, quando: p.quando };
    rpc('event_message_save', { p_church_id: S.igreja, p: q }).then(function (r) {
      var g = G(); if (g && g.evMsgAtualizar && r && r.mensagem) g.evMsgAtualizar(ev.origem, ev.id, r.mensagem);
      fecharModal(); S.comSub = 'prog';
      toast(r && r.acao === 'enviando' ? 'Texto guardado no evento, mas o envio que está em andamento não muda.' : 'Envio programado ✓');
      return carregarComs().then(pintarComs);
    }, function (e) {
      if (b) b.disabled = false;
      var t = String((e && (e.message || e.code)) || '');
      toast(/REQUIRED_FIELD/.test(t) ? 'Escreva a mensagem ou coloque uma imagem no evento.' : /WHEN_INVALID/.test(t) ? MSG.WHEN_INVALID : negado(e) ? 'Você não tem permissão para cultos e eventos.' : traduz(e), true);
    });
  }

  /* ── Grupos de envio (GRUPOS_1) ──
     Dois tipos: por nível na igreja (o do usuário; quem não tem usuário, o nível marcado na pessoa; "Sem nível") — recalculado na hora do
     envio — e pessoas escolhidas (1 a 500). Nada é apagado: o grupo é inativado com motivo e fica no histórico. */
  function carregarGrupos() {
    return rpc('msg_groups_list', { p_church_id: S.igreja, p_inativos: !!S.grpInativos }).then(function (r) {
      S.grupos = r && Array.isArray(r.grupos) ? r : { grupos: [], niveis: [] };
    }, function (e) { S.grupos = { _erro: semFuncao(e) ? 'Os grupos de envio precisam da atualização GRUPOS_1 no servidor.' : traduz(e), grupos: [], niveis: [] }; });
  }
  function nomeNivel(c) {
    var n = ((S.grupos && S.grupos.niveis) || []).filter(function (x) { return x.codigo === c; })[0];
    return n ? n.nome : c;
  }
  function descGrupo(g) {
    if (g.tipo === 'pessoas') return (g.pessoas || []).length + ' pessoa(s) escolhida(s)';
    return 'Nível: ' + (g.niveis || []).map(nomeNivel).join(', ') + (g.incluirVisitantes ? ' · com visitantes' : '');
  }
  function opcoesGrupo(sel) {
    var l = ((S.grupos && S.grupos.grupos) || []).filter(function (g) { return g.status === 'active'; });
    if (sel && !l.some(function (g) { return g.id === sel; })) l = [{ id: sel, nome: 'Grupo escolhido (inativo ou fora da lista)', qtd: 0 }].concat(l);
    return '<option value="">' + (l.length ? 'Escolha…' : 'Nenhum grupo criado ainda') + '</option>' + l.map(function (g) {
      return '<option value="' + esc(g.id) + '"' + (g.id === sel ? ' selected' : '') + '>' + esc(g.nome) + ' (' + esc(g.qtd || 0) + ' pessoa' + (+g.qtd === 1 ? '' : 's') + ')</option>';
    }).join('');
  }
  function pintarGrupos() {
    if (S.aba !== 'grupos') return;
    var G0 = S.grupos || { grupos: [] };
    if (G0._erro) return corpo('<div class="g-empty">' + esc(G0._erro) + '</div>');
    var l = G0.grupos || [];
    corpo('<div class="g-card"><div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
      '<div><h2 class="g-h2" style="margin:0">Grupos de envio</h2><p class="g-hint" style="margin:4px 0 0">Monte o público uma vez e use nos comunicados e nas mensagens de cultos e eventos.</p></div>' +
      '<button type="button" class="g-btn g-btn--primary" data-at="novoGrupo">Novo grupo</button></div>' +
      '<label class="g-check" style="display:flex;gap:6px;align-items:center;margin-top:10px"><input type="checkbox" id="atd-ginat"' + (S.grpInativos ? ' checked' : '') + '> Mostrar inativos</label></div>' +
      (l.length ? '<div class="g-list" style="margin-top:12px">' + l.map(function (g) {
        var ativo = g.status === 'active';
        return '<div class="g-card" style="margin-top:8px' + (ativo ? '' : ';opacity:.7') + '"><div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:flex-start">' +
          '<div><b>' + esc(g.nome) + '</b> <span class="g-badge g-badge--' + (g.tipo === 'pessoas' ? 'lavender' : 'success') + '">' + (g.tipo === 'pessoas' ? 'Pessoas escolhidas' : 'Por nível') + '</span>' +
          (ativo ? '' : ' <span class="g-badge g-badge--neutral">Inativo</span>') +
          '<p class="g-hint" style="margin:4px 0">' + esc(descGrupo(g)) + '</p>' +
          '<p style="margin:0"><b>' + esc(g.qtd || 0) + '</b> pessoa' + (+g.qtd === 1 ? '' : 's') + ' hoje</p>' +
          (ativo ? '' : '<p class="g-hint" style="margin:4px 0 0">Inativado' + (g.inativadoEm ? ' em ' + esc(dataHora(g.inativadoEm)) : '') + (g.motivo ? ': ' + esc(g.motivo) : '') + '</p>') + '</div>' +
          (ativo ? '<div class="g-actions"><button type="button" class="g-btn g-btn--ghost" data-at="editarGrupo" data-v="' + esc(g.id) + '">Editar</button>' +
            '<button type="button" class="g-btn g-btn--ghost" data-at="inativarGrupo" data-v="' + esc(g.id) + '">Inativar</button></div>' : '') +
          '</div></div>';
      }).join('') + '</div>' : '<div class="g-empty" style="margin-top:12px">Nenhum grupo de envio' + (S.grpInativos ? '' : ' ativo') + ' ainda.</div>'));
  }

  /* ── Grupos do WhatsApp (WA_GRUPOS_1): grupos reais do número da igreja, só para enviar comunicados. Liberar passa pela Edge
     (lê a lista na Zapster); inativar/reativar são RPCs com motivo. Só Master/Pastor agem (podeLiberar vem do banco). ── */
  function carregarWaGrupos() {
    return rpc('atend_wa_groups_list', { p_church_id: S.igreja, p_inativos: !!S.waInativos }).then(function (r) {
      S.waGrupos = r && Array.isArray(r.grupos) ? r : { grupos: [], podeLiberar: false };
    }, function (e) { S.waGrupos = { _erro: semFuncao(e) ? 'Os grupos do WhatsApp precisam da atualização WA_GRUPOS_1 no servidor.' : traduz(e), grupos: [], podeLiberar: false }; });
  }
  function pintarWaGrupos() {
    if (S.aba !== 'wagrupos') return;
    var W = S.waGrupos || { grupos: [] };
    if (W._erro) return corpo('<div class="g-empty">' + esc(W._erro) + '</div>');
    var l = W.grupos || [], pode = !!W.podeLiberar;
    corpo('<div class="g-card"><div class="g-card__body"><div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
      '<div><h2 class="g-h2" style="margin:0">Grupos do WhatsApp</h2>' +
      '<p class="g-hint" style="margin:4px 0 0">Os grupos servem só para enviar comunicados. O 2Gather não lê as mensagens dos grupos.</p></div>' +
      (pode ? '<button type="button" class="g-btn g-btn--primary" data-at="waBuscar">Buscar grupos do WhatsApp</button>' : '') + '</div>' +
      (pode ? '' : '<p class="g-hint" style="margin:8px 0 0">Só o Master e o Pastor liberam, inativam ou reativam grupos.</p>') +
      '<label class="g-check" style="display:flex;gap:6px;align-items:center;margin-top:10px"><input type="checkbox" id="atd-wginat"' + (S.waInativos ? ' checked' : '') + '> Mostrar inativos</label></div></div>' +
      (l.length ? '<div class="g-list" style="margin-top:12px">' + l.map(function (g) {
        var ativo = g.status === 'active';
        return '<div class="g-card" style="margin-top:8px' + (ativo ? '' : ';opacity:.7') + '"><div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:flex-start">' +
          '<div><b>' + esc(g.nome || 'Grupo sem nome') + '</b> ' + badge(ativo ? 'Ativo' : 'Inativo', ativo ? 'success' : 'neutral') +
          (g.avisos ? ' ' + badge('Só admins enviam', 'warning') : '') +
          '<p style="margin:4px 0 0"><b>' + esc(g.total == null ? '—' : g.total) + '</b> participante' + (+g.total === 1 ? '' : 's') + '</p>' +
          (ativo ? '' : '<p class="g-hint" style="margin:4px 0 0">Inativado' + (g.motivo ? ': ' + esc(g.motivo) : '') + '</p>') + '</div>' +
          (pode ? '<div class="g-actions"><button type="button" class="g-btn g-btn--ghost" data-at="' + (ativo ? 'waInativar' : 'waReativar') + '" data-v="' + esc(g.id) + '">' + (ativo ? 'Inativar' : 'Reativar') + '</button></div>' : '') +
          '</div></div>';
      }).join('') + '</div>' : '<div class="g-empty" style="margin-top:12px">Nenhum grupo do WhatsApp ' + (S.waInativos ? '' : 'liberado ') + 'ainda.' + (pode ? ' Toque em "Buscar grupos do WhatsApp".' : '') + '</div>'));
  }
  function waGrupoPorId(v) { return ((S.waGrupos && S.waGrupos.grupos) || []).filter(function (x) { return x.id === v; })[0]; }
  function waMudar(acao, t) {
    var m = motivo(); if (!m) return;
    t.disabled = true;
    rpc(acao === 'in' ? 'atend_wa_group_inactivate' : 'atend_wa_group_reactivate', { p_church_id: S.igreja, p_id: S.waAlvo, p_reason: m }).then(function () {
      fecharModal(); toast(acao === 'in' ? 'Grupo inativado ✓' : 'Grupo reativado ✓'); return carregarWaGrupos().then(pintarWaGrupos);
    }, function (e) { t.disabled = false; toast(traduz(e), true); });
  }
  function formGrupo(g) {
    var niv = (S.grupos && S.grupos.niveis) || [], tipo = g ? g.tipo : 'niveis', marc = {};
    (g && g.niveis || []).forEach(function (c) { marc[c] = 1; });
    S.grpEd = g ? g.id : null;
    S.grpPes = g && Array.isArray(g.pessoas) ? g.pessoas.map(function (x) { return { id: x.id, nome: x.nome }; }) : [];
    modal('<h2 class="g-h2">' + (g ? 'Editar grupo de envio' : 'Novo grupo de envio') + '</h2>' +
      '<label class="g-label" for="atd-gnome" style="margin-top:8px">Nome do grupo</label><input id="atd-gnome" class="g-input" maxlength="80" value="' + esc(g ? g.nome : '') + '" placeholder="Ex.: Líderes e supervisores">' +
      '<label class="g-label" for="atd-gtipo" style="margin-top:8px">Como montar</label><select id="atd-gtipo" class="g-select">' +
      '<option value="niveis"' + (tipo === 'niveis' ? ' selected' : '') + '>Pelo nível na igreja</option><option value="pessoas"' + (tipo === 'pessoas' ? ' selected' : '') + '>Escolher as pessoas</option></select>' +
      '<div id="atd-gnivw"' + (tipo === 'niveis' ? '' : ' hidden') + ' style="margin-top:8px"><div class="g-label">Níveis</div>' +
      niv.map(function (n) {
        return '<label class="g-check" style="display:flex;gap:6px;align-items:center;margin:4px 0"><input type="checkbox" data-atd-gniv="' + esc(n.codigo) + '"' + (marc[n.codigo] ? ' checked' : '') + '> ' + esc(n.nome) + '</label>';
      }).join('') +
      '<label class="g-check" style="display:flex;gap:6px;align-items:center;margin:8px 0 0"><input type="checkbox" id="atd-gvis"' + (g && g.incluirVisitantes ? ' checked' : '') + '> Incluir visitantes</label>' +
      '<div class="g-hint">Nível do usuário no app; quem não tem usuário entra pelo nível marcado no cadastro. Recalculado na hora de cada envio.</div></div>' +
      '<div id="atd-gpesw"' + (tipo === 'pessoas' ? '' : ' hidden') + '><label class="g-label" for="atd-gpq" style="margin-top:8px">Buscar pessoa pelo nome</label>' +
      '<input id="atd-gpq" class="g-input" autocomplete="off" data-atd-gbusca="1"><div id="atd-gpres" class="g-list" style="margin-top:6px"></div>' +
      '<div id="atd-gpsel" style="display:flex;flex-wrap:wrap;gap:6px;margin-top:8px"></div></div>' +
      '<div id="atd-gprev" class="g-hint" style="margin-top:8px"></div>' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="previaGrupo">Ver quem entra</button>' +
      '<button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-at="salvarGrupo">Salvar</button></div>');
    pintarGrpPes();
  }
  function pintarGrpPes() {
    var w = $('atd-gpsel'); if (!w) return;
    w.innerHTML = S.grpPes.length ? S.grpPes.map(function (x) {
      return '<span class="g-badge g-badge--lavender" style="display:inline-flex;gap:4px;align-items:center">' + esc(x.nome) +
        ' <button type="button" aria-label="Tirar ' + esc(x.nome) + '" data-at="tirarPesGrp" data-v="' + esc(x.id) + '" style="border:0;background:none;cursor:pointer;padding:0 2px">×</button></span>';
    }).join('') + '<span class="g-hint" style="width:100%">' + S.grpPes.length + ' pessoa(s) escolhida(s)</span>' : '<span class="g-hint">Nenhuma pessoa escolhida ainda.</span>';
  }
  function buscarPesGrp(q) {
    var res = $('atd-gpres'); if (!res) return;
    q = String(q || '').trim().toLowerCase(); if (q.length < 2) { res.innerHTML = ''; return; }
    var g = G(), l = []; try { l = (g && g.pessoas && g.pessoas()) || []; } catch (e) { l = []; }
    var ja = {}; S.grpPes.forEach(function (x) { ja[x.id] = 1; });
    var achou = l.filter(function (p) { return p && p.id && !ja[p.id] && String(p.nome || '').toLowerCase().indexOf(q) >= 0; }).slice(0, 8);
    res.innerHTML = achou.length ? achou.map(function (p) {
      return '<button type="button" class="g-list__item" style="width:100%;text-align:left;background:none;border:0;cursor:pointer" data-at="addPesGrp" data-v="' + esc(p.id) + '" data-nome="' + esc(p.nome) + '">' +
        '<span class="g-list__body"><span class="g-list__title">' + esc(p.nome) + '</span></span></button>';
    }).join('') : '<div class="g-hint">Ninguém com esse nome na lista carregada.</div>';
  }
  function grupoForm() {
    var tipo = $('atd-gtipo').value, p = { nome: $('atd-gnome').value.trim(), tipo: tipo };
    if (tipo === 'niveis') {
      p.niveis = Array.prototype.map.call(document.querySelectorAll('[data-atd-gniv]:checked'), function (x) { return x.getAttribute('data-atd-gniv'); });
      p.incluirVisitantes = !!($('atd-gvis') && $('atd-gvis').checked);
    } else p.pessoas = S.grpPes.map(function (x) { return x.id; });
    return p;
  }
  function grupoValido(p, comNome) {
    if (comNome && !p.nome) { toast('Dê um nome ao grupo.', true); return false; }
    if (p.tipo === 'niveis' && !p.niveis.length) { toast('Marque pelo menos um nível.', true); return false; }
    if (p.tipo === 'pessoas' && !p.pessoas.length) { toast('Escolha pelo menos uma pessoa.', true); return false; }
    return true;
  }
  function limparPrevGrp() { var pv = $('atd-gprev'); if (pv) pv.innerHTML = ''; }
  function previaGrupo() {
    var p = grupoForm(), pv = $('atd-gprev'); if (!grupoValido(p, false)) return;
    pv.textContent = 'Calculando…';
    rpc('msg_group_preview', { p_church_id: S.igreja, p: p }).then(function (r) {
      r = r || {}; var n = r.nomes || [];
      pv.innerHTML = '<b>' + esc(r.pessoas || 0) + '</b> pessoa(s) no grupo hoje, ' + esc(r.comWhatsApp || 0) + ' com WhatsApp no cadastro.' +
        (n.length ? '<br>' + n.map(esc).join(', ') + (+r.pessoas > n.length ? '…' : '') : '');
    }, function (e) { pv.textContent = ''; toast(traduz(e), true); });
  }
  function salvarGrupo(t) {
    var p = grupoForm(); if (!grupoValido(p, true)) return;
    if (S.grpEd) p.id = S.grpEd;
    t.disabled = true;
    rpc('msg_group_save', { p_church_id: S.igreja, p: p }).then(function (g) {
      fecharModal(); toast((S.grpEd ? 'Grupo salvo ✓ ' : 'Grupo criado ✓ ') + ((g && g.qtd) || 0) + ' pessoa(s)'); S.grpEd = null;
      return carregarGrupos().then(pintarGrupos);
    }, function (e) { t.disabled = false; toast(traduz(e), true); });
  }

  /* ── Ajustes ── */
  function campo(id, rot, val, tipo, extra, dica) {
    return '<div><label class="g-label" for="' + id + '">' + rot + '</label><input id="' + id + '" class="g-input" type="' + (tipo || 'number') + '" value="' + esc(val) + '"' + (extra || '') + '>' + (dica ? '<div class="g-hint">' + dica + '</div>' : '') + '</div>';
  }
  function pintarAjustes() {
    if (S.aba !== 'ajustes') return;
    var a = S.ajustes || {}, k = S.canal || {}, u = a.uso || {};
    if (a._erro) return corpo('<div class="g-alert g-alert--danger">' + esc(a._erro) + '</div>');
    var semFranquia = !(+a.franquiaUsd > 0);
    corpo('<div class="g-card" style="margin-bottom:12px"><div class="g-card__body"><h3 class="g-card__title">Inteligência artificial</h3>' +
      '<label class="g-check" style="margin-top:8px"><input type="checkbox" id="atd-sia"' + (a.iaLigada ? ' checked' : '') + '> IA responde as mensagens</label>' +
      '<label class="g-check" style="margin-top:4px"><input type="checkbox" id="atd-ssens"' + (a.iaEmSensivel ? ' checked' : '') + '> IA também atende conversas sensíveis (oração, aconselhamento)</label>' +
      '<label class="g-label" for="atd-stom" style="margin-top:8px">Tom das respostas</label><input id="atd-stom" class="g-input" maxlength="300" value="' + esc(a.tom || '') + '">' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:8px;margin-top:8px">' +
      campo('atd-spausa', 'Pausa da IA depois da equipe (min)', a.pausaMin, 'number', ' min="1"') +
      campo('atd-ssla', 'Aviso se a equipe não responder em (min)', a.slaMin, 'number', ' min="1"') +
      campo('atd-sfranq', 'Limite de gasto da IA por mês (US$)', a.franquiaUsd, 'number', ' min="0" step="0.5"', 'Gasto neste mês: US$ ' + Number(u.custoMes || 0).toFixed(2) + (semFranquia ? '' : ' (' + esc(u.pct) + '%)')) + '</div>' +
      (semFranquia ? '<div class="g-alert g-alert--warning" style="margin-top:8px">Sem limite de gasto definido a IA não responde. A IA é paga pela igreja: defina um valor mensal.</div>' : '') +
      '</div></div>' +
      ('nomeIa' in a ? cardPerfil(a) : '') +
      '<p class="g-hint" style="margin:0 0 12px">Intervalo entre mensagens, limites e horário dos envios automáticos ficam no módulo Mensagens › Regras de envio.</p>' +
      '<div class="g-card" style="margin-bottom:12px"><div class="g-card__body"><h3 class="g-card__title">Guarda das conversas</h3>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:8px;margin-top:8px">' +
      campo('atd-sret', 'Guardar conversas por (dias)', a.retencaoDias, 'number', ' min="1"') +
      campo('atd-sretsens', 'Conversas sensíveis por (dias)', a.retencaoSensivelDias, 'number', ' min="1"') + '</div>' +
      '<p class="g-hint" style="margin-top:8px">Depois desse prazo o texto das mensagens é removido; o registro da conversa continua.</p></div></div>' +
      '<div class="g-actions"><button type="button" class="g-btn g-btn--primary" data-at="salvarAjustes">Salvar ajustes</button></div>');
  }
  /** ATEND_IA_2: como a atendente se apresenta e escreve. Texto vazio limpa o campo. */
  function cardPerfil(a) {
    var pend = +a.sugestoesPendentes || 0;
    return '<div class="g-card" style="margin-bottom:12px"><div class="g-card__body"><h3 class="g-card__title">Atendente</h3>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:8px;margin-top:8px">' +
      campo('atd-snome', 'Nome da atendente', a.nomeIa || '', 'text', ' maxlength="40" placeholder="Ex.: Ana"', 'em branco: sem nome') +
      '<div><label class="g-label" for="atd-stam">Tamanho das respostas</label><select id="atd-stam" class="g-select">' +
      '<option value="curta"' + (a.tamanho !== 'media' ? ' selected' : '') + '>Curtas (até 3 parágrafos)</option>' +
      '<option value="media"' + (a.tamanho === 'media' ? ' selected' : '') + '>Médias (até 5 parágrafos)</option></select></div></div>' +
      '<label class="g-label" for="atd-ssaud" style="margin-top:8px">Saudação da primeira resposta</label>' +
      '<input id="atd-ssaud" class="g-input" maxlength="300" placeholder="Ex.: Oi! Aqui é a Ana, da Viver Church. Que bom falar com você!" value="' + esc(a.saudacao || '') + '">' +
      '<label class="g-label" for="atd-shor" style="margin-top:8px">Horário de atendimento da equipe</label>' +
      '<input id="atd-shor" class="g-input" maxlength="200" placeholder="Ex.: segunda a sexta, das 9h às 18h" value="' + esc(a.horarioEquipe || '') + '">' +
      '<div class="g-hint">Fora desse horário, quando passar a conversa para a equipe, a IA avisa que a resposta vem no próximo horário.</div>' +
      '<label class="g-label" for="atd-sreg" style="margin-top:8px">Orientações extras para a IA</label>' +
      '<textarea id="atd-sreg" class="g-textarea" rows="3" maxlength="1500" placeholder="Ex.: Chame o pastor de Pr. Rafael. Convide sempre para o culto de domingo.">' + esc(a.regrasExtras || '') + '</textarea>' +
      '<div class="g-hint">Valem junto com as regras de segurança da IA (que não mudam: não pede documentos, não aconselha, passa assuntos sensíveis para a equipe).</div>' +
      '<label class="g-check" style="margin-top:8px"><input type="checkbox" id="atd-sbot"' + (a.seApresentaComoIa ? ' checked' : '') + '> Na primeira resposta, dizer que é a atendente automática</label>' +
      '<label class="g-check" style="margin-top:4px"><input type="checkbox" id="atd-semo"' + (a.emojis !== false ? ' checked' : '') + '> Usar emojis (no máximo um por mensagem)</label>' +
      '<label class="g-check" style="margin-top:4px"><input type="checkbox" id="atd-sapr"' + (a.aprender !== false ? ' checked' : '') + '> Aprender com as respostas da equipe</label>' +
      '<div class="g-hint">A IA lê as conversas que a equipe respondeu (nunca as sensíveis) e sugere perguntas e respostas em Informações para a IA. Nada entra sem alguém aceitar.' +
      (pend ? ' <b>' + pend + ' sugest' + (pend === 1 ? 'ão' : 'ões') + ' para revisar.</b>' : '') + '</div>' +
      '</div></div>';
  }
  function salvarAjustes() {
    var p = { iaLigada: $('atd-sia').checked, iaEmSensivel: $('atd-ssens').checked, tom: $('atd-stom').value,
      pausaMin: num('atd-spausa', null), slaMin: num('atd-ssla', null), franquiaUsd: num('atd-sfranq', null),
      retencaoDias: num('atd-sret', null), retencaoSensivelDias: num('atd-sretsens', null) };
    Object.keys(p).forEach(function (x) { if (p[x] === null) delete p[x]; });
    if ($('atd-snome') && 'nomeIa' in (S.ajustes || {})) {   // ATEND_IA_2: só manda o perfil se o servidor já tem os campos
      p.nomeIa = $('atd-snome').value; p.saudacao = $('atd-ssaud').value; p.horarioEquipe = $('atd-shor').value; p.regrasExtras = $('atd-sreg').value;
      p.tamanho = $('atd-stam').value; p.seApresentaComoIa = $('atd-sbot').checked; p.emojis = $('atd-semo').checked; p.aprender = $('atd-sapr').checked;
    }
    var b = document.querySelector('[data-at="salvarAjustes"]'); if (b) b.disabled = true;
    rpc('atend_settings_save', { p_church_id: S.igreja, p: p }).then(function (s) {
      S.ajustes = s || S.ajustes; toast('Ajustes salvos ✓'); autoCarregar(true); return Promise.all([carregarCanal(), carregarStatus()]);
    }, function (e) { toast(traduz(e), true); }).then(function () { if (b) b.disabled = false; pintarAjustes(); });
  }

  /* ── Regras de envio (módulo Mensagens): proteção do número, valem para todos os pontos e comunicados ── */
  function pintarRegras() {
    if (S.aba !== 'regras') return;
    var a = S.ajustes || {}, k = S.canal || {};
    if (a._erro) return corpo('<div class="g-alert g-alert--danger">' + esc(a._erro) + '</div>');
    corpo(cardChave() +
      '<div class="g-card" style="margin-bottom:12px"><div class="g-card__body"><h3 class="g-card__title">Proteção do número</h3>' +
      '<p class="g-muted" style="margin:4px 0 0">Valem para tudo que sai sozinho: pontos automáticos e agendados dos módulos e comunicados. O WhatsApp bloqueia números que mandam muito, rápido demais ou fora de hora.</p>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:8px;margin-top:8px">' +
      campo('atd-sritmo', 'Intervalo entre mensagens (s)', Math.round((k.ritmoMs || 3000) / 1000), 'number', ' min="3" max="60"', 'mínimo 3 s') +
      campo('atd-slim', 'Mensagens automáticas por dia (número)', k.limiteDiario || '', 'number', ' min="1" max="1000"') +
      campo('atd-smax', 'Automáticas por pessoa por dia', a.maxAutoPessoaDia, 'number', ' min="1"') +
      campo('atd-sjini', 'Enviar automáticas a partir de (h)', a.janelaInicio, 'number', ' min="6" max="12"', 'entre 6 e 12 h') +
      campo('atd-sjfim', 'Até (h)', a.janelaFim, 'number', ' min="14" max="24"', 'entre 14 e 24 h (24 = até meia-noite)') +
      '<div><label class="g-label" for="atd-smid">Tamanho máximo do anexo</label><select id="atd-smid" class="g-input">' +
      [1, 2, 5, 10, 16].map(function (n) { return '<option value="' + n + '"' + (n === limiteMb() ? ' selected' : '') + '>' + n + ' MB</option>'; }).join('') +
      '</select><div class="g-hint">use o do seu plano na Zapster</div></div></div>' +
      (S.canal ? '' : '<p class="g-hint" style="margin-top:8px">Intervalo e limite do número ficam disponíveis depois de conectar o WhatsApp (Atendimento › Conexão).</p>') +
      '<p class="g-hint" style="margin-top:8px">Sempre: intervalo mínimo por ponto, uma vez só por fato, quem responder SAIR não recebe mais e só recebe quem permitiu contato no cadastro.</p></div></div>' +
      '<div class="g-actions"><button type="button" class="g-btn g-btn--primary" data-at="salvarRegras">Salvar regras</button></div>');
  }
  function salvarRegras() {
    var ritmo = num('atd-sritmo', 3);
    if (ritmo < 3) return toast(MSG.RHYTHM_TOO_FAST, true);
    var ji = num('atd-sjini', 8), jf = num('atd-sjfim', 21);
    if (!(ji >= 6 && ji <= 12 && jf >= 14 && jf <= 24)) return toast(MSG.WINDOW_INVALID, true);
    var p = { maxAutoPessoaDia: num('atd-smax', null), janelaInicio: ji, janelaFim: jf, midiaMaxMb: num('atd-smid', null) };
    if (S.canal) { p.ritmoMs = Math.round(ritmo * 1000); var lim = num('atd-slim', null); if (lim != null) p.limiteDiario = lim; }
    Object.keys(p).forEach(function (x) { if (p[x] === null) delete p[x]; });
    var b = document.querySelector('[data-at="salvarRegras"]'); if (b) b.disabled = true;
    rpc('atend_settings_save', { p_church_id: S.igreja, p: p }).then(function (s) {
      S.ajustes = s || S.ajustes; toast('Regras salvas ✓'); autoCarregar(true); return Promise.all([carregarCanal(), carregarStatus()]);
    }, function (e) { toast(traduz(e), true); }).then(function () { if (b) b.disabled = false; pintarRegras(); });
  }
  function depoisDaChave(r) { S.resumo = r || S.resumo; fecharModal(); if (S.aba === 'auto') pintarAutos(); else if (S.aba === 'regras') pintarRegras(); else if (S.aba === 'com') pintarComs(); }

  /* ───────── ações (cliques) ───────── */
  var ACOES = {
    aba: function (v) { abrirAba(v); },
    filtro: function (v) { S.filtro = v; pintarCaixa(); },
    abrirConv: function (v) {
      var c = (S.lista || []).filter(function (x) { return x.id === v; })[0]; if (!c) return;
      S.conv = c; S.msgs = null; S.rascunho = ''; S.interna = false; pintarConversa(); carregarMsgs(); window.scrollTo(0, 0);
    },
    voltarLista: function () { S.conv = null; S.msgs = null; pintarCaixa(); carregarLista(); },
    enviar: enviar,
    iaRetomar: function (v, t) {
      t.disabled = true;
      edge('iaRetomar', { conversaId: S.conv.id }).then(function () { return depoisDeMudar('Conversa devolvida à IA ✓'); }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    sensivel: function () {
      formMotivo('Marcar como sensível', 'Conversa sensível sai da prévia da caixa, só quem pode ver assuntos sensíveis abre e a IA deixa de responder (salvo se liberado nos Ajustes).', 'confSensivel',
        '<label class="g-label" for="atd-tema">Assunto</label><select id="atd-tema" class="g-select" style="margin-bottom:8px"><option value="prayer">Oração</option><option value="counseling">Aconselhamento</option><option value="other_sensitive">Outro assunto sensível</option></select>');
    },
    confSensivel: function () {
      var m = motivo(); if (!m) return;
      rpc('atend_mark_sensitive', { p_church_id: S.igreja, p_conversation_id: S.conv.id, p_topic: $('atd-tema').value, p_reason: m })
        .then(function () { return depoisDeMudar('Conversa marcada como sensível ✓'); }, function (e) { toast(traduz(e), true); });
    },
    encerrar: function () { formMotivo('Encerrar conversa', 'A conversa sai da caixa. Se a pessoa escrever de novo, abre uma nova.', 'confEncerrar'); },
    confEncerrar: function () {
      var m = motivo(); if (!m) return;
      rpc('atend_close', { p_church_id: S.igreja, p_conversation_id: S.conv.id, p_reason: m })
        .then(function () { return depoisDeMudar('Conversa encerrada ✓'); }, function (e) { toast(traduz(e), true); });
    },
    vincular: formVincular,
    escolherPessoa: function (v, t) { $('atd-pid').value = v; $('atd-psel').innerHTML = 'Escolhida: <b>' + esc(t.getAttribute('data-nome')) + '</b>'; $('atd-pres').innerHTML = ''; },
    confVincular: function () {
      var pid = $('atd-pid').value; if (!uuid(pid)) return toast('Escolha a pessoa.', true);
      var m = motivo(); if (!m) return;
      rpc('atend_contact_link', { p_church_id: S.igreja, p_contact_id: S.conv.contatoId, p_person_id: pid, p_reason: m })
        .then(function () { return depoisDeMudar('Contato ligado à pessoa ✓'); }, function (e) { toast(traduz(e), true); });
    },
    visitante: function () {
      modal('<h2 class="g-h2">Cadastrar como visitante</h2><p class="g-muted" style="margin:6px 0 12px">Cria a pessoa no cadastro da igreja como visitante, com este WhatsApp. O cadastro confere se ela já existe.</p>' +
        '<label class="g-label" for="atd-vnome">Nome completo</label><input id="atd-vnome" class="g-input" maxlength="120" value="' + esc(S.conv.nome || '') + '">' +
        '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
        '<button type="button" class="g-btn g-btn--primary" data-at="confVisitante">Cadastrar</button></div>');
    },
    confVisitante: function () {
      var n = $('atd-vnome').value.trim(); if (n.split(/\s+/).length < 2) return toast('Informe nome e sobrenome.', true);
      rpc('atend_contact_promote_visitor', { p_church_id: S.igreja, p_contact_id: S.conv.contatoId, p_full_name: n })
        .then(function () { var g = G(); if (g && g.sincronizar) try { g.sincronizar(); } catch (e) {} return depoisDeMudar('Visitante cadastrado ✓'); },
          function (e) { toast(/DUPLIC/i.test(String(e && (e.message || e.details))) ? 'Já existe uma pessoa com esses dados. Use "Ligar a uma pessoa".' : traduz(e), true); });
    },
    fechar: fecharModal,
    conectar: function (v, t) {
      if (!$('atd-termo').checked) return toast(MSG.TERMS_REQUIRED, true);
      acaoCanal('canalConectar', { nome: $('atd-cnome').value, termoVersao: TERMO }, t);
    },
    gerarQr: function (v, t) { acaoCanal('canalQr', null, t); },
    gerarCodigo: function (v, t) {
      var n = String(($('atd-cnum') || {}).value || '').replace(/\D/g, '');
      if (n.length === 10 || n.length === 11) n = '55' + n;
      if (n.length < 12 || n.length > 13) return toast(MSG.NUMERO_INVALIDO, true);
      acaoCanal('canalCodigo', { numero: n }, t, function (r) { S.codigo = (r && r.codigo) || ''; });
    },
    desconectar: function () {
      modal('<h2 class="g-h2">Desconectar o número?</h2><p class="g-muted" style="margin:6px 0 12px">O WhatsApp sai do 2Gather e as respostas param até conectar de novo. As conversas ficam guardadas.</p>' +
        '<div class="g-actions"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-at="confDesconectar">Desconectar</button></div>');
    },
    confDesconectar: function (v, t) { fecharModal(); acaoCanal('canalDesconectar', null, t); },
    encerrarCanal: function () { formMotivo('Encerrar o canal', 'O número é desconectado, as mensagens na fila são canceladas e o canal fica inativo (as conversas continuam guardadas). Para voltar, conecte de novo.', 'confEncerrarCanal'); },
    confEncerrarCanal: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      edge('canalEncerrar', { motivo: m }).then(function () { fecharModal(); toast('Canal encerrado ✓'); S.codigo = ''; return Promise.all([carregarCanal(), carregarStatus()]); },
        function (e) { t.disabled = false; toast(traduz(e), true); }).then(pintarConexao);
    },
    novaBase: function () { formBase(null); },
    editarBase: function (v) { var k = (S.base || []).filter(function (x) { return x.id === v; })[0]; if (k) formBase(k); },
    salvarBase: salvarBase,
    revisarSug: function (v) { var g = (S.sugs || []).filter(function (x) { return x.id === v; })[0]; if (g) formSugestao(g); },
    aceitarSug: function (v, t) { decidirSug(true, t); },
    descartarSug: function (v, t) { decidirSug(false, t); },
    salvarAuto: salvarAuto,
    novoCom: function () { formCom(null); },
    verCom: function (v) { verCom(v); },
    inserirNome: function () { inserirNome(); },
    addForma: function () { addForma(); },
    tirarForma: function (v) { tirarForma(v); },
    quandoRapido: function (v) { quandoRapido(v); },
    editarCom: function (v) { abrirEdicao(v, false); },
    replanejarCom: function (v) { abrirEdicao(v, true); },
    verEvento: function (v, t) {
      var c = v && achaCom(v), id = t.getAttribute('data-ev') || (c && c.origem && c.origem.id), g = G();
      fecharModal(); if (id && g && g.formasEnvio) g.formasEnvio(id);
    },
    previaCom: previaCom,
    maisPesCom: function () { $('atd-cpesw').hidden = false; pintarPes(); $('atd-cpq').focus(); },
    salvarCom: salvarCom,
    comForcar: function () { var x = S.comSeguir; S.comSeguir = null; if (x) { S.volOk = x.marca; salvarCom(); } },   // ENVIO-VOL-1
    comAumentar: aumentarESeguir,
    limDia: function (v) { formLimiteDia(v); },
    limDiaSalvar: function (v) { salvarLimiteDia(v, false); },
    limDiaPadrao: function (v) { salvarLimiteDia(v, true); },
    comSub: function (v) { S.comSub = v === 'env' || v === 'canc' ? v : 'prog'; pintarComs(); },   // ENVIOS-ABAS-1
    comVista: function (v) { S.comVista = v === 'agenda' ? 'agenda' : 'lista'; pintarComs(); },   // AGENDA-1
    agMes: function (v) { var m = S.agMes || new Date(); S.agMes = new Date(m.getFullYear(), m.getMonth() + (+v || 0), 1); S.agDia = null; pintarComs(); },
    agDia: function (v) { S.agDia = S.agDia === v ? null : v; pintarComs(); },
    agItem: function (v) { agendaCartao(v); },   // ENVIOS-LAYOUT-1
    agFechar: function () { fecharModal(); },
    pausarCom: function (v, t) {
      t.disabled = true;
      rpc('atend_broadcast_pause', { p_church_id: S.igreja, p_id: v }).then(function (r) {
        toast('Envio pausado ✓' + (r && r.seguradas ? ' (' + r.seguradas + ' mensagem(ns) seguras na fila)' : '') + '. Nada sai até retomar.'); if (document.getElementById('g2atd-agcard')) fecharModal(); return carregarComs().then(pintarComs);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    retomarCom: function (v, t) {
      t.disabled = true;
      rpc('atend_broadcast_resume', { p_church_id: S.igreja, p_id: v }).then(function (r) {
        toast('Envio retomado ✓' + (r && r.soltas ? ' (' + r.soltas + ' mensagem(ns) voltaram para a fila)' : '')); if (document.getElementById('g2atd-agcard')) fecharModal(); return carregarComs().then(pintarComs);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    cancelarCom: function (v) { S.comCancelar = v; formMotivo('Cancelar comunicado', 'As mensagens de WhatsApp que ainda estão na fila são canceladas e os avisos do app saem do sino. O que já saiu pelo WhatsApp continua registrado.', 'confCancelarCom'); },
    tirarMid: function () { descartarVid(); S.comMid = null; pintarMid(); },
    compactarVid: function () { compactarVid(); },
    cancelarSerie: function (v) { S.comCancelar = v; formMotivo('Cancelar a série', 'Cancela este envio e todas as repetições que ainda não saíram, e nenhuma nova é criada. O que já saiu fica registrado.', 'confCancelarSerie'); },
    confCancelarSerie: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_broadcast_cancel_series', { p_church_id: S.igreja, p_id: S.comCancelar, p_reason: m }).then(function (r) {
        fecharModal(); toast('Série cancelada ✓' + (r && r.canceladas ? ' (' + r.canceladas + ' envio(s))' : '')); return carregarComs().then(pintarComs);
      }, function (e) { t.disabled = false; toast(semFuncao(e) ? 'Repetição precisa da atualização COM_REC_1 no servidor.' : traduz(e), true); });
    },
    confCancelarCom: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_broadcast_cancel', { p_church_id: S.igreja, p_id: S.comCancelar, p_reason: m }).then(function (r) {
        fecharModal(); toast('Comunicado cancelado ✓' + (r && r.canceladas ? ' (' + r.canceladas + ' na fila)' : '')); return carregarComs().then(pintarComs);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    addPesCom: function (v, t) {
      if (S.comPes.length >= 500) return toast(MSG.PEOPLE_INVALID, true);
      S.comPes.push({ id: v, nome: t.getAttribute('data-nome') }); var q = $('atd-cpq'); if (q) { q.value = ''; q.focus(); } $('atd-cpres').innerHTML = ''; pintarPes();
      var pv = $('atd-cprev'); if (pv) pv.innerHTML = '';
    },
    /* GRUPOS-1 */
    novoGrupo: function () { formGrupo(null); },
    editarGrupo: function (v) { var g = ((S.grupos && S.grupos.grupos) || []).filter(function (x) { return x.id === v; })[0]; if (g) formGrupo(g); },
    previaGrupo: function () { previaGrupo(); },
    salvarGrupo: function (v, t) { salvarGrupo(t); },
    addPesGrp: function (v, t) {
      if (S.grpPes.length >= 500) return toast(MSG.PEOPLE_INVALID, true);
      S.grpPes.push({ id: v, nome: t.getAttribute('data-nome') }); var q = $('atd-gpq'); if (q) { q.value = ''; q.focus(); } $('atd-gpres').innerHTML = ''; pintarGrpPes(); limparPrevGrp();
    },
    tirarPesGrp: function (v) { S.grpPes = S.grpPes.filter(function (x) { return x.id !== v; }); pintarGrpPes(); limparPrevGrp(); },
    inativarGrupo: function (v) {
      var g = ((S.grupos && S.grupos.grupos) || []).filter(function (x) { return x.id === v; })[0]; if (!g) return;
      S.grpInat = v;
      formMotivo('Inativar o grupo "' + g.nome + '"', 'O grupo sai da lista de públicos. Nada é apagado: os envios que já usaram o grupo continuam no histórico. ' +
        'Se ele estiver num envio agendado ou na mensagem de um culto/evento, troque o público antes.', 'confInativarGrupo');
    },
    confInativarGrupo: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('msg_group_inactivate', { p_church_id: S.igreja, p_id: S.grpInat, p_reason: m }).then(function () {
        fecharModal(); toast('Grupo inativado ✓'); return carregarGrupos().then(pintarGrupos);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    /* WA_GRUPOS_1 */
    waInativar: function (v) {
      var g = waGrupoPorId(v); if (!g) return; S.waAlvo = v;
      formMotivo('Inativar o grupo "' + g.nome + '"', 'O grupo deixa de poder receber comunicados. Nada é apagado: fica no histórico com o motivo.', 'confWaInativar');
    },
    confWaInativar: function (v, t) { waMudar('in', t); },
    waReativar: function (v) {
      var g = waGrupoPorId(v); if (!g) return; S.waAlvo = v;
      formMotivo('Reativar o grupo "' + g.nome + '"', 'O grupo volta a poder receber comunicados.', 'confWaReativar');
    },
    confWaReativar: function (v, t) { waMudar('re', t); },
    waBuscar: function (v, t) {
      t.disabled = true;
      edge('gruposListar').then(function (r) {
        t.disabled = false;
        var nomesLib = {}; ((S.waGrupos && S.waGrupos.grupos) || []).forEach(function (g) { if (g.status === 'active' && g.idExterno) nomesLib[String(g.idExterno).replace(/^group:/, '')] = true; });
        var l = (r && r.grupos) || []; S.waBusca = l;
        modal('<h2 class="g-h2">Grupos do WhatsApp</h2><p class="g-muted" style="margin:6px 0 12px">Os grupos servem só para enviar comunicados. O 2Gather não lê as mensagens dos grupos.</p>' +
          (l.length ? '<div class="g-list" style="max-height:50vh;overflow:auto">' + l.map(function (g, i) {
            var ja = !!nomesLib[String(g.id).replace(/^group:/, '')];
            return '<label class="g-check" style="display:flex;gap:8px;align-items:center;padding:8px 0"><input type="checkbox" data-atd-wgsel="' + i + '"' + (ja ? ' checked' : '') + '> ' +
              '<span><b>' + esc(g.nome || 'Grupo sem nome') + '</b> <span class="g-hint">' + esc(g.total == null ? '—' : g.total) + ' participante(s)</span>' + (ja ? ' ' + badge('Já liberado', 'success') : '') + '</span></label>';
          }).join('') + '</div>' : '<div class="g-empty">Nenhum grupo encontrado neste WhatsApp.</div>') +
          '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button>' +
          (l.length ? '<button type="button" class="g-btn g-btn--primary" data-at="waLiberar">Liberar selecionados</button>' : '') + '</div>');
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    waLiberar: function (v, t) {
      var ids = [].slice.call(document.querySelectorAll('#g2atd-m [data-atd-wgsel]:checked')).map(function (c) { var g = (S.waBusca || [])[+c.getAttribute('data-atd-wgsel')]; return g && g.id; }).filter(Boolean);
      if (!ids.length) return toast(MSG.GRUPOS_VAZIO, true);
      t.disabled = true;
      edge('gruposLiberar', { ids: ids }).then(function (r) {
        r = r || {}; fecharModal(); S.waBusca = null;
        toast('Grupos liberados ✓ ' + (r.novos || 0) + ' novo(s), ' + (r.atualizados || 0) + ' atualizado(s)' + (r.inativos ? ', ' + r.inativos + ' inativo(s)' : ''));
        return carregarWaGrupos().then(pintarWaGrupos);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    pesComoGrupo: function (v, t) {
      var nome = ($('atd-cpgn') || {}).value; nome = String(nome || '').trim();
      if (!S.comPes.length) return toast('Escolha pelo menos uma pessoa.', true);
      if (!nome) return toast('Dê um nome ao grupo.', true);
      t.disabled = true;
      rpc('msg_group_save', { p_church_id: S.igreja, p: { nome: nome, tipo: 'pessoas', pessoas: S.comPes.map(function (x) { return x.id; }) } }).then(function (g) {
        t.disabled = false; $('atd-cpgn').value = ''; toast('Grupo "' + nome + '" salvo ✓ Ele já aparece em "Um grupo de envio".');
        return carregarGrupos().then(function () {
          var s = $('atd-cgrp'); if (s) s.innerHTML = opcoesGrupo(s.value);
        });
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    tirarPesCom: function (v) { S.comPes = S.comPes.filter(function (x) { return x.id !== v; }); pintarPes(); var pv = $('atd-cprev'); if (pv) pv.innerHTML = ''; },
    selEntrar: function () { S.selModo = true; S.sel = {}; pintarCaixa(); },
    selSair: function () { S.selModo = false; S.sel = {}; pintarCaixa(); },
    selConv: function (v) { if (S.sel[v]) delete S.sel[v]; else S.sel[v] = true; pintarCaixa(); },
    selTodas: function () {
      var vis = (S.lista || []).filter(function (c) { return c.status === 'human'; });
      var todas = vis.every(function (c) { return S.sel[c.id]; });
      S.sel = {}; if (!todas) vis.forEach(function (c) { S.sel[c.id] = true; });
      pintarCaixa();
    },
    limparSel: function () {
      var n = Object.keys(S.sel).length;
      if (!n) return toast('Escolha pelo menos uma conversa.', true);
      formMotivo('Encerrar conversas selecionadas', 'Encerra ' + n + ' conversa(s) escolhida(s). Nada é apagado: elas ficam em Encerradas, com o motivo e o histórico. Se a pessoa escrever de novo, abre uma nova conversa.', 'confLimparSel');
    },
    confLimparSel: function (v, t) {
      var m = motivo(); if (!m) return;
      var ids = Object.keys(S.sel);
      t.disabled = true;
      rpc('atend_close_team_some', { p_church_id: S.igreja, p_ids: ids, p_reason: m }).then(function (r) {
        r = r || {}; fecharModal(); S.selModo = false; S.sel = {};
        toast('Conversas encerradas ✓ ' + (r.encerradas || 0) + (r.sensiveisMantidas ? '; ' + r.sensiveisMantidas + ' sensível(is) mantida(s)' : '') + (r.ignoradas ? '; ' + r.ignoradas + ' já mudaram de status' : ''));
        return Promise.all([carregarLista(), carregarStatus()]).then(pintarCaixa);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    limparEquipe: function () {
      var n = (S.lista || []).filter(function (c) { return c.status === 'human'; }).length;
      formMotivo('Limpar conversas com a equipe', 'Encerra as ' + n + ' conversa(s) da aba "Com a equipe". Nada é apagado: elas ficam em Encerradas, com o motivo e o histórico. ' +
        'Aguardando equipe e Com a IA não mudam. Se a pessoa escrever de novo, abre uma nova conversa.', 'confLimparEquipe');
    },
    confLimparEquipe: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_close_team_all', { p_church_id: S.igreja, p_reason: m }).then(function (r) {
        r = r || {}; fecharModal();
        toast('Conversas limpas ✓ ' + (r.encerradas || 0) + ' encerrada(s)' + (r.sensiveisMantidas ? '; ' + r.sensiveisMantidas + ' sensível(is) mantida(s)' : ''));
        return Promise.all([carregarLista(), carregarStatus()]).then(pintarCaixa);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    limparFila: function () {
      formMotivo('Cancelar todos os envios na fila', 'Cancela os comunicados agendados ou em andamento e todas as mensagens automáticas que ainda não saíram. ' +
        'Nada é apagado: ficam como canceladas, com o motivo. As mensagens já enviadas não voltam, e as respostas da equipe nas conversas não são afetadas.', 'confLimparFila');
    },
    confLimparFila: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_queue_cancel_all', { p_church_id: S.igreja, p_reason: m }).then(function (r) {
        r = r || {}; fecharModal(); toast('Fila limpa ✓ ' + (r.mensagens || 0) + ' mensagem(ns) e ' + (r.comunicados || 0) + ' comunicado(s) cancelados');
        autoCarregar(true); return carregarComs().then(pintarComs);
      }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    salvarAjustes: salvarAjustes,
    salvarRegras: salvarRegras,
    irConexao: function () { S.abaMod.atendimento = 'conexao'; var g = G(); if (g && g.irAba) g.irAba('atendimento'); },
    iaLigar: function () {
      modal('<h2 class="g-h2">Ligar a IA dos atendimentos?</h2><p class="g-muted" style="margin:6px 0 12px">A IA passa a responder primeiro as novas mensagens, com as Informações para a IA. ' +
        'Pedidos de oração, aconselhamento e assuntos delicados continuam indo para a equipe.</p>' +
        '<div class="g-actions"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-at="confIaLigar">Ligar IA</button></div>');
    },
    confIaLigar: function (v, t) {
      t.disabled = true;
      rpc('atend_ai_toggle', { p_church_id: S.igreja, p_on: true, p_reason: null }).then(function (r) { return depoisIa(r, t); }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    iaDesligar: function () {
      formMotivo('Desligar a IA dos atendimentos', 'As conversas que estão com a IA passam para a equipe (aba Aguardando equipe). Novas mensagens esperam a equipe até religar.', 'confIaDesligar');
    },
    confIaDesligar: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_ai_toggle', { p_church_id: S.igreja, p_on: false, p_reason: m }).then(function (r) { return depoisIa(r, t); }, function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    pausarEnvios: function () {
      formMotivo('Pausar todos os envios automáticos', 'Nada sai pelos pontos automáticos, agendados e comunicados até religar. O que já está na fila espera; os botões manuais continuam funcionando.', 'confPausar');
    },
    confPausar: function (v, t) {
      var m = motivo(); if (!m) return;
      t.disabled = true;
      rpc('atend_auto_pause', { p_church_id: S.igreja, p_paused: true, p_reason: m }).then(function (r) { toast('Envios automáticos pausados ✓'); autoCarregar(true); depoisDaChave(r); },
        function (e) { t.disabled = false; toast(traduz(e), true); });
    },
    religarEnvios: function () {
      modal('<h2 class="g-h2">Religar os envios automáticos?</h2><p class="g-muted" style="margin:6px 0 12px">Os pontos em Automático ou Agendado voltam a sair e a fila que estava esperando é liberada, sempre com as regras de envio.</p>' +
        '<div class="g-actions"><button type="button" class="g-btn g-btn--ghost" data-at="fechar">Cancelar</button><button type="button" class="g-btn g-btn--primary" data-at="confReligar">Religar</button></div>');
    },
    confReligar: function (v, t) {
      t.disabled = true;
      rpc('atend_auto_pause', { p_church_id: S.igreja, p_paused: false, p_reason: null }).then(function (r) { toast('Envios automáticos religados ✓'); autoCarregar(true); depoisDaChave(r); },
        function (e) { t.disabled = false; toast(traduz(e), true); });
    }
  };
  /* COM-UX-2: o cartão do envio também abre pelo teclado */
  document.addEventListener('keydown', function (ev) {
    var t = ev.target; if ((ev.key === 'Enter' || ev.key === ' ') && t && t.classList && t.classList.contains('cm-card__corpo')) { ev.preventDefault(); t.click(); }
  });
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-at]'); if (!t) return;
    var a = t.getAttribute('data-at'); if (!ACOES[a]) return;
    if (!t.closest('#g2atd') && !t.closest('#g2atd-m')) return;
    ev.preventDefault(); ev.stopPropagation();
    try { ACOES[a](t.getAttribute('data-v'), t); } catch (e) { console.warn('[2Gather] atendimento', e); toast('Não foi possível concluir.', true); }
  });
  document.addEventListener('input', function (ev) {
    var t = ev.target; if (!t || !t.id) return;
    if (t.id === 'atd-txt') S.rascunho = t.value;
    else if (t.getAttribute('data-atd-busca')) buscarPessoa(t.value);
    else if (t.getAttribute('data-atd-cbusca')) buscarPesCom(t.value);
    else if (t.getAttribute('data-atd-gbusca')) buscarPesGrp(t.value);   // GRUPOS-1
  });
  document.addEventListener('change', function (ev) {
    var t = ev.target; if (!t) return;
    if (t.id === 'atd-int') { S.interna = t.checked; S.rascunho = ($('atd-txt') || {}).value || S.rascunho; pintarConversa(); }
    else if (t.getAttribute && t.getAttribute('data-atd-modo') != null) trocarModo(t.getAttribute('data-atd-modo'));
    else if (t.id === 'atd-cpub') trocarPublico();
    else if (t.classList && (t.classList.contains('cm-f-pub') || t.classList.contains('cm-f-rep'))) trocarForma(t.closest('.cm-forma'));
    else if (t.id === 'atd-cfile') anexarMidia(t.files && t.files[0]);   // COM-REC-1
    else if (t.id === 'atd-crep') trocarRep();
    else if (t.id === 'atd-cfim') { $('atd-cfimdw').hidden = t.value !== 'data'; $('atd-cfimqw').hidden = t.value !== 'qtd'; }
    else if (t.id === 'atd-gtipo') { $('atd-gnivw').hidden = t.value !== 'niveis'; $('atd-gpesw').hidden = t.value !== 'pessoas'; limparPrevGrp(); }   // GRUPOS-1
    else if (t.getAttribute && (t.getAttribute('data-atd-gniv') != null || t.id === 'atd-gvis')) limparPrevGrp();
    else if (t.id === 'atd-wginat') { S.waInativos = t.checked; carregarWaGrupos().then(pintarWaGrupos); }
    else if (t.id === 'atd-ginat') { S.grpInativos = t.checked; carregarGrupos().then(pintarGrupos); }
  });

  /* ───────── atualização com a tela aberta ───────── */
  var tique = 0;
  setInterval(function () {
    if (!v39() || document.hidden || !S.ver) return;
    tique++;
    if (!naAba()) { if (tique % 30 === 0) carregarStatus().then(function () {}); return; }   // contador do Início a cada ~2 min
    if (!$('g2atd') || document.querySelector('#modal.on')) return;
    if (S.aba === 'caixa') {
      if (S.conv && tique % 2 === 0) carregarMsgs();
      if (tique % 4 === 0) { carregarLista(); carregarStatus(); }
    } else if (S.aba === 'conexao' && S.canal && S.canal.status !== 'connected' && S.canal.status !== 'blocked') carregarCanal();
  }, 2500);

  /* conferir o acesso depois do login e quando a igreja muda */
  var ultimaIgreja = null;
  setInterval(function () {
    if (!v39()) return;
    var ig = igrejaId(); if (!ig || ig === ultimaIgreja) return;
    ultimaIgreja = ig; conferirAcesso(); autoCarregar(true);   // AUTO-TRAVA-1: saber o modo antes de o módulo desenhar o botão
  }, 1500);

  /* ───────── ATEND-ETQ-1: etiqueta nos módulos (G2_AUTO) ─────────
     Cada módulo põe um marcador <div data-g2-auto="código do ponto"></div> perto do botão manual de WhatsApp.
     Aqui o marcador é preenchido com o modo escolhido no módulo Mensagens (app.atend_points_mode, conferido no banco).
     AUTO-TRAVA-1/2: botão que envia o MESMO aviso do ponto (automático ou agendado) leva data-g2-man="código" e some quando o envio automático está
     operando (sozinho); data-g2-so="código" é o contrário (só aparece nesse caso). Sem automático operando, tudo como antes. */
  var AUTO = { ig: null, d: null, em: 0, pedindo: false, t: 0 };
  function autoCarregar(forcar) {
    if (!v39()) return;
    var ig = igrejaId(); if (!ig) return;
    if (AUTO.ig !== ig) { AUTO.ig = ig; AUTO.d = null; AUTO.em = 0; }
    if (AUTO.pedindo) { if (forcar) AUTO.denovo = true; return; }   // AUTO-TRAVA-3: mudou o modo durante uma leitura, lê de novo
    if (!forcar && AUTO.em && Date.now() - AUTO.em < 120000) return;
    AUTO.pedindo = true;
    rpc('atend_points_mode', { p_church_id: ig })
      .then(function (d) { if (AUTO.ig === ig) AUTO.d = d || null; })
      .catch(function () { if (AUTO.ig === ig) AUTO.d = null; })   // sem a ATEND_WA_3 ou sem acesso: nenhuma etiqueta
      .then(function () { AUTO.em = Date.now(); AUTO.pedindo = false; autoPintar(); if (AUTO.denovo) { AUTO.denovo = false; autoCarregar(true); } });
  }
  function autoHtml(code) {
    var d = AUTO.d; if (!d || !d.pontos) return '';
    var m = d.pontos[code]; if (m !== 'automatic' && m !== 'scheduled') return '';
    var k = d.canal || null, pausada = !!(d.pausada || (k && k.pausada));
    var tipo = m === 'scheduled' ? 'agendado' : 'automático', cls, txt;
    if (pausada) { cls = 'warning'; txt = 'Envio ' + tipo + ' pausado na igreja: se precisar, envie por aqui.'; }
    else if (!k) { cls = 'info'; txt = 'Envio ' + tipo + ' escolhido no módulo Mensagens.'; }
    else if (k.filaLigada && k.numeroConectado) { cls = 'success'; txt = 'Envio ' + tipo + ' ligado: a mensagem sai sozinha pelo número da igreja' + (m === 'scheduled' ? ', no horário programado.' : '.'); }
    else { cls = 'warning'; txt = 'Envio ' + tipo + ' escolhido, mas o número da igreja ainda não está enviando: envie por aqui.'; }
    var nome = (d.nomes && d.nomes[code]) || '';
    var ir = window.G2_MSGS && window.G2_MSGS.pode() ? ' <a href="#" data-g2-auto-ir="1" style="color:inherit;font-weight:600;text-decoration:underline">Ajustar em Mensagens</a>' : '';
    return '<div class="g-alert g-alert--' + cls + '" style="font-size:12.5px;line-height:1.45;padding:8px 12px;margin:6px 0 8px">' +
      (nome ? '<b>' + esc(nome) + '</b> · ' : '') + esc(txt) + ir + '</div>';
  }
  /* AUTO-TRAVA-1: esconde/mostra conforme o modo. Enquanto o modo ainda não chegou, o botão manual espera escondido. */
  function autoTravar() {
    var l = document.querySelectorAll('[data-g2-man],[data-g2-so]'); if (!l.length) return 0;
    var ig = v39() ? igrejaId() : null, espera = !!ig && (AUTO.ig !== ig || !AUTO.em);
    for (var i = 0; i < l.length; i++) {
      var man = l[i].getAttribute('data-g2-man'), so = window.G2_AUTO.sozinho(man || l[i].getAttribute('data-g2-so'));
      if (man ? (espera || so) : !so) l[i].setAttribute('data-g2-off', '1'); else l[i].removeAttribute('data-g2-off');
    }
    return l.length;
  }
  function autoPintar() {
    var l = document.querySelectorAll('[data-g2-auto]');
    for (var i = 0; i < l.length; i++) {
      var h = autoHtml(l[i].getAttribute('data-g2-auto'));
      if (l[i].getAttribute('data-g2-h') !== h) { l[i].setAttribute('data-g2-h', h); l[i].innerHTML = h; }
    }
    if (autoTravar() || l.length) autoCarregar(false);
  }
  if (typeof MutationObserver === 'function' && document.body) {
    new MutationObserver(function () {
      autoTravar();   // na mesma hora, para o botão não piscar
      if (AUTO.t) return;
      AUTO.t = setTimeout(function () { AUTO.t = 0; autoPintar(); }, 60);
    }).observe(document.body, { childList: true, subtree: true });
  }
  (function () {
    var st = document.createElement('style'); st.textContent = '[data-g2-off]{display:none !important}';   // ds-exception: precisa vencer o display das classes
    (document.head || document.documentElement).appendChild(st);
  })();
  document.addEventListener('click', function (ev) {   // AUTO-TRAVA-1: segunda trava, caso a tela esteja desatualizada
    var b = ev.target && ev.target.closest ? ev.target.closest('[data-g2-man]') : null;
    if (!b || !window.G2_AUTO.sozinho(b.getAttribute('data-g2-man'))) return;
    ev.preventDefault(); ev.stopImmediatePropagation(); autoTravar();
    toast('Envio ' + (window.G2_AUTO.modo(b.getAttribute('data-g2-man')) === 'scheduled' ? 'agendado' : 'automático') + ' ligado: este aviso sai sozinho.');
  }, true);
  document.addEventListener('click', function (ev) {
    var a = ev.target && ev.target.closest ? ev.target.closest('[data-g2-auto-ir]') : null; if (!a) return;
    ev.preventDefault();
    var g = G(); if (!g) return;
    if (typeof g.fechar === 'function') g.fechar();
    if (typeof g.irAba === 'function') g.irAba('mensagens');
  });
  window.G2_AUTO = {
    versao: VERSAO,
    /** marcador para o módulo pôr perto do botão manual (preenchido sozinho) */
    marca: function (code) { return '<div data-g2-auto="' + esc(code) + '">' + autoHtml(code) + '</div>'; },
    modo: function (code) { return AUTO.d && AUTO.d.pontos ? (AUTO.d.pontos[code] || 'manual') : null; },
    recarregar: function () { autoCarregar(true); },
    /** true só quando o envio sai mesmo sozinho (automático ou agendado, sem pausa, número conectado) */
    sozinho: function (code) {
      var d = AUTO.d, k = d && d.canal;
      return !!(d && AUTO.ig === igrejaId() && d.pontos && (d.pontos[code] === 'automatic' || d.pontos[code] === 'scheduled') && !d.pausada && k && !k.pausada && k.filaLigada && k.numeroConectado);
    },
    _s: AUTO
  };
  autoPintar();   // o que já estava na tela antes deste arquivo carregar

  A.html = html;
  A.montar = montar;
  /* módulo Mensagens: mesmo estado e mesmo acesso de gestão (atend.manage, conferido no banco) */
  window.G2_MSGS = { versao: VERSAO, html: htmlMsgs, montar: montar,
    pode: function () { reiniciarSeTrocouIgreja(); return S.gerir === true; },
    compor: function (p) {
      var g = G(); reiniciarSeTrocouIgreja(); S.compor = p; S.abaMod.mensagens = 'com'; S.comVista = 'lista';
      if (cfg().aba === 'mensagens') abrirAba('com'); else if (g && g.irAba) g.irAba('mensagens');
    },
    pausada: function () { return !!(S.resumo && S.resumo.pausada); } };
})();
