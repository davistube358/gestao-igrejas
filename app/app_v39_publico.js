/* 2Gather v39 - PUBLICO-2: configuracao da pagina publica (/app/?igreja=) e QR Code das cadeiras.
   Modulo independente: abre por qualquer elemento [data-publico]. Master configura; Pastor publica a palavra.
   Quem decide e o banco (v39_public_*). */
(function () {
  'use strict';
  var el = null, d = null, capaNova = '', abaPub = 'aparece';
  function G() { return window.__gc || null; }
  function cfg() { return G() ? G().cfg() : {}; }
  function ig() { return cfg().usuario && cfg().usuario.igrejaId; }
  function toast(m) { if (G()) G().toast(m); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function cliente() { var V = window.G2_V39 || {}; return Promise.resolve(!V.client && V.init ? V.init() : null).then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client; }); }
  function rpc(n, a) { return cliente().then(function (c) { return c.schema('app').rpc(n, a); }).then(function (r) { if (r.error) throw r.error; return r.data; }); }
  function erro(e) { var m = String((e && (e.message || e.details)) || e); toast(/PERMISSION|ACCESS/.test(m) ? 'Seu perfil não permite esta ação.' : m.replace(/^[A-Z_]+:\s*/, '')); }
  function url() { return 'https://2gather.app.br/app/?igreja=' + encodeURIComponent(d.slug); }
  function $(s) { return el.querySelector(s); }
  function todos(s) { return Array.prototype.slice.call(el.querySelectorAll(s)); }

  function campo(id, rot, val, extra) { return '<div class="g-field"><label class="g-field-label" for="' + id + '">' + rot + '</label><input class="g-input" id="' + id + '" value="' + esc(val) + '" ' + (extra || '') + '></div>'; }
  function area(id, rot, val, linhas, max) { return '<div class="g-field"><label class="g-field-label" for="' + id + '">' + rot + '</label><textarea class="g-textarea" id="' + id + '" rows="' + linhas + '" maxlength="' + max + '">' + esc(val) + '</textarea></div>'; }
  function marca(classe, valor, rot, on) { return '<label class="g-check"><input type="checkbox" class="' + classe + '" value="' + esc(valor) + '"' + (on ? ' checked' : '') + '> <span>' + rot + '</span></label>'; }
  function cartao(titulo, corpo) { return '<div class="g-card" style="margin-bottom:12px"><h3 class="g-card__title">' + titulo + '</h3>' + corpo + '</div>'; }
  function pastorLinha(p) { p = p || {}; return '<div class="pub-pastor" style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:8px"><input class="g-input pp-nome" placeholder="Nome" maxlength="80" value="' + esc(p.nome) + '"><input class="g-input pp-cargo" placeholder="Função" maxlength="60" value="' + esc(p.cargo) + '"><input class="g-input pp-insta" placeholder="@instagram" maxlength="31" value="' + esc(p.instagram) + '"><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pub="tirarpastor">Retirar</button></div>'; }

  function desenhar() {
    var c = d.config || {}, pix = c.pix || {}, m = d.podeConfigurar, u = url();
    var ocultos = c.ocultos || [], lideres = {}; (c.ministerios || []).forEach(function (x) { if (x.lider) lideres[x.id] = 1; });
    var palavra = cartao('Palavra do pastor',
      '<input type="hidden" id="pw-id">' + campo('pw-autor', 'Autor', '', 'maxlength="80"') + campo('pw-titulo', 'Título', '', 'maxlength="120"') + campo('pw-vers', 'Versículo (opcional)', '', 'maxlength="80"') +
      area('pw-texto', 'Texto', '', 6, 6000) + campo('pw-video', 'Link do vídeo (opcional)', '', 'maxlength="300" placeholder="https://"') +
      '<button type="button" class="g-btn g-btn--primary" data-pub="publicar">Publicar palavra</button>' +
      (d.palavras || []).map(function (w) { return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + esc(w.titulo) + '</div><div class="g-list__meta">' + esc(w.autor) + ' · ' + new Date(w.publicadoEm).toLocaleDateString('pt-BR') + '</div></div><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pub="editar" data-id="' + w.id + '">Editar</button><button type="button" class="g-btn g-btn--danger-text g-btn--sm" data-pub="arquivar" data-id="' + w.id + '">Arquivar</button></div>'; }).join(''));

    var gerar = !m || c.ativa ? '' : cartao('Versão membro', '<p class="g-help">Um toque coloca a página da igreja no ar, com a agenda e os ministérios já cadastrados, e libera o link e o QR Code. Pix, Instagram, pastores e foto você completa depois.</p><button type="button" class="g-btn g-btn--primary" data-pub="gerar">Gerar versão membro</button>');
    var qrCard = !m || !c.ativa ? '' : cartao('QR Code para as cadeiras', '<p class="g-help">Use este mesmo endereço na bio do Instagram, no WhatsApp e no telão. Quem já tem login no celular cai direto no app.</p><p class="g-help" style="overflow-wrap:anywhere">' + esc(u) + '</p><div id="pb-qr" style="max-width:200px"></div><div class="g-actions"><button type="button" class="g-btn g-btn--secondary" data-pub="baixar">Baixar imagem</button><button type="button" class="g-btn g-btn--outline" data-pub="copiar">Copiar link</button><a class="g-btn g-btn--outline" target="_blank" rel="noopener" href="publico.html?igreja=' + encodeURIComponent(d.slug) + '&ver=1">Ver como o membro vê</a></div>');
    var dados = !m ? '' : cartao('Boas-vindas e contatos', campo('pb-boas', 'Frase de boas-vindas', c.boasVindas, 'maxlength="80" placeholder="Que bom que você veio."') +
        area('pb-primeira', 'Primeira visita (como é o culto, crianças, estacionamento)', c.primeiraVez, 5, 1500) +
        campo('pb-zap', 'WhatsApp da secretaria (com DDD)', c.whatsapp, 'maxlength="20" inputmode="tel" placeholder="' + (d.whatsappAuto ? 'vazio = número do Atendimento, final ' + esc(String(d.whatsappAuto).slice(-4)) : '(16) 99999-9999') + '"') +
        campo('pb-insta', 'Instagram da igreja (só o usuário)', c.instagram, 'maxlength="31" placeholder="@suaigreja"') +
        '<div class="g-field"><label class="g-field-label" for="pb-capa">Foto de capa (só com autorização de quem aparece)</label><input type="file" accept="image/*" id="pb-capa"><div class="g-help" id="pb-capast">' + (c.capaPath ? 'Há uma foto publicada.' : 'Sem foto.') + '</div>' +
        (c.capaPath ? marca('pub-semcapa', '1', 'Retirar a foto', false) : '') + '</div>') +
      cartao('Pix', '<p class="g-help">Confira duas vezes: a oferta cai direto nesta chave. Celular como chave: +55 e o DDD.</p>' +
        campo('px-chave', 'Chave Pix', pix.chave, 'maxlength="77"') + campo('px-nome', 'Nome do recebedor (como no banco)', pix.nome, 'maxlength="25"') + campo('px-cidade', 'Cidade', pix.cidade, 'maxlength="15"')) +
      cartao('Pastores', '<div id="pb-pastores">' + (c.pastores || []).map(pastorLinha).join('') + '</div><button type="button" class="g-btn g-btn--outline g-btn--sm" data-pub="maispastor">Adicionar pastor</button>');
    var aparece = !m ? '' : cartao('Ministérios que aparecem', '<p class="g-help">Todos os ativos aparecem. Desmarque o que quiser esconder.</p>' + (d.ministerios || []).map(function (x) { return '<div class="pub-min">' + marca('pm-on', x.id, '<b>' + esc(x.nome) + '</b>', ocultos.indexOf(x.id) < 0) + (x.lider ? marca('pm-lider', x.id, 'Mostrar o líder: ' + esc(x.lider) + ' (com autorização)', lideres[x.id]) : '') + '</div>'; }).join('') || '<p class="g-muted">Nenhum ministério ativo.</p>') +
      cartao('Quero ser membro', marca('pub-membro', '1', '<b>Mostrar o botão na página</b> (o pedido vai para a secretaria, o pastor e o Master)', c.membro !== false)) +
      cartao('Oração e servir', marca('pub-oracao', '1', '<b>Receber pedidos de oração</b> (só pastor e Master leem)', c.oracao !== false) + marca('pub-servir', '1', '<b>Mostrar "Quero servir"</b> nos ministérios (o líder é avisado; sem líder com acesso, pastor e Master)', c.servir !== false)) +
      cartao('GCs perto de você', marca('pub-gcs', '1', '<b>Mostrar os GCs na página</b> (só nome, bairro, dia e distância aproximada)', c.gcs !== false) + '<p class="g-help">Desmarque o GC que não deve aparecer.</p>' + (d.grupos || []).map(function (x) { return marca('pg-on', x.id, esc(x.nome) + (x.bairro ? ' · ' + esc(x.bairro) : ''), ocultos.indexOf(x.id) < 0); }).join('')) +
      cartao('Comunicados que aparecem', '<p class="g-help">Comunicado enviado para a <b>igreja toda</b> aparece sozinho na página, que qualquer pessoa abre sem login. Só aparece o que está no prazo: comunicado de evento (até o evento terminar) ou com data limite de inscrição. Comunicado sem data não aparece. Desmarque o que quiser esconder.</p>' + ((d.comunicados || []).map(function (x) { return marca('pc-on', x.id, esc(x.titulo) + ' · ' + new Date(x.data).toLocaleDateString('pt-BR'), ocultos.indexOf(x.id) < 0); }).join('') || '<p class="g-muted">Nenhum comunicado recente.</p>')) +
      cartao('Eventos que aparecem', '<p class="g-help">Os eventos da igreja toda aparecem sozinhos. Desmarque o que quiser esconder.</p>' + ((d.eventos || []).map(function (e) { return marca('pe-on', e.id, esc(e.nome) + ' · ' + new Date(e.inicio).toLocaleDateString('pt-BR') + (e.vao ? ' · ' + e.vao + ' vão' : ''), ocultos.indexOf(e.id) < 0); }).join('') || '<p class="g-muted">Nenhum evento próximo.</p>'));
    /* AJUSTES-1: status em cima; o resto em abas. Todas ficam na tela (só escondidas), então Salvar lê tudo como antes. */
    var abas = m ? [['aparece', 'O que aparece'], ['dados', 'Dados da igreja'], ['palavra', 'Palavra']] : [['palavra', 'Palavra']];
    if (!abas.some(function (a) { return a[0] === abaPub; })) abaPub = abas[0][0];
    var parte = function (id, h) { return '<div class="pub-aba" data-aba="' + id + '"' + (abaPub === id ? '' : ' hidden') + '>' + h + '</div>'; };
    el.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Página pública"><div class="g-modal__head"><h2 class="g-h3">Página pública</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pub="fechar" data-g2x="1">Fechar</button></div><div class="g-modal__body">' +
      (m ? cartao('Situação', marca('pub-ativa', '1', '<b>Página no ar</b> (aberta para qualquer pessoa, sem login)', c.ativa)) : '') + gerar + qrCard +
      '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-pub="pedidos" style="margin-bottom:12px">Pedidos recebidos</button>' +
      (abas.length > 1 ? '<div class="g-chips" role="tablist" style="margin-bottom:12px">' + abas.map(function (a) { return '<button type="button" role="tab" class="g-chip' + (abaPub === a[0] ? ' is-active on' : '') + '" aria-selected="' + (abaPub === a[0]) + '" data-pub="aba" data-v="' + a[0] + '">' + a[1] + '</button>'; }).join('') + '</div>' : '') +
      (m ? parte('aparece', aparece) + parte('dados', dados) : '') + parte('palavra', palavra) +
      (m ? '<div class="g-actions g-actions--sticky pub-salvar" style="bottom:0"' + (abaPub === 'palavra' ? ' hidden' : '') + '><button type="button" class="g-btn g-btn--primary" data-pub="salvar">Salvar página</button></div>' : '') +
      '</div></div>';
    if (qrCard) qr();
  }

  function carregarQrLib() {
    if (window.qrcode) return Promise.resolve();
    return new Promise(function (ok, no) { var s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.js'; s.crossOrigin = 'anonymous'; s.onload = ok; s.onerror = no; document.head.appendChild(s); });
  }
  function codigo() { var g = window.qrcode(0, 'M'); g.addData(url()); g.make(); return g; }
  function qr() { carregarQrLib().then(function () { var q = el && $('#pb-qr'); if (q) q.innerHTML = codigo().createSvgTag({ scalable: true }); }).catch(function () {}); }
  function baixar() {
    carregarQrLib().then(function () {
      var g = codigo(), n = g.getModuleCount(), t = 16, b = 4, cv = document.createElement('canvas'), x = cv.getContext('2d');
      cv.width = cv.height = (n + b * 2) * t;
      x.fillStyle = 'white'; x.fillRect(0, 0, cv.width, cv.height); x.fillStyle = 'black';   // ds-exception: canvas do QR precisa de preto no branco
      for (var i = 0; i < n; i++) for (var j = 0; j < n; j++) if (g.isDark(i, j)) x.fillRect((j + b) * t, (i + b) * t, t, t);
      var a = document.createElement('a'); a.download = 'qrcode-' + d.slug + '.png'; a.href = cv.toDataURL('image/png'); a.click();
    }).catch(function () { toast('Não foi possível gerar o QR Code.'); });
  }

  function enviarCapa(arq) {
    var img = new Image(), u = URL.createObjectURL(arq);
    img.onload = function () {
      var k = Math.min(1, 1200 / img.width), cv = document.createElement('canvas'); cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
      cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height); URL.revokeObjectURL(u);
      cv.toBlob(function (b) {
        var path = ig() + '/branding/capa-' + Date.now() + '.jpg';
        $('#pb-capast').textContent = 'Enviando a foto…';
        cliente().then(function (c) { return c.storage.from('2gather-media').upload(path, b, { contentType: 'image/jpeg', upsert: false }); })
          .then(function (r) { if (r.error) throw r.error; capaNova = path; $('#pb-capast').textContent = 'Foto enviada. Toque em Salvar página.'; })
          .catch(function (e) { $('#pb-capast').textContent = 'Não foi possível enviar a foto.'; erro(e); });
      }, 'image/jpeg', 0.82);
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = u;
  }

  function v(id) { var x = $('#' + id); return x ? x.value.trim() : ''; }
  function salvar() {
    var c = d.config || {}, semCapa = el.querySelector('.pub-semcapa:checked');
    var lider = todos('.pm-lider:checked').map(function (x) { return x.value; });
    var p = {
      ativa: !!el.querySelector('.pub-ativa:checked'), boasVindas: v('pb-boas'), primeiraVez: v('pb-primeira'), instagram: v('pb-insta'), whatsapp: v('pb-zap'),
      capaPath: capaNova || (semCapa ? '' : c.capaPath || ''),
      pix: { chave: v('px-chave'), nome: v('px-nome'), cidade: v('px-cidade') },
      pastores: todos('.pub-pastor').map(function (l) { return { nome: l.querySelector('.pp-nome').value.trim(), cargo: l.querySelector('.pp-cargo').value.trim(), instagram: l.querySelector('.pp-insta').value.trim() }; }).filter(function (x) { return x.nome; }),
      ocultos: todos('.pe-on:not(:checked),.pc-on:not(:checked),.pm-on:not(:checked),.pg-on:not(:checked)').map(function (x) { return x.value; }),
      gcs: !!el.querySelector('.pub-gcs:checked'),
      membro: !!el.querySelector('.pub-membro:checked'),
      oracao: !!el.querySelector('.pub-oracao:checked'),
      servir: !!el.querySelector('.pub-servir:checked'),
      ministerios: lider.map(function (id) { return { id: id, lider: true }; })
    };
    var mudouPix = ((c.pix || {}).chave || '') !== p.pix.chave;
    if (mudouPix && p.pix.chave && !window.__gc.gPerguntar('Mudar a chave Pix?', 'A chave Pix vai passar a ser: ' + p.pix.chave + '\nRecebedor: ' + p.pix.nome + '\nConfirma?', 'Confirmar', function () { salvar(); })) return;
    rpc('v39_public_page_save', { p_church_id: ig(), p: p }).then(function (r) { d.config = r.config; capaNova = ''; toast('Página salva.'); desenhar(); }).catch(erro);
  }

  /* um toque: liga a pagina com o que ja estiver salvo; agenda e ministerios entram sozinhos */
  function gerar(b) {
    var p = {}, c = d.config || {};
    Object.keys(c).forEach(function (k) { p[k] = c[k]; });
    p.ativa = true; b.disabled = true;
    rpc('v39_public_page_save', { p_church_id: ig(), p: p }).then(function (r) { d.config = r.config; toast('Pronto! A versão membro está no ar.'); desenhar(); }).catch(function (e) { b.disabled = false; erro(e); });
  }

  function abrir() {
    if (!ig() || cfg().token !== 'supabase-v39') { toast('Entre no app para configurar a página.'); return; }
    rpc('v39_public_page_get', { p_church_id: ig() }).then(function (r) {
      d = r; capaNova = '';
      if (!el) { el = document.createElement('div'); el.className = 'g-overlay g-overlay--sheet'; el.style.zIndex = '1200'; el.addEventListener('click', clique); el.addEventListener('change', function (e) { if (e.target.id === 'pb-capa' && e.target.files[0]) enviarCapa(e.target.files[0]); }); }
      document.body.appendChild(el); desenhar();
    }).catch(erro);
  }
  function clique(e) {
    var b = e.target.closest('[data-pub]'); if (!b) return;
    var a = b.dataset.pub;
    if (a === 'fechar') el.remove();
    else if (a === 'aba') {
      abaPub = b.dataset.v;
      todos('.pub-aba').forEach(function (x) { x.hidden = x.dataset.aba !== abaPub; });
      todos('[role=tab]').forEach(function (x) { var on = x.dataset.v === abaPub; x.classList.toggle('is-active', on); x.classList.toggle('on', on); x.setAttribute('aria-selected', on); });
      if ($('.pub-salvar')) $('.pub-salvar').hidden = abaPub === 'palavra';
    }
    else if (a === 'gerar') gerar(b);
    else if (a === 'pedidos') pedidos();
    else if (a === 'salvar') salvar();
    else if (a === 'baixar') baixar();
    else if (a === 'copiar') navigator.clipboard.writeText(url()).then(function () { toast('Link copiado.'); });
    else if (a === 'maispastor') $('#pb-pastores').insertAdjacentHTML('beforeend', pastorLinha());
    else if (a === 'tirarpastor') b.closest('.pub-pastor').remove();
    else if (a === 'editar') {
      var w = d.palavras.filter(function (x) { return x.id === b.dataset.id; })[0];
      $('#pw-id').value = w.id; $('#pw-autor').value = w.autor; $('#pw-titulo').value = w.titulo; $('#pw-vers').value = w.versiculo || ''; $('#pw-texto').value = w.texto; $('#pw-video').value = w.video || '';
      $('#pw-titulo').focus();
    } else if (a === 'publicar') {
      b.disabled = true;
      rpc('v39_public_word_save', { p_church_id: ig(), p: { id: v('pw-id'), autor: v('pw-autor'), titulo: v('pw-titulo'), versiculo: v('pw-vers'), texto: v('pw-texto'), video: v('pw-video') } })
        .then(function () { toast('Palavra publicada.'); return rpc('v39_public_page_get', { p_church_id: ig() }); })
        .then(function (r) { d.palavras = r.palavras; atualizarPalavras(); }).catch(erro).then(function () { b.disabled = false; });
    } else if (a === 'arquivar') {
      window.gPedirTexto({ titulo: 'Arquivar palavra', texto: 'Motivo para arquivar:', ok: 'Arquivar', erro: function (x) { return String(x || '').trim() ? '' : 'Informe o motivo.'; } }).then(function (motivo) {
        if (!motivo) return;
        return rpc('v39_public_word_archive', { p_church_id: ig(), p_id: b.dataset.id, p_reason: motivo }).then(function () {
          d.palavras = d.palavras.filter(function (x) { return x.id !== b.dataset.id; }); atualizarPalavras(); toast('Palavra arquivada.'); });
      }).catch(erro);
    }
  }
  /* redesenhar apagaria o que foi digitado nos outros cartoes e ainda nao salvo: guarda e devolve */
  function atualizarPalavras() {
    var guard = todos('input:not([type=file]),textarea').filter(function (x) { return !/^pw-/.test(x.id); }).map(function (x) { return x.type === 'checkbox' ? x.checked : x.value; });
    var pastores = $('#pb-pastores') ? todos('.pub-pastor').map(function (l) { return { nome: l.querySelector('.pp-nome').value, cargo: l.querySelector('.pp-cargo').value, instagram: l.querySelector('.pp-insta').value }; }) : null;
    var tinha = pastores ? (d.config.pastores || []) : null;
    if (pastores) d.config.pastores = pastores;
    desenhar();
    if (pastores) d.config.pastores = tinha;
    todos('input:not([type=file]),textarea').filter(function (x) { return !/^pw-/.test(x.id); }).forEach(function (x, i) { if (i < guard.length) { if (x.type === 'checkbox') x.checked = guard[i]; else x.value = guard[i]; } });
  }

  /* PUBLICO-2: pedidos "Quero conhecer". O banco so devolve os que a pessoa pode ver (lider do GC, supervisor, pastor, master). */
  var pd = null, itens = [];
  var SIT = { novo: 'Novo', contatado: 'Contatado', cadastrado: 'Cadastrado', encerrado: 'Encerrado' };
  function dataBr(s) { return String(s || '').split('-').reverse().join('/'); }
  var FICHA = [['apelido', 'Apelido'], ['sexo', 'Sexo'], ['cep', 'CEP'], ['endereco', 'Rua'], ['numero', 'Número'], ['complemento', 'Complemento'], ['bairro', 'Bairro'], ['cidade', 'Cidade'],
    ['canal', 'Como conheceu'], ['canalOutro', 'Qual'], ['frequentaIgreja', 'Frequenta alguma igreja'], ['igrejaQual', 'Qual igreja'], ['aceitaVisita', 'Aceita visita em casa'], ['conv', 'Convidado por'], ['obs', 'Observações']];
  var soTipo = '';
  function aberto(x) { return x.situacao === 'novo' || x.situacao === 'contatado'; }
  function temFone(x) { return !!x.celular && x.celular !== '0000000000'; }
  function oQue(x) { return x.tipo === 'membro' ? '<b>Quer ser membro</b>' : x.tipo === 'oracao' ? '<b>Pedido de oração</b>' : x.tipo === 'servir' ? 'Quer servir em ' + esc(x.ministerio) : 'Quer conhecer o ' + esc(x.gc); }
  function textoOracao(x) { return x.tipo === 'oracao' && x.ficha && x.ficha.texto ? '<div class="g-note">' + esc(x.ficha.texto) + '</div>' : ''; }
  function zapDe(x) { return 'https://wa.me/' + (x.celular.length <= 11 ? '55' : '') + x.celular; }
  function ficha(x) {
    var f = x.ficha || (x.bairro ? { bairro: x.bairro } : {});
    var l = (x.nasc ? [['Nascimento', dataBr(x.nasc)]] : []).concat(FICHA.filter(function (c) { return f[c[0]]; }).map(function (c) { return [c[1], f[c[0]]]; }));
    return l.length ? '<div class="g-help" style="margin:6px 0 10px">' + l.map(function (c) { return '<div><b>' + c[0] + ':</b> ' + esc(c[1]) + '</div>'; }).join('') + '</div>' : '';
  }
  function pintarPedidos() {
    var l = soTipo ? itens.filter(function (x) { return x.tipo === soTipo; }) : itens;
    var titulo = soTipo === 'membro' ? 'Cadastros para aprovar' : 'Pedidos da página pública';
    pd.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="' + titulo + '"><div class="g-modal__head"><h2 class="g-h2">' + titulo + '</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-ped="fechar" data-g2x="1">Fechar</button></div><div class="g-modal__body">' +
      (l.length ? l.map(function (x) {
        var m = x.tipo === 'membro';
        return cartao(esc(x.nome) + ' · ' + SIT[x.situacao], '<p class="g-help">' + oQue(x) + ' · ' + new Date(x.em).toLocaleDateString('pt-BR') + (x.nota ? ' · ' + esc(x.nota) : '') + '</p>' + textoOracao(x) + (m && aberto(x) ? ficha(x) : '') +
          '<div class="g-actions" style="flex-wrap:wrap">' + (temFone(x) ? '<a class="g-btn g-btn--secondary g-btn--sm" target="_blank" rel="noopener" href="' + zapDe(x) + '">WhatsApp ' + esc(x.celular) + '</a>' : '') +
          (x.situacao === 'novo' ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-ped="contatado" data-id="' + x.id + '">' + (x.tipo === 'oracao' ? 'Já orei' : 'Já falei') + '</button>' : '') +
          (m && aberto(x) ? '<button type="button" class="g-btn g-btn--primary g-btn--sm" data-ped="aprovar" data-v="Membro" data-id="' + x.id + '">Aprovar como membro</button><button type="button" class="g-btn g-btn--outline g-btn--sm" data-ped="aprovar" data-v="Visitante" data-id="' + x.id + '">Aprovar como visitante</button>' : '') +
          (aberto(x) ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-ped="encerrado" data-id="' + x.id + '">' + (m ? 'Recusar' : 'Encerrar') + '</button>' : '') + '</div>');
      }).join('') : '<div class="g-empty">' + (soTipo === 'membro' ? 'Nenhum cadastro para aprovar.' : 'Nenhum pedido.') + '</div>') + '</div></div>';
  }
  function pedidos(tipo) {
    soTipo = tipo === 'membro' ? 'membro' : '';
    if (!ig() || cfg().token !== 'supabase-v39') { toast('Entre no app para ver os pedidos.'); return; }
    rpc('v39_public_requests_list', { p_church_id: ig() }).then(function (r) {
      itens = r.itens || []; contar(itens);
      if (soTipo) itens.sort(function (a, b) { return (aberto(b) ? 1 : 0) - (aberto(a) ? 1 : 0); });
      if (!pd) { pd = document.createElement('div'); pd.className = 'g-overlay g-overlay--sheet'; pd.style.zIndex = '1250'; pd.addEventListener('click', cliquePedido); }
      document.body.appendChild(pd); pintarPedidos();
    }).catch(erro);
  }
  function situacao(id, s, nota) {
    return rpc('v39_public_request_update', { p_church_id: ig(), p_id: id, p_status: s, p_note: nota || null }).then(function () {
      itens.forEach(function (x) { if (x.id === id) { x.situacao = s; if (nota) x.nota = nota; } }); if (pd && pd.isConnected) pintarPedidos(); contar(itens);
    });
  }
  /* PUBLICO-7: a secretaria aprova; o banco grava com o mesmo cadastro de pessoa do app (base unica) e a autorizacao LGPD. */
  function aprovar(b, confirma) {
    var x = itens.filter(function (i) { return i.id === b.dataset.id; })[0], tipo = b.dataset.v;
    if (!x || (!confirma && !window.__gc.gPerguntar('Aprovar cadastro?', 'Aprovar ' + x.nome + ' como ' + tipo.toLowerCase() + ' e cadastrar em Pessoas?', 'Aprovar', function () { aprovar(b, confirma); }))) return;
    b.disabled = true;
    rpc('v39_public_member_approve', { p_church_id: ig(), p_id: x.id, p_tipo: tipo, p_confirma: !!confirma }).then(function () {
      x.situacao = 'cadastrado'; x.ficha = null; pintarPedidos(); contar(itens); toast('Aprovado. Já está em Pessoas.');
      if (G() && G().sincronizar) G().sincronizar();
    }).catch(function (err) {
      b.disabled = false;
      var m = String((err && err.message) || err);
      if (/PERSON_NAME_MATCH/.test(m)) { window.__gc.gConfirmar('Nome repetido', 'Já existe alguém chamado ' + x.nome + ' em Pessoas. É outra pessoa?', 'É outra pessoa', function () { aprovar(b, true); }); }
      else if (/PERSON_DUPLICATE/.test(m)) toast('Esta pessoa já está cadastrada em Pessoas. Confira lá e use Recusar com o motivo "já cadastrada".');
      else erro(err);
    });
  }
  /* PUBLICO-7: "Quero conhecer" e respondido dentro dos Avisos (o lider nao precisa de outra tela). */
  var av = { de: '', em: 0, itens: [], redesenhar: null };
  function acoesAviso(id, redesenhar) {
    av.redesenhar = redesenhar;
    if (av.de !== ig() || Date.now() - av.em > 60000) {
      if (av.de !== ig()) av.itens = [];
      av.de = ig(); av.em = Date.now();
      rpc('v39_public_requests_list', { p_church_id: ig() }).then(function (r) { av.itens = r.itens || []; redesenharAvisos(); }).catch(function () { av.em = 0; });
    }
    var x = av.itens.filter(function (i) { return i.id === id; })[0];
    if (!x || x.tipo === 'membro' || x.nome === 'Removido') return '';
    return '<div style="padding:8px 0 12px;border-bottom:1px solid var(--ln)"><div class="sb"><b>' + esc(x.nome) + '</b>' + (temFone(x) ? ' · ' + esc(x.celular) : '') + (x.bairro ? ' · ' + esc(x.bairro) : '') + ' · ' + SIT[x.situacao] + '</div>' + textoOracao(x) + '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">' +
      (temFone(x) ? '<a class="g-btn g-btn--secondary g-btn--sm" target="_blank" rel="noopener" href="' + zapDe(x) + '">Chamar no WhatsApp</a>' : '') +
      (x.situacao === 'novo' ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-avp="contatado" data-id="' + x.id + '">' + (x.tipo === 'oracao' ? 'Já orei' : 'Já falei') + '</button>' : '') +
      (aberto(x) ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-avp="encerrado" data-id="' + x.id + '">Encerrar</button>' : '') + '</div></div>';
  }
  function redesenharAvisos() { if (av.redesenhar && document.querySelector('#modal [data-e="abrirAviso"]')) av.redesenhar(); }
  function cliqueAviso(b) {
    var id = b.dataset.id;
    function gravar(s, nota) {
      return situacao(id, s, nota).then(function () { av.itens.forEach(function (x) { if (x.id === id) x.situacao = s; }); redesenharAvisos(); });
    }
    if (b.dataset.avp === 'contatado') gravar('contatado').catch(erro);
    else window.gPedirTexto({ titulo: 'Encerrar pedido', texto: 'Motivo (ex.: já participa, não quis):', ok: 'Encerrar', erro: function (x) { return String(x || '').trim() ? '' : 'Informe o motivo.'; } }).then(function (m) { if (m) return gravar('encerrado', m); }).catch(erro);
  }
  function cliquePedido(e) {
    var b = e.target.closest('[data-ped]'); if (!b) return;
    if (b.dataset.ped === 'fechar') pd.remove();
    else if (b.dataset.ped === 'contatado') situacao(b.dataset.id, 'contatado').catch(erro);
    else if (b.dataset.ped === 'aprovar') aprovar(b);
    else window.gPedirTexto({ titulo: 'Encerrar pedido', texto: 'Motivo (ex.: já participa, não quis):', ok: 'Encerrar', erro: function (x) { return String(x || '').trim() ? '' : 'Informe o motivo.'; } }).then(function (m) { if (m) return situacao(b.dataset.id, 'encerrado', m); }).catch(erro);
  }
  /* PUBLICO-7: no Inicio, pastor e master tem a Palavra a um toque; secretaria, pastor e master veem os cadastros para aprovar.
     "Quero conhecer" fica so nos Avisos. Preenche so o proprio espaco, sem redesenhar a tela. */
  var ini = { de: '', n: 0, em: 0 };
  function papelTem(re) { var u = cfg().usuario || {}; return re.test(String(u.papel || '')); }
  function linha(attr, icone, titulo, sub, botao) {
    var ic = window.G2_NAV && G2_NAV.desenho ? G2_NAV.desenho(icone) : '';
    return '<button type="button" class="g2-lin" ' + attr + '><span class="g2-lin__ic"><svg viewBox="0 0 24 24" aria-hidden="true">' + ic + '</svg></span><span class="g2-lin__t">' + titulo + '<small>' + sub + '</small></span><span class="g-btn g-btn--sm g-btn--primary">' + botao + '</span></button>';
  }
  function htmlIni() {
    if (!ig() || cfg().token !== 'supabase-v39') return '';
    var h = '';
    if (ini.n && ini.de === ig()) h += linha('data-pub-abrir', 'pessoas', ini.n === 1 ? '1 cadastro para aprovar' : ini.n + ' cadastros para aprovar', 'quem pediu para ser membro', 'Ver');
    return h ? '<div class="g-card g2-lista">' + h + '</div>' : '';   // GAB-5A: a Palavra saiu do Início (está no Gabinete)
  }
  function pintarIni() { todosIni().forEach(function (x) { x.innerHTML = htmlIni(); }); }
  function todosIni() { return [].slice.call(document.querySelectorAll('[data-pub-ini]')); }
  function contar(l) { ini = { de: ig(), n: l.filter(function (x) { return x.tipo === 'membro' && aberto(x); }).length, em: Date.now() }; pintarIni(); }
  function blocoIni() {
    if (ig() && cfg().token === 'supabase-v39' && papelTem(/master|pastor|secret/i) && (ini.de !== ig() || Date.now() - ini.em > 60000)) {
      if (ini.de !== ig()) ini.n = 0;
      ini.de = ig(); ini.em = Date.now();
      rpc('v39_public_requests_list', { p_church_id: ig() }).then(function (r) { contar(r.itens || []); }).catch(function () { /* sem acesso: nao mostra nada */ });
    }
    return '<div data-pub-ini>' + htmlIni() + '</div>';
  }

  /* PALAVRA-X-1: titulo com o X ao lado; fica preso no topo enquanto a janela rola. */
  function cabecaPalavra(attr) {
    return '<div class="g-modal__head" style="display:flex;align-items:center;justify-content:space-between;gap:12px;position:sticky;top:0;z-index:1;background:var(--g-canvas)"><div class="g-h2" role="heading" aria-level="2">Palavra do pastor</div>' +
      '<button type="button" class="g-btn g-btn--ghost" ' + attr + '="fechar" data-g2x="1" aria-label="Fechar" title="Fechar" style="flex:none;width:44px;height:44px;padding:0;border-radius:50%">' +
      '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><path d="M18 6L6 18M6 6l12 12"/></svg></button></div>';
  }

  /* PUBLICO-7: tela so da Palavra do pastor: escrever ou colar e publicar. A lista completa (arquivar) segue em Configuracoes. */
  var pl = null, palavras = [], paginaNoAr = true;
  /* PALAVRA-IMG-1: uma imagem por mensagem. novo = foto escolhida (ainda nao enviada); tirou = remover a que estava */
  var foto = { novo: null, url: '', tinha: false, tirou: false };
  function limparFoto() { if (foto.url) URL.revokeObjectURL(foto.url); foto = { novo: null, url: '', tinha: false, tirou: false }; }
  function mostrarFoto() {
    var i = na('pl-prev'); i.hidden = !foto.url; if (foto.url) i.src = foto.url; else i.removeAttribute('src');
    na('pl-tirar').hidden = !(foto.url || (foto.tinha && !foto.tirou));
    na('pl-escolher').textContent = foto.url || (foto.tinha && !foto.tirou) ? 'Trocar imagem' : 'Adicionar imagem';
  }
  function escolherFoto(arq) {
    var img = new Image(), u = URL.createObjectURL(arq);
    img.onload = function () {
      var k = Math.min(1, 1600 / Math.max(img.width, img.height)), cv = document.createElement('canvas'); cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
      var x = cv.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, cv.width, cv.height); x.drawImage(img, 0, 0, cv.width, cv.height); URL.revokeObjectURL(u);   // ds-exception: fundo da foto convertida para JPEG
      cv.toBlob(function (b) { if (foto.url) URL.revokeObjectURL(foto.url); foto.novo = b; foto.url = URL.createObjectURL(b); foto.tirou = false; mostrarFoto(); }, 'image/jpeg', 0.82);
    };
    img.onerror = function () { URL.revokeObjectURL(u); toast('Arquivo de imagem inválido.'); };
    img.src = u;
  }
  function verFotoGravada(path) {
    var id = na('pl-id').value;
    cliente().then(function (c) { return c.storage.from('2gather-media').download(path); }).then(function (r) {
      if (r.error || na('pl-id').value !== id || foto.novo || foto.tirou) return;
      foto.url = URL.createObjectURL(r.data); mostrarFoto();
    }).catch(function () {});
  }
  function enviarFoto() {
    if (!foto.novo) return Promise.resolve(foto.tirou ? '' : null);
    var path = ig() + '/palavra/' + Date.now() + '.jpg';
    return cliente().then(function (c) { return c.storage.from('2gather-media').upload(path, foto.novo, { contentType: 'image/jpeg', upsert: false }); })
      .then(function (r) { if (r.error) throw r.error; return path; });
  }
  function primeiraLinha(txt) {
    var l = txt.split('\n'), t = (l[0] || '').trim();
    if (l.length > 1 && t.length <= 80 && l.slice(1).join('\n').trim()) return { titulo: t, texto: l.slice(1).join('\n').trim() };
    return { titulo: t.length > 60 ? t.slice(0, 60).trim() + '…' : t, texto: txt };
  }
  function pintarPalavra() {
    var u = cfg().usuario || {};
    pl.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Palavra do pastor">' + cabecaPalavra('data-pal') + '<div class="g-modal__body">' +
      (paginaNoAr ? '' : '<div class="g-alert g-alert--warning">A página pública está desligada: a palavra aparece quando o Master ligar a página.</div>') +
      '<input type="hidden" id="pl-id"><div class="g-field"><label class="g-field-label" for="pl-texto">Mensagem</label><textarea class="g-textarea" id="pl-texto" rows="11" maxlength="6000" placeholder="Escreva ou cole aqui. Se deixar o título em branco, a primeira linha vira o título."></textarea></div>' +
      '<div style="display:flex;justify-content:space-between;align-items:center;margin:0 0 10px"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-pal="colar">Colar</button><span class="g-help" id="pl-conta">0 de 6000</span></div>' +
      campo('pl-titulo', 'Título (opcional)', '', 'maxlength="120"') +
      '<div class="g-field"><span class="g-field-label">Imagem (opcional)</span><img id="pl-prev" alt="Imagem da mensagem" hidden style="width:100%;height:auto;border-radius:var(--g-r-md);margin-bottom:8px">' +
      '<div style="display:flex;gap:8px"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-pal="foto" id="pl-escolher">Adicionar imagem</button><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pal="tirar" id="pl-tirar" hidden>Remover</button></div>' +
      '<input type="file" id="pl-arq" accept="image/*" hidden></div>' +
      '<details style="margin-bottom:12px"><summary class="g-help">Versículo, vídeo e autor</summary>' + campo('pl-vers', 'Versículo', '', 'maxlength="80"') + campo('pl-video', 'Link do vídeo', '', 'maxlength="300" placeholder="https://"') + campo('pl-autor', 'Autor', u.nome || '', 'maxlength="80"') + '</details>' +
      '<div class="g-alert g-alert--danger" id="pl-erro" role="alert" hidden></div>' +
      '<button type="button" class="g-btn g-btn--primary" data-pal="publicar">Publicar</button>' +
      (palavras.length ? '<h3 class="g-card__title" style="margin-top:18px">Já publicadas</h3>' + palavras.map(function (w) { return '<div class="g-list__item"><div class="g-list__body"><div class="g-list__title">' + esc(w.titulo) + '</div><div class="g-list__meta">' + esc(w.autor) + ' · ' + new Date(w.publicadoEm).toLocaleDateString('pt-BR') + '</div></div><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pal="editar" data-id="' + w.id + '">Editar</button></div>'; }).join('') : '') +
      '</div></div>';
  }
  function na(id) { return pl.querySelector('#' + id); }
  function contarLetras() { na('pl-conta').textContent = na('pl-texto').value.length + ' de 6000'; }
  function palavra() {
    if (!ig() || cfg().token !== 'supabase-v39') { toast('Entre no app para publicar.'); return; }
    rpc('v39_public_page_get', { p_church_id: ig() }).then(function (r) {
      palavras = r.palavras || []; paginaNoAr = !!(r.config && r.config.ativa);
      if (!pl) { pl = document.createElement('div'); pl.className = 'g-overlay g-overlay--sheet'; pl.style.zIndex = '1240'; pl.addEventListener('click', cliquePalavra); pl.addEventListener('input', function (e) { if (e.target.id === 'pl-texto') contarLetras(); }); pl.addEventListener('change', function (e) { if (e.target.id === 'pl-arq' && e.target.files[0]) escolherFoto(e.target.files[0]); }); }
      document.body.appendChild(pl); limparFoto(); pintarPalavra();
    }).catch(erro);
  }
  function cliquePalavra(e) {
    var b = e.target.closest('[data-pal]'); if (!b) return;
    var a = b.dataset.pal;
    if (a === 'fechar') { if ((na('pl-texto').value.trim() || foto.novo) && !na('pl-id').value && !window.__gc.gPerguntar('Sair sem publicar?', 'Sair sem publicar?', 'Sair', function () { cliquePalavra(e); })) return; limparFoto(); pl.remove(); }
    else if (a === 'foto') { na('pl-arq').value = ''; na('pl-arq').click(); }
    else if (a === 'tirar') { if (foto.url) URL.revokeObjectURL(foto.url); foto.url = ''; foto.novo = null; foto.tirou = true; mostrarFoto(); }
    else if (a === 'colar') {
      (navigator.clipboard && navigator.clipboard.readText ? navigator.clipboard.readText() : Promise.reject()).then(function (t) {
        var c = na('pl-texto'); c.value = (c.value ? c.value + '\n' : '') + t; c.value = c.value.slice(0, 6000); contarLetras();
      }).catch(function () { toast('Toque e segure no campo e escolha Colar.'); na('pl-texto').focus(); });
    } else if (a === 'editar') {
      var w = palavras.filter(function (x) { return x.id === b.dataset.id; })[0];
      na('pl-id').value = w.id; na('pl-texto').value = w.texto; na('pl-titulo').value = w.titulo; na('pl-vers').value = w.versiculo || ''; na('pl-video').value = w.video || ''; na('pl-autor').value = w.autor; contarLetras(); limparFoto(); foto.tinha = !!w.imagemPath; mostrarFoto(); if (w.imagemPath) verFotoGravada(w.imagemPath); na('pl-texto').focus();
    } else if (a === 'publicar') {
      var txt = na('pl-texto').value.trim(), tit = na('pl-titulo').value.trim();
      var av = na('pl-erro'); av.hidden = true;
      if (!txt) { av.textContent = 'Escreva ou cole a mensagem.'; av.hidden = false; return; }
      var partes = tit ? { titulo: tit, texto: txt } : primeiraLinha(txt);
      b.disabled = true; b.textContent = 'Publicando…';
      var dados = { id: na('pl-id').value, autor: na('pl-autor').value.trim(), titulo: partes.titulo, versiculo: na('pl-vers').value.trim(), texto: partes.texto, video: na('pl-video').value.trim() };
      enviarFoto().then(function (path) { if (path !== null) dados.imagem = path; return rpc('v39_public_word_save', { p_church_id: ig(), p: dados }); })
        .then(function () { limparFoto(); pl.remove(); toast('Palavra publicada.'); lidas.em = 0; })
        .catch(function (err) {
          b.disabled = false; b.textContent = 'Publicar';
          var m = String((err && (err.message || err.details)) || err);
          av.textContent = 'Não publicou: ' + (/PERMISSION|ACCESS/.test(m) ? 'seu perfil não permite esta ação.' : m.replace(/^[A-Z_]+:\s*/, '')); av.hidden = false;
        });
    }
  }
  /* PALAVRA-FAIXA-1: mensagens publicadas, para qualquer pessoa da igreja ler (faixa do Inicio e tela completa). So na memoria. */
  var lidas = { de: '', em: 0, lendo: false, lista: null }, fotos = {};
  function mensagens(avisar) {
    if (!ig() || cfg().token !== 'supabase-v39') return null;
    var de = ig();
    if (lidas.de !== de) lidas = { de: de, em: 0, lendo: false, lista: null };
    if (!lidas.lendo && (!lidas.em || Date.now() - lidas.em > 300000)) {
      var eu = lidas; eu.lendo = true;
      rpc('v39_word_list', { p_church_id: de }).then(function (r) { eu.lista = (r && r.palavras) || []; })
        .catch(function (e) { if (!eu.lista) eu.lista = []; console.info('[2Gather][palavra] indisponivel', (e && e.message) || e); })
        .then(function () { eu.lendo = false; eu.em = Date.now(); if (eu === lidas && avisar) avisar(); });
    }
    return lidas.lista;
  }
  function imagem(path) {
    if (!path) return Promise.resolve('');
    if (!fotos[path]) fotos[path] = cliente().then(function (c) { return c.storage.from('2gather-media').download(path); })
      .then(function (r) { if (r.error) throw r.error; return URL.createObjectURL(r.data); })
      .catch(function () { delete fotos[path]; return ''; });
    return fotos[path];
  }
  var lt = null;
  function data(x) { return new Date(x).toLocaleDateString('pt-BR'); }
  function mostrarLeitura(id) {
    var l = lidas.lista || [], w = l.filter(function (x) { return x.id === id; })[0] || l[0];
    var v = window.G2_VERSICULO ? window.G2_VERSICULO() : null;
    var corpo;
    if (w) {
      var video = /^https:\/\//i.test(w.video || '') ? '<a class="g-btn g-btn--primary" target="_blank" rel="noopener" href="' + esc(w.video) + '">Assistir</a>' : '';
      var outras = l.filter(function (x) { return x.id !== w.id; });
      corpo = (w.imagemPath ? '<img data-pal-img="' + esc(w.imagemPath) + '" alt="Imagem da mensagem" hidden style="width:100%;height:auto;border-radius:var(--g-r-md);margin-bottom:12px">' : '') +
        (w.versiculo ? '<div class="g-eyebrow">' + esc(w.versiculo) + '</div>' : '') +
        '<h3 class="g-h2">' + esc(w.titulo) + '</h3><p class="g-sm g-muted">' + esc([w.autor, data(w.publicadoEm)].filter(Boolean).join(' · ')) + '</p>' +
        '<p style="white-space:pre-wrap;overflow-wrap:anywhere">' + esc(w.texto) + '</p>' +
        '<div style="display:flex;flex-wrap:wrap;gap:var(--g-s2)">' + video + '<button type="button" class="g-btn g-btn--outline" data-ler="enviar" data-id="' + esc(w.id) + '">Compartilhar</button></div>' +
        (outras.length ? '<h3 class="g-section-title">Anteriores</h3><div class="g-list">' + outras.map(function (x) {
          return '<button type="button" class="g-list__item" style="width:100%;border:0;text-align:left;font:inherit;cursor:pointer" data-ler="abrir" data-id="' + esc(x.id) + '"><span class="g-list__body"><span class="g-list__title">' + esc(x.titulo) + '</span><span class="g-list__meta">' + data(x.publicadoEm) + '</span></span></button>'; }).join('') + '</div>' : '');
    } else {
      corpo = v ? '<div class="g-eyebrow">VERSÍCULO DA SEMANA</div><h3 class="g-h2">' + esc(v.texto) + '</h3><p class="g-muted">' + esc(v.ref) + '</p><p class="g-help">A próxima mensagem do pastor aparece aqui.</p>' : '<p class="g-muted">Nenhuma mensagem publicada.</p>';
    }
    if (!lt) { lt = document.createElement('div'); lt.className = 'g-overlay g-overlay--sheet'; lt.style.zIndex = '1240'; lt.addEventListener('click', cliqueLeitura); }
    lt.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Palavra do pastor">' + cabecaPalavra('data-ler') + '<div class="g-modal__body">' + corpo + '</div></div>';
    document.body.appendChild(lt);
    var m = lt.querySelector('.g-modal'); if (m) m.scrollTop = 0;
    var img = lt.querySelector('[data-pal-img]');
    if (img) imagem(img.getAttribute('data-pal-img')).then(function (u) { if (u) { img.src = u; img.hidden = false; } });
  }
  function ler(id) {
    if (lidas.lista && lidas.de === ig()) return mostrarLeitura(id);
    mensagens(function () { mostrarLeitura(id); });
  }
  function cliqueLeitura(e) {
    var b = e.target.closest('[data-ler]'); if (!b) return;
    if (b.dataset.ler === 'fechar') lt.remove();
    else if (b.dataset.ler === 'abrir') mostrarLeitura(b.dataset.id);
    else {
      var w = (lidas.lista || []).filter(function (x) { return x.id === b.dataset.id; })[0]; if (!w) return;
      var t = w.titulo + (w.versiculo ? '\n' + w.versiculo : '') + '\n\n' + w.texto + '\n\n' + w.autor;
      if (navigator.share) navigator.share({ text: t }).catch(function () {}); else window.open('https://wa.me/?text=' + encodeURIComponent(t), '_blank');
    }
  }

  window.G2_PUBLICO = { pedidos: pedidos, blocoIni: blocoIni, acoesAviso: acoesAviso, palavra: palavra, mensagens: mensagens, imagem: imagem, ler: ler };

  document.addEventListener('click', function (e) {
    if (!e.target.closest) return;
    var av1 = e.target.closest('[data-avp]');
    if (e.target.closest('[data-publico]')) abrir();
    else if (e.target.closest('[data-pub-abrir]')) pedidos('membro');
    else if (e.target.closest('[data-pub-palavra]')) palavra();
    else if (av1) cliqueAviso(av1);
  });
})();
