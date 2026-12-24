/* 2Gather - Pagina publica da igreja (PUBLICO-2), em /app/. Sem login e sem carregar o app.js.
   Dados: Edge "publico" (lista fechada de campos). Todo texto vindo do banco passa por esc(). */
(function () {
  'use strict';
  var URL_EDGE = 'https://kybrwsxvdbwjtwakczyj.supabase.co/functions/v1/publico';
  var CHAVE = 'sb_publishable_eYAiKCusJIf-mBLiXflj1w_lQw6ALW1';   // publica por desenho (app/config.js)
  var DIAS = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
  var MES = ['JAN', 'FEV', 'MAR', 'ABR', 'MAI', 'JUN', 'JUL', 'AGO', 'SET', 'OUT', 'NOV', 'DEZ'];
  var Q = new URLSearchParams(location.search);
  var slug = (Q.get('igreja') || '').trim().toLowerCase();
  // Volta sem o ?igreja= (icone da tela inicial no Android, endereco digitado): usa a ultima igreja aberta neste aparelho.
  try { if (!slug) slug = localStorage.getItem('g2.igreja') || ''; } catch (e) { /* sem armazenamento */ }

  /* Entrar: o app de sempre (entrar=1 faz a porta nao voltar para ca). Quem ja tem login vai direto, salvo na conferencia (ver=1). */
  function urlEntrar() { return './?' + (slug ? 'igreja=' + encodeURIComponent(slug) + '&' : '') + 'entrar=1'; }
  var logado = false;
  try { var c = JSON.parse(localStorage.getItem('gcbv5_cfg') || 'null'); logado = !!(c && c.token && c.usuario); } catch (e) { /* sem armazenamento */ }
  if (logado && !Q.has('ver')) { location.replace('./'); return; }
  function esquecer() { try { localStorage.removeItem('g2.visitante'); } catch (e) { /* sem armazenamento */ } }

  /* Tela inicial: Android/computador com o convite do navegador; iPhone e navegadores de dentro de apps, com passo a passo. */
  var UA = navigator.userAgent, convite = null;
  var IOS = /iPhone|iPad|iPod/.test(UA) || (/Macintosh/.test(UA) && navigator.maxTouchPoints > 1);
  var DENTRO = /Instagram|FBAN|FBAV|FB_IAB|Line\/|; wv\)/.test(UA);
  var INSTALADO = window.navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches;
  if (!IOS) { var lm = document.createElement('link'); lm.rel = 'manifest'; lm.href = 'manifest.webmanifest'; document.head.appendChild(lm); }
  if (!IOS && 'serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(function () {});
  window.addEventListener('beforeinstallprompt', function (e) { e.preventDefault(); convite = e; });
  window.addEventListener('appinstalled', function () { var c = $('instalar'); if (c) c.hidden = true; aviso('Pronto! O ícone já está na sua tela.'); });
  function endPagina() { return location.origin + location.pathname.replace(/publico(\.html)?$/, '') + '?igreja=' + encodeURIComponent(slug); }
  function compartilhar(texto) {
    if (navigator.share) navigator.share({ text: texto }).catch(function () {});
    else window.open('https://wa.me/?text=' + encodeURIComponent(texto), '_blank', 'noopener');
  }
  function cartaoInstalar() {
    return '<div class="instalar" id="instalar">' + (INSTALADO ? '<b>Chame mais alguém</b><p class="mut">Envie o endereço da igreja para quem você quer convidar.</p><div class="row"><a class="pb-btn soft" data-link>' + ic('share') + 'Enviar o link</a></div>'
      : '<b>Volte sempre com um toque</b><p class="mut">Deixe a igreja na tela inicial do seu celular, sem precisar do QR Code.</p><div class="row"><a class="pb-btn coral" data-instalar>Instalar</a><a class="pb-btn soft" data-link>' + ic('share') + 'Enviar o link</a></div>') + '</div>';
  }
  function folha(titulo, passos, extra) {
    var f = document.createElement('div'); f.className = 'folha'; f.setAttribute('role', 'dialog'); f.setAttribute('aria-modal', 'true'); f.setAttribute('aria-label', titulo);
    f.innerHTML = '<div><h2>' + titulo + '</h2>' + passos.map(function (p, i) { return '<div class="passo"><b>' + (i + 1) + '</b><p>' + p + '</p></div>'; }).join('') + (extra || '') + '<a class="pb-btn ink wide" style="margin-top:20px" data-fechar>Entendi</a></div>';
    document.querySelector('.app').appendChild(f);
  }
  function instalar() {
    if (DENTRO) return folha('Abra no navegador', ['Este navegador de dentro do app não instala.', 'Toque no menu (os três pontos) e escolha <b>Abrir no navegador</b>, ou copie o link e abra no ' + (IOS ? 'Safari.' : 'Chrome.')], '<a class="pb-btn coral wide" style="margin-top:18px" data-copiar="pagina">Copiar o link</a>');
    if (convite) { convite.prompt(); convite.userChoice.then(function () { convite = null; }); return; }
    if (IOS) return folha('No iPhone ou iPad', ['Toque em <b>Compartilhar</b> ' + ic('subir') + ' na barra do navegador. Se não aparecer, toque antes nos três pontos.', 'Role e escolha <b>Adicionar à Tela de Início</b>.', 'Toque em <b>Adicionar</b>. O ícone aparece junto dos seus apps.']);
    folha('No Android', ['Toque no menu do navegador (os três pontos).', 'Escolha <b>Instalar app</b> ou <b>Adicionar à tela inicial</b>.', 'Confirme. O ícone aparece junto dos seus apps.']);
  }
  var d = null, tAviso, $ = function (id) { return document.getElementById(id); };

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function todos(s) { return [].slice.call(document.querySelectorAll(s)); }
  function ic(n) { return '<svg class="i" aria-hidden="true"><use href="#' + n + '"/></svg>'; }
  function iniciais(n) { return esc(String(n || '?').replace(/^(pr|pra|pastor|pastora)\.?\s+/i, '').split(/\s+/).filter(function (p) { return !/^(de|da|do|das|dos|e)$/i.test(p); }).slice(0, 2).map(function (p) { return p.charAt(0); }).join('').toUpperCase()); }
  function aviso(m) { var a = $('toast'); a.textContent = m; a.classList.add('on'); clearTimeout(tAviso); tAviso = setTimeout(function () { a.classList.remove('on'); }, 2800); }
  function insta(u, rot) { return '<a class="pb-btn white" target="_blank" rel="noopener" href="https://instagram.com/' + encodeURIComponent(u) + '">' + ic('insta') + rot + '</a>'; }
  function quando(iso) { var x = new Date(iso); return { dia: x.getDate(), mes: MES[x.getMonth()], txt: DIAS[x.getDay()] + ', ' + x.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) }; }
  function link(u) { return /^https:\/\//.test(u || '') ? u : ''; }

  function proximoCulto() {
    var agora = new Date(), melhor = null;
    (d.cultos || []).forEach(function (c) {
      var h = /^(\d{1,2}):(\d{2})/.exec(c.horario || ''); if (!h || c.dia === '' || c.dia == null) return;
      var x = new Date(agora); x.setHours(+h[1], +h[2], 0, 0); x.setDate(x.getDate() + ((+c.dia - x.getDay() + 7) % 7));
      if (x <= agora) x.setDate(x.getDate() + 7);
      if (!melhor || x < melhor.data) melhor = { data: x, nome: c.nome };
    });
    return melhor;
  }
  function contagem() {
    var el = $('count'), p = el && proximoCulto(); if (!p) return;
    var m = Math.max(0, Math.round((p.data - new Date()) / 60000));
    el.innerHTML = [[Math.floor(m / 1440), 'dias'], [Math.floor(m / 60) % 24, 'horas'], [m % 60, 'min']]
      .map(function (v) { return '<b>' + v[0] + '<small>' + v[1] + '</small></b>'; }).join('');
  }

  /* Pix "copia e cola" (BR Code EMV), sem valor: a pessoa digita no banco. */
  function campo(id, v) { return id + String(v.length).padStart(2, '0') + v; }
  function limpo(s, n) { return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z0-9 .-]/g, '').toUpperCase().slice(0, n); }
  function crc16(s) { var c = 0xFFFF; for (var i = 0; i < s.length; i++) { c ^= s.charCodeAt(i) << 8; for (var j = 0; j < 8; j++) c = c & 0x8000 ? ((c << 1) ^ 0x1021) & 0xFFFF : (c << 1) & 0xFFFF; } return c.toString(16).toUpperCase().padStart(4, '0'); }
  function brcode(p, desc) {
    var conta = campo('00', 'br.gov.bcb.pix') + campo('01', p.chave), extra = desc ? campo('02', limpo(desc, 20)) : '';
    if (conta.length + extra.length <= 99) conta += extra;
    var s = campo('00', '01') + campo('26', conta) + campo('52', '0000') + campo('53', '986') +
      campo('58', 'BR') + campo('59', limpo(p.nome, 25)) + campo('60', limpo(p.cidade, 15)) + campo('62', campo('05', '***')) + '6304';
    return s + crc16(s);
  }

  /* PUBLICO-2: GCs proximos. A posicao do aparelho vai so para ordenar e nao e guardada; aparece bairro e distancia aproximada. */
  var gcs = null, gcSel = null, posicao = null;
  function pedir(corpo) {
    corpo.slug = slug;
    return fetch(URL_EDGE, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: CHAVE, Authorization: 'Bearer ' + CHAVE }, body: JSON.stringify(corpo) }).then(function (r) { return r.json(); }).then(function (r) { if (!r.ok) throw new Error(r.erro || ''); return r; });
  }
  function gcCard(g) {
    var quando = g.dia == null ? '' : DIAS[g.dia] + (g.hora ? ', ' + g.hora : '');
    var faixa = [g.tipo, g.idadeMin != null && g.idadeMax != null && g.idadeMax < 99 ? g.idadeMin + ' a ' + g.idadeMax + ' anos' : ''].filter(Boolean).join(' · ');
    return '<div class="gc"><div class="who"><span class="av">' + iniciais(g.nome) + '</span><div><b>' + esc(g.nome) + '</b><div class="mut">' + esc(g.bairro || '') + '</div></div></div>' +
      (g.km != null ? '<span class="tag near">cerca de ' + g.km + ' km</span>' : '') + (quando ? '<span class="tag">' + esc(quando) + '</span>' : '') + (faixa ? '<span class="tag">' + esc(faixa) + '</span>' : '') +
      '<a class="pb-btn coral wide" data-conhecer="' + esc(g.id) + '">Quero conhecer</a></div>';
  }
  var gcTipo = '';
  function listarGcs() {
    var el = $('gclista'); if (!el) return;
    var tipos = gcs.map(function (g) { return g.tipo; }).filter(function (x, i, l) { return x && l.indexOf(x) === i; }).sort();
    if (tipos.indexOf(gcTipo) < 0) gcTipo = '';
    $('gcchips').innerHTML = tipos.length > 1 ? [''].concat(tipos).map(function (x) { return '<button type="button" class="chip' + (x === gcTipo ? ' on' : '') + '" data-gctipo="' + esc(x) + '">' + esc(x || 'Todos') + '</button>'; }).join('') : '';
    var lista = gcTipo ? gcs.filter(function (g) { return g.tipo === gcTipo; }) : gcs;
    el.innerHTML = lista.length ? lista.map(gcCard).join('') : '<p class="mut">Nenhum GC disponível por enquanto.</p>';
  }
  function carregarGcs() {
    var el = $('gclista'); if (!el) return;
    el.innerHTML = '<p class="mut">Carregando…</p>';
    pedir(posicao ? { acao: 'gcs', lat: posicao.lat, lng: posicao.lng } : { acao: 'gcs' }).then(function (r) { gcs = r.gcs || []; listarGcs(); })
      .catch(function () { el.innerHTML = '<p class="mut">Não consegui carregar os GCs.</p><a class="pb-btn soft wide" data-recarregar>Tentar de novo</a>'; });
  }
  function localizar(b) {
    if (!navigator.geolocation) return aviso('Este aparelho não informa a localização.');
    b.textContent = 'Procurando…';
    navigator.geolocation.getCurrentPosition(function (p) { posicao = { lat: Math.round(p.coords.latitude * 1000) / 1000, lng: Math.round(p.coords.longitude * 1000) / 1000 }; b.hidden = true; carregarGcs(); },
      function () { b.textContent = 'Ordenar pelos mais perto de mim'; aviso('Sem a localização, mostro todos pelo bairro.'); }, { timeout: 10000, maximumAge: 300000 });
  }
  function armadilha(id) { return '<input class="armadilha" id="' + id + '" tabindex="-1" autocomplete="off" aria-hidden="true">'; }
  function aceite(id, texto) { return '<label class="ck"><input type="checkbox" id="' + id + '"> <span>' + texto + ' <a href="../privacidade.html" target="_blank" rel="noopener"><u>Privacidade</u></a></span></label>'; }
  function falhou(b) { return function (x) { b.disabled = false; aviso(x && x.message && !/fetch/i.test(x.message) ? x.message : 'Não consegui enviar. Confira a internet.'); }; }
  function enviado(titulo, texto) {
    var w = (d.palavras || [])[0];
    $('enviado').innerHTML = '<div class="done"><div class="ring">' + ic('check') + '</div><h2>' + titulo + '</h2><p class="mut" style="margin:10px 0 24px">' + texto + '</p>' +
      (w ? '<a class="pb-btn ink wide" data-go="palavra">Ler a palavra</a>' : '') + '<p style="margin-top:14px"><a data-go="inicio"><u>Voltar ao início</u></a></p></div>';
    ir('enviado');
  }
  function telaConhecer(id) {
    gcSel = (gcs || []).filter(function (g) { return g.id === id; })[0]; if (!gcSel) return;
    $('conhecer').innerHTML = cabeca(esc(gcSel.nome), 'gcs') + '<div class="pad"><div class="pb-card peach"><p><b>Falta pouco!</b></p><p>Diga quem é você e o líder chama no WhatsApp.</p></div><form id="pedido" novalidate>' +
      entrada('pn', 'Como podemos te chamar?', 'autocomplete="name" maxlength="80"') + entrada('pc', 'Seu WhatsApp', 'inputmode="tel" autocomplete="tel" maxlength="20"') + armadilha('ps') +
      aceite('pa', 'Autorizo ' + esc(d.nome) + ' a usar meu nome e celular para o contato sobre este GC. Os dados são guardados por até 6 meses.') +
      '<button class="pb-btn coral wide" type="submit" id="pb-enviar">Avisar o líder</button></form></div>';
    $('pedido').addEventListener('submit', enviarPedido); ir('conhecer');
  }
  function enviarPedido(e) {
    e.preventDefault();
    var n = $('pn').value.trim(), c = $('pc').value.replace(/\D/g, ''), b = $('pb-enviar');
    if (n.length < 2) return aviso('Informe seu nome.');
    if (c.length < 10) return aviso('Informe o celular com DDD.');
    if (!$('pa').checked) return aviso('Marque a autorização para continuar.');
    b.disabled = true;
    pedir({ acao: 'conhecer', gcId: gcSel.id, nome: n, celular: c, aceite: true, site: $('ps').value }).then(function () {
      enviado('Pronto! O líder já sabe.', 'Logo alguém do ' + esc(gcSel.nome) + ' vai falar com você.');
    }).catch(falhou(b));
  }
  function enviarOracao(e) {
    e.preventDefault();
    var t = $('or-texto').value.trim(), b = $('or-enviar');
    if (t.length < 5) return aviso('Escreva seu pedido.');
    b.disabled = true;
    pedir({ acao: 'oracao', texto: t, nome: $('or-nome').value.trim(), site: $('or-site').value }).then(function () {
      $('oracaoform').reset(); b.disabled = false; enviado('Recebemos o seu pedido.', 'Vamos orar por você.');
    }).catch(falhou(b));
  }
  function abrirServir(id) {
    var m = (d.ministerios || []).filter(function (x) { return x.id === id; })[0]; if (!m) return;
    var f = document.createElement('div'); f.className = 'folha'; f.setAttribute('role', 'dialog'); f.setAttribute('aria-modal', 'true'); f.setAttribute('aria-label', 'Quero servir');
    f.innerHTML = '<form id="servir" novalidate><h2>Servir em ' + esc(m.nome) + '</h2><p class="mut">O líder recebe seu pedido e chama você no WhatsApp.</p>' +
      entrada('sn', 'Seu nome', 'autocomplete="name" maxlength="80"') + entrada('sc', 'Seu WhatsApp', 'inputmode="tel" autocomplete="tel" maxlength="20"') + armadilha('ss') +
      aceite('sa', 'Autorizo ' + esc(d.nome) + ' a usar meu nome e celular para falar comigo sobre este ministério. Os dados são guardados por até 6 meses.') +
      '<button class="pb-btn coral wide" type="submit" id="sv-enviar">Quero servir</button><a class="pb-btn soft wide" style="margin-top:8px" data-fechar>Cancelar</a></form>';
    document.querySelector('.app').appendChild(f);
    $('servir').addEventListener('submit', function (e) {
      e.preventDefault();
      var n = $('sn').value.trim(), c = $('sc').value.replace(/\D/g, ''), b = $('sv-enviar');
      if (n.length < 2) return aviso('Informe seu nome.');
      if (c.length < 10) return aviso('Informe o celular com DDD.');
      if (!$('sa').checked) return aviso('Marque a autorização para continuar.');
      b.disabled = true;
      pedir({ acao: 'servir', ministerioId: id, nome: n, celular: c, aceite: true, site: $('ss').value }).then(function () { f.remove(); enviado('Pronto! Recebemos.', 'Alguém de ' + esc(m.nome) + ' vai falar com você.'); }).catch(falhou(b));
    });
  }

  /* "Eu vou" e "Amém": so um codigo do aparelho, sem nome nem telefone. */
  function guardado(k) { try { return JSON.parse(localStorage.getItem('g2.' + k) || '[]'); } catch (e) { return []; } }
  function aparelho() {
    var a = ''; try { a = localStorage.getItem('g2.aparelho') || ''; } catch (e) { /* sem armazenamento */ }
    if (!a) { a = 'ap-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 12) + Math.random().toString(36).slice(2, 8); try { localStorage.setItem('g2.aparelho', a); } catch (e) { /* idem */ } }
    return a;
  }
  function rotuloVou(on) { return on ? 'Você vai' : 'Eu vou'; }
  function botaoVou(e) { if (!e.id) return ''; var on = guardado('vou').indexOf(e.id) >= 0; return '<button type="button" class="pb-btn soft go' + (on ? ' ok' : '') + '" data-reagir="vou" data-alvo="' + esc(e.id) + '">' + rotuloVou(on) + '</button>'; }
  function botaoAmem(w) { if (!w.id) return ''; var on = guardado('amem').indexOf(w.id) >= 0; return '<button type="button" class="pb-btn soft' + (on ? ' ok' : '') + '" data-reagir="amem" data-alvo="' + esc(w.id) + '">Amém · <span>' + (w.amens || 0) + '</span></button>'; }
  function reagir(b) {
    var tipo = b.dataset.reagir, alvo = b.dataset.alvo, l = guardado(tipo), on = l.indexOf(alvo) < 0;
    b.disabled = true;
    pedir({ acao: 'reagir', tipo: tipo, alvo: alvo, aparelho: aparelho(), marcado: on }).then(function (r) {
      l = l.filter(function (x) { return x !== alvo; }); if (on) l.push(alvo);
      try { localStorage.setItem('g2.' + tipo, JSON.stringify(l.slice(-100))); } catch (e) { /* idem */ }
      todos('[data-reagir="' + tipo + '"][data-alvo="' + alvo + '"]').forEach(function (x) {
        x.classList.toggle('ok', on);
        if (tipo === 'vou') x.textContent = rotuloVou(on); else x.querySelector('span').textContent = r.total;
      });
      if (tipo === 'amem') d.palavras.forEach(function (w) { if (w.id === alvo) w.amens = r.total; });
      b.disabled = false;
    }).catch(falhou(b));
  }

  /* "Me lembre": arquivo de calendario com o culto toda semana e alarme 1 hora antes. Nada e enviado. */
  function lembrar() {
    var p = proximoCulto(); if (!p) return;
    var z = function (x) { return x.getFullYear() + String(x.getMonth() + 1).padStart(2, '0') + String(x.getDate()).padStart(2, '0') + 'T' + String(x.getHours()).padStart(2, '0') + String(x.getMinutes()).padStart(2, '0') + '00'; };
    var t = function (x) { return String(x || '').replace(/[\\;,]/g, ' ').replace(/\s+/g, ' ').trim(); };
    var ics = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//2Gather//pagina-publica//PT', 'BEGIN:VEVENT', 'UID:culto-' + slug + '-' + p.data.getDay() + '@2gather.app.br', 'DTSTAMP:' + z(new Date()),
      'DTSTART:' + z(p.data), 'DURATION:PT1H30M', 'RRULE:FREQ=WEEKLY', 'SUMMARY:' + t((p.nome || 'Culto') + ' - ' + d.nome), 'LOCATION:' + t(endereco()),
      'BEGIN:VALARM', 'ACTION:DISPLAY', 'DESCRIPTION:Culto em 1 hora', 'TRIGGER:-PT1H', 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
    var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ics], { type: 'text/calendar' })); a.download = 'culto.ics'; document.body.appendChild(a); a.click(); a.remove();
    aviso('Abra o arquivo e salve no calendário. Ele avisa 1 hora antes.');
  }

  /* PUBLICO-5: Quero ser membro. O pedido vai para a secretaria; o cadastro e feito por ela, na base unica. */
  /* PUBLICO-7: a mesma ficha do app (sem CPF e sem os campos internos); vai para a aprovacao da secretaria. */
  var CAMPOS = { nome: 'mn', fone: 'mc', nasc: 'md', apelido: 'map', sexo: 'msx', cep: 'mcep', endereco: 'mru', numero: 'mnu', complemento: 'mco', bairro: 'mba', cidade: 'mci',
    canal: 'mca', canalOutro: 'mcao', frequentaIgreja: 'mfi', igrejaQual: 'miq', aceitaVisita: 'mav', conv: 'mcv', obs: 'mob' };
  function enviarMembro(e) {
    e.preventDefault();
    var f = {}, b = $('mb-enviar'); Object.keys(CAMPOS).forEach(function (k) { f[k] = $(CAMPOS[k]).value.trim(); });
    function falta(id, txt) { aviso(txt); $(id).focus(); }
    if (f.nome.indexOf(' ') < 0) return falta('mn', 'Informe nome e sobrenome.');
    if (f.fone.replace(/\D/g, '').length < 10) return falta('mc', 'Informe o celular com DDD.');
    if (!f.nasc) return falta('md', 'Informe a data de nascimento.');
    if (!f.sexo) return falta('msx', 'Informe o sexo.');
    if (passo === 1) return irPasso(2);
    if (!f.bairro) return falta('mba', 'Informe o bairro.');
    if (!f.cidade) return falta('mci', 'Informe a cidade.');
    if (passo === 2) return irPasso(3);
    if (f.aceitaVisita === 'Sim' && !f.endereco) { irPasso(2); return falta('mru', 'Para receber visita, informe a rua.'); }
    if (f.aceitaVisita === 'Sim' && !f.numero) { irPasso(2); return falta('mnu', 'Informe o número (sem número, escreva S/N).'); }
    if (f.canal !== 'Outros') f.canalOutro = '';
    if (f.frequentaIgreja !== 'Sim') f.igrejaQual = '';
    if (!$('ma').checked) return aviso('Marque a autorização para continuar.');
    b.disabled = true;
    pedir({ acao: 'membro', nome: f.nome, celular: f.fone, ficha: f, aceite: true, site: $('ms').value }).then(function () {
      $('membroform').innerHTML = '<h2>Recebemos sua ficha!</h2><p class="mut" style="margin:8px 0 18px">A secretaria vai conferir e falar com você pelo WhatsApp.</p><a class="pb-btn ink wide" data-go="inicio">Voltar ao início</a>';
      $('mb-barra').hidden = true; $('view').scrollTop = 0;
    }).catch(function (x) { b.disabled = false; aviso(x && x.message && !/fetch/i.test(x.message) ? x.message : 'Não consegui enviar. Confira a internet.'); });
  }
  function entrada(id, rot, extra) { return '<input class="in-f" id="' + id + '" placeholder="' + rot + '" aria-label="' + rot + '" ' + (extra || '') + '>'; }
  function escolha(id, rot, lista) { return '<label class="mut lb" for="' + id + '">' + rot + '</label><select class="in-f" id="' + id + '">' + lista.map(function (o) { return '<option value="' + (o === '— selecionar —' ? '' : o) + '">' + o + '</option>'; }).join('') + '</select>'; }
  var passo = 1;
  function telaMembro() {
    var SN = ['Não', 'Sim'];
    return '<div class="head"><a class="back" data-voltar aria-label="Voltar">' + ic('next') + '</a><h2>Fazer parte</h2></div><div class="steps" id="mb-barra"><i class="f"></i><i></i><i></i></div>' +
      '<div class="pad"><form id="membroform" novalidate><p class="mut" id="mb-passo">Passo 1 de 3</p>' +
      '<fieldset class="passof" data-passo="1"><h2>Como você se chama?</h2>' + entrada('mn', 'Nome completo *', 'autocomplete="name" maxlength="80"') + entrada('map', 'Como gosta de ser chamado(a)', 'autocomplete="nickname" maxlength="60"') +
      entrada('mc', 'Seu WhatsApp com DDD *', 'inputmode="tel" autocomplete="tel" maxlength="20"') +
      '<label class="mut lb" for="md">Data de nascimento *</label><input class="in-f" id="md" type="date" autocomplete="bday">' + escolha('msx', 'Sexo *', ['— selecionar —', 'Masculino', 'Feminino']) + '</fieldset>' +
      '<fieldset class="passof" data-passo="2" hidden><h2>Onde você mora?</h2>' + entrada('mcep', 'CEP (preenche o endereço)', 'inputmode="numeric" autocomplete="postal-code" maxlength="9"') +
      entrada('mru', 'Rua', 'autocomplete="address-line1" maxlength="120"') + entrada('mnu', 'Número', 'maxlength="12"') + entrada('mco', 'Complemento', 'maxlength="60"') +
      entrada('mba', 'Bairro *', 'maxlength="80"') + entrada('mci', 'Cidade *', 'maxlength="80" value="' + esc((d.endereco || {}).cidade || '') + '"') + '</fieldset>' +
      '<fieldset class="passof" data-passo="3" hidden><h2>Você e a igreja</h2>' + escolha('mca', 'Como conheceu a igreja', ['— selecionar —', 'Evangelismo', 'Convite de membros', 'GC', 'Redes sociais', 'Outros']) +
      '<div id="mcaow" hidden>' + entrada('mcao', 'Qual? (informe)', 'maxlength="80"') + '</div>' + entrada('mcv', 'Quem convidou você', 'maxlength="80"') +
      escolha('mfi', 'Frequenta outra igreja?', SN) + '<div id="miqw" hidden>' + entrada('miq', 'Qual igreja?', 'maxlength="80"') + '</div>' +
      escolha('mav', 'Aceita receber uma visita em casa?', SN) +
      '<textarea class="in-f" id="mob" rows="3" maxlength="500" placeholder="Algo que queira nos contar (opcional)" aria-label="Observações" style="padding-top:14px"></textarea>' + armadilha('ms') +
      aceite('ma', 'Autorizo ' + esc(d.nome) + ' a usar estes dados para o meu cadastro e para falar comigo. Enquanto não for aprovado, o pedido fica guardado por até 6 meses.') + '</fieldset>' +
      '<button class="pb-btn coral wide" type="submit" id="mb-enviar" style="margin-top:16px">Continuar</button></form></div>';
  }
  function irPasso(n) {
    passo = n;
    todos('.passof').forEach(function (x) { x.hidden = +x.dataset.passo !== n; });
    todos('#mb-barra i').forEach(function (x, i) { x.classList.toggle('f', i < n); });
    $('mb-passo').textContent = 'Passo ' + n + ' de 3';
    $('mb-enviar').textContent = n < 3 ? 'Continuar' : 'Enviar ficha';
    $('view').scrollTop = 0;
  }

  /* CEP preenche rua, bairro e cidade; telefone ganha a mascara; "Outros" e "Sim" abrem o campo "Qual?" */
  function ajudaFicha(e) {
    var t = e.target;
    if (t.id === 'mca') $('mcaow').hidden = t.value !== 'Outros';
    if (t.id === 'mfi') $('miqw').hidden = t.value !== 'Sim';
    if (e.type !== 'input') return;
    if (t.id === 'mc') { var n = t.value.replace(/\D/g, '').slice(0, 11); if (n.length > 2) t.value = '(' + n.slice(0, 2) + ') ' + (n.length > 10 ? n.slice(2, 7) + '-' + n.slice(7) : n.length > 6 ? n.slice(2, 6) + '-' + n.slice(6) : n.slice(2)); }
    if (t.id === 'mcep') {
      var c = t.value.replace(/\D/g, '').slice(0, 8); t.value = c.length > 5 ? c.slice(0, 5) + '-' + c.slice(5) : c;
      if (c.length === 8) fetch('https://viacep.com.br/ws/' + c + '/json/', { credentials: 'omit' }).then(function (r) { return r.json(); }).then(function (j) {
        if (!j || j.erro || t.value.replace(/\D/g, '') !== c) return;
        if (j.logradouro) $('mru').value = j.logradouro;
        if (j.bairro) $('mba').value = j.bairro;
        if (j.localidade) $('mci').value = j.localidade + (j.uf ? '/' + j.uf : '');
        $('mnu').focus();
      }).catch(function () { /* sem consulta: a pessoa digita */ });
    }
  }

  function cabeca(titulo, volta) { return '<div class="head">' + (volta === false ? '' : '<a class="back" data-go="' + (volta || 'inicio') + '" aria-label="Voltar">' + ic('next') + '</a>') + '<h2>' + titulo + '</h2></div>'; }
  function palavraCard(w) {
    var v = !w && window.G2_VERSICULO ? window.G2_VERSICULO() : null;
    if (!w) return '<div class="pb-card lav"><span class="mut">' + (v ? 'Versículo da semana' : 'Palavra do pastor') + '</span><p class="quote">' + (v ? '“' + esc(v.texto) + '”' : 'A próxima mensagem chega aqui.') + '</p>' + (v ? '<p class="mut">' + esc(v.ref) + '</p>' : '') + '<a class="pb-btn ink wide" data-go="palavra">Abrir</a></div>';
    var min = Math.max(1, Math.round(String(w.texto || '').split(/\s+/).length / 180));
    return '<div class="pb-card lav">' + (w.imagem ? '<img class="com-img" alt="" loading="lazy" src="' + esc(w.imagem) + '">' : '') + '<span class="mut">Palavra do pastor · ' + min + ' min de leitura</span><p class="quote">“' + esc(w.titulo) + '”</p><div class="row"><a class="pb-btn ink" data-go="palavra">Ler agora</a><a class="pb-btn white" data-enviar>' + ic('share') + 'Enviar</a></div></div>';
  }
  function endereco() { var e = d.endereco || {}; return [[e.rua, e.numero].filter(Boolean).join(', '), e.bairro, e.cidade].filter(Boolean).join(' · '); }
  /* eventos marcados e, para cada culto da semana, a proxima data */
  function itensAgenda() {
    var agora = new Date();
    var cultos = (d.cultos || []).map(function (c) {
      var h = /^(\d{1,2}):(\d{2})/.exec(c.horario || ''); if (!h || c.dia === '' || c.dia == null) return null;
      var x = new Date(agora); x.setHours(+h[1], +h[2], 0, 0); x.setDate(x.getDate() + ((+c.dia - x.getDay() + 7) % 7)); if (x <= agora) x.setDate(x.getDate() + 7);
      return { nome: c.nome, inicio: x.toISOString(), culto: true };
    }).filter(Boolean);
    return (d.eventos || []).concat(cultos).sort(function (a, b) { return new Date(a.inicio) - new Date(b.inicio); });
  }
  function arte(i) { var c = i % 2 ? ['var(--g-ink)', 'var(--g-lavender)', 60] : ['var(--g-coral)', 'var(--g-coral-600)', 170]; return '<svg viewBox="0 0 220 110" preserveAspectRatio="none" aria-hidden="true"><rect width="220" height="110" fill="' + c[0] + '"/><circle cx="' + c[2] + '" cy="105" r="70" fill="' + c[1] + '"/></svg>'; }
  function cartaoEvento(e, i, c) {
    var q = quando(e.inicio);
    return '<div class="ev">' + noZap(e.nome, comArte(e.imagem ? e : c, i) + '<span class="date">' + q.dia + '<small>' + q.mes + '</small></span>', 'art') + '<div class="tx">' + noZap(e.nome, '<b>' + esc(e.nome) + '</b><span class="mut">' + q.txt + (e.local ? ' · ' + esc(e.local) : '') + '</span>', 'ev-tx') +
      botaoCard(e.nome, c) + botaoVou(e) + '</div></div>';
  }
  /* PUBLICO-10: comunicados para a igreja toda entram no "Vem ai". Se o evento ja esta na agenda, o cartao dele ganha a arte e o "Saiba mais". */
  /* cards do "Vem ai" continuam o atendimento no WhatsApp da secretaria */
  function zap(titulo) { return d.whatsapp ? 'https://wa.me/' + String(d.whatsapp).replace(/\D/g, '') + '?text=' + encodeURIComponent('Olá! Vi no app: ' + titulo + '. Gostaria de saber mais.') : ''; }
  function noZap(titulo, html, classe) { var u = zap(titulo); return u ? '<a class="' + classe + '" href="' + u + '" target="_blank" rel="noopener">' + html + '</a>' : '<div class="' + classe + '">' + html + '</div>'; }
  function botaoCard(titulo, c) {
    var u = zap(titulo);
    if (u) return '<a class="pb-btn soft go" href="' + u + '" target="_blank" rel="noopener">Falar no WhatsApp</a>';
    return c ? '<button type="button" class="pb-btn soft go" data-com="' + esc(c.id) + '">Saiba mais</button>' : '';
  }
  function comArte(c, i) { return c && c.imagem ? '<img alt="" loading="lazy" src="' + esc(c.imagem) + '">' : arte(i); }
  function cartaoComunicado(c, i) {
    var q = c.inicio ? quando(c.inicio) : null, data = new Date(c.data).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
    return '<div class="ev">' + noZap(c.titulo, comArte(c, i) + (q ? '<span class="date">' + q.dia + '<small>' + q.mes + '</small></span>' : ''), 'art') + '<div class="tx">' + noZap(c.titulo, '<b>' + esc(c.titulo) + '</b><span class="mut">' +
      (q ? q.txt + (c.local ? ' · ' + esc(c.local) : '') : 'Comunicado de ' + data) + '</span>', 'ev-tx') + botaoCard(c.titulo, c) + '</div></div>';
  }
  function vemAi(proximos) {
    var coms = d.comunicados || [], usados = [];
    var evs = proximos.map(function (e, i) {
      var c = e.id && coms.filter(function (x) { return x.eventoId === e.id; })[0]; if (c) usados.push(c.id);
      return cartaoEvento(e, i, c);
    });
    return coms.filter(function (c) { return usados.indexOf(c.id) < 0; }).map(cartaoComunicado).concat(evs).join('');
  }
  function abrirComunicado(id) {
    var c = (d.comunicados || []).filter(function (x) { return x.id === id; })[0]; if (!c) return;
    var f = document.createElement('div'); f.className = 'folha'; f.setAttribute('role', 'dialog'); f.setAttribute('aria-modal', 'true'); f.setAttribute('aria-label', c.titulo);
    var texto = esc(c.texto || '').replace(/https:\/\/[^\s<]+/g, function (u) { return '<a href="' + u + '" target="_blank" rel="noopener"><u>' + u + '</u></a>'; });
    f.innerHTML = '<div>' + (c.imagem ? '<img class="com-img" alt="" src="' + esc(c.imagem) + '">' : '') + '<h2>' + esc(c.titulo) + '</h2><p class="pre com-tx">' + texto + '</p><a class="pb-btn ink wide" data-fechar>Fechar</a></div>';
    document.querySelector('.app').appendChild(f);
  }
  function linhaAgenda(e) {
    var q = quando(e.inicio);
    var x = new Date(e.inicio), fer = window.G2_FERIADOS ? G2_FERIADOS.selo(x.getFullYear() + '-' + ('0' + (x.getMonth() + 1)).slice(-2) + '-' + ('0' + x.getDate()).slice(-2), (d.endereco || {}).cidade || 'Matão/SP') : '';   // FERIADOS-1
    return '<div class="gc" data-cat="' + (e.culto ? 'culto' : 'evento') + '">' + (e.imagem ? '<img class="com-img" alt="" loading="lazy" src="' + esc(e.imagem) + '">' : '') + '<div class="who"><span class="av">' + q.dia + '</span><div><b>' + esc(e.nome) + '</b><div class="mut">' + q.dia + ' ' + q.mes.toLowerCase() + ' · ' + q.txt + (e.local ? ' · ' + esc(e.local) : '') + '</div>' + (fer ? '<div>' + fer + '</div>' : '') + '</div></div>' + botaoVou(e) + '</div>';
  }
  var MAPA = '<div class="map" aria-hidden="true"><svg viewBox="0 0 360 150" preserveAspectRatio="xMidYMid slice"><rect width="360" height="150" fill="var(--g-lavender-soft)"/><path d="M-10 110 L370 40M90 -10 L150 160M250 -10 L230 160M-10 30 L370 130" stroke="var(--g-surface)" stroke-width="9" fill="none"/><circle cx="180" cy="80" r="34" fill="var(--g-coral-soft)"/><circle cx="180" cy="80" r="9" fill="var(--g-ink)"/><circle cx="120" cy="50" r="11" fill="var(--g-coral)"/><circle cx="265" cy="105" r="11" fill="var(--g-coral)"/></svg></div>';
  var DESTINOS = ['Dízimo', 'Oferta', 'Campanha'], destino = 'Dízimo';

  function telas() {
    var w = (d.palavras || [])[0], px = d.pix && d.pix.chave ? d.pix : null, p = proximoCulto(), t = {};
    var mins = d.ministerios || [], temPastores = (d.pastores || []).length, temPrimeira = d.primeiraVez || endereco() || (d.cultos || []).length;
    var temGcs = !!d.temGcs, podeServir = d.temServir && mins.some(function (m) { return m.id; }), ag = itensAgenda();
    var proximos = (d.eventos || []).length ? d.eventos.slice(0, 6) : ag.slice(0, 4);
    var atalho = function (go, icone, nome) { return '<a class="st" data-go="' + go + '"><span><i>' + ic(icone) + '</i></span>' + nome + '</a>'; };

    t.inicio = '<div class="hero">' + (d.capa ? '<img class="foto" alt="" src="' + esc(d.capa) + '"><div class="veu"></div>' : '<svg viewBox="0 0 400 330" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><circle cx="330" cy="70" r="90" fill="var(--g-ink-700)"/><circle cx="330" cy="70" r="44" fill="var(--g-coral)"/><path d="M0 250 Q110 180 220 235 T400 215 V330 H0z" fill="var(--g-ink-700)"/></svg>') +
      '<div class="in"><div class="brand">' + (d.logo ? '<img alt="" src="' + esc(d.logo) + '">' : '<span class="logo">' + iniciais(d.nome) + '</span>') + esc(d.nome) +
      '<a class="pb-btn white entrar" href="' + urlEntrar() + '">' + (logado ? 'Meu app' : 'Entrar') + '</a>' +
      (d.instagram ? '<a class="round" target="_blank" rel="noopener" aria-label="Instagram da igreja" href="https://instagram.com/' + encodeURIComponent(d.instagram) + '">' + ic('insta') + '</a>' : '') + '</div>' +
      '<h1>' + esc(d.boasVindas || 'Que bom que você veio.') + '</h1>' +
      (p ? '<p>Próximo culto: ' + DIAS[p.data.getDay()] + ', ' + p.data.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) + '</p><div class="count" id="count"></div>' : '<p></p>') +
      '<div class="row">' + (temPrimeira ? '<a class="pb-btn coral" data-go="primeira">Primeira vez aqui?</a>' : '') + (p ? '<a class="pb-btn white" data-lembrar>Me lembre</a>' : '') + '</div></div></div>' +
      '<div class="stories">' + atalho('palavra', 'book', 'Palavra') + (temPastores ? atalho('igreja', 'people', 'Pastores') : '') + (d.temOracao ? atalho('oracao', 'heart', 'Oração') : '') + (d.temMembro ? atalho('membro', 'star', 'Ser membro') : '') + '</div>' +
      '<div class="pad"><h3>Para você hoje</h3>' + palavraCard(w) +
      (proximos.length || (d.comunicados || []).length ? '<h3>Vem aí <a data-go="agenda">Ver agenda</a></h3><div class="rail">' + vemAi(proximos) + '</div>' : '') +
      (temGcs ? '<h3>Encontre sua turma</h3><div class="pb-card peach"><h2>Tem um GC pertinho de você</h2><p style="margin:8px 0 16px">Grupos pequenos, em casas, durante a semana.</p><a class="pb-btn coral wide" data-go="gcs">' + ic('pin') + 'Achar meu GC</a></div>' : '') +
      '<h3>Faça parte</h3><div class="grid">' + (mins.length ? '<a class="box lav" data-go="ministerios">' + ic('people') + '<span>Quero servir<small>Ministérios</small></span></a>' : '') +
      '<a class="box dark" data-go="contribuir">' + ic('heart') + '<span>Contribuir<small>' + (px ? 'Pix em 2 toques' : 'Em breve') + '</small></span></a></div>' +
      cartaoInstalar() +
      '<p class="mut" style="text-align:center;margin-top:24px">Já é da igreja? <a href="' + urlEntrar() + '"><u>Entrar no app</u></a> · <a href="../privacidade.html"><u>Privacidade</u></a></p></div>';

    if (temGcs) t.gcs = cabeca('GCs perto de você', false) + '<div class="pad">' + MAPA + '<a class="pb-btn soft wide" style="margin-top:12px" data-local>Ordenar pelos mais perto de mim</a><div class="chips" id="gcchips"></div><div id="gclista"></div></div>';
    if (temGcs) { t.conhecer = ''; }
    t.enviado = '';

    if (d.temMembro) t.membro = telaMembro();

    if (temPrimeira) t.primeira = cabeca('Primeira visita') + '<div class="pad"><p>Sem pressa e sem vergonha. Veja o que esperar.</p>' +
      '<div class="gc" style="margin-top:16px"><b>Quando e onde</b>' + (d.cultos || []).map(function (c) { return '<p class="mut">' + DIAS[+c.dia] + ', ' + esc(c.horario) + ' · ' + esc(c.nome) + '</p>'; }).join('') +
      (endereco() ? '<p class="mut">' + esc(endereco()) + '</p><a class="pb-btn soft wide" style="margin-top:10px" target="_blank" rel="noopener" href="https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(d.nome + ' ' + endereco()) + '">Abrir no mapa</a>' : '') + '</div>' +
      '<div class="gc"><b>Como é o culto</b><p class="mut pre">' + esc(d.primeiraVez || 'Música, palavra e oração.') + '</p></div>' +
      (mins.some(function (m) { return /kids|infantil|crian/i.test(m.nome); }) ? '<div class="gc"><b>Levando crianças?</b><p class="mut">O ministério Kids recebe as crianças.</p></div>' : '') +
      (temGcs ? '<a class="pb-btn coral wide" data-go="gcs">Conhecer um GC</a>' : '') + '</div>';

    t.palavra = cabeca('Palavra do pastor') + '<div class="pad">' + (!w ? (window.G2_VERSICULO ? '<div class="pb-card dark"><span>' + esc(window.G2_VERSICULO().ref) + '</span><p class="quote">' + esc(window.G2_VERSICULO().texto) + '</p></div><p class="mut" style="margin-top:14px">A próxima mensagem do pastor chega aqui.</p>' : '<div class="pb-card dark"><p class="quote">A próxima mensagem chega aqui.</p></div>') : d.palavras.map(function (x, i) {
      var corpo = (x.imagem ? '<img class="com-img" alt="" loading="lazy" src="' + esc(x.imagem) + '">' : '') + '<p class="pre">' + esc(x.texto) + '</p>';   // PALAVRA-IMG-1
      var video = link(x.video) ? '<a class="pb-btn coral wide" target="_blank" rel="noopener" href="' + esc(x.video) + '">Assistir</a>' : '';
      var data = new Date(x.publicadoEm).toLocaleDateString('pt-BR', { weekday: 'long', day: '2-digit', month: '2-digit' });
      if (i) return '<details class="gc"><summary><b>' + esc(x.titulo) + '</b><div class="mut">' + data + '</div></summary>' + corpo + (video ? '<div style="margin-top:12px">' + video + '</div>' : '') + '</details>';
      return '<div class="pb-card dark"><span>' + esc(x.versiculo || '') + '</span><p class="quote">' + esc(x.titulo) + '</p>' + video + '</div>' +
        '<div class="who" style="margin:18px 0"><span class="av">' + iniciais(x.autor) + '</span><div><b>' + esc(x.autor) + '</b><div class="mut">Publicado ' + data + '</div></div></div>' + corpo +
        '<div class="row" style="margin-top:18px">' + botaoAmem(x) + '<a class="pb-btn soft" data-enviar>Compartilhar</a></div>' + (d.palavras.length > 1 ? '<h3>Anteriores</h3>' : '');
    }).join('')) + '</div>';

    t.agenda = cabeca('Agenda', false) + '<div class="pad">' + ((d.eventos || []).length && (d.cultos || []).length ? '<div class="chips">' + [['', 'Tudo'], ['culto', 'Cultos'], ['evento', 'Eventos']].map(function (c, i) { return '<button type="button" class="chip' + (i ? '' : ' on') + '" data-filtro="' + c[0] + '">' + c[1] + '</button>'; }).join('') + '</div>' : '') +
      (ag.length ? ag.map(linhaAgenda).join('') : '<p class="mut">Nada marcado por enquanto.</p>') + '</div>';

    if (d.temOracao) t.oracao = cabeca('Podemos orar por você?') + '<div class="pad"><form id="oracaoform" novalidate><p>Só o pastor e o administrador da igreja leem o seu pedido.</p>' +
      '<textarea class="in-f" id="or-texto" maxlength="600" style="height:130px;padding-top:14px" placeholder="Escreva aqui" aria-label="Seu pedido"></textarea>' + entrada('or-nome', 'Seu nome (opcional)', 'maxlength="80"') + armadilha('or-site') +
      '<p class="mut" style="margin-top:10px">O pedido é apagado depois de 6 meses. <a href="../privacidade.html" target="_blank" rel="noopener"><u>Privacidade</u></a></p><button class="pb-btn coral wide" type="submit" id="or-enviar" style="margin-top:14px">Enviar pedido</button></form></div>';

    if (temPastores) t.igreja = cabeca('Pastores') + '<div class="pad">' + (d.pastores || []).map(function (x) {
      return '<div class="pb-card lav" style="text-align:center;margin-bottom:12px"><span class="av" style="width:88px;height:88px;margin:0 auto 10px;font-size:26px">' + iniciais(x.nome) + '</span><h2>' + esc(x.nome) + '</h2><p class="mut">' + esc(x.cargo) + '</p>' + (x.instagram ? '<div style="margin-top:12px">' + insta(x.instagram, 'Seguir') + '</div>' : '') + '</div>'; }).join('') + '</div>';

    // PUBLICO-ATALHOS-1: ministérios em tela própria (antes vinham junto com os pastores)
    if (mins.length) t.ministerios = cabeca(podeServir ? 'Onde você pode servir' : 'Ministérios') + '<div class="pad">' + mins.map(function (m) { return '<div class="gc"><div class="who"><span class="av">' + iniciais(m.nome) + '</span><div><b>' + esc(m.nome) + '</b>' + (m.descricao ? '<div class="mut">' + esc(m.descricao) + '</div>' : '') + (m.lider ? '<div class="mut">Líder: ' + esc(m.lider) + '</div>' : '') + '</div></div>' + (podeServir && m.id ? '<a class="pb-btn soft wide" data-servir="' + esc(m.id) + '">Quero servir</a>' : '') + '</div>'; }).join('') + '</div>';

    t.contribuir = cabeca('Contribuir', false) + '<div class="pad">' + (px ? '<div class="pb-card peach" style="text-align:center"><p><b>Obrigado por semear com a gente.</b></p><div class="vals">' + DESTINOS.map(function (x) { return '<button type="button" class="chip' + (x === destino ? ' on' : '') + '" data-destino="' + x + '">' + x + '</button>'; }).join('') + '</div><div class="qr" id="pixqr"></div><p><b>' + esc(px.nome) + '</b></p><p class="mut pre">Chave: ' + esc(px.chave) + '</p>' +
      '<a class="pb-btn coral wide" style="margin-top:14px" data-copiar="chave">Copiar chave Pix</a><a class="pb-btn white wide" style="margin-top:8px" data-copiar="codigo">Copiar Pix copia e cola</a></div><p class="mut" style="margin-top:12px">Confira o nome do recebedor no seu banco. O pagamento acontece lá, não aqui.</p>'
      : '<div class="pb-card peach" style="text-align:center"><p><b>Obrigado por semear com a gente.</b></p><p class="mut" style="margin-top:8px">A contribuição pelo app ainda não está disponível. Fale com a equipe da igreja.</p></div>') + '</div>';
    return t;
  }

  function ir(id) {
    var alvo = $(id) || $('inicio'); if (!alvo) return;
    todos('.scr').forEach(function (s) { s.classList.toggle('on', s === alvo); });
    var aba = alvo.id === 'conhecer' ? 'gcs' : alvo.id;
    todos('.nav a').forEach(function (a) { a.classList.toggle('on', a.dataset.go === aba); });
    $('view').scrollTop = 0;
    if (alvo.id === 'gcs' && !gcs) carregarGcs();
    if (alvo.id === 'membro' && passo !== 1 && $('mb-enviar')) irPasso(1);
  }
  function qrPix() {
    var q = $('pixqr'); if (!q) return;
    if (!window.qrcode) { q.hidden = true; return; }
    try { var g = window.qrcode(0, 'M'); g.addData(brcode(d.pix, destino)); g.make(); q.innerHTML = g.createSvgTag({ scalable: true }); } catch (e) { q.hidden = true; }
  }

  /* PUBLICO-12: o "Vem ai" passa sozinho, um cartao por vez, e volta ao inicio. Para enquanto a pessoa mexe,
     com a folha aberta, fora da tela inicial e para quem pediu menos movimento no aparelho. */
  var mexeu = 0, girando = null;
  function girar() {
    var r = document.querySelector('#inicio.on .rail'); if (!r || document.hidden || document.querySelector('.folha') || Date.now() - mexeu < 8000) return;
    if (r.matches(':hover') || r.contains(document.activeElement)) return;
    var c = r.querySelector('.ev'), fim = r.scrollWidth - r.clientWidth; if (!c || fim <= 4) return;
    r.scrollTo({ left: r.scrollLeft >= fim - 4 ? 0 : r.scrollLeft + c.offsetWidth + 12, behavior: 'smooth' });
  }
  function ligarCarrossel() {
    var r = document.querySelector('.rail'); if (!r) return;
    ['pointerdown', 'touchstart', 'touchmove', 'wheel'].forEach(function (n) { r.addEventListener(n, function () { mexeu = Date.now(); }, { passive: true }); });
    if (!girando && !(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)) girando = setInterval(girar, 4000);
  }

  function desenhar() {
    var t = telas();
    document.title = d.nome;
    var mt = document.querySelector('meta[name="apple-mobile-web-app-title"]'); if (mt) mt.content = d.nome;   // nome do icone no iPhone
    try { localStorage.setItem('g2.igreja', slug); if (!logado) localStorage.setItem('g2.visitante', slug); } catch (e) { /* sem armazenamento */ }
    $('view').innerHTML = Object.keys(t).map(function (k) { return '<section class="scr" id="' + k + '">' + t[k] + '</section>'; }).join('');
    if ($('membroform')) { $('membroform').addEventListener('submit', enviarMembro); $('membroform').addEventListener('input', ajudaFicha); $('membroform').addEventListener('change', ajudaFicha); }
    if ($('oracaoform')) $('oracaoform').addEventListener('submit', enviarOracao);
    $('nav').innerHTML = [['inicio', 'home', 'Início'], ['agenda', 'cal', 'Agenda'], ['gcs', 'pin', 'Meu GC'], ['palavra', 'book', 'Palavra'], ['contribuir', 'heart', 'Contribuir']]
      .filter(function (x) { return x[0] in t; }).map(function (x) { return x[0] === 'gcs' ? '<a class="mid" data-go="gcs"><i>' + ic(x[1]) + '</i>' + x[2] + '</a>' : '<a data-go="' + x[0] + '">' + ic(x[1]) + x[2] + '</a>'; }).join('');
    $('nav').hidden = false;
    qrPix();
    ir('inicio'); ligarCarrossel(); contagem(); setInterval(contagem, 30000);
  }

  function copiar(txt, ok) { navigator.clipboard.writeText(txt).then(function () { aviso(ok); }).catch(function () { aviso('Não consegui copiar. Toque e segure a chave.'); }); }
  document.addEventListener('click', function (e) {
    var go = e.target.closest('[data-go]'), cp = e.target.closest('[data-copiar]');
    if (go) ir(go.dataset.go);
    if (cp) {
      if (cp.dataset.copiar === 'pagina') copiar(endPagina(), 'Link copiado.');
      else copiar(cp.dataset.copiar === 'chave' ? d.pix.chave : brcode(d.pix, destino), 'Copiado. Cole no app do seu banco.');
    }
    var rg = e.target.closest('[data-reagir]'), fl = e.target.closest('[data-filtro]'), gt = e.target.closest('[data-gctipo]'), de = e.target.closest('[data-destino]'), sv = e.target.closest('[data-servir]');
    if (rg) reagir(rg);
    var cm = e.target.closest('[data-com]'); if (cm) abrirComunicado(cm.dataset.com);
    if (sv) abrirServir(sv.dataset.servir);
    if (gt) { gcTipo = gt.dataset.gctipo; listarGcs(); }
    if (fl) { todos('[data-filtro]').forEach(function (x) { x.classList.toggle('on', x === fl); }); todos('[data-cat]').forEach(function (x) { x.hidden = !!fl.dataset.filtro && x.dataset.cat !== fl.dataset.filtro; }); }
    if (de) { destino = de.dataset.destino; todos('[data-destino]').forEach(function (x) { x.classList.toggle('on', x === de); }); qrPix(); }
    if (e.target.closest('[data-lembrar]')) lembrar();
    if (e.target.closest('[data-voltar]')) { if (passo > 1 && $('mb-enviar')) irPasso(passo - 1); else ir('inicio'); }
    if (e.target.closest('[data-instalar]')) instalar();
    if (e.target.closest('[data-local]')) localizar(e.target.closest('[data-local]'));
    if (e.target.closest('[data-recarregar]')) carregarGcs();
    if (e.target.closest('[data-conhecer]')) telaConhecer(e.target.closest('[data-conhecer]').dataset.conhecer);
    if (e.target.closest('[data-link]')) compartilhar(d.nome + '\n' + endPagina());
    if (e.target.closest('[data-fechar]') || e.target.classList.contains('folha')) { var fo = document.querySelector('.folha'); if (fo) fo.remove(); }
    if (e.target.closest('[data-enviar]')) {
      var w = d.palavras[0];
      compartilhar('“' + w.titulo + '” - ' + w.autor + '\n' + endPagina());
    }
  });

  function parado(titulo, texto) { $('view').innerHTML = '<div class="done"><h2>' + titulo + '</h2><p class="mut" style="margin:10px 0 24px">' + texto + '</p><a class="pb-btn ink wide" href="' + urlEntrar() + '">Abrir o 2Gather</a></div>'; }
  /* Pagina desligada, igreja sem cadastro ou servidor fora: segue para o login, como antes desta pagina existir. */
  function seguirParaLogin() { esquecer(); location.replace(urlEntrar()); }
  function pedirCodigo() {
    $('view').innerHTML = '<form class="done" id="acha"><h2>Encontre sua igreja</h2><p class="mut" style="margin:10px 0 8px">Aponte a câmera para o QR Code das cadeiras ou digite o código da igreja.</p><input class="in-f" id="codigo" aria-label="Código da igreja" autocapitalize="none" autocomplete="off" maxlength="80"><button class="pb-btn coral wide" style="margin:14px 0" type="submit">Abrir</button><a class="pb-btn soft wide" href="' + urlEntrar() + '">Já tenho login</a></form>';
    $('acha').addEventListener('submit', function (e) { e.preventDefault(); var v = $('codigo').value.trim().toLowerCase(); if (v) location.href = 'publico.html?igreja=' + encodeURIComponent(v); });
  }
  function carregar() {
    if (!slug) return pedirCodigo();
    var corta = window.AbortController ? new AbortController() : null, t = corta && setTimeout(function () { corta.abort(); }, 8000);
    fetch(URL_EDGE, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: CHAVE, Authorization: 'Bearer ' + CHAVE }, body: JSON.stringify({ slug: slug }), signal: corta ? corta.signal : undefined })
      .then(function (r) { return r.json(); }).then(function (r) {
        if (!r.ok) throw new Error(r.erro);
        clearTimeout(t);
        if (!r.existe || !r.ativa) return seguirParaLogin();
        d = r; desenhar();
      }).catch(function () { clearTimeout(t); if (navigator.onLine === false) return parado('Sem conexão', 'Confira a internet e abra o QR Code de novo.'); seguirParaLogin(); });
  }
  window.__publico = { desenhar: function (x, s) { d = x; slug = s || slug; desenhar(); }, brcode: brcode };   // usado na conferencia local
  carregar();
})();
