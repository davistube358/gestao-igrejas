/* 2Gather v39 · Vaquinha do ministério e pedido ao pastor · VAQ-3
   Carregar DEPOIS do app_v39_ministerios.js (usa G2_MIN._u). Requer no Supabase: sql/VAQ_1_aplicar.sql.
   A vaquinha é separada do Financeiro (não gera lançamento). O pedido ao pastor é uma despesa e segue a aprovação do Financeiro. */
(function () {
  'use strict';
  var VERSAO = 'VAQ-3';
  if (window.G2_VAQ) return;
  var K = window.G2_VAQ = { versao: VERSAO };
  console.info('[2Gather] vaquinha ' + VERSAO);

  var BUCKET = '2gather-media';
  var D = {}, CARREGANDO = {}, IMG = {}, MIN = null, FORM = null;

  function U() { return window.G2_MIN._u; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function brl(v) { return Number(v || 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }); }
  function dataBr(s) { var p = String(s || '').slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] + '/' + p[0] : ''; }
  function hoje() { var d = new Date(); return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function chave() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 10); }
  function erro(e) {
    var m = '';
    try { m = JSON.parse(e.details).message; } catch (x) { /* sem detalhe */ }
    if (e && e.message === 'PERMISSION_DENIED') m = 'Somente o líder do ministério.';
    if (e && e.message === 'FIN_REASON_REQUIRED') m = 'Informe o motivo.';
    return m || (e && e.message) || 'Não foi possível concluir. Tente de novo.';
  }
  function num(s) {   // "1.234,50" ou "1234.50"
    var t = String(s || '').replace(/[^\d.,]/g, '');
    if (t.indexOf(',') >= 0) t = t.replace(/\./g, '').replace(',', '.');
    else if (/^\d{1,3}(\.\d{3})+$/.test(t)) t = t.replace(/\./g, '');
    var n = parseFloat(t); return isFinite(n) ? Math.round(n * 100) / 100 : 0;
  }
  function emReais(v) { return v ? Number(v).toFixed(2).replace('.', ',') : ''; }

  function css() {
    if ($('g2vaq-css')) return;
    var s = document.createElement('style'); s.id = 'g2vaq-css';
    s.textContent = '.vq-bar{height:12px;border-radius:var(--g-r-full);background:var(--g-cloud);overflow:hidden;margin:10px 0 6px}.vq-bar i{display:block;height:100%;background:var(--g-coral);border-radius:var(--g-r-full)}' +
      '.vq-card{margin-top:12px}.vq-img{height:150px;border-radius:var(--g-r-lg);background:var(--g-placeholder) center/cover no-repeat;margin-bottom:10px}' +
      '.vq-row{display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap}.vq-acts{display:flex;gap:8px;flex-wrap:wrap;margin-top:10px}' +
      '.vq-big{font:800 24px var(--g-font-display);color:var(--g-ink)}.vq-full{width:100%;justify-content:center;margin-top:10px}' +
      '.vq-festa{position:fixed;inset:0;z-index:10000;background:var(--g-ink);color:var(--g-surface);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;padding:24px;text-align:center;overflow:hidden}' +
      '.vq-festa h2{font:800 30px var(--g-font-display);color:var(--g-surface);margin:0}.vq-gift{width:180px;height:180px;overflow:visible}' +
      '.vq-lid{transform-origin:20px 50px;animation:vqlid .9s var(--g-ease) .7s forwards}.vq-box{transform-origin:65px 120px;animation:vqshake .7s ease-in-out}' +
      '@keyframes vqshake{20%{transform:rotate(-6deg)}40%{transform:rotate(6deg)}60%{transform:rotate(-4deg)}80%{transform:rotate(4deg)}}@keyframes vqlid{to{transform:translate(-18px,-42px) rotate(-28deg)}}' +
      '.vq-spark{position:absolute;width:7px;height:7px;border-radius:var(--g-r-full);opacity:0;animation:vqboom 1.5s ease-out infinite}' +
      '@keyframes vqboom{0%{transform:translate(0,0) scale(1);opacity:0}8%{opacity:1}100%{transform:translate(var(--x),var(--y)) scale(.3);opacity:0}}' +
      '@media (prefers-reduced-motion:reduce){.vq-lid{animation-duration:.01s;animation-delay:0s}.vq-box,.vq-spark{animation:none}}';
    document.head.appendChild(s);
  }

  /* ───────── dados ───────── */
  function carregar(min) {
    if (CARREGANDO[min]) return;
    CARREGANDO[min] = true;
    U().rpc('v39_vaq_painel', { p_ministry_id: min }).then(function (r) { D[min] = r || {}; D[min].lido = Date.now(); }, function (e) { D[min] = { erro: erro(e) }; })
      .then(function () { CARREGANDO[min] = false; U().pintar(); festaPendente(min); });
  }
  function recarregar() { if (MIN) { delete D[MIN.id]; U().pintar(); } }
  function urlImg(path) {
    if (!path) return '';
    var c = IMG[path]; if (c && c.ate > Date.now()) return c.url;
    if (!c) {
      IMG[path] = { url: '', ate: 0 };
      U().cliente().then(function (cl) { return cl.storage.from(BUCKET).createSignedUrl(path, 3600); }).then(function (r) {
        if (r && r.data) { IMG[path] = { url: r.data.signedUrl, ate: Date.now() + 3000000 }; U().pintar(); }
      }).catch(function () {});
    }
    return '';
  }

  /* ───────── tela ───────── */
  var ST_PED = { draft: ['Rascunho', 'neutral'], pending_approval: ['Aguardando pastor', 'warning'], approved: ['Aprovado: pode seguir', 'success'],
    rejected: ['Recusado', 'danger'], correction_requested: ['Pediram ajuste', 'warning'], paid: ['Pago', 'success'], partially_paid: ['Pago em parte', 'success'],
    cancelled: ['Cancelado', 'neutral'], reversed: ['Estornado', 'neutral'] };
  function badge(t, tom) { return '<span class="g-badge g-badge--' + tom + '">' + esc(t) + '</span>'; }
  function bt(acao, id, rotulo, tipo) { return '<button class="g-btn g-btn--' + (tipo || 'outline') + ' g-btn--sm" data-vq="' + acao + '" data-v="' + esc(id) + '">' + rotulo + '</button>'; }

  function cardVaq(v, lid) {
    var pct = Math.min(100, Math.round(Number(v.recebido) / Number(v.meta) * 100)), falta = Math.max(0, Number(v.meta) - Number(v.recebido)), foto = urlImg(v.foto);
    var h = '<div class="g-card vq-card">' + (v.foto ? '<div class="vq-img"' + (foto ? ' style="background-image:url(\'' + esc(foto) + '\')"' : '') + '></div>' : '') +
      '<div class="vq-row"><b>' + esc(v.titulo) + '</b>' + (v.status === 'reached' ? badge('Conseguimos!', 'success') : v.status === 'cancelled' ? badge('Cancelada', 'neutral') : badge(pct + '%', 'lavender')) + '</div>' +
      (v.descricao ? '<div class="sb">' + esc(v.descricao) + '</div>' : '') +
      '<div class="vq-bar"><i style="width:' + pct + '%"></i></div><div><span class="vq-big">' + brl(v.recebido) + '</span> <span class="sb">de ' + brl(v.meta) + (falta && v.status === 'open' ? ' · faltam ' + brl(falta) : '') + '</span></div>' +
      '<div class="sb">De ' + dataBr(v.inicio) + ' a ' + dataBr(v.fim) + '</div>';
    if (v.status === 'cancelled') return h + '<div class="sb">Motivo: ' + esc(v.motivo) + '</div></div>';
    h += '<div class="sb">' + (v.mensal ? '<b>Sua parte: ' + brl(v.mensal) + ' por mês.</b> ' : '') + 'Você já ajudou com ' + brl(v.meu) + '.</div>';
    var a = [];
    if (v.pix) a.push(bt('pix', v.id, 'Copiar PIX'));
    if (lid) a.push(bt('baixa', v.id, 'Recebi dinheiro', 'primary'), bt('editar', v.id, 'Editar'), v.podeExcluir ? bt('excluir', v.id, 'Excluir', 'ghost') : bt('cancelar', v.id, 'Cancelar', 'ghost'));
    if (v.status === 'reached') { a.push(bt('festa', v.id, 'Ver a festa')); if (lid) a.push(bt('pedirVaq', v.id, 'Pedir a compra')); }
    h += '<div class="vq-acts">' + a.join('') + '</div>';
    if (lid && (v.lancamentos || []).length) h += '<details style="margin-top:10px"><summary>Valores recebidos (' + v.lancamentos.length + ')</summary>' + v.lancamentos.map(function (l) {
      var estornado = l.status === 'reversed';
      return '<div class="vq-row" style="margin-top:8px"><div><div>' + esc(l.nome) + ' · ' + brl(l.valor) + '</div><div class="sb">' + dataBr(l.data) + ' · ' + (l.forma === 'pix' ? 'PIX' : 'Dinheiro') +
        (estornado ? ' · desfeito: ' + esc(l.motivo) : '') + '</div></div>' + (estornado ? badge('Desfeito', 'neutral') : bt('estornar', l.id, 'Desfazer', 'ghost')) + '</div>';
    }).join('') + '</details>';
    return h + '</div>';
  }
  function cardPed(q) {
    var st = ST_PED[q.status] || [q.status, 'neutral'], a = [];
    if (q.status === 'correction_requested') a.push(bt('ajustar', q.id, 'Ajustar e reenviar', 'primary'));
    if (q.status === 'pending_approval' || q.status === 'correction_requested' || q.status === 'approved') a.push(bt('cancelarPed', q.id, 'Cancelar pedido', 'ghost'));
    return '<div class="g-card vq-card"><div class="vq-row"><b>' + esc(q.oQue) + '</b>' + badge(st[0], st[1]) + '</div><div class="sb">' + brl(q.aprovado || q.valor) + ' · pedido em ' + dataBr(q.data) + '</div>' +
      '<div class="sb">' + esc(q.porque) + '</div>' + (/^https?:\/\//i.test(q.link || '') ? '<div class="sb"><a href="' + esc(q.link) + '" target="_blank" rel="noopener noreferrer">Abrir o link</a></div>' : '') +
      (q.motivo ? '<div class="sb"><b>Motivo:</b> ' + esc(q.motivo) + '</div>' : '') + (a.length ? '<div class="vq-acts">' + a.join('') + '</div>' : '') + '</div>';
  }
  K.tela = function (m) {
    css(); MIN = m;
    var d = D[m.id];
    if (!d) { carregar(m.id); return '<div class="g-card vq-card"><div class="g-empty">Carregando…</div></div>'; }
    if (d.lido && Date.now() - d.lido > 60000) carregar(m.id);   // relê para mostrar a decisão do pastor e baixas de outros
    if (d.erro) return '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>' + bt('atualizar', m.id, 'Tentar de novo');
    var h = '';
    if (d.lider && m.status === 'active') h += '<button class="g-btn g-btn--primary g-btn--lg vq-full" data-vq="nova">+ Nova vaquinha</button>' +
      '<button class="g-btn g-btn--secondary g-btn--lg vq-full" data-vq="pedir">Pedir ao pastor</button>';
    h += (d.vaquinhas || []).map(function (v) { return cardVaq(v, d.lider); }).join('') || '<div class="g-card vq-card"><div class="g-empty">Nenhuma vaquinha por enquanto.</div></div>';
    if (d.lider && (d.pedidos || []).length) h += '<h3 class="g-section-title" style="margin-top:20px">Pedidos ao pastor</h3>' + d.pedidos.map(cardPed).join('');
    return h;
  };

  /* ───────── formulários ───────── */
  function campo(id, rotulo, valor, extra) { return '<div class="g-field"><label class="g-label" for="' + id + '">' + rotulo + '</label><input class="g-input" id="' + id + '" value="' + esc(valor || '') + '" ' + (extra || '') + '></div>'; }
  function area(id, rotulo, valor) { return '<div class="g-field"><label class="g-label" for="' + id + '">' + rotulo + '</label><textarea class="g-input" id="' + id + '" rows="3">' + esc(valor || '') + '</textarea></div>'; }
  function janela(titulo, corpo, botao, acao) {
    U().modal('<h2 class="g-h2">' + titulo + '</h2>' + corpo + '<button class="g-btn g-btn--primary g-btn--lg vq-full" id="vq-ok" data-vq="' + acao + '">' + botao + '</button>' +
      '<button class="g-btn g-btn--outline vq-full" data-a="fechar">Voltar</button>');
  }
  function acha(lista, id) { return (((D[MIN.id] || {})[lista]) || []).filter(function (x) { return x.id === id; })[0]; }

  function formVaq(v) {
    v = v || { inicio: hoje() };
    FORM = { id: v.id || null, foto: null, sugerir: !v.id };
    janela(v.id ? 'Editar vaquinha' : 'Nova vaquinha',
      '<div class="g-field"><label class="g-label" for="vq-foto">Foto (opcional)</label><input class="g-input" type="file" accept="image/*" id="vq-foto"></div>' +
      campo('vq-titulo', 'Objetivo', v.titulo, 'maxlength="120" placeholder="Ex.: Som novo"') + area('vq-desc', 'Descrição', v.descricao) +
      campo('vq-meta', 'Valor total (R$)', emReais(v.meta), 'inputmode="decimal"') + campo('vq-inicio', 'Começa', v.inicio, 'type="date"') + campo('vq-fim', 'Termina', v.fim, 'type="date"') +
      campo('vq-mensal', 'Cada um ajuda com (R$ por mês)', emReais(v.mensal), 'inputmode="decimal"') + '<div class="sb" id="vq-conta"></div>' +
      campo('vq-pix', 'Chave PIX para receber (opcional)', v.pix, 'maxlength="140"'),
      v.id ? 'Salvar' : 'Criar e avisar a todos', 'salvarVaq');
    conta();
  }
  function meses() {
    var a = String(($('vq-inicio') || {}).value || ''), b = String(($('vq-fim') || {}).value || '');
    if (!a || !b || b < a) return 0;
    var dias = (new Date(b + 'T12:00') - new Date(a + 'T12:00')) / 86400000 + 1;
    return Math.max(1, Math.round(dias / 30.4));
  }
  function conta() {
    var el = $('vq-conta'); if (!el || !FORM) return;
    var meta = num($('vq-meta').value), m = meses(), p = Number((D[MIN.id] || {}).membros || 0), campoM = $('vq-mensal');
    if (FORM.sugerir && meta && m && p) campoM.value = emReais(Math.ceil(meta / p / m));
    var v = num(campoM.value);
    el.textContent = (v && m && p) ? p + ' pessoas × ' + m + ' mês(es) × ' + brl(v) + ' = ' + brl(p * m * v) + (p * m * v >= meta ? '. Fecha a meta.' : '. Não fecha a meta.') : '';
  }
  function reduzir(file) {
    return new Promise(function (ok, falha) {
      var img = new Image(), url = URL.createObjectURL(file);
      img.onload = function () {
        var f = Math.min(1, 1200 / img.width), c = document.createElement('canvas');
        c.width = Math.round(img.width * f); c.height = Math.round(img.height * f);
        c.getContext('2d').drawImage(img, 0, 0, c.width, c.height); URL.revokeObjectURL(url);
        c.toBlob(function (b) { if (b) ok(b); else falha(new Error('Foto inválida.')); }, 'image/jpeg', 0.82);
      };
      img.onerror = function () { URL.revokeObjectURL(url); falha(new Error('Foto inválida.')); };
      img.src = url;
    });
  }
  function enviarFoto(min) {
    var f = $('vq-foto') && $('vq-foto').files[0];
    if (!f) return Promise.resolve(null);
    var caminho = U().igrejaId() + '/ministerios/' + min + '/vaq-' + Date.now() + '.jpg';
    return Promise.all([reduzir(f), U().cliente()]).then(function (r) {
      return r[1].storage.from(BUCKET).upload(caminho, r[0], { contentType: 'image/jpeg', upsert: false });
    }).then(function (u) { if (u.error) throw u.error; return caminho; });
  }

  function formBaixa(v) {
    FORM = { vaqId: v.id, chave: chave() };
    janela('Recebi dinheiro',
      '<div class="g-field"><label class="g-label" for="vq-pessoa">De quem</label><select class="g-input" id="vq-pessoa"><option value="">Escolha a pessoa</option>' +
      (v.pessoas || []).map(function (p) { return '<option value="' + esc(p.pessoaId) + '">' + esc(p.nome) + ' (já deu ' + brl(p.total) + ')</option>'; }).join('') + '</select></div>' +
      campo('vq-valor', 'Valor (R$)', emReais(v.mensal), 'inputmode="decimal"') +
      '<div class="g-field"><label class="g-label" for="vq-forma">Como recebeu</label><select class="g-input" id="vq-forma"><option value="pix">PIX</option><option value="cash">Dinheiro</option></select></div>' +
      campo('vq-data', 'Quando', hoje(), 'type="date" max="' + hoje() + '"'), 'Confirmar', 'salvarBaixa');
  }
  function formPedido(q) {
    FORM = { id: q.id || null, chave: chave() };
    janela('Pedido ao pastor', '<div class="sb">A igreja paga, se for aprovado.</div>' +
      campo('vq-oque', 'O que precisa', q.oQue, 'maxlength="200"') + area('vq-porque', 'Por que precisa (objetivo)', q.porque) +
      campo('vq-link', 'Link do produto (opcional)', q.link, 'type="url" placeholder="https://"') + campo('vq-vl', 'Valor (R$)', emReais(q.valor), 'inputmode="decimal"'),
      'Enviar ao pastor', 'salvarPedido');
  }

  function salvar(promessa, msg, depois) {
    var b = $('vq-ok'); if (b) b.disabled = true;
    promessa.then(function (r) { U().fecharModal(); U().toast(msg); recarregar(); if (depois) depois(r); })
      .catch(function (e) { if (b) b.disabled = false; U().toast(erro(e), true); });
  }
  function comMotivo(texto, fn, msg) {
    window.gPedirTexto({ texto: texto, valor: '' }).then(function (mot) {
      mot = String(mot || '').trim(); if (!mot) return;
      fn(mot).then(function () { U().toast(msg); recarregar(); }).catch(function (e) { U().toast(erro(e), true); });
    });
  }

  /* ───────── festa: presente abrindo e fogos ───────── */
  function festa(v) {
    css();
    var el = document.createElement('div');
    el.className = 'vq-festa'; el.setAttribute('role', 'dialog'); el.setAttribute('aria-label', 'Meta atingida');
    el.innerHTML = '<svg class="vq-gift" viewBox="0 0 130 130" aria-hidden="true"><g class="vq-box"><rect x="24" y="62" width="82" height="62" rx="6" fill="var(--g-coral)"/><rect x="58" y="62" width="14" height="62" fill="var(--g-surface)"/>' +
      '<g class="vq-lid"><rect x="18" y="44" width="94" height="20" rx="5" fill="var(--g-coral-600)"/><rect x="58" y="44" width="14" height="20" fill="var(--g-surface)"/>' +
      '<path d="M65 44C50 20 30 30 40 40s25 4 25 4c0 0 15 6 25-4s-10-20-25 4z" fill="none" stroke="var(--g-surface)" stroke-width="6" stroke-linejoin="round"/></g></g></svg>' +
      '<h2>Conseguimos!</h2><div>' + esc(v.titulo) + ' · ' + brl(v.meta) + '</div><button class="g-btn g-btn--primary g-btn--lg">Fechar</button>';
    var cores = ['--g-coral', '--g-lavender', '--g-surface', '--g-warning'];
    [[22, 22, 1.2], [76, 18, 1.6], [50, 10, 2.1], [14, 62, 2.4], [86, 58, 1.9]].forEach(function (f, i) {
      for (var k = 0; k < 18; k++) {
        var s = document.createElement('i'), a = k / 18 * Math.PI * 2, r = 55 + (k % 3) * 18;
        s.className = 'vq-spark';
        s.style.cssText = 'left:' + f[0] + '%;top:' + f[1] + '%;background:var(' + cores[(i + k % 2) % 4] + ');--x:' + Math.cos(a) * r + 'px;--y:' + (Math.sin(a) * r + 16) + 'px;animation-delay:' + f[2] + 's';
        el.appendChild(s);
      }
    });
    el.querySelector('button').onclick = function () { el.remove(); };
    document.body.appendChild(el);
    try { localStorage.setItem('g2vaq-festa-' + v.id, '1'); } catch (e) { /* sem armazenamento */ }
  }
  K.festa = festa;
  function festaPendente(min) {
    if (!MIN || MIN.id !== min) return;
    var v = ((D[min] || {}).vaquinhas || []).filter(function (x) {
      try { return x.status === 'reached' && !localStorage.getItem('g2vaq-festa-' + x.id); } catch (e) { return false; }
    })[0];
    if (v) festa(v);
  }

  /* ───────── ações ───────── */
  var A = {
    atualizar: recarregar,
    nova: function () { formVaq(null); },
    editar: function (id) { formVaq(acha('vaquinhas', id)); },
    salvarVaq: function () {
      var min = MIN.id, f = FORM;
      var p = { id: f.id, ministerioId: min, titulo: $('vq-titulo').value.trim(), descricao: $('vq-desc').value.trim(), meta: num($('vq-meta').value),
        mensal: num($('vq-mensal').value) || '', inicio: $('vq-inicio').value, fim: $('vq-fim').value, pix: $('vq-pix').value.trim() };
      if (!p.titulo || !p.meta || !p.inicio || !p.fim) return U().toast('Preencha objetivo, valor e datas.', true);
      salvar(enviarFoto(min).then(function (foto) { p.foto = foto; return U().rpc('v39_vaq_save', { p: p }); }), f.id ? 'Vaquinha salva.' : 'Vaquinha criada.');
    },
    baixa: function (id) { formBaixa(acha('vaquinhas', id)); },
    salvarBaixa: function () {
      var f = FORM, v = acha('vaquinhas', f.vaqId), valor = num($('vq-valor').value), pessoa = $('vq-pessoa').value;
      if (!pessoa || !valor) return U().toast('Escolha a pessoa e o valor.', true);
      salvar(U().rpc('v39_vaq_baixa', { p: { vaqId: f.vaqId, pessoaId: pessoa, valor: valor, forma: $('vq-forma').value, data: $('vq-data').value, chave: f.chave } }),
        'Valor registrado.', function (r) { if (r && r.atingiu) festa(v); });
    },
    estornar: function (id) { comMotivo('Desfazer este valor. Informe o motivo:', function (m) { return U().rpc('v39_vaq_estorno', { p_id: id, p_reason: m }); }, 'Valor desfeito.'); },
    excluir: async function (id) {
      if (!(await window.__gc.gPergunta('Excluir a vaquinha?', 'Excluir esta vaquinha? Ela ainda não começou e sai da lista.', 'Excluir'))) return;
      U().rpc('v39_vaq_cancelar', { p_id: id, p_reason: '' }).then(function () { U().toast('Vaquinha excluída.'); recarregar(); }).catch(function (e) { U().toast(erro(e), true); });
    },
    cancelar: function (id) { comMotivo('Cancelar a vaquinha. Informe o motivo:', function (m) { return U().rpc('v39_vaq_cancelar', { p_id: id, p_reason: m }); }, 'Vaquinha cancelada.'); },
    pix: function (id) {
      var v = acha('vaquinhas', id);
      navigator.clipboard.writeText(v.pix).then(function () { U().toast('PIX copiado.'); }, function () { U().toast('PIX: ' + v.pix); });
    },
    festa: function (id) { festa(acha('vaquinhas', id)); },
    pedir: function () { formPedido({}); },
    pedirVaq: function (id) { var v = acha('vaquinhas', id); formPedido({ oQue: v.titulo, porque: v.descricao, valor: v.meta }); },
    ajustar: function (id) { formPedido(acha('pedidos', id)); },
    salvarPedido: function () {
      var f = FORM, p = { id: f.id, ministerioId: MIN.id, oQue: $('vq-oque').value.trim(), porque: $('vq-porque').value.trim(), link: $('vq-link').value.trim(), valor: num($('vq-vl').value), chave: f.chave };
      if (!p.oQue || !p.porque || !p.valor) return U().toast('Diga o que precisa, por quê e o valor.', true);
      salvar(U().rpc('v39_vaq_pedido_enviar', { p: p }), 'Pedido enviado ao pastor.');
    },
    cancelarPed: function (id) { comMotivo('Cancelar o pedido. Informe o motivo:', function (m) { return U().rpc('v39_vaq_pedido_cancelar', { p_id: id, p_reason: m }); }, 'Pedido cancelado.'); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-vq]'); if (!t) return;
    var fn = A[t.getAttribute('data-vq')]; if (fn) { ev.preventDefault(); fn(t.getAttribute('data-v')); }
  });
  document.addEventListener('input', function (ev) {
    var id = ev.target && ev.target.id;
    if (!FORM || ['vq-meta', 'vq-inicio', 'vq-fim', 'vq-mensal'].indexOf(id) < 0) return;
    if (id === 'vq-mensal') FORM.sugerir = false;
    conta();
  });
})();
