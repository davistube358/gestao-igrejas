/* ══════════════════════════════════════════════════════════════════════
   COM-RESP-1 (banco: COM_RESP_1): comunicado que pede resposta.
   Equipe: bloco no formulário do comunicado (opções e valores, perguntas, dados de cadastro, campanha que recebe) e
   quadro de respostas. Membro: "Aguardando sua resposta" no Início. Total, vagas, pré-cadastro e conta a receber são
   decididos no banco; o recebimento é o do Financeiro (Campanhas).
   ══════════════════════════════════════════════════════════════════════ */
(function () {
  'use strict';
  var S = { igreja: null, forms: {}, camps: null, erroCamps: false, q: null, meus: [], em: 0, falta: false, aberto: null };
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || null; }
  function cfg() { var g = G(); try { return (g && g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function igreja() { var u = cfg().usuario || {}; return /^[0-9a-f-]{36}$/i.test(String(u.igrejaId || '')) ? u.igrejaId : null; }
  function toast(t, erro) { var g = G(); if (g && g.toast) g.toast(t, erro); }
  function modal(h) { var g = G(); if (g && g.abrirModal) g.abrirModal('<div id="g2cr-m">' + h + '</div>'); }
  function fechar() { var g = G(); if (g && g.fechar) g.fechar(); }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () {
      if (!V.client) throw new Error('SEM_SERVIDOR');
      var b = V.client.schema('app'); return (b.__rpcOriginal || b.rpc).call(b, nome, args || {});
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  var MSG = {
    COM_FROM_EVENT: 'Mensagem de culto/evento usa a confirmação de presença do próprio evento.', COM_WA_GROUP: 'Grupo do WhatsApp não tem resposta individual.',
    COM_OPTION_INVALID: 'Confira as opções: nome, valor e vagas.', COM_QUESTION_INVALID: 'Há pergunta incompleta.', COM_TOO_MANY: 'Até 10 opções e 15 perguntas.',
    COM_PAY_INVALID: 'Escolha a forma de pagamento.', COM_CLOSED: 'O prazo de resposta acabou.', COM_FULL: 'Vagas esgotadas.', COM_LOCKED: 'Sua resposta já foi registrada. Para mudar, fale com a equipe.',
    COM_NOBODY: 'Ninguém está sem resposta.', COM_REMIND_PENDING: 'Já existe um lembrete na fila.', COM_HAS_PAYMENT: 'Há recebimento lançado: estorne no Financeiro antes de cancelar.',
    COM_DATA_INVALID: 'Confira o e-mail e a data de nascimento.', COM_ALREADY: 'Esta pessoa já tem resposta neste comunicado.', PERMISSION_DENIED: 'Você não tem permissão para isso (valores exigem a permissão do Financeiro).'
  };
  function erro(e) {
    var t = String((e && (e.message || e.code)) || ''), k = Object.keys(MSG).filter(function (x) { return t.indexOf(x) >= 0; })[0];
    return k ? MSG[k] : (t.replace(/^[A-Z_]+:\s*/, '') || 'Não foi possível concluir.');
  }
  function reais(v) { return 'R$ ' + (Number(v) || 0).toFixed(2).replace('.', ',').replace(/\B(?=(\d{3})+(?!\d))/g, '.'); }
  function valorNum(t) { t = String(t || '').trim(); if (t.indexOf(',') >= 0) t = t.replace(/\./g, '').replace(',', '.'); else if (/^-?[1-9]\d{0,2}(\.\d{3})+$/.test(t)) t = t.replace(/\./g, ''); return t; }
  var TIPOS = { participar: 'Quero participar / Agora não', aceite: 'Aceito / Não aceito', presenca: 'Confirmo / Não vou' };
  var PAGTO = { pix: 'Pix', dinheiro: 'Dinheiro na secretaria', cartao: 'Cartão na secretaria', link: 'Link de pagamento' };
  var TIPO_PERG = { texto: 'Texto', numero: 'Número', simnao: 'Sim ou não', escolha: 'Escolha' };
  var SIT = { talking: ['Em conversa', 'lavender'], registered: ['Inscrito', 'success'], waitlist: ['Lista de espera', 'warning'], declined: ['Não vai', 'neutral'], team: ['Falar com equipe', 'coral'], cancelled: ['Cancelado', 'neutral'], confirmed: ['Confirmou', 'success'] };

  function chk(id, rotulo, marcado, extra) { return '<label class="g-check" style="display:flex;gap:8px;align-items:center;margin-top:6px"><input type="checkbox" id="' + id + '"' + (marcado ? ' checked' : '') + (extra || '') + '> ' + rotulo + '</label>'; }
  function campo(rotulo, html) { return '<label class="g-label" style="margin-top:8px;display:block">' + rotulo + '</label>' + html; }
  function input(cls, val, ph, tipo) { return '<input class="g-input ' + cls + '" type="' + (tipo || 'text') + '" value="' + esc(val == null ? '' : val) + '" placeholder="' + esc(ph || '') + '" aria-label="' + esc(ph || '') + '">'; }
  function select(cls, ops, val, extra) { return '<select class="g-select ' + cls + '"' + (extra || '') + '>' + Object.keys(ops).map(function (k) { return '<option value="' + esc(k) + '"' + (String(val) === k ? ' selected' : '') + '>' + esc(ops[k]) + '</option>'; }).join('') + '</select>'; }

  /* ── formulário do comunicado ── */
  function linhaOpcao(o) {
    o = o || {};
    return '<div class="cr-op" data-id="' + esc(o.id || '') + '" style="display:grid;grid-template-columns:2fr 1fr 1fr auto;gap:6px;margin-top:6px">' +
      input('cr-onome', o.nome, 'Nome (ex.: Adulto)') + input('cr-ovalor', o.valor == null ? '' : String(o.valor).replace('.', ','), 'Valor') + input('cr-ovagas', o.vagas, 'Vagas') +
      '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-cr="tirar" aria-label="Retirar opção">×</button></div>';
  }
  function linhaPergunta(q) {
    q = q || {};
    return '<div class="cr-pq" data-id="' + esc(q.id || '') + '" style="border:1px solid var(--g-line);border-radius:var(--g-r-md);padding:8px;margin-top:6px">' + input('cr-qtexto', q.texto, 'Pergunta') +
      '<div style="display:flex;gap:6px;flex-wrap:wrap;align-items:center;margin-top:6px">' + select('cr-qtipo', TIPO_PERG, q.tipo || 'texto', ' aria-label="Tipo da resposta" style="width:auto"') +
      '<label class="g-check"><input type="checkbox" class="cr-qobr"' + (q.obrigatoria !== false ? ' checked' : '') + '> Obrigatória</label>' +
      '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-cr="tirar">Retirar</button></div>' +
      '<div style="margin-top:6px">' + input('cr-qesc', q.escolhas, 'Opções da escolha, separadas por vírgula') + '</div></div>';
  }
  /* COM-RESP-2: blocos recolhidos; com a IA desligada a tela mostra só o essencial (a pessoa só confirma) */
  function bloco2(id, titulo, aberto, corpoHtml) {
    return '<details id="' + id + '" class="cr-sec" data-titulo="' + esc(titulo) + '"' + (aberto ? ' open' : '') + ' style="border-top:1px solid var(--g-line);margin-top:10px;padding-top:10px">' +
      '<summary class="g-card__title" style="cursor:pointer;min-height:32px"><span>' + esc(titulo) + '</span> <span class="cr-res g-hint"></span></summary>' + corpoHtml + '</details>';
  }
  function resumir() {
    var n = function (sel) { return document.querySelectorAll(sel).length; }, por = function (id, t) { var el = document.querySelector('#' + id + ' .cr-res'); if (el) el.textContent = t; };
    var o = n('#cr-ops .cr-op'), q = n('#cr-pqs .cr-pq'), d = n('#cr-s-dados input[id^="cr-d-"]:checked');
    por('cr-s-valores', o ? '· ' + o + (o === 1 ? ' opção' : ' opções') : '· nenhuma opção');
    por('cr-s-dados', q || d ? '· ' + [q ? q + (q === 1 ? ' pergunta' : ' perguntas') : '', d ? d + (d === 1 ? ' dado' : ' dados') : ''].filter(Boolean).join(', ') : '· nada a perguntar');
  }
  function formHtml(c, iaGeral) {
    var iaOff = iaGeral === false;
    var f = (c && S.forms[c.id]) || null, on = !!f; f = f || {};
    var ate = f.ate || '', pags = f.pagamentos || [], dados = f.dados || [];
    var camps = { '': 'Escolha a campanha…' };
    (S.camps || []).forEach(function (x) { if (['draft', 'planned', 'active'].indexOf(x.status) >= 0) camps[x.id] = x.nome; });
    if (f.campanhaId && !camps[f.campanhaId]) camps[f.campanhaId] = 'Campanha atual';
    return '<fieldset style="border:1px solid var(--g-line);border-radius:var(--g-r-lg);padding:12px;margin:12px 0 0" data-tinha="' + (on ? '1' : '') + '">' +
      chk('cr-on', '<b>Pedir resposta (confirmação ou aceite)</b>', on) +
      '<div id="cr-corpo"' + (on ? '' : ' hidden') + '>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:8px"><div>' + campo('Tipo de resposta', select('cr-tipo', TIPOS, f.tipo || 'participar', ' id="cr-tipo"')) +
      '</div><div>' + campo('Responder até (opcional)', '<input id="cr-ate" class="g-input" type="date" value="' + esc(ate) + '">') + '</div></div>' +
      (iaOff ? '<div class="g-alert g-alert--info" style="margin-top:10px">A IA está desligada: a pessoa só responde a confirmação. Não precisa preencher mais nada.</div>' : '') +
      '<div' + (iaOff ? ' hidden' : '') + '>' + chk('cr-ia', 'Se aceitar, a IA continua a conversa', f.iaContinua !== false) + '</div>' +
      (iaOff ? '<p class="g-hint" style="margin-top:8px">Opcional: o que estiver abaixo vale para quem completar a inscrição pelo app.</p>' : '') +
      bloco2('cr-s-valores', 'Valores e pagamento', !iaOff && f.iaContinua !== false,
        '<p class="g-hint">Vagas em branco = sem limite.</p>' +
        '<div id="cr-ops">' + (f.opcoes || []).map(linhaOpcao).join('') + '</div><button type="button" class="g-btn g-btn--outline g-btn--sm" data-cr="maisOp" style="margin-top:8px">+ Opção</button>' +
        chk('cr-qtd', 'Perguntar a quantidade de cada opção', f.perguntarQtd !== false) + chk('cr-espera', 'Vagas esgotadas: lista de espera', f.espera !== false) +
        campo('Formas de pagamento', Object.keys(PAGTO).map(function (k) { return chk('cr-pg-' + k, PAGTO[k], pags.indexOf(k) >= 0); }).join('')) +
        campo('Chave Pix e favorecido', '<input id="cr-pix" class="g-input" maxlength="200" value="' + esc(f.chavePix || '') + '">') +
        '<div style="display:grid;grid-template-columns:1fr 1fr;gap:8px"><div>' + campo('Parcelas (máximo)', '<input id="cr-parc" class="g-input" type="number" min="1" max="12" value="' + esc(f.parcelas || 1) + '">') +
        '</div><div>' + campo('Pagar até', '<input id="cr-pagarate" class="g-input" type="date" value="' + esc(f.pagarAte || '') + '">') + '</div></div>' +
        campo('Campanha do Financeiro que recebe os valores', select('cr-camp', camps, f.campanhaId || '', ' id="cr-camp"')) +
        '<p class="g-hint">' + (S.erroCamps ? 'Seu acesso não lista campanhas do Financeiro: comunicado com valor precisa ser salvo por quem tem essa permissão.' : 'Cada inscrição com valor vira conta a receber no nome da pessoa, nesta campanha.') + '</p>') +
      bloco2('cr-s-dados', 'Dados e perguntas', false,
        '<p class="g-hint">Nome e telefone sempre são conferidos. Quem não está na base ganha pré-cadastro de visitante.</p>' +
        chk('cr-d-nascimento', 'Pedir data de nascimento, se faltar', dados.indexOf('nascimento') >= 0) + chk('cr-d-email', 'Pedir e-mail, se faltar', dados.indexOf('email') >= 0) +
        '<div id="cr-pqs">' + (f.perguntas || []).map(linhaPergunta).join('') + '</div>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-cr="maisPq" style="margin-top:8px">+ Pergunta</button>') +
      // só servem à conversa da IA: somem com ela desligada (os valores salvos são mantidos)
      '<div' + (iaOff ? ' hidden' : '') + '>' + bloco2('cr-s-mais', 'Mais opções da IA', false,
        chk('cr-aberto', 'Quem não recebeu também pode pedir pelo WhatsApp', !!f.aberto) +
        chk('cr-conferir', 'Pedir para a pessoa conferir o resumo antes de registrar', f.conferir !== false) +
        campo('Outras informações que a IA pode usar', '<textarea id="cr-info" class="g-textarea" rows="4" maxlength="2000">' + esc(f.info || '') + '</textarea>')) + '</div>' +
      '</div></fieldset>';
  }
  /* devolve null quando não há nada a gravar; {erro} quando falta algo */
  function coletar() {
    var on = $('cr-on'); if (!on) return null;
    if (!on.checked) return on.closest('fieldset').getAttribute('data-tinha') ? { ativo: false } : null;
    var todas = function (sel) { return Array.prototype.slice.call(document.querySelectorAll(sel)); };
    var ops = todas('#cr-ops .cr-op').map(function (l) {
      return { id: l.getAttribute('data-id'), nome: l.querySelector('.cr-onome').value.trim(), valor: valorNum(l.querySelector('.cr-ovalor').value) || '0', vagas: l.querySelector('.cr-ovagas').value.trim() };
    }).filter(function (o) { return o.nome || o.valor !== '0' || o.vagas; });
    var pqs = todas('#cr-pqs .cr-pq').map(function (l) {
      return { id: l.getAttribute('data-id'), texto: l.querySelector('.cr-qtexto').value.trim(), tipo: l.querySelector('.cr-qtipo').value, escolhas: l.querySelector('.cr-qesc').value.trim(), obrigatoria: l.querySelector('.cr-qobr').checked };
    }).filter(function (q) { return q.texto; });
    var p = { ativo: true, tipo: $('cr-tipo').value, ate: $('cr-ate').value, iaContinua: $('cr-ia').checked, aberto: $('cr-aberto').checked, opcoes: ops, perguntarQtd: $('cr-qtd').checked,
      espera: $('cr-espera').checked, pagamentos: Object.keys(PAGTO).filter(function (k) { return $('cr-pg-' + k).checked; }), chavePix: $('cr-pix').value.trim(), parcelas: $('cr-parc').value,
      pagarAte: $('cr-pagarate').value, campanhaId: $('cr-camp').value, dados: ['nascimento', 'email'].filter(function (k) { return $('cr-d-' + k).checked; }), perguntas: pqs,
      info: $('cr-info').value.trim(), conferir: $('cr-conferir').checked };
    var abrir = function (m) { var d = $('cr-s-valores'); if (d) d.open = true; return { erro: m }; };
    if (ops.some(function (o) { return !o.nome; })) return abrir('Dê um nome a cada opção.');
    var pago = ops.some(function (o) { return Number(o.valor) > 0; });
    if (pago && !p.pagamentos.length) return abrir('Escolha a forma de pagamento.');
    if (pago && p.pagamentos.indexOf('pix') >= 0 && !p.chavePix) return abrir('Informe a chave Pix.');
    if (pago && !p.campanhaId) return abrir('Escolha a campanha do Financeiro que recebe os valores.');
    return { p: p };
  }

  /* ── dados da equipe ── */
  function carregar(ig) {
    S.igreja = ig;
    var a = rpc('atend_com_forms', { p_church_id: ig }).then(function (m) { S.forms = m || {}; S.falta = false; }, function (e) { S.forms = {}; S.falta = /atend_com_forms|does not exist|schema cache|PGRST202/i.test(String(e && (e.message || e.code))); });
    var b = S.camps ? null : rpc('v39_fin_campaigns', { p_church_id: ig }).then(function (l) { S.camps = Array.isArray(l) ? l : []; S.erroCamps = false; }, function () { S.erroCamps = true; });
    return Promise.all([a, b]);
  }
  function salvar(ig, id, p) { return rpc('atend_com_form_save', { p_church_id: ig, p_broadcast_id: id, p: p }); }
  function cartao(c) {
    var f = S.forms[c.id]; if (!f) return '';
    return '<div style="display:flex;justify-content:space-between;gap:8px;align-items:center;flex-wrap:wrap;margin:0 0 8px"><span class="g-badge g-badge--lavender">Pede resposta · ' + (+f.inscritos || 0) + ' inscrito(s) · ' + (+f.conversa || 0) + ' em andamento</span>' +
      '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-cr="quadro" data-v="' + esc(c.id) + '">Respostas</button></div>';
  }
  function detalhe(r, form) {
    var itens = (r.itens || []).map(function (i) { return i.qtd + ' × ' + i.nome; }).join(', ');
    var resp = (form.perguntas || []).filter(function (q) { return r.respostas && r.respostas[q.id]; }).map(function (q) { return q.texto + ' ' + r.respostas[q.id]; }).join(' · ');
    var pag = r.total > 0 ? reais(r.total) + (r.pagamento ? ' · ' + (PAGTO[r.pagamento] || r.pagamento) + (r.parcelas > 1 ? ' em ' + r.parcelas + 'x' : '') : '') + (r.compromissoId ? ' · recebido ' + reais(r.pago) : '') : '';
    return [itens, pag, resp, r.aviso ? 'Atenção: ' + r.aviso : '', r.motivo ? 'Motivo: ' + r.motivo : ''].filter(Boolean).map(esc).join('<br>');
  }
  function quadro(id) {
    modal('<h2 class="g-h2">Respostas</h2><p class="g-muted">Carregando…</p>');
    return rpc('atend_com_responses', { p_church_id: S.igreja, p_broadcast_id: id }).then(function (q) {
      S.q = { id: id, d: q };
      var l = q.linhas || [], n = function (s) { return l.filter(function (x) { return x.situacao === s; }).length; };
      var soma = function (k) { return l.filter(function (x) { return x.situacao === 'registered'; }).reduce(function (a, x) { return a + (Number(x[k]) || 0); }, 0); };
      var vagas = (q.vagas || []).filter(function (v) { return v.vagas; }).map(function (v) { return v.usadas + ' de ' + v.vagas + ' vagas de ' + v.nome; }).join(' · ');
      modal('<h2 class="g-h2">' + esc(q.titulo) + '</h2>' +
        '<div style="display:grid;grid-template-columns:repeat(4,1fr);gap:6px;text-align:center;margin:10px 0">' + [[n('registered') + n('confirmed'), 'Confirmados'], [n('talking') + n('team'), 'Em andamento'], [n('declined'), 'Não vão'], [q.semResposta, 'Sem resposta']].map(function (x) {
          return '<div style="border:1px solid var(--g-line);border-radius:var(--g-r-md);padding:8px 2px"><b style="display:block;font-size:20px">' + (+x[0] || 0) + '</b><span class="g-xs g-muted">' + x[1] + '</span></div>'; }).join('') + '</div>' +
        '<p class="g-hint">' + esc([vagas, soma('total') > 0 ? 'previsto ' + reais(soma('total')) + ' · recebido ' + reais(soma('pago')) : ''].filter(Boolean).join(' · ')) + '</p>' +
        (l.length ? l.map(function (r) {
          var st = SIT[r.situacao] || [r.situacao, 'neutral'];
          return '<div style="border-bottom:1px solid var(--g-line);padding:8px 0"><div style="display:flex;justify-content:space-between;gap:8px"><b>' + esc(r.nome) + '</b><span class="g-badge g-badge--' + st[1] + '">' + st[0] + '</span></div>' +
            '<div class="g-sm g-muted">' + detalhe(r, q.form) + '</div>' +
            (r.situacao !== 'cancelled' && r.situacao !== 'declined' ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-cr="cancelar" data-v="' + esc(r.id) + '">Cancelar inscrição</button>' : '') + '</div>';
        }).join('') : '<p class="g-muted">Ninguém respondeu ainda.</p>') +
        (soma('total') > 0 ? '<p class="g-hint">O recebimento é lançado em Financeiro › Campanhas, no compromisso de cada pessoa.</p>' : '') +
        '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-cr="fechar">Fechar</button>' +
        (+q.semResposta > 0 ? '<button type="button" class="g-btn g-btn--outline" data-cr="lembrar">Lembrar sem resposta</button>' : '') + '</div>');
    }, function (e) { fechar(); toast(erro(e), true); });
  }

  /* ── membro (Início) ── */
  function meus() {
    var ig = igreja(); if (!ig || (S.ig2 === ig && Date.now() - S.em < 60000)) return;
    S.ig2 = ig; S.em = Date.now();
    rpc('app_com_mine', { p_church_id: ig }).then(function (l) {
      var antes = JSON.stringify(S.meus); S.meus = Array.isArray(l) ? l : [];
      if (JSON.stringify(S.meus) !== antes) { var g = G(); if (g && g.render) g.render(); }
    }, function () { /* sem o SQL ou sem acesso: o quadro não aparece */ });
  }
  function bloco() {
    setTimeout(meus, 0);
    var l = S.ig2 === igreja() ? S.meus.filter(function (x) { return !x.minha || x.minha.situacao !== 'declined'; }) : [];
    if (!l.length) return '';
    return '<h2 class="g-section-title">Aguardando sua resposta</h2>' + l.map(function (x) {
      var m = x.minha, completa = !(x.opcoes || []).length && !(x.perguntas || []).length, so = m && m.situacao === 'confirmed';
      var feito = m && (m.situacao === 'registered' || m.situacao === 'waitlist' || (so && completa));
      return '<div class="g-card" style="margin-bottom:10px"><div class="g-card__body"><b>' + esc(x.titulo) + '</b><p class="g-muted" style="white-space:pre-wrap;margin:4px 0">' + esc(x.mensagem) + '</p>' +
        (feito ? '<p class="g-sm"><b>' + (SIT[m.situacao] || [''])[0] + '</b>' + (m.total > 0 ? ' · ' + reais(m.total) : '') + (m.pagamento === 'pix' && x.chavePix && m.situacao === 'registered' ? ' · Pix: ' + esc(x.chavePix) : '') + '</p>'
          : (so ? '<p class="g-sm"><b>Você confirmou.</b> Falta completar sua inscrição.</p>' : '') + '<div class="g-actions" style="justify-content:flex-start"><button type="button" class="g-btn g-btn--primary g-btn--sm" data-cr="responder" data-v="' + esc(x.root) + '">' + (so ? 'Completar' : 'Responder') + '</button></div>') + '</div></div>';
    }).join('');
  }
  function responder(root) {
    var x = S.meus.filter(function (y) { return y.root === root; })[0]; if (!x) return;
    S.aberto = x;
    var rot = (TIPOS[x.tipo] || TIPOS.participar).split(' / ');
    modal('<h2 class="g-h2">' + esc(x.titulo) + '</h2>' + (x.ate ? '<p class="g-hint">Responder até ' + esc(x.ate.split('-').reverse().join('/')) + '</p>' : '') +
      (x.info ? '<p class="g-muted" style="white-space:pre-wrap">' + esc(x.info) + '</p>' : '') +
      (x.opcoes || []).map(function (o) {
        return campo(esc(o.nome) + (Number(o.valor) > 0 ? ' · ' + reais(o.valor) : ''), x.perguntarQtd ? '<input class="g-input cr-rq" type="number" min="0" max="99" value="0" data-id="' + esc(o.id) + '" aria-label="Quantidade">'
          : '<label class="g-check"><input type="checkbox" class="cr-rc" data-id="' + esc(o.id) + '"> Quero</label>');
      }).join('') +
      (x.perguntas || []).map(function (q) {
        var ops = { '': 'Escolha…' };
        (q.tipo === 'simnao' ? ['Sim', 'Não'] : String(q.escolhas || '').split(',')).forEach(function (v) { v = v.trim(); if (v) ops[v] = v; });
        return campo(esc(q.texto) + (q.obrigatoria ? '' : ' (opcional)'), q.tipo === 'simnao' || q.tipo === 'escolha' ? select('cr-rp', ops, '', ' data-id="' + esc(q.id) + '"')
          : '<input class="g-input cr-rp" data-id="' + esc(q.id) + '" maxlength="500" type="' + (q.tipo === 'numero' ? 'number' : 'text') + '">');
      }).join('') +
      ((x.dados || []).indexOf('nascimento') >= 0 ? campo('Data de nascimento (se ainda não está no cadastro)', '<input id="cr-rnasc" class="g-input" type="date">') : '') +
      ((x.dados || []).indexOf('email') >= 0 ? campo('E-mail (se ainda não está no cadastro)', '<input id="cr-rmail" class="g-input" type="email">') : '') +
      ((x.pagamentos || []).length ? campo('Pagamento', select('cr-rpag', Object.assign({ '': 'Escolha…' }, x.pagamentos.reduce(function (a, k) { a[k] = PAGTO[k]; return a; }, {})), '', ' id="cr-rpag"')) +
        (x.parcelas > 1 ? campo('Parcelas (até ' + x.parcelas + ')', '<input id="cr-rparc" class="g-input" type="number" min="1" max="' + x.parcelas + '" value="1">') : '') : '') +
      '<p id="cr-total" class="g-sm" style="margin-top:8px"></p>' +
      '<div class="g-actions" style="margin-top:12px"><button type="button" class="g-btn g-btn--ghost" data-cr="recusar">' + esc(rot[1]) + '</button><button type="button" class="g-btn g-btn--primary" data-cr="aceitar">' + esc(rot[0]) + '</button></div>');
    somar();
  }
  function itensForm() {
    return Array.prototype.slice.call(document.querySelectorAll('#g2cr-m .cr-rq, #g2cr-m .cr-rc')).map(function (el) {
      return { id: el.getAttribute('data-id'), qtd: el.type === 'checkbox' ? (el.checked ? 1 : 0) : Math.max(0, parseInt(el.value, 10) || 0) };
    });
  }
  function somar() {
    var el = $('cr-total'), x = S.aberto; if (!el || !x) return;
    var t = itensForm().reduce(function (a, i) { var o = (x.opcoes || []).filter(function (y) { return y.id === i.id; })[0]; return a + (o ? Number(o.valor) * i.qtd : 0); }, 0);
    el.textContent = t > 0 ? 'Total: ' + reais(t) : '';
  }
  function enviar(aceitar, bt) {
    var x = S.aberto; if (!x) return;
    var p = { aceitar: aceitar };
    if (aceitar) {
      p.itens = itensForm(); p.respostas = {};
      document.querySelectorAll('#g2cr-m .cr-rp').forEach(function (el) { p.respostas[el.getAttribute('data-id')] = el.value.trim(); });
      p.dados = { nascimento: ($('cr-rnasc') || {}).value || '', email: ($('cr-rmail') || {}).value || '' };
      p.pagamento = ($('cr-rpag') || {}).value || ''; p.parcelas = ($('cr-rparc') || {}).value || '';
    }
    bt.disabled = true;
    rpc('app_com_answer', { p_church_id: igreja(), p_root: x.root, p: p }).then(function (r) {
      fechar(); toast(!aceitar ? 'Resposta registrada ✓' : r && r.status === 'waitlist' ? 'Você entrou na lista de espera.' : 'Inscrição registrada ✓');
      S.em = 0; meus();
    }, function (e) { bt.disabled = false; toast(erro(e), true); });
  }

  document.addEventListener('change', function (ev) {
    if (ev.target.id === 'cr-on') { $('cr-corpo').hidden = !ev.target.checked; resumir(); }
    else if (ev.target.id === 'cr-ia') $('cr-s-valores').open = ev.target.checked;
    else if (ev.target.classList && (ev.target.classList.contains('cr-rc'))) somar();
  });
  // o resumo de cada bloco é atualizado ao abrir ou fechar ('toggle' não borbulha: captura)
  document.addEventListener('toggle', function (ev) { if (ev.target.classList && ev.target.classList.contains('cr-sec')) resumir(); }, true);
  document.addEventListener('input', function (ev) { if (ev.target.classList && ev.target.classList.contains('cr-rq')) somar(); });
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-cr]'); if (!t) return;
    ev.preventDefault(); ev.stopPropagation();
    var a = t.getAttribute('data-cr'), v = t.getAttribute('data-v');
    if (a === 'maisOp') $('cr-ops').insertAdjacentHTML('beforeend', linhaOpcao());
    else if (a === 'maisPq') $('cr-pqs').insertAdjacentHTML('beforeend', linhaPergunta());
    else if (a === 'tirar') t.closest('.cr-op, .cr-pq').remove();
    else if (a === 'fechar') fechar();
    else if (a === 'quadro') quadro(v);
    else if (a === 'responder') responder(v);
    else if (a === 'aceitar') enviar(true, t);
    else if (a === 'recusar') enviar(false, t);
    else if (a === 'lembrar') {
      t.disabled = true;
      rpc('atend_com_remind', { p_church_id: S.igreja, p_broadcast_id: S.q.id }).then(function (r) { fechar(); toast('Lembrete na fila para ' + (r && r.pessoas) + ' pessoa(s) ✓'); }, function (e) { t.disabled = false; toast(erro(e), true); });
    } else if (a === 'cancelar') {
      if (!window.gPedirTexto) return toast('Atualize o app para cancelar.', true);
      var volta = S.q.id;
      window.gPedirTexto({ titulo: 'Cancelar inscrição', texto: 'Informe o motivo. A conta a receber também é cancelada.', obrigatorio: true }).then(function (motivo) {
        if (!motivo) return;
        rpc('atend_com_cancel', { p_church_id: S.igreja, p_response_id: v, p_reason: motivo }).then(function () { toast('Inscrição cancelada ✓'); quadro(volta); }, function (e) { toast(erro(e), true); });
      });
    }
  }, true);

  window.__gComResp = { carregar: carregar, resumir: resumir, formHtml: formHtml, coletar: coletar, salvar: salvar, cartao: cartao, bloco: bloco, erro: erro };
  console.log('[2Gather] comunicado com resposta COM-RESP-2');
})();
