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
  function ic(n) { return '<svg class="i" aria-hidden="true"><use href="#' + n + '"/></svg>'; }
  function iniciais(n) { return esc(String(n || '?').replace(/^(pr|pra|pastor|pastora)\.?\s+/i, '').split(/\s+/).slice(0, 2).map(function (p) { return p.charAt(0); }).join('').toUpperCase()); }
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
  function brcode(p) {
    var s = campo('00', '01') + campo('26', campo('00', 'br.gov.bcb.pix') + campo('01', p.chave)) + campo('52', '0000') + campo('53', '986') +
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
    return '<div class="gc"><div class="who"><span class="av">' + iniciais(String(g.nome).replace(/^gc\s+/i, '')) + '</span><div><b>' + esc(g.nome) + '</b><div class="mut">' + esc(g.bairro || '') + '</div></div></div>' +
      (g.km != null ? '<span class="tag near">cerca de ' + g.km + ' km</span>' : '') + (quando ? '<span class="tag">' + esc(quando) + '</span>' : '') + (faixa ? '<span class="tag">' + esc(faixa) + '</span>' : '') +
      '<a class="pb-btn coral wide" data-conhecer="' + esc(g.id) + '">Quero conhecer</a></div>';
  }
  function listarGcs() {
    var el = $('gclista'); if (!el) return;
    el.innerHTML = gcs.length ? gcs.map(gcCard).join('') : '<p class="mut">Nenhum GC disponível por enquanto.</p>';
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
  function abrirPedido(id) {
    gcSel = (gcs || []).filter(function (g) { return g.id === id; })[0]; if (!gcSel) return;
    var f = document.createElement('div'); f.className = 'folha'; f.setAttribute('role', 'dialog'); f.setAttribute('aria-modal', 'true'); f.setAttribute('aria-label', 'Quero conhecer');
    f.innerHTML = '<form id="pedido" novalidate><h2>' + esc(gcSel.nome) + '</h2><p class="mut">O líder recebe seu pedido e chama você no WhatsApp.</p>' +
      '<input class="in-f" id="pn" placeholder="Seu nome" aria-label="Seu nome" autocomplete="name" maxlength="80">' +
      '<input class="in-f" id="pc" placeholder="Celular com DDD" aria-label="Celular com DDD" inputmode="tel" autocomplete="tel" maxlength="20">' +
      '<input class="armadilha" id="ps" tabindex="-1" autocomplete="off" aria-hidden="true">' +
      '<label class="ck"><input type="checkbox" id="pa"> <span>Autorizo ' + esc(d.nome) + ' a usar meu nome e celular para o contato sobre este GC. Os dados são guardados por até 6 meses. <a href="../privacidade.html" target="_blank" rel="noopener"><u>Privacidade</u></a></span></label>' +
      '<button class="pb-btn coral wide" type="submit" id="pb-enviar">Enviar pedido</button><a class="pb-btn soft wide" style="margin-top:8px" data-fechar>Cancelar</a></form>';
    document.querySelector('.app').appendChild(f);
    $('pedido').addEventListener('submit', enviarPedido);
  }
  function enviarPedido(e) {
    e.preventDefault();
    var n = $('pn').value.trim(), c = $('pc').value.replace(/\D/g, ''), b = $('pb-enviar');
    if (n.length < 2) return aviso('Informe seu nome.');
    if (c.length < 10) return aviso('Informe o celular com DDD.');
    if (!$('pa').checked) return aviso('Marque a autorização para continuar.');
    b.disabled = true;
    pedir({ acao: 'conhecer', gcId: gcSel.id, nome: n, celular: c, aceite: true, site: $('ps').value }).then(function () {
      $('pedido').innerHTML = '<h2>Pedido enviado!</h2><p class="mut" style="margin:8px 0 18px">Logo alguém do ' + esc(gcSel.nome) + ' vai falar com você.</p><a class="pb-btn ink wide" data-fechar>Entendi</a>';
    }).catch(function (x) { b.disabled = false; aviso(x && x.message && !/fetch/i.test(x.message) ? x.message : 'Não consegui enviar. Confira a internet.'); });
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
    if (!f.bairro) return falta('mba', 'Informe o bairro.');
    if (!f.cidade) return falta('mci', 'Informe a cidade.');
    if (f.aceitaVisita === 'Sim' && !f.endereco) return falta('mru', 'Para receber visita, informe a rua.');
    if (f.aceitaVisita === 'Sim' && !f.numero) return falta('mnu', 'Informe o número (sem número, escreva S/N).');
    if (f.canal !== 'Outros') f.canalOutro = '';
    if (f.frequentaIgreja !== 'Sim') f.igrejaQual = '';
    if (!$('ma').checked) return aviso('Marque a autorização para continuar.');
    b.disabled = true;
    pedir({ acao: 'membro', nome: f.nome, celular: f.fone, ficha: f, aceite: true, site: $('ms').value }).then(function () {
      $('membroform').innerHTML = '<h2>Recebemos sua ficha!</h2><p class="mut" style="margin:8px 0 18px">A secretaria vai conferir e falar com você pelo WhatsApp.</p><a class="pb-btn ink wide" data-go="inicio">Voltar ao início</a>';
      $('view').scrollTop = 0;
    }).catch(function (x) { b.disabled = false; aviso(x && x.message && !/fetch/i.test(x.message) ? x.message : 'Não consegui enviar. Confira a internet.'); });
  }
  function entrada(id, rot, extra) { return '<input class="in-f" id="' + id + '" placeholder="' + rot + '" aria-label="' + rot + '" ' + (extra || '') + '>'; }
  function escolha(id, rot, lista) { return '<label class="mut lb" for="' + id + '">' + rot + '</label><select class="in-f" id="' + id + '">' + lista.map(function (o) { return '<option value="' + (o === '— selecionar —' ? '' : o) + '">' + o + '</option>'; }).join('') + '</select>'; }
  function telaMembro() {
    var SN = ['Não', 'Sim'];
    return cabeca('Fazer parte') + '<div class="pad"><form id="membroform" novalidate><p class="mut">Preencha sua ficha. A secretaria confere e aprova. Com * é obrigatório.</p>' +
      '<h3>Sobre você</h3>' + entrada('mn', 'Nome completo *', 'autocomplete="name" maxlength="80"') + entrada('map', 'Como gosta de ser chamado(a)', 'autocomplete="nickname" maxlength="60"') +
      entrada('mc', 'WhatsApp com DDD *', 'inputmode="tel" autocomplete="tel" maxlength="20"') +
      '<label class="mut lb" for="md">Data de nascimento *</label><input class="in-f" id="md" type="date" autocomplete="bday">' +
      escolha('msx', 'Sexo *', ['— selecionar —', 'Masculino', 'Feminino']) +
      '<h3>Onde você mora</h3>' + entrada('mcep', 'CEP (preenche o endereço)', 'inputmode="numeric" autocomplete="postal-code" maxlength="9"') +
      entrada('mru', 'Rua', 'autocomplete="address-line1" maxlength="120"') + entrada('mnu', 'Número', 'maxlength="12"') + entrada('mco', 'Complemento', 'maxlength="60"') +
      entrada('mba', 'Bairro *', 'maxlength="80"') + entrada('mci', 'Cidade *', 'maxlength="80" value="' + esc((d.endereco || {}).cidade || '') + '"') +
      '<h3>Você e a igreja</h3>' + escolha('mca', 'Como conheceu a igreja', ['— selecionar —', 'Evangelismo', 'Convite de membros', 'GC', 'Redes sociais', 'Outros']) +
      '<div id="mcaow" hidden>' + entrada('mcao', 'Qual? (informe)', 'maxlength="80"') + '</div>' + entrada('mcv', 'Quem convidou você', 'maxlength="80"') +
      escolha('mfi', 'Frequenta outra igreja?', SN) + '<div id="miqw" hidden>' + entrada('miq', 'Qual igreja?', 'maxlength="80"') + '</div>' +
      escolha('mav', 'Aceita receber uma visita em casa?', SN) +
      '<textarea class="in-f" id="mob" rows="3" maxlength="500" placeholder="Algo que queira nos contar (opcional)" aria-label="Observações" style="padding-top:14px"></textarea>' +
      '<input class="armadilha" id="ms" tabindex="-1" autocomplete="off" aria-hidden="true">' +
      '<label class="ck"><input type="checkbox" id="ma"> <span>Autorizo ' + esc(d.nome) + ' a usar estes dados para o meu cadastro e para falar comigo. Enquanto não for aprovado, o pedido fica guardado por até 6 meses. <a href="../privacidade.html" target="_blank" rel="noopener"><u>Privacidade</u></a></span></label>' +
      '<button class="pb-btn coral wide" type="submit" id="mb-enviar">Enviar ficha</button></form></div>';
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

  function cabeca(titulo) { return '<div class="head"><a class="back" data-go="inicio" aria-label="Voltar">' + ic('next') + '</a><h2>' + titulo + '</h2></div>'; }
  function palavraCard(w) { return '<div class="pb-card lav"><span class="mut">Palavra de ' + esc(w.autor) + '</span><p class="quote">“' + esc(w.titulo) + '”</p><div class="row"><a class="pb-btn ink" data-go="palavra">Ler agora</a><a class="pb-btn white" data-enviar>' + ic('share') + 'Enviar</a></div></div>'; }
  function eventoCard(e) { var q = quando(e.inicio); return '<div class="gc"><div class="who"><span class="av">' + q.dia + '</span><div><b>' + esc(e.nome) + '</b><div class="mut">' + q.dia + ' ' + q.mes.toLowerCase() + ' · ' + q.txt + (e.local ? ' · ' + esc(e.local) : '') + '</div></div></div></div>'; }
  function endereco() { var e = d.endereco || {}; return [[e.rua, e.numero].filter(Boolean).join(', '), e.bairro, e.cidade].filter(Boolean).join(' · '); }

  function telas() {
    var w = (d.palavras || [])[0], ev = d.eventos || [], px = d.pix && d.pix.chave ? d.pix : null, p = proximoCulto(), t = {};
    var temGente = (d.pastores || []).length || (d.ministerios || []).length, temPrimeira = d.primeiraVez || endereco() || (d.cultos || []).length;
    var temGcs = !!d.temGcs;
    var atalho = function (go, icone, nome) { return '<a class="st" data-go="' + go + '"><span><i>' + ic(icone) + '</i></span>' + nome + '</a>'; };

    t.inicio = '<div class="hero">' + (d.capa ? '<img class="foto" alt="" src="' + esc(d.capa) + '"><div class="veu"></div>' : '<svg viewBox="0 0 400 330" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><circle cx="330" cy="70" r="90" fill="var(--g-ink-700)"/><circle cx="330" cy="70" r="44" fill="var(--g-coral)"/><path d="M0 250 Q110 180 220 235 T400 215 V330 H0z" fill="var(--g-ink-700)"/></svg>') +
      '<div class="in"><div class="brand">' + (d.logo ? '<img alt="" src="' + esc(d.logo) + '">' : '<span class="logo">' + iniciais(d.nome) + '</span>') + esc(d.nome) +
      '<a class="pb-btn white entrar" href="' + urlEntrar() + '">' + (logado ? 'Meu app' : 'Entrar') + '</a>' +
      (d.instagram ? '<a class="round" target="_blank" rel="noopener" aria-label="Instagram da igreja" href="https://instagram.com/' + encodeURIComponent(d.instagram) + '">' + ic('insta') + '</a>' : '') + '</div>' +
      '<h1>' + esc(d.boasVindas || 'Que bom que você veio.') + '</h1>' +
      (p ? '<p>Próximo culto: ' + DIAS[p.data.getDay()] + ', ' + p.data.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) + '</p><div class="count" id="count"></div>' : '<p></p>') +
      (temPrimeira ? '<div class="row"><a class="pb-btn coral" data-go="primeira">Primeira vez aqui?</a></div>' : '') + '</div></div>' +
      '<div class="stories">' + (w ? atalho('palavra', 'book', 'Palavra') : '') + atalho('agenda', 'cal', 'Agenda') + (temGcs ? atalho('gcs', 'pin', 'GCs') : '') + (temGente ? atalho('igreja', 'people', 'Nossa gente') : '') + (px ? atalho('contribuir', 'heart', 'Contribuir') : '') + '</div>' +
      '<div class="pad">' + (INSTALADO ? '' : cartaoInstalar()) + (w ? '<h3>Para você hoje</h3>' + palavraCard(w) : '') +
      (temGcs ? '<div class="pb-card peach"><p><b>Tem um GC pertinho de você</b></p><p class="mut" style="margin:6px 0 14px">Grupos pequenos que se encontram durante a semana.</p><a class="pb-btn coral wide" data-go="gcs">Achar meu GC</a></div>' : '') +
      (d.temMembro ? '<div class="pb-card lav"><p><b>Quer fazer parte?</b></p><p class="mut" style="margin:6px 0 14px">Preencha sua ficha e a secretaria fala com você.</p><a class="pb-btn ink wide" data-go="membro">Quero ser membro</a></div>' : '') +
      (ev.length ? '<h3>Vem aí <a data-go="agenda">Ver agenda</a></h3>' + ev.slice(0, 3).map(eventoCard).join('') : '') +
      (INSTALADO ? cartaoInstalar() : '') +
      '<p class="mut" style="text-align:center;margin-top:20px">Já é da igreja? <a href="' + urlEntrar() + '"><u>Entrar no app</u></a> · <a href="../privacidade.html"><u>Privacidade</u></a></p></div>';

    if (temGcs) t.gcs = cabeca('GCs perto de você') + '<div class="pad"><a class="pb-btn soft wide" style="margin:6px 0 14px" data-local>Ordenar pelos mais perto de mim</a><div id="gclista"></div></div>';

    if (d.temMembro) t.membro = telaMembro();

    if (temPrimeira) t.primeira = cabeca('Primeira visita') + '<div class="pad">' +
      ((d.cultos || []).length ? '<div class="gc"><b>Quando</b>' + d.cultos.map(function (c) { return '<p class="mut">' + DIAS[+c.dia] + ', ' + esc(c.horario) + ' · ' + esc(c.nome) + '</p>'; }).join('') + '</div>' : '') +
      (endereco() ? '<div class="gc"><b>Onde</b><p class="mut">' + esc(endereco()) + '</p><a class="pb-btn soft wide" style="margin-top:10px" target="_blank" rel="noopener" href="https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(d.nome + ' ' + endereco()) + '">Abrir no mapa</a></div>' : '') +
      (d.primeiraVez ? '<div class="gc"><p class="pre">' + esc(d.primeiraVez) + '</p></div>' : '') + '</div>';

    if (w) t.palavra = cabeca('Palavra do pastor') + '<div class="pad">' + d.palavras.map(function (x, i) {
      var corpo = '<p class="pre">' + esc(x.texto) + '</p>' + (link(x.video) ? '<a class="pb-btn soft wide" style="margin-top:14px" target="_blank" rel="noopener" href="' + esc(x.video) + '">Assistir</a>' : '');
      var quem = '<div class="mut">' + esc(x.autor) + ' · ' + new Date(x.publicadoEm).toLocaleDateString('pt-BR') + '</div>';
      return i ? '<details class="gc"><summary><b>' + esc(x.titulo) + '</b>' + quem + '</summary>' + corpo + '</details>'
        : '<div class="pb-card dark"><span>' + esc(x.versiculo || '') + '</span><p class="quote">' + esc(x.titulo) + '</p></div><div style="margin:16px 0">' + quem + '</div>' + corpo + '<a class="pb-btn coral wide" style="margin-top:14px" data-enviar>' + ic('share') + 'Enviar para alguém</a>' + (d.palavras.length > 1 ? '<h3>Anteriores</h3>' : '');
    }).join('') + '</div>';

    t.agenda = cabeca('Agenda') + '<div class="pad">' + ((d.cultos || []).length ? '<h3>Toda semana</h3>' + d.cultos.map(function (c) { return '<div class="gc"><b>' + esc(c.nome) + '</b><div class="mut">' + DIAS[+c.dia] + ', ' + esc(c.horario) + '</div></div>'; }).join('') : '') +
      (ev.length ? '<h3>Próximos eventos</h3>' + ev.map(eventoCard).join('') : '') + (!ev.length && !(d.cultos || []).length ? '<p class="mut">Nada marcado por enquanto.</p>' : '') + '</div>';

    if (temGente) t.igreja = cabeca('Nossa gente') + '<div class="pad">' + (d.pastores || []).map(function (x) {
      return '<div class="pb-card lav" style="text-align:center;margin-bottom:12px"><span class="av" style="width:80px;height:80px;margin:0 auto 10px;font-size:24px">' + iniciais(x.nome) + '</span><h2>' + esc(x.nome) + '</h2><p class="mut">' + esc(x.cargo) + '</p>' + (x.instagram ? '<div style="margin-top:12px">' + insta(x.instagram, 'Seguir') + '</div>' : '') + '</div>'; }).join('') +
      ((d.ministerios || []).length ? '<h3>Ministérios</h3>' + d.ministerios.map(function (m) { return '<div class="gc"><div class="who"><span class="av">' + iniciais(m.nome) + '</span><div><b>' + esc(m.nome) + '</b>' + (m.descricao ? '<div class="mut">' + esc(m.descricao) + '</div>' : '') + (m.lider ? '<div class="mut">Líder: ' + esc(m.lider) + '</div>' : '') + '</div></div></div>'; }).join('') : '') + '</div>';

    if (px) t.contribuir = cabeca('Contribuir') + '<div class="pad"><div class="pb-card peach" style="text-align:center"><p><b>Obrigado por semear com a gente.</b></p><div class="qr" id="pixqr"></div><p><b>' + esc(px.nome) + '</b></p><p class="mut pre">Chave: ' + esc(px.chave) + '</p>' +
      '<a class="pb-btn coral wide" style="margin-top:14px" data-copiar="chave">Copiar chave Pix</a><a class="pb-btn white wide" style="margin-top:8px" data-copiar="codigo">Copiar Pix copia e cola</a></div><p class="mut" style="margin-top:12px">Confira o nome do recebedor no seu banco antes de confirmar. O pagamento acontece lá, não aqui.</p></div>';
    return t;
  }

  function ir(id) {
    var alvo = $(id) || $('inicio'); if (!alvo) return;
    document.querySelectorAll('.scr').forEach(function (s) { s.classList.toggle('on', s === alvo); });
    document.querySelectorAll('.nav a').forEach(function (a) { a.classList.toggle('on', a.dataset.go === alvo.id); });
    $('view').scrollTop = 0;
    if (alvo.id === 'gcs' && !gcs) carregarGcs();
  }

  function desenhar() {
    var t = telas();
    document.title = d.nome;
    var mt = document.querySelector('meta[name="apple-mobile-web-app-title"]'); if (mt) mt.content = d.nome;   // nome do icone no iPhone
    try { localStorage.setItem('g2.igreja', slug); if (!logado) localStorage.setItem('g2.visitante', slug); } catch (e) { /* sem armazenamento */ }
    $('view').innerHTML = Object.keys(t).map(function (k) { return '<section class="scr" id="' + k + '">' + t[k] + '</section>'; }).join('');
    if ($('membroform')) { $('membroform').addEventListener('submit', enviarMembro); $('membroform').addEventListener('input', ajudaFicha); $('membroform').addEventListener('change', ajudaFicha); }
    $('nav').innerHTML = [['inicio', 'home', 'Início'], ['agenda', 'cal', 'Agenda'], ['gcs', 'pin', 'GCs'], ['palavra', 'book', 'Palavra'], ['igreja', 'people', 'Igreja'], ['contribuir', 'heart', 'Contribuir']]
      .filter(function (x) { return t[x[0]]; }).map(function (x) { return '<a data-go="' + x[0] + '">' + ic(x[1]) + x[2] + '</a>'; }).join('');
    $('nav').hidden = false;
    var q = $('pixqr');
    if (q && window.qrcode) { try { var g = window.qrcode(0, 'M'); g.addData(brcode(d.pix)); g.make(); q.innerHTML = g.createSvgTag({ scalable: true }); } catch (e) { q.hidden = true; } } else if (q) q.hidden = true;
    ir('inicio'); contagem(); setInterval(contagem, 30000);
  }

  function copiar(txt, ok) { navigator.clipboard.writeText(txt).then(function () { aviso(ok); }).catch(function () { aviso('Não consegui copiar. Toque e segure a chave.'); }); }
  document.addEventListener('click', function (e) {
    var go = e.target.closest('[data-go]'), cp = e.target.closest('[data-copiar]');
    if (go) ir(go.dataset.go);
    if (cp) {
      if (cp.dataset.copiar === 'pagina') copiar(endPagina(), 'Link copiado.');
      else copiar(cp.dataset.copiar === 'chave' ? d.pix.chave : brcode(d.pix), 'Copiado. Cole no app do seu banco.');
    }
    if (e.target.closest('[data-instalar]')) instalar();
    if (e.target.closest('[data-local]')) localizar(e.target.closest('[data-local]'));
    if (e.target.closest('[data-recarregar]')) carregarGcs();
    if (e.target.closest('[data-conhecer]')) abrirPedido(e.target.closest('[data-conhecer]').dataset.conhecer);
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
