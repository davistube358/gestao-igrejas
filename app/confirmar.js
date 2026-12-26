/* 2Gather KIDS-28 — página do responsável, sem login (KIDS-28: logo, fundo do app e animação no fim). O código vem depois do # (não vai para o log do site). */
(function () {
  'use strict';
  var URL_EDGE = 'https://kybrwsxvdbwjtwakczyj.supabase.co/functions/v1/kids-confirma';
  var CHAVE = 'sb_publishable_eYAiKCusJIf-mBLiXflj1w_lQw6ALW1';   // publica por desenho (app/config.js)
  // mesmo texto que app.v39_kids_consent_set grava
  var TERMO = 'Autorizo a igreja a guardar o cadastro, a foto do rosto (para conferência na entrega) e, no caso da criança, alergias, doenças e restrições, para o cuidado no Kids enquanto a criança participar (até 12 anos). Vale por 12 meses.';
  var token = location.hash.slice(1), nasc = '', dados = null, fotos = {};
  var tela = document.getElementById('tela');
  var LOGO = '<span class="g-logo" aria-label="2Gather"><svg class="g-logo__mark" viewBox="0 0 92 104" aria-hidden="true"><path d="M8 48 L8 22 Q8 6 24 6 L62 6 C76 6 86 16 86 30 C86 46 72 54 52 58 L52 30 L32 30 C22 30 15 39 8 48 Z"/><path d="M8 48 L8 22 Q8 6 24 6 L62 6 C76 6 86 16 86 30 C86 46 72 54 52 58 L52 30 L32 30 C22 30 15 39 8 48 Z" transform="rotate(180 46 52)"/></svg><span class="g-logo__word">2Gather</span></span>';
  var ICONE = { ok: '<path d="M22 44l14 14 27-30"/>', no: '<path d="M28 28l28 28"/><path d="M56 28L28 56"/>' };   // mesmo desenho das mensagens do app (CAD_ICONES)

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return '&#' + c.charCodeAt(0) + ';'; }); }
  function chamar(corpo) {
    return fetch(URL_EDGE, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: CHAVE, Authorization: 'Bearer ' + CHAVE }, body: JSON.stringify(corpo) })
      .then(function (r) { return r.json(); });
  }
  function fim(tipo, titulo, texto) { tela.onchange = null; tela.innerHTML = LOGO + '<div class="g-card cad-msg" role="alert"><div class="cad-av cad-av--' + tipo + '" aria-hidden="true"><svg viewBox="0 0 84 84">' + ICONE[tipo] + '</svg></div><h1>' + titulo + '</h1><p>' + texto + '</p></div>'; }
  function invalido() { fim('no', 'Este link não vale mais', 'Peça um novo para a equipe do Kids.'); }

  function pedirData(msg) {
    tela.innerHTML = LOGO + '<p class="sb">Kids</p><h1>Qual a data de nascimento da criança?</h1>' +
      (msg ? '<div class="al no" role="alert">' + msg + '</div>' : '') +
      '<input type="date" class="g-input" id="nasc" aria-label="Data de nascimento da criança"><button class="g-btn g-btn--primary g-btn--lg" id="ir">Continuar</button>';
    document.getElementById('ir').onclick = function () {
      var v = document.getElementById('nasc').value, b = this; if (!v) return;
      b.disabled = true;
      chamar({ acao: 'abrir', token: token, nasc: v }).then(function (r) {
        if (r.ok) { nasc = v; dados = r; return formulario(); }
        if (r.motivo === 'invalido') return invalido();
        pedirData(r.motivo === 'data' ? 'Data não confere. Restam ' + Number(r.restam) + ' tentativas.' : 'Não foi possível conferir agora. Tente de novo.');
      }).catch(function () { pedirData('Sem conexão. Tente de novo.'); });
    };
  }

  function pendencias() {
    var aut = [], foto = [];
    dados.itens.forEach(function (it, i) {
      if (it.autorizacao) aut.push(it.quem === 'voce' ? 'por mim' : 'por ' + esc(it.nome));
      if (it.foto) foto.push({ i: i, titulo: it.quem === 'voce' ? 'Sua foto' : 'Foto de ' + esc(it.nome) });
    });
    return { aut: aut, foto: foto };
  }
  function pronto() {
    var p = pendencias(), aceite = document.getElementById('aceite'), b = document.getElementById('enviar');
    b.disabled = (p.aut.length && !aceite.checked) || p.foto.some(function (f) { return !fotos[f.i]; });
  }
  function formulario() {
    var p = pendencias(), n = 0;
    var h = LOGO + '<p class="sb">' + esc(dados.igreja) + ' · Kids</p><h1>Oi, ' + esc(dados.nome) + '</h1><p class="sb">Para a entrada no Kids, falta:</p>';
    if (p.aut.length) h += '<div class="g-card"><h2>' + (++n) + '. Autorização ' + p.aut.join(' e ') + '</h2><p class="sb">' + TERMO + '</p><label class="chk"><input type="checkbox" id="aceite">Li e autorizo</label></div>';
    p.foto.forEach(function (f) {
      h += '<div class="g-card"><h2>' + (++n) + '. ' + f.titulo + '</h2><p class="sb">Rosto de frente, sem óculos escuros ou boné.</p><img class="prev" id="prev' + f.i + '" alt="Foto escolhida" hidden>' +
        '<label class="g-btn g-btn--primary g-btn--lg">Tirar foto<input type="file" accept="image/*" capture="user" data-i="' + f.i + '" hidden></label>' +
        '<label class="g-btn g-btn--outline g-btn--lg">Escolher da galeria<input type="file" accept="image/*" data-i="' + f.i + '" hidden></label></div>';
    });
    h += '<div class="al no" id="erro" role="alert" hidden></div><button class="g-btn g-btn--primary g-btn--lg" id="enviar" disabled>Enviar para a equipe</button>';
    tela.innerHTML = h;
    tela.onchange = function (e) {
      var el = e.target;
      if (el.type === 'file' && el.files[0]) reduzir(el.files[0], el.getAttribute('data-i'));
      else pronto();
    };
    document.getElementById('enviar').onclick = enviar;
  }
  function erro(t) { var e = document.getElementById('erro'); e.textContent = t; e.hidden = false; }
  function reduzir(arq, i) {
    var img = new Image(), u = URL.createObjectURL(arq);
    img.onload = function () {
      var k = Math.min(1, 800 / Math.max(img.width, img.height)), cv = document.createElement('canvas');
      cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
      cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height); URL.revokeObjectURL(u);
      fotos[i] = cv.toDataURL('image/jpeg', 0.8);
      var p = document.getElementById('prev' + i); p.src = fotos[i]; p.hidden = false;
      pronto();
    };
    img.onerror = function () { erro('Não consegui ler essa imagem. Tente outra.'); };
    img.src = u;
  }
  function enviar() {
    var b = document.getElementById('enviar'), a = document.getElementById('aceite');
    b.disabled = true; b.textContent = 'Enviando…';
    chamar({ acao: 'enviar', token: token, nasc: nasc, aceite: !!(a && a.checked), fotos: fotos }).then(function (r) {
      if (r.ok) return fim('ok', 'Enviado!', 'Agora procure a equipe do Kids. Ela confere e libera a entrada.');
      if (r.motivo === 'invalido') return invalido();
      throw new Error();
    }).catch(function () { b.textContent = 'Enviar para a equipe'; pronto(); erro('Não foi possível enviar. Confira a conexão e tente de novo.'); });
  }

  if (/^[0-9a-f]{64}$/.test(token)) pedirData(); else invalido();
})();
