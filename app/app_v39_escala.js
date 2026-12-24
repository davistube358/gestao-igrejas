/* 2Gather v39 · Avisos pessoais (sino) e "Minhas escalas" · ESCALA-7 (KIDS_4)
   ESCALA-7 (30/11, decisão do Diogo): "Minhas escalas" só aparece no Início quando há algo para responder (confirmar, pedido de troca,
             troca para autorizar). O cartão vazio com a explicação saiu (aparecia até para master/pastor fora da equipe); avisos e
             lembretes continuam no sino. Substitui o ESCALA-2 (cartão sempre visível).
   ESCALA-6: escala confirmada (ou "não posso") sai do Início e fica nos Avisos (sino), em "Minhas próximas escalas"; no Início só
             o que pede ação. Lembretes 24 h / 12 h / 2 h vêm do banco (KIDS_13). Notificação do aparelho com o app aberto.
   ESCALA-5: atualiza a cada render após 15 s (antes 60 s) e a cada 60 s com o app aberto (antes 2 min); recarregar() chamado pelo Kids ao salvar.
   ESCALA-4: o sino não esperava o login: a 1ª busca falhava (sem sessão) e só tentava de novo após 2 min. Agora tenta de novo em
             poucos segundos, recarrega ao entrar/trocar de conta ou igreja e ao voltar para o app.
   ESCALA-3: o caminho para escalar agora é Kids → Agenda → Ajustar evento (salas e escala).
   ESCALA-2: "Minhas escalas" fica sempre visível no Início para quem é da equipe do Kids (ou líder/admin), mesmo sem escala.
   Carregar DEPOIS do app.js, do app_v39_ministerios.js e do app_v39_kids.js. Requer KIDS_4_escala_aplicar.sql.
   - Sino no topo com o número de avisos não lidos (app.notifications da própria conta); a lista marca como lido.
   - "Minhas escalas" no Início: Confirmo / Não posso (motivo) / Passar para outro voluntário da equipe do Kids.
   - Troca de escala: quem recebe aceita ou recusa (motivo); depois o líder autoriza ou não (motivo).
   - Sem o SQL no servidor, nada aparece (o resto do app segue igual).
   O WhatsApp continua pelo wa.me do líder (na sala do culto, módulo Kids); depois vira mensagem automática pela API. */
(function () {
  'use strict';
  var VERSAO = 'ESCALA-14';   // ESCALA-14: blocoMin só com os pedidos de troca. Antes: ESCALA-12 (GAB-3): aviso gab_* abre o item no Gabinete. Antes: ESCALA-10 (MIN-PADRAO-1): escalas e trocas de todos os ministérios no Início, nos Avisos e no ministério.   // ESCALA-9 (AVISOS-LIMPAR-1): botão Limpar lidas nos Avisos. Antes: ESCALA-8 (MIN-ESC-1): aviso min_* abre o ministério. Antes: ESCALA-7
  if (window.G2_ESCALA) return;
  console.info('[2Gather] escala ' + VERSAO);

  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function G() { return window.__gc || {}; }
  function cfg() { var g = G(); try { return (g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function pill(txt, cor) { return '<span class="g-badge ' + gBadgeCls(cor) + '">' + esc(txt) + '</span>'; }   // DS-1: mapa de badges do DESIGN.md §8
  function v39() { return cfg().token === 'supabase-v39'; }
  function rpc(n, a) { return U().rpc(n, a); }
  function toast(t, e) { U().toast(t, e); }
  function modal(h) { U().modal(h); }
  function fechar() { U().fecharModal(); }
  function traduz(e) { return (window.G2_KIDS && G2_KIDS._t && G2_KIDS._t.traduz) ? G2_KIDS._t.traduz(e) : U().traduz(e); }
  function semFuncao(e) { return /PGRST202|find the function/i.test(String((e && (e.message || e.code)) || '')); }
  function diaHora(iso) {
    if (!iso) return ''; var d = new Date(iso); if (isNaN(d)) return '';
    return d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }) + ' ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  }
  function quando(iso) {
    var d = new Date(iso); if (isNaN(d)) return ''; var m = Math.round((Date.now() - d.getTime()) / 60000);
    return m < 1 ? 'agora' : m < 60 ? 'há ' + m + ' min' : m < 1440 ? 'há ' + Math.round(m / 60) + ' h' : diaHora(iso);
  }

  var E = { min: null, n: 0, itens: [], esc: null, vistos: null, kids: [], kidsEm: 0, tentativas: 0, chave: '', em: 0, carregando: false, desligado: false, inicio: false };

  function carregar() {
    if (!v39() || !U() || E.desligado || E.carregando || !cfg().usuario || !(window.G2_V39 || {}).client) return Promise.resolve();
    E.carregando = true; var falhou = false;
    return Promise.all([
      rpc('v39_my_notifications', { p_limite: 30 }).then(function (r) { E.n = (r && r.naoLidas) || 0; E.itens = (r && r.itens) || []; notificarNovos(); }),
      rpc('v39_kids_my_schedule', {}).then(function (r) { E.esc = r || null; }),
      rpc('v39_min_my_schedule', {}).then(function (r) { E.min = r || null; }).catch(function () { /* sem o recurso no servidor */ }),
      (Date.now() - E.kidsEm < 600000 ? Promise.resolve() : rpc('v39_min_list', {}).then(function (l) {   // ESCALA-2: Kids em que a pessoa tem papel
        E.kids = (Array.isArray(l) ? l : []).filter(function (m) { return m.tipo === 'kids' && m.status === 'active' && m.meuPapel; }); E.kidsEm = Date.now();
      }).catch(function () { /* sem a lista, o card só aparece com escala */ }))
    ]).catch(function (e) { if (semFuncao(e)) E.desligado = true; else { falhou = true; console.warn('[2Gather][escala]', e); } })
      .then(function () {
        E.carregando = false; E.em = falhou ? 0 : Date.now(); pintarSino(); pintarCard(); verPush();
        if (falhou && E.tentativas++ < 6) setTimeout(carregar, 4000 * E.tentativas);   // ESCALA-4: sessão ainda carregando
        else if (!falhou) E.tentativas = 0;
      });
  }

  /* ESCALA-6: notificação do aparelho (com o app aberto ou em segundo plano) para avisos novos */
  function podeNotificar() { return typeof Notification !== 'undefined' && Notification.permission === 'granted'; }
  function notificarNovos() {
    var nao = (E.itens || []).filter(function (n) { return n.status === 'unread'; });
    if (E.vistos === null) { E.vistos = {}; nao.forEach(function (n) { E.vistos[n.id] = 1; }); return; }   // 1ª carga: não dispara
    nao.forEach(function (n) {
      if (E.vistos[n.id]) return; E.vistos[n.id] = 1;
      if (!podeNotificar() || (window.g2Push && window.g2Push.ativo())) return;   // PUSH-3: com push neste aparelho, só o push notifica
      var op = { body: n.texto || '', tag: 'g2-' + n.id, icon: './icons/icon-192.png', badge: './icons/icon-192.png' };
      try {
        if (navigator.serviceWorker && navigator.serviceWorker.controller) navigator.serviceWorker.ready.then(function (rg) { rg.showNotification(n.titulo, op); }).catch(function () { try { new Notification(n.titulo, op); } catch (e) { /* segue */ } });
        else new Notification(n.titulo, op);
      } catch (e) { /* segue */ }
    });
  }
  function pedirPermissao() {
    if (typeof Notification === 'undefined') return toast('Este aparelho não aceita notificações do navegador.', true);
    Notification.requestPermission().then(function (p) { toast(p === 'granted' ? 'Notificações ativadas neste aparelho.' : 'Notificações não autorizadas no aparelho.', p !== 'granted'); listaAvisos(); });
  }

  /* ───────── sino ───────── */
  var SINO = '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.7 21a2 2 0 0 1-3.4 0"/></svg>';
  /* ATALHOS-GRADE-1: o que um modulo tem esperando (Lar de Vida, Mensagens) tambem conta no sino e aparece no topo dos Avisos */
  function pendencias() { try { return window.__gcNav.modulos().filter(function (m) { return !m.breve && m.n > 0; }); } catch (e) { return []; } }
  function blocoPendencias() {
    var l = pendencias(); if (!l.length) return '';
    return '<div class="nm" style="margin:4px 2px 6px">Pendências</div><div class="g-card g2-lista" style="margin-bottom:12px">' + l.map(function (m) {
      return '<button type="button" class="g-btn g-btn--ghost" data-e="pendencia" data-v="' + m.id + '" style="width:100%;justify-content:space-between">' + m.nome + ' <span class="g-count">' + m.n + '</span></button>';
    }).join('') + '</div>';
  }
  function pintarSino() {
    var hd = document.querySelector('#s-app header'); if (!hd) return;
    var s = $('g2-sino');
    if (E.desligado || !v39()) { if (s) s.remove(); return; }
    if (!s) {
      s = document.createElement('span'); s.id = 'g2-sino'; s.setAttribute('data-e', 'sino'); s.setAttribute('role', 'button'); s.setAttribute('tabindex', '0'); s.setAttribute('aria-label', 'Avisos'); s.title = 'Avisos';
      s.className = 'g-btn g-btn--ghost g-btn--icon'; s.style.position = 'relative';   // DS-1
      var pap = $('h-papel'); if (pap && pap.parentNode) pap.parentNode.insertBefore(s, pap); else hd.appendChild(s);
    }
    var t = E.n + pendencias().reduce(function (a, m) { return a + m.n; }, 0);
    s.innerHTML = SINO + (t ? '<span class="g-count" style="position:absolute;top:4px;right:2px">' + (t > 99 ? '99+' : t) + '</span>' : '');
  }
  /* EMAIL_AVISOS_1: cada pessoa liga ou desliga o e-mail dos avisos importantes. Sem a função no banco, o bloco não aparece. */
  function blocoEmail() {
    if (typeof E.email !== 'boolean') {
      if (E.email === undefined) { E.email = null; rpc('v39_email_pref', {}).then(function (v) { E.email = !!v; listaAvisos(); }).catch(function () {}); }
      return '';
    }
    return '<div class="g-card" style="padding:10px 14px;margin:6px 0 10px;display:flex;gap:10px;align-items:center"><span style="flex:1" class="sb">E-mail quando um aviso importante ficar 24 h sem leitura: <b>' + (E.email ? 'ligado' : 'desligado') + '</b></span><button class="g-btn g-btn--outline g-btn--sm" data-e="emailPref">' + (E.email ? 'Desligar' : 'Ligar') + '</button></div>';
  }
  function listaAvisos() {
    var l = E.itens || [];
    var prox = ((E.esc && E.esc.escalas) || []).concat(escalasMin()).filter(function (x) { return x.resposta !== 'pending'; });
    var perm = typeof Notification !== 'undefined' && Notification.permission === 'default';
    modal('<h2 class="g-h2">Avisos</h2>' +
      (perm ? '<div class="g-card" style="padding:10px 14px;margin:6px 0 10px;display:flex;gap:10px;align-items:center"><span style="flex:1" class="sb">Receba os lembretes da escala (24 h, 12 h e 2 h antes) como notificação neste aparelho.</span><button class="g-btn g-btn--primary g-btn--sm" data-e="permitir">Ativar</button></div>' : '') +
      (prox.length ? '<div class="nm" style="margin:4px 2px 6px">Minhas próximas escalas</div><div class="g-card" style="padding:2px 14px;margin-bottom:12px">' + prox.map(blocoEscala).join('') + '</div>' : '') +
      blocoPendencias() + blocoEmail() + (window.G2_NAV ? '<button class="g-btn g-btn--outline g-btn--sm" data-g2n="mural" style="margin-bottom:10px">Mural e alertas da igreja</button>' : '') + '<div class="nm" style="margin:4px 2px 6px">Avisos</div>' + botoesAvisos(l) +
      '<div class="g-card" style="padding:2px 14px;margin-top:8px">' + (l.length ? l.map(function (n) {
        var nova = n.status === 'unread';
        return '<div class="row cl" data-e="abrirAviso" data-v="' + esc(n.id) + '" style="cursor:pointer;padding:9px 0;align-items:flex-start;border-bottom:1px solid var(--ln)">' +
          '<div class="info"><div class="nm">' + (nova ? '<span style="display:inline-block;width:8px;height:8px;border-radius:50%;background:var(--g-danger);margin-right:6px"></span>' : '') + esc(n.titulo) + '</div>' +
          '<div class="sb" style="white-space:normal">' + esc(n.texto || '') + '</div><div class="sb">' + esc(quando(n.em)) + '</div></div></div>' +
          (/^(gc_conhecer|servir_pedido|oracao_pedido)$/.test(n.tipo || '') && window.G2_PUBLICO && G2_PUBLICO.acoesAviso ? G2_PUBLICO.acoesAviso(n.origemId, listaAvisos) : '');
      }).join('') : '<div class="g-empty">Nenhum aviso.</div>') + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  /* AVISOS-LIMPAR-1: "Limpar lidas" tira da lista os avisos já lidos (no banco viram dispensados; nada é apagado) */
  function botoesAvisos(l) {
    var lidas = l.some(function (n) { return n.status === 'read'; });
    if (!E.n && !lidas) return '';
    return '<div style="display:flex;gap:6px;flex-wrap:wrap">' + (E.n ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="lerTodos">Marcar todos como lidos</button>' : '') +
      (lidas ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="limparLidas">Limpar lidas</button>' : '') + '</div>';
  }
  function limparLidas(botao) {
    if (botao) botao.disabled = true;
    return rpc('v39_notification_clear_read', {}).then(function () {
      E.itens = (E.itens || []).filter(function (n) { return n.status !== 'read'; });
      toast('Avisos lidos removidos da lista.'); listaAvisos(); E.em = 0;
      return carregar().then(function () { if (document.querySelector('#modal [data-e="abrirAviso"], #modal [data-e="emailPref"]')) listaAvisos(); });
    }).catch(function (e) { if (botao) botao.disabled = false; toast(traduz(e), true); });
  }
  function lerAviso(id) {
    return rpc('v39_notification_read', { p_id: id || null }).then(function () {
      (E.itens || []).forEach(function (n) { if (!id || n.id === id) n.status = 'read'; });
      E.n = (E.itens || []).filter(function (n) { return n.status === 'unread'; }).length; pintarSino();
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function abrirAviso(id) {
    var n = (E.itens || []).filter(function (x) { return x.id === id; })[0]; if (!n) return;
    (n.status === 'unread' ? lerAviso(id) : Promise.resolve()).then(function () {
      if (n.tipo === 'membro_pedido' && window.G2_PUBLICO) { fechar(); G2_PUBLICO.pedidos('membro'); }   // PUBLICO-7: abre a aprovacao; "Quero conhecer" responde no proprio aviso
      else if (/^kids_/.test(n.tipo || '')) { fechar(); irInicio(); }
      else if (/^gab_/.test(n.tipo || '') && window.G2_GAB && G2_GAB.abrirAviso) { fechar(); G2_GAB.abrirAviso(n, listaAvisos); }   // GAB-3
      else if (/^min_/.test(n.tipo || '') && n.meta && n.meta.ministry_id && window.G2_MIN && G2_MIN.abrir) { fechar(); G2_MIN.abrir(n.meta.ministry_id, 'agenda'); }   // MIN-ESC-1: escala dos outros ministérios
      else listaAvisos();
    });
  }
  /* GAB-3: toque na notificação do celular. Só os avisos do Gabinete abrem o item; os demais seguem como antes. */
  var doPush = null;
  function abrirDoPush(id) { if (/^[0-9a-f]{8}-[0-9a-f-]{27}$/i.test(String(id || ''))) { doPush = { id: String(id), ate: Date.now() + 120000 }; E.em = 0; if (E.carregando) setTimeout(function () { E.em = 0; carregar(); }, 1500); else carregar(); } }
  function verPush() {
    if (!doPush) return;
    if (Date.now() > doPush.ate) { doPush = null; return; }
    var id = doPush.id, n = (E.itens || []).filter(function (x) { return x.id === id; })[0]; if (!n) return;
    doPush = null;
    if (/^gab_/.test(n.tipo || '')) abrirAviso(id);
  }
  /* app fechado: a notificação abre ./?aviso=<id> */
  try {
    var qs = new URLSearchParams(location.search), qa = qs.get('aviso');
    if (qa) { qs.delete('aviso'); history.replaceState(null, document.title, location.pathname + (qs.toString() ? '?' + qs.toString() : '') + location.hash); doPush = { id: qa, ate: Date.now() + 120000 }; }
  } catch (e) { /* segue */ }
  function irInicio() {
    var g = G(), c = cfg();
    if (E.inicio) { var el = $('g2esc'); if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' }); return; }
    if (g.irAba) { try { g.irAba(c.modo === 'ger' ? 'bi' : 'painel'); } catch (e) { /* segue */ } }
  }

  /* ───────── Minhas escalas (Início) ───────── */
  var RESP = { pending: ['aguardando sua resposta', 'var(--g-warning-ink)'], confirmed: ['confirmado', 'var(--g-success)'], declined: ['não posso', 'var(--g-danger)'] };
  function rotulo(x) { return esc(x.sala) + ' · ' + esc(x.culto || x.evento) + ' · ' + esc(diaHora(x.inicio)); }
  /* escalas dos ministérios gerais; "podeTrocar" só quando o servidor já tem a troca (MIN_PADRAO_1) */
  function escalasMin() { var r = E.min || {}; return (r.escalas || []).map(function (x) { x.min = true; x.podeTrocar = !!r.paraMim; return x; }); }
  function marcaMin(l) { return (l || []).map(function (t) { t.min = true; return t; }); }
  function card() {
    var r = E.esc || {}, rm = E.min || {};
    var es = (r.escalas || []).concat(escalasMin()).filter(function (x) { return x.resposta === 'pending'; });
    var pm = (r.paraMim || []).concat(marcaMin(rm.paraMim)), au = (r.autorizar || []).concat(marcaMin(rm.autorizar));
    var vazio = !es.length && !pm.length && !au.length;
    if (vazio) return '';   // ESCALA-7: sem nada para responder, o cartão não aparece (confirmadas e lembretes ficam no sino)
    return '<div class="g-card" style="margin:10px 0 12px;padding:10px 14px"><div class="nm" style="font-size:15px;margin-bottom:4px">Minhas escalas</div>' + pedidos(au, pm, es) +
      '<div class="sb" style="margin-top:6px">Depois de confirmar, a escala fica no sino (Avisos), com lembretes 24 h, 12 h e 2 h antes.</div></div>';
  }
  /* bloco dentro da tela do ministério (abas Hoje e Escala) */
  function blocoMin(minId, semId, soPedidos) {
    var rm = E.min; if (!rm) { if (!E.carregando && Date.now() - E.em > 15000) carregar().then(repintarMin); return ''; }
    var es = soPedidos ? [] : escalasMin().filter(function (x) { return x.ministerioId === minId && x.staffId !== semId; });   // MIN-TELAS-1: a do destaque não repete
    var f = function (t) { return t.ministerioId === minId; };
    var pm = marcaMin((rm.paraMim || []).filter(f)), au = marcaMin((rm.autorizar || []).filter(f));
    if (!es.length && !pm.length && !au.length) return '';
    return '<div class="nm" style="margin:6px 2px">' + (soPedidos ? 'Pedidos de troca' : 'Minhas escalas neste ministério') + '</div><div class="g-card" style="padding:2px 14px;margin-bottom:12px">' + pedidos(au, pm, es) + '</div>';
  }
  function repintarMin() { if (window.G2_MIN && G2_MIN.mudouEscala) G2_MIN.mudouEscala(); }
  function pedidos(au, pm, es) {
    var h = '';
    au.forEach(function (t) {
      h += '<div style="padding:8px 0;border-top:1px solid var(--ln)">' + pill('troca para autorizar', 'var(--pri)') +
        '<div style="margin-top:4px"><b>' + esc(t.de) + '</b> → <b>' + esc(t.para) + '</b></div><div class="sb">' + rot(t) + (t.motivo ? ' · motivo: ' + esc(t.motivo) : '') + '</div>' +
        '<div style="display:flex;gap:6px;margin-top:6px;flex-wrap:wrap"><button class="g-btn g-btn--primary g-btn--sm" data-e="' + (t.min ? 'mAprovar' : 'aprovar') + '" data-v="' + esc(t.id) + '">Autorizar</button>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-e="' + (t.min ? 'mNaoAprovar' : 'naoAprovar') + '" data-v="' + esc(t.id) + '">Não autorizar</button></div></div>';
    });
    pm.forEach(function (t) {
      h += '<div style="padding:8px 0;border-top:1px solid var(--ln)">' + pill('pedido de troca para você', 'var(--pri)') +
        '<div style="margin-top:4px"><b>' + esc(t.de) + '</b> quer passar a escala para você</div><div class="sb">' + rot(t) + (t.motivo ? ' · motivo: ' + esc(t.motivo) : '') + '</div>' +
        '<div style="display:flex;gap:6px;margin-top:6px;flex-wrap:wrap"><button class="g-btn g-btn--primary g-btn--sm" data-e="' + (t.min ? 'mAceitar' : 'aceitar') + '" data-v="' + esc(t.id) + '">Aceitar</button>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-e="' + (t.min ? 'mRecusarTroca' : 'recusarTroca') + '" data-v="' + esc(t.id) + '">Não posso</button></div>' +
        '<div class="sb" style="margin-top:4px">Depois de aceitar, o líder ainda precisa autorizar.</div></div>';
    });
    es.forEach(function (x) { h += blocoEscala(x); });
    return h;
  }
  function rot(t) { return t.min ? esc(t.ministerio) + ' · ' + esc(t.evento) + ' · ' + esc(diaHora(t.inicio)) + ' (' + esc(t.funcao) + ')' : rotulo(t); }
  function blocoEscala(x) {
      var st = RESP[x.resposta] || RESP.pending, tr = x.transferencia, h = '';
      h += '<div style="padding:8px 0;border-top:1px solid var(--ln)"><div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap"><b>' + esc(x.min ? x.ministerio : x.sala) + '</b>' +
        '<span class="sb">(' + esc(x.funcao) + ')</span>' + pill(st[0], st[1]) + '</div><div class="sb">' + esc(x.culto || x.evento) + ' · ' + esc(diaHora(x.inicio)) + (x.min && x.local ? ' · ' + esc(x.local) : '') + '</div>' + (x.min && window.G2_CORES ? G2_CORES(x.paleta, x.cores) : '') +
        (x.resposta === 'declined' && x.motivoRecusa ? '<div class="sb">Seu motivo: ' + esc(x.motivoRecusa) + '</div>' : '');
      if (tr) {
        h += '<div class="sb" style="margin-top:4px">Troca pedida para <b>' + esc(tr.para) + '</b> · ' + (tr.status === 'pending_leader' ? 'aceita, aguardando o líder' : 'aguardando a resposta') +
          '. Até a autorização, a escala continua com você.</div><button class="g-btn g-btn--outline g-btn--sm" style="margin-top:6px" data-e="' + (x.min ? 'mCancelarTroca' : 'cancelarTroca') + '" data-v="' + esc(tr.id) + '">Cancelar pedido de troca</button>';
      } else {
        h += '<div style="display:flex;gap:6px;margin-top:6px;flex-wrap:wrap">' +
          (x.resposta !== 'confirmed' ? '<button class="g-btn g-btn--primary g-btn--sm" data-e="' + (x.min ? 'mConfirmar' : 'confirmar') + '" data-v="' + esc(x.staffId) + '">Confirmo</button>' : '') +
          (x.resposta !== 'declined' ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="' + (x.min ? 'mNaoPosso' : 'naoPosso') + '" data-v="' + esc(x.staffId) + '">Não posso</button>' : '') +
          (!x.min || x.podeTrocar ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="' + (x.min ? 'mTransferir' : 'transferir') + '" data-v="' + esc(x.staffId) + '">Passar para outro</button>' : '') + '</div>';
      }
      return h + '</div>';
  }
  function pintarCard() {
    if (!E.inicio) return;
    var m = $('main'); if (!m) return;
    var el = $('g2esc'), html = E.desligado ? '' : card();
    if (!el) { el = document.createElement('div'); el.id = 'g2esc'; m.insertBefore(el, m.firstChild); }
    el.innerHTML = html;
  }

  /* ───────── ações ───────── */
  function depois(msg) { return function () { fechar(); toast(msg); E.em = 0; return carregar().then(repintarMin); }; }
  function falhou(e) { toast(traduz(e), true); }
  function pedirMotivo(titulo, texto, acao, id, rotuloBt) {
    modal('<h2 class="g-h2">' + esc(titulo) + '</h2>' + (texto ? '<div class="sb">' + esc(texto) + '</div>' : '') +
      '<label>Motivo *</label><textarea id="g2e-motivo" rows="3" maxlength="500"></textarea>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-e="' + acao + '" data-v="' + esc(id) + '">' + esc(rotuloBt || 'Enviar') + '</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Voltar</button>');
  }
  function motivo() { var t = $('g2e-motivo'); var v = t ? t.value.trim() : ''; if (!v) toast('Informe o motivo.', true); return v; }
  function escala(id) { return ((E.esc && E.esc.escalas) || []).concat(escalasMin()).filter(function (x) { return x.staffId === id; })[0] || null; }
  function formTransferir(staffId) {
    var x = escala(staffId); if (!x) return;
    modal('<h2 class="g-h2">Passar a escala</h2><div class="sb">' + rot(x) + '</div><div class="g-empty">Carregando a equipe…</div>');
    rpc('v39_min_members', { p_ministry_id: x.ministerioId, p_incluir_encerrados: false }).then(function (l) {
      var eu = (cfg().usuario || {}).pessoaId;
      l = (Array.isArray(l) ? l : []).filter(function (p) { return p.status === 'active' && p.temLogin && p.pessoaId !== eu; });
      var porFuncao = !!(x.min && x.funcao && x.funcao !== 'Voluntário');   // TROCA-FUN-1: só quem tem a mesma função cadastrada pode receber
      if (porFuncao) l = l.filter(function (p) { return (p.funcoes || []).some(function (f) { return f.nome === x.funcao; }); });
      modal('<h2 class="g-h2">Passar a escala</h2><div class="sb">' + rot(x) + '</div>' +
        '<div class="sb" style="margin-top:6px">Quem receber precisa aceitar e depois o líder autoriza. Até lá, a escala continua com você.</div>' +
        '<label>Para quem *</label><select id="g2e-para"><option value="">Escolha…</option>' + l.map(function (p) { return '<option value="' + esc(p.pessoaId) + '">' + esc(p.nome) + '</option>'; }).join('') + '</select>' +
        (porFuncao && l.length ? '<div class="sb">Só aparece quem tem a função ' + esc(x.funcao) + '.</div>' : '') +
        (l.length ? '' : '<div class="g-alert g-alert--danger">Ninguém da equipe com acesso ao app' + (porFuncao ? ' e com a função ' + esc(x.funcao) : '') + ' para receber.</div>') +
        '<label>Motivo (opcional)</label><textarea id="g2e-motivo" rows="2" maxlength="500"></textarea>' +
        '<div class="gap"></div><button class="g-btn g-btn--primary" data-e="' + (x.min ? 'mEnviarTroca' : 'enviarTroca') + '" data-v="' + esc(staffId) + '">Pedir a troca</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Voltar</button>');
    }).catch(falhou);
  }
  var ACOES = {
    abrirKids: function (id) { if (window.G2_MIN && G2_MIN.abrir) G2_MIN.abrir(id, 'agenda'); },
    permitir: pedirPermissao,
    pendencia: function (id) { window.__gcNav.irDoModal(id); },
    sino: function () { if (Date.now() - E.em > 15000) carregar().then(listaAvisos); else listaAvisos(); },
    lerTodos: function () { lerAviso(null).then(listaAvisos); },
    limparLidas: function (v, botao) { limparLidas(botao); },
    emailPref: function () { rpc('v39_email_pref', { p_enabled: !E.email }).then(function (v) { E.email = !!v; listaAvisos(); }).catch(function (e) { toast(traduz(e), true); }); },
    abrirAviso: abrirAviso,
    confirmar: function (id) { rpc('v39_kids_schedule_respond', { p: { staffId: id, resposta: 'confirmed' } }).then(depois('Escala confirmada. Obrigado!')).catch(falhou); },
    naoPosso: function (id) { var x = escala(id); pedirMotivo('Não posso nesta escala', x ? x.sala + ' · ' + diaHora(x.inicio) + '. O líder será avisado.' : '', 'naoPossoOk', id); },
    naoPossoOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_kids_schedule_respond', { p: { staffId: id, resposta: 'declined', motivo: m } }).then(depois('Resposta enviada ao líder.')).catch(falhou); },
    transferir: formTransferir,
    enviarTroca: function (id) {
      var s = $('g2e-para'), para = s ? s.value : ''; if (!para) return toast('Escolha para quem passar.', true);
      var mt = $('g2e-motivo');
      rpc('v39_kids_transfer_request', { p: { staffId: id, paraPessoaId: para, motivo: mt ? mt.value.trim() : '' } }).then(depois('Pedido de troca enviado.')).catch(falhou);
    },
    cancelarTroca: function (id) { rpc('v39_kids_transfer_cancel', { p: { transferenciaId: id } }).then(depois('Pedido de troca cancelado.')).catch(falhou); },
    aceitar: function (id) { rpc('v39_kids_transfer_respond', { p: { transferenciaId: id, aceita: true } }).then(depois('Troca aceita. Falta o líder autorizar.')).catch(falhou); },
    recusarTroca: function (id) { pedirMotivo('Não posso assumir', 'Quem pediu a troca será avisado.', 'recusarTrocaOk', id); },
    recusarTrocaOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_kids_transfer_respond', { p: { transferenciaId: id, aceita: false, motivo: m } }).then(depois('Resposta enviada.')).catch(falhou); },
    aprovar: function (id) { rpc('v39_kids_transfer_decide', { p: { transferenciaId: id, aprova: true } }).then(depois('Troca autorizada.')).catch(falhou); },
    naoAprovar: function (id) { pedirMotivo('Não autorizar a troca', 'Os dois voluntários serão avisados.', 'naoAprovarOk', id); },
    naoAprovarOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_kids_transfer_decide', { p: { transferenciaId: id, aprova: false, motivo: m } }).then(depois('Troca não autorizada.')).catch(falhou); },
    mConfirmar: function (id) { rpc('v39_min_schedule_respond', { p: { staffId: id, resposta: 'confirmed' } }).then(depois('Escala confirmada. Obrigado!')).catch(falhou); },
    mNaoPosso: function (id) { var x = escala(id); pedirMotivo('Não posso nesta escala', x ? x.ministerio + ' · ' + diaHora(x.inicio) + '. O líder será avisado.' : '', 'mNaoPossoOk', id); },
    mNaoPossoOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_min_schedule_respond', { p: { staffId: id, resposta: 'declined', motivo: m } }).then(depois('Resposta enviada ao líder.')).catch(falhou); },
    mTransferir: formTransferir,
    mEnviarTroca: function (id) {
      var s = $('g2e-para'), para = s ? s.value : ''; if (!para) return toast('Escolha para quem passar.', true);
      var mt = $('g2e-motivo');
      rpc('v39_min_transfer_request', { p: { staffId: id, paraPessoaId: para, motivo: mt ? mt.value.trim() : '' } }).then(depois('Pedido de troca enviado.')).catch(falhou);
    },
    mCancelarTroca: function (id) { rpc('v39_min_transfer_cancel', { p: { transferenciaId: id } }).then(depois('Pedido de troca cancelado.')).catch(falhou); },
    mAceitar: function (id) { rpc('v39_min_transfer_respond', { p: { transferenciaId: id, aceita: true } }).then(depois('Troca aceita. Falta o líder autorizar.')).catch(falhou); },
    mRecusarTroca: function (id) { pedirMotivo('Não posso assumir', 'Quem pediu a troca será avisado.', 'mRecusarTrocaOk', id); },
    mRecusarTrocaOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_min_transfer_respond', { p: { transferenciaId: id, aceita: false, motivo: m } }).then(depois('Resposta enviada.')).catch(falhou); },
    mAprovar: function (id) { rpc('v39_min_transfer_decide', { p: { transferenciaId: id, aprova: true } }).then(depois('Troca autorizada.')).catch(falhou); },
    mNaoAprovar: function (id) { pedirMotivo('Não autorizar a troca', 'Os dois voluntários serão avisados.', 'mNaoAprovarOk', id); },
    mNaoAprovarOk: function (id) { var m = motivo(); if (!m) return; rpc('v39_min_transfer_decide', { p: { transferenciaId: id, aprova: false, motivo: m } }).then(depois('Troca não autorizada.')).catch(falhou); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-e]'); if (!t) return;
    var a = t.getAttribute('data-e'); if (!ACOES[a]) return;
    if (!t.closest('#g2esc') && !t.closest('#g2min') && !t.closest('#modal') && t.id !== 'g2-sino') return;
    ev.preventDefault(); ev.stopPropagation();
    if (t.disabled) return;
    try { ACOES[a](t.getAttribute('data-v'), t); } catch (e) { console.warn('[2Gather] escala', e); toast('Não foi possível concluir.', true); }
  });

  /* chamado no fim do render() do app.js */
  window.G2_ESCALA = {
    versao: VERSAO,
    abrirDoPush: abrirDoPush,
    blocoMin: blocoMin,
    minhas: escalasMin,
    aposRender: function (ehInicio) {
      var u = cfg().usuario || {}, ch = v39() ? [u.igrejaId, u.pessoaId || u.id || u.email || u.nome].join('|') : '';
      if (ch !== E.chave) { E.chave = ch; E.n = 0; E.itens = []; E.esc = null; E.min = null; E.kids = []; E.kidsEm = 0; E.em = 0; E.tentativas = 0; }   // ESCALA-4: entrou/trocou de conta ou igreja
      E.inicio = !!ehInicio && v39();
      pintarSino(); pintarCard();
      if (Date.now() - E.em > 15000) carregar();
    },
    recarregar: function () { E.em = 0; if (E.carregando) { setTimeout(function () { carregar(); }, 1500); return Promise.resolve(); } return carregar(); }
  };
  setInterval(function () { if (!document.hidden && cfg().token) carregar(); }, 60000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden && Date.now() - E.em > 15000 && cfg().token) carregar(); });
})();
