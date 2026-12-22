/* 2Gather v39 - PUBLICO-2: configuracao da pagina publica (/app/?igreja=) e QR Code das cadeiras.
   Modulo independente: abre por qualquer elemento [data-publico]. Master configura; Pastor publica a palavra.
   Quem decide e o banco (v39_public_*). */
(function () {
  'use strict';
  var el = null, d = null, capaNova = '';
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
    var conf = !m ? '' : cartao('Página', marca('pub-ativa', '1', '<b>Página no ar</b> (aberta para qualquer pessoa, sem login)', c.ativa) +
        campo('pb-boas', 'Frase de boas-vindas', c.boasVindas, 'maxlength="80" placeholder="Que bom que você veio."') +
        area('pb-primeira', 'Primeira visita (como é o culto, crianças, estacionamento)', c.primeiraVez, 5, 1500) +
        campo('pb-insta', 'Instagram da igreja (só o usuário)', c.instagram, 'maxlength="31" placeholder="@suaigreja"') +
        '<div class="g-field"><label class="g-field-label" for="pb-capa">Foto de capa (só com autorização de quem aparece)</label><input type="file" accept="image/*" id="pb-capa"><div class="g-help" id="pb-capast">' + (c.capaPath ? 'Há uma foto publicada.' : 'Sem foto.') + '</div>' +
        (c.capaPath ? marca('pub-semcapa', '1', 'Retirar a foto', false) : '') + '</div>') +
      cartao('Pix', '<p class="g-help">Confira duas vezes: a oferta cai direto nesta chave. Celular como chave: +55 e o DDD.</p>' +
        campo('px-chave', 'Chave Pix', pix.chave, 'maxlength="77"') + campo('px-nome', 'Nome do recebedor (como no banco)', pix.nome, 'maxlength="25"') + campo('px-cidade', 'Cidade', pix.cidade, 'maxlength="15"')) +
      cartao('Pastores', '<div id="pb-pastores">' + (c.pastores || []).map(pastorLinha).join('') + '</div><button type="button" class="g-btn g-btn--outline g-btn--sm" data-pub="maispastor">Adicionar pastor</button>') +
      cartao('Ministérios que aparecem', '<p class="g-help">Todos os ativos aparecem. Desmarque o que quiser esconder.</p>' + (d.ministerios || []).map(function (x) { return '<div class="pub-min">' + marca('pm-on', x.id, '<b>' + esc(x.nome) + '</b>', ocultos.indexOf(x.id) < 0) + (x.lider ? marca('pm-lider', x.id, 'Mostrar o líder: ' + esc(x.lider) + ' (com autorização)', lideres[x.id]) : '') + '</div>'; }).join('') || '<p class="g-muted">Nenhum ministério ativo.</p>') +
      cartao('Quero ser membro', marca('pub-membro', '1', '<b>Mostrar o botão na página</b> (o pedido vai para a secretaria, o pastor e o Master)', c.membro !== false)) +
      cartao('GCs perto de você', marca('pub-gcs', '1', '<b>Mostrar os GCs na página</b> (só nome, bairro, dia e distância aproximada)', c.gcs !== false) + '<p class="g-help">Desmarque o GC que não deve aparecer.</p>' + (d.grupos || []).map(function (x) { return marca('pg-on', x.id, esc(x.nome) + (x.bairro ? ' · ' + esc(x.bairro) : ''), ocultos.indexOf(x.id) < 0); }).join('')) +
      cartao('Eventos que aparecem', '<p class="g-help">Os eventos da igreja toda aparecem sozinhos. Desmarque o que quiser esconder.</p>' + ((d.eventos || []).map(function (e) { return marca('pe-on', e.id, esc(e.nome) + ' · ' + new Date(e.inicio).toLocaleDateString('pt-BR'), ocultos.indexOf(e.id) < 0); }).join('') || '<p class="g-muted">Nenhum evento próximo.</p>')) +
      '<div class="g-actions g-actions--sticky" style="bottom:0"><button type="button" class="g-btn g-btn--primary" data-pub="salvar">Salvar página</button></div>';

    el.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Página pública"><div class="g-modal__head"><h2 class="g-h3">Página pública</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-pub="fechar">Fechar</button></div><div class="g-modal__body"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-pub="pedidos" style="margin-bottom:12px">Pedidos recebidos</button>' + gerar + qrCard + conf + palavra + '</div></div>';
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
      ativa: !!el.querySelector('.pub-ativa:checked'), boasVindas: v('pb-boas'), primeiraVez: v('pb-primeira'), instagram: v('pb-insta'),
      capaPath: capaNova || (semCapa ? '' : c.capaPath || ''),
      pix: { chave: v('px-chave'), nome: v('px-nome'), cidade: v('px-cidade') },
      pastores: todos('.pub-pastor').map(function (l) { return { nome: l.querySelector('.pp-nome').value.trim(), cargo: l.querySelector('.pp-cargo').value.trim(), instagram: l.querySelector('.pp-insta').value.trim() }; }).filter(function (x) { return x.nome; }),
      ocultos: todos('.pe-on:not(:checked),.pm-on:not(:checked),.pg-on:not(:checked)').map(function (x) { return x.value; }),
      gcs: !!el.querySelector('.pub-gcs:checked'),
      membro: !!el.querySelector('.pub-membro:checked'),
      ministerios: lider.map(function (id) { return { id: id, lider: true }; })
    };
    var mudouPix = ((c.pix || {}).chave || '') !== p.pix.chave;
    if (mudouPix && p.pix.chave && !window.confirm('A chave Pix vai passar a ser: ' + p.pix.chave + '\nRecebedor: ' + p.pix.nome + '\nConfirma?')) return;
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
  function pintarPedidos() {
    pd.innerHTML = '<div class="g-modal" role="dialog" aria-modal="true" aria-label="Pedidos da página pública"><div class="g-modal__head"><h2 class="g-h3">Pedidos da página pública</h2><button type="button" class="g-btn g-btn--ghost g-btn--sm" data-ped="fechar">Fechar</button></div><div class="g-modal__body">' +
      (itens.length ? itens.map(function (x) {
        var zap = 'https://wa.me/' + (x.celular.length <= 11 ? '55' : '') + x.celular;
        return cartao(esc(x.nome) + ' · ' + SIT[x.situacao], '<p class="g-help">' + (x.tipo === 'membro' ? '<b>Quer ser membro</b>' + (x.nasc ? ' · nasc. ' + dataBr(x.nasc) : '') + (x.bairro ? ' · ' + esc(x.bairro) : '') : 'Quer conhecer o ' + esc(x.gc)) + ' · ' + new Date(x.em).toLocaleDateString('pt-BR') + (x.nota ? ' · ' + esc(x.nota) : '') + '</p><div class="g-actions"><a class="g-btn g-btn--secondary g-btn--sm" target="_blank" rel="noopener" href="' + zap + '">WhatsApp ' + esc(x.celular) + '</a>' +
          (x.situacao === 'novo' ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-ped="contatado" data-id="' + x.id + '">Já falei</button>' : '') +
          (x.tipo === 'membro' && (x.situacao === 'novo' || x.situacao === 'contatado') ? '<button type="button" class="g-btn g-btn--primary g-btn--sm" data-ped="cadastrar" data-id="' + x.id + '">Cadastrar em Pessoas</button>' : '') +
          (x.situacao !== 'encerrado' && x.situacao !== 'cadastrado' ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-ped="encerrado" data-id="' + x.id + '">Encerrar</button>' : '') + '</div>');
      }).join('') : '<div class="g-empty">Nenhum pedido.</div>') + '</div></div>';
  }
  function pedidos() {
    if (!ig() || cfg().token !== 'supabase-v39') { toast('Entre no app para ver os pedidos.'); return; }
    rpc('v39_public_requests_list', { p_church_id: ig() }).then(function (r) {
      itens = r.itens || []; contar(itens);
      if (!pd) { pd = document.createElement('div'); pd.className = 'g-overlay g-overlay--sheet'; pd.style.zIndex = '1250'; pd.addEventListener('click', cliquePedido); }
      document.body.appendChild(pd); pintarPedidos();
    }).catch(erro);
  }
  function situacao(id, s, nota) {
    return rpc('v39_public_request_update', { p_church_id: ig(), p_id: id, p_status: s, p_note: nota || null }).then(function () {
      itens.forEach(function (x) { if (x.id === id) { x.situacao = s; if (nota) x.nota = nota; } }); pintarPedidos(); contar(itens);
    });
  }
  /* PUBLICO-5: o mesmo cadastro de pessoa do app (base unica; o banco recusa nome repetido). Entra como Visitante: a secretaria muda a situacao na ficha. */
  function cadastrar(b) {
    var x = itens.filter(function (i) { return i.id === b.dataset.id; })[0];
    if (!x || !window.confirm('Cadastrar ' + x.nome + ' em Pessoas?')) return;
    b.disabled = true;
    rpc('v39_save_person', { p_church_id: ig(), p_person: { nome: x.nome, fone: x.celular, nasc: x.nasc || '', bairro: x.bairro || '', tipo: 'Visitante' } })
      .then(function () { return situacao(x.id, 'cadastrado'); })
      .then(function () { toast('Cadastrado em Pessoas. Atualize a lista para ver.'); })
      .catch(function (err) { b.disabled = false; erro(err); });
  }
  function cliquePedido(e) {
    var b = e.target.closest('[data-ped]'); if (!b) return;
    if (b.dataset.ped === 'fechar') pd.remove();
    else if (b.dataset.ped === 'contatado') situacao(b.dataset.id, 'contatado').catch(erro);
    else if (b.dataset.ped === 'cadastrar') cadastrar(b);
    else window.gPedirTexto({ titulo: 'Encerrar pedido', texto: 'Motivo (ex.: já participa, não quis):', ok: 'Encerrar', erro: function (x) { return String(x || '').trim() ? '' : 'Informe o motivo.'; } }).then(function (m) { if (m) return situacao(b.dataset.id, 'encerrado', m); }).catch(erro);
  }
  /* PUBLICO-5: pedidos novos tambem no Inicio (o aviso vai so ao lider; pastor, Master e supervisor veem aqui). Preenche so o
     proprio espaco, sem redesenhar a tela. */
  var ini = { de: '', n: 0, em: 0 };
  function htmlIni() {
    if (!ini.n || ini.de !== ig()) return '';
    var ic = window.G2_NAV && G2_NAV.desenho ? G2_NAV.desenho('gcs') : '';
    return '<div class="g-card g2-lista"><button type="button" class="g2-lin" data-pub-abrir><span class="g2-lin__ic"><svg viewBox="0 0 24 24" aria-hidden="true">' + ic + '</svg></span><span class="g2-lin__t">' +
      (ini.n === 1 ? '1 pedido novo da página pública' : ini.n + ' pedidos novos da página pública') + '<small>conhecer um GC ou ser membro</small></span><span class="g-btn g-btn--sm g-btn--primary">Ver</span></button></div>';
  }
  function pintarIni() { todosIni().forEach(function (x) { x.innerHTML = htmlIni(); }); }
  function todosIni() { return [].slice.call(document.querySelectorAll('[data-pub-ini]')); }
  function contar(l) { ini = { de: ig(), n: l.filter(function (x) { return x.situacao === 'novo'; }).length, em: Date.now() }; pintarIni(); }
  function blocoIni() {
    if (ig() && cfg().token === 'supabase-v39' && (ini.de !== ig() || Date.now() - ini.em > 60000)) {
      if (ini.de !== ig()) ini.n = 0;
      ini.de = ig(); ini.em = Date.now();
      rpc('v39_public_requests_list', { p_church_id: ig() }).then(function (r) { contar(r.itens || []); }).catch(function () { /* sem acesso: nao mostra nada */ });
    }
    return '<div data-pub-ini>' + htmlIni() + '</div>';
  }
  window.G2_PUBLICO = { pedidos: pedidos, blocoIni: blocoIni };

  document.addEventListener('click', function (e) { if (!e.target.closest) return; if (e.target.closest('[data-publico]')) abrir(); else if (e.target.closest('[data-pub-abrir]')) pedidos(); });
})();
