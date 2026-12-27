/* NAV-1 · navegação nova (subida 2 do layout): barra flutuante, menu que empurra a tela, busca, trilho no computador,
   transições e deslizar para voltar. Só apresentação: telas, permissões e cliques continuam os do app.js
   (data-a="nav" / "modulo" / "fichaPessoa"), recebidos pela ponte window.__gcNav. Mockup: inicio-layout-10. */
(function () {
  var app = document.getElementById('s-app'), raiz = document.documentElement;
  var casca = app && app.querySelector('.g-app'), acoes = app && app.querySelector('.g-apphead .g-topbar__actions');
  if (!app || !casca || !acoes) return;
  function B() { return window.__gcNav || null; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function sem(s) { return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase(); }
  function el(tag, attrs) { var e = document.createElement(tag); Object.keys(attrs || {}).forEach(function (k) { e.setAttribute(k, attrs[k]); }); return e; }
  var CEL = window.matchMedia('(max-width:768px)'), CALMO = window.matchMedia('(prefers-reduced-motion:reduce)');
  if (/Android/i.test(navigator.userAgent)) raiz.classList.add('g2-android');

  /* um desenho por destino: nenhum se repete */
  var P = {
    inicio: '<path d="M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    agenda: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M8 3v4M16 3v4M3 10h18"/>',
    pessoas: '<circle cx="9" cy="8" r="4"/><path d="M2 21c0-4 3-6 7-6s7 2 7 6M17 4a4 4 0 0 1 0 8M19 15c2 1 3 3 3 6"/>',
    visitantes: '<circle cx="9" cy="8" r="4"/><path d="M2 21c0-4 3-6 7-6s7 2 7 6M19 8v6M16 11h6"/>',
    gcs: '<circle cx="12" cy="5" r="3"/><circle cx="5" cy="18" r="3"/><circle cx="19" cy="18" r="3"/><path d="M10 7l-4 8M14 7l4 8M8 18h8"/>',
    lar: '<path d="M12 20s-8-4.5-8-10.5a4.3 4.3 0 0 1 8-2.2 4.3 4.3 0 0 1 8 2.2C20 15.5 12 20 12 20z"/>',
    cultos: '<path d="M12 2v5M9.5 4.5h5M4 21V11l8-4 8 4v10M2 21h20M10 21v-5h4v5"/>',
    ministerios: '<path d="M9 18V5l11-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="17" cy="16" r="3"/>',
    atendimento: '<path d="M21 12a8 8 0 0 1-12 7l-6 2 2-5a8 8 0 1 1 16-4z"/>',
    instituto: '<path d="M2 9l10-5 10 5-10 5zM6 11v5c3 3 9 3 12 0v-5M22 9v6"/>',
    treinamentos: '<path d="M4 4h7a1 1 0 0 1 1 1v15a2 2 0 0 0-2-2H4zM20 4h-7a1 1 0 0 0-1 1v15a2 2 0 0 1 2-2h6z"/>',
    gabinete: '<path d="M3 21h18M5 21V7l7-4 7 4v14M9 21v-5h6v5M9 10h.01M15 10h.01"/>',
    planejamento: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1"/>',
    financeiro: '<rect x="3" y="6" width="18" height="13" rx="3"/><path d="M3 10h18M7 15h4"/>',
    relatorios: '<path d="M4 20V11M10 20V4M16 20v-7M22 20H2"/>',
    mensagens: '<path d="M22 2L11 13M22 2l-7 20-4-9-9-4z"/>',
    ajustes: '<path d="M4 7h10M18 7h2M4 17h4M12 17h8"/><circle cx="16" cy="7" r="2"/><circle cx="10" cy="17" r="2"/>',
    cadastros: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    mais: '<rect x="4" y="4" width="6" height="6" rx="2"/><rect x="14" y="4" width="6" height="6" rx="2"/><rect x="4" y="14" width="6" height="6" rx="2"/><rect x="14" y="14" width="6" height="6" rx="2"/>',
    menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
    avisos: '<path d="M6 9a6 6 0 0 1 12 0c0 6 2 7 2 8H4c0-1 2-2 2-8M10 21h4"/>',
    busca: '<circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/>',
    fechar: '<path d="M6 6l12 12M18 6L6 18"/>'
  };
  var DE = { gcs: ['gcs', 'Grupos de crescimento'], chamada: ['agenda', 'Encontros e eventos'], lvnovo: ['visitantes', 'Acompanhamento'], lv: ['lar', 'Visitas'], lar: ['lar', 'Visitas'], lvcasas: ['lar', 'Visitas'], cultos: ['cultos', 'Presença e escalas'], instituto: ['instituto', 'Cursos e atendimentos'], membros: ['pessoas', 'Cadastro de pessoas'], pessoas: ['pessoas', 'Pessoas do GC'], financeiro: ['financeiro', 'Lançamentos'], cursos: ['treinamentos', 'Reuniões'], relatorios: ['relatorios', 'Indicadores'], ministerios: ['ministerios', 'Equipes'], planejamento: ['planejamento', 'Metas e calendário'], gabinete: ['gabinete', 'Agenda pastoral'], atendimento: ['atendimento', 'Atendimento e envios'], mensagens: ['mensagens', 'Envios'] };
  function ic(k) { return '<svg class="g2-i" viewBox="0 0 24 24" aria-hidden="true">' + (P[k] || P.mais) + '</svg>'; }
  function cont(n) { return n ? '<b class="g-count g2-n">' + (n > 99 ? '99+' : n) + '</b>' : ''; }

  /* ── o que a pessoa pode abrir (sempre pelas regras do app) ── */
  function modulos() { try { return B().modulos().filter(function (m) { return !m.breve; }); } catch (e) { return []; } }
  function abas() { try { return B().abas(); } catch (e) { return []; } }
  /** Barra: Início, Agenda e Pessoas (cada um só se a pessoa tem acesso). O resto vai para o Menu. */
  function principais() {
    var a = abas(), m = modulos(), ids = {}, r = [];
    a.concat(m).forEach(function (x) { ids[x.id] = true; });
    if (a[0]) r.push({ id: a[0].id, nome: 'Início', ic: 'inicio', a: 'nav' });
    var ag = ids.chamada ? 'chamada' : ids.cultos ? 'cultos' : '';
    if (ag) r.push({ id: ag, nome: 'Agenda', ic: 'agenda', a: 'nav' });
    var pe = ids.pessoas ? 'pessoas' : ids.membros ? 'membros' : '';
    if (pe) r.push({ id: pe, nome: 'Pessoas', ic: 'pessoas', a: 'nav' });
    return r;
  }
  function idAvisos() { var a = abas().filter(function (x) { return x.id === 'avisos' || x.id === 'alertas'; })[0]; return a ? a.id : 'avisos'; }
  function idAjustes() { var a = abas().filter(function (x) { return x.id === 'conta' || x.id === 'mais'; })[0]; return a ? a.id : 'conta'; }
  function nAvisos() { var b = document.querySelector('#nav [data-v="' + idAvisos() + '"] .bdg'); return b ? parseInt(b.textContent, 10) || 0 : 0; }

  /* ── barra inferior e lupa ── */
  var dock = el('div', { id: 'g2-dock' });
  dock.innerHTML = '<nav id="g2-bar" aria-label="Menu"></nav><button type="button" id="g2-lupa" data-g2n="busca" aria-label="Buscar">' + ic('busca') + '</button>';
  app.appendChild(dock);
  var bar = dock.firstChild;

  var topoBusca = el('button', { type: 'button', id: 'g2-topbusca', 'data-g2n': 'busca' });
  topoBusca.innerHTML = ic('busca') + '<span>O que você quer fazer?</span><kbd>Ctrl K</kbd>';
  app.querySelector('.g-apphead').insertBefore(topoBusca, acoes);

  function ativoApp() { var b = document.querySelector('#nav [data-a="nav"].is-active'); return b ? b.getAttribute('data-v') : ''; }
  /* o botão Voltar diz para onde volta */
  function nomeVoltar(p) {
    var b = $('b-voltar'); if (!b || !B()) return;
    var id = B().anterior(), nome = 'Voltar';
    if (!id || id === B().inicio()) nome = 'Início';
    else if (id === idAvisos()) nome = 'Avisos';
    else if (id === idAjustes()) nome = 'Ajustes';
    else { var x = p.concat(modulos()).filter(function (y) { return y.id === id; })[0]; if (x) nome = x.nome; }
    var s = b.querySelector('span'); if (!s) { s = el('span'); b.appendChild(s); b.classList.add('g2-nome'); }
    if (s.textContent !== nome) { s.textContent = nome; b.setAttribute('aria-label', 'Voltar para ' + nome); }
  }
  var assinatura = '';
  function desenharBarra() {
    var nav = $('nav'); if (!nav || !B()) return;
    var p = principais(), atual = B().cfg().aba;
    var sel = p.filter(function (x) { return x.id === atual; })[0] || p.filter(function (x) { return x.id === ativoApp(); })[0];
    var foraDaBarra = atual === idAvisos() || atual === idAjustes();
    var pend = modulos().reduce(function (s, m) { return p.some(function (x) { return x.id === m.id; }) ? s : s + (m.n || 0); }, 0) + nAvisos();
    var h = p.map(function (x) {
      var on = !foraDaBarra && sel && sel.id === x.id;
      return '<button type="button" data-a="nav" data-v="' + x.id + '" class="g2-t' + (on ? ' on" aria-current="page' : '') + '"><i>' + ic(x.ic) + '</i><span>' + x.nome + '</span></button>';
    }).join('') + '<button type="button" data-g2n="menu" class="g2-t' + (foraDaBarra || !sel ? ' on' : '') + '"><i>' + ic('menu') + '</i><span>Menu</span>' + cont(pend) + '</button>';
    if (h !== assinatura) { assinatura = h; bar.innerHTML = h; }
    nomeVoltar(p);
    trilho(p);
  }

  /* ── computador: trilho (Início, Agenda, Pessoas, GCs, Financeiro, Mais, Ajustes) ── */
  function trilho(p) {
    var nav = $('nav'); if (!nav || nav.querySelector('[data-fsec]')) return;   // Financeiro aberto: o menu é o dele
    [].slice.call(nav.querySelectorAll('.g2-extra')).forEach(function (x) { x.remove(); });
    var ordem = {}, extras = modulos().filter(function (m) { return (m.id === 'gcs' || m.id === 'financeiro') && !p.some(function (x) { return x.id === m.id; }); });
    var lista = p.concat(extras.map(function (m) { return { id: m.id, nome: m.nome, ic: DE[m.id][0], a: 'modulo' }; }));
    lista.forEach(function (x, i) { ordem[x.id] = i + 1; });
    [].forEach.call(nav.querySelectorAll('button[data-v]'), function (b) {
      var id = b.getAttribute('data-v'), aj = id === idAjustes(), n = ordem[id];
      b.classList.toggle('g2-fora', !n && !aj);
      b.style.order = aj ? 90 : n || '';
      var x = lista.filter(function (y) { return y.id === id; })[0];
      var k = aj ? 'ajustes' : x && x.ic;
      if (k && b.getAttribute('data-g2ic') !== k) { b.innerHTML = ic(k) + (aj ? 'Ajustes' : x.nome); b.setAttribute('data-g2ic', k); }
    });
    lista.forEach(function (x) {
      if (nav.querySelector('button[data-v="' + x.id + '"]')) return;
      var b = el('button', { type: 'button', 'data-a': x.a, 'data-v': x.id, 'class': 'g-nav-item g2-extra' + (B().cfg().aba === x.id ? ' is-active on' : '') });
      b.style.order = ordem[x.id]; b.innerHTML = ic(x.ic) + x.nome; nav.appendChild(b);
    });
    /* só um item aceso: o app marca o Início quando a tela atual não está nas abas dele */
    var atual = B().cfg().aba;
    if (lista.some(function (x) { return x.id === atual; })) [].forEach.call(nav.querySelectorAll('button[data-v]'), function (b) {
      var on = b.getAttribute('data-v') === atual; b.classList.toggle('is-active', on); b.classList.toggle('on', on);
      if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
    });
    var mais = el('button', { type: 'button', 'data-g2n': 'menu', 'class': 'g-nav-item g2-extra' });
    var pend = modulos().reduce(function (t, m) { return lista.some(function (x) { return x.id === m.id; }) ? t : t + (m.n || 0); }, 0) + nAvisos();
    mais.style.order = 80; mais.innerHTML = ic('mais') + 'Mais' + (pend ? '<span class="bdg g-count">' + pend + '</span>' : ''); nav.appendChild(mais);
  }

  /* ── menu que empurra a tela ── */
  var gav = el('aside', { id: 'g2-gav', 'aria-label': 'Menu' }), veu = el('div', { id: 'g2-veu' });
  app.appendChild(gav); app.appendChild(veu);
  function linha(acao, v, k, nome, desc, n) {
    return '<button type="button" class="g2-mod" data-a="' + acao + '" data-v="' + v + '" data-q="' + esc(sem(nome + ' ' + desc)) + '"><span class="g2-chip" data-area="' + (B().area(v) || 'pessoas') + '">' + ic(k) + '</span><span class="g2-t2">' + esc(nome) + '<small>' + esc(desc) + '</small></span>' + cont(n) + '</button>';
  }
  function abrirMenu() {
    if (!B()) return;
    var p = principais(), ma = idAvisos(), dent = function (id) { return p.some(function (x) { return x.id === id; }); };
    var trilhoTem = CEL.matches ? {} : { gcs: 1, financeiro: 1 };
    var lst = modulos().filter(function (m) { return !dent(m.id) && !trilhoTem[m.id]; });
    var grupos = [['pessoas', 'Pessoas'], ['igreja', 'Igreja'], ['gestao', 'Gestão']].map(function (g) {
      var h = lst.filter(function (m) { return B().area(m.id) === g[0]; }).map(function (m) { var d = DE[m.id] || ['mais', '']; return linha('modulo', m.id, d[0], m.nome, d[1], m.n); }).join('');
      if (g[0] === 'pessoas' && B().cfg().modo === 'lv' && B().pode('visitantes')) h += linha('nav', 'lvmeus', 'cadastros', 'Meus cadastros', 'Quem você cadastrou', 0);
      return h ? '<div class="g2-g"><div class="g2-grp">' + g[1] + '</div>' + h + '</div>' : '';
    }).join('');
    if (!aberto()) B().abriu();
    gav.innerHTML = '<div class="g2-gtop"><h2 class="g-h2">' + (CEL.matches ? 'Menu' : 'Mais módulos') + '</h2><button type="button" class="g-btn g-btn--ghost g-btn--icon" data-g2n="fechar" aria-label="Fechar menu">' + ic('fechar') + '</button></div>' +
      '<label class="g2-filtro">' + ic('busca') + '<input id="g2-filtrar" placeholder="Filtrar módulos…" aria-label="Filtrar módulos" autocomplete="off"></label>' + grupos +
      '<div class="g2-g"><div class="g2-grp">Você</div>' + linha('nav', ma, 'avisos', 'Mural e alertas', 'Recados da igreja', nAvisos()) + linha('nav', idAjustes(), 'ajustes', 'Configurações', 'Conta, permissões e sistema', 0) + '</div>';
    raiz.classList.add('g2-gav-on');
  }
  function fecharMenu() { raiz.classList.remove('g2-gav-on'); }
  function aberto() { return raiz.classList.contains('g2-busca-on') || raiz.classList.contains('g2-gav-on'); }
  gav.addEventListener('input', function (e) {
    if (e.target.id !== 'g2-filtrar') return;
    var q = sem(e.target.value);
    [].forEach.call(gav.querySelectorAll('.g2-g'), function (g) {
      var v = 0; [].forEach.call(g.querySelectorAll('.g2-mod'), function (m) { var ok = m.getAttribute('data-q').indexOf(q) >= 0; m.hidden = !ok; if (ok) v++; });
      g.hidden = !v;
    });
  });

  /* ── BUSCA-FRASES-1: "quero cadastrar um visitante" → leva à tela certa ──
     Tudo no aparelho (nada é enviado). Só sugere o que a pessoa já abre: o destino sai de modulos()/principais().
     o = assunto (precisa bater) · v = verbo (desempata) · para = destinos em ordem (vale o 1º que a pessoa tem)
     se = permissão extra, quando a ação citada tem botão restrito. Palavra curta (até 3 letras) só vale inteira. */
  var CRIAR = 'cadastr registr inclu adicion nov cri inseri lanc abri agend marc';
  var INTENCOES = [
    { t: 'Relatórios', o: 'relatori indicador grafico numero estatistic resumo mapa cresciment', v: 'ver ger tir baix', para: [['relatorios', 'Indicadores']] },
    { t: 'Cadastrar visitante', o: 'visitant visita', v: CRIAR + ' cheg primeir', para: [['lvnovo', 'Novo cadastro'], ['chamada', 'Abra o encontro e cadastre o visitante'], ['cultos', 'Abra o culto para cadastrar']] },
    { t: 'Cadastrar membro', o: 'membro', v: CRIAR, para: [['lvnovo', 'Opção “Cadastrar membro sem GC”'], ['pessoas', 'Botão + em Pessoas'], ['membros', 'Cadastro de pessoas']] },
    { t: 'Procurar uma pessoa', o: 'pessoa membro ficha cadastro telefone celular endereco contato foto familia', v: 'procur busc ver ach consult edit atualiz corrig alter', para: [['membros', 'Cadastro de pessoas'], ['pessoas', 'Pessoas do GC'], ['lvmeus', 'Quem você cadastrou']] },
    { t: 'Criar um GC', o: 'gc celula grupo', v: 'cri nov abri cadastr', se: 'rede', para: [['gcs', 'Botão “+ Cadastrar novo GC”']] },
    { t: 'Grupos de crescimento', o: 'gc celula grupo discipul lider', v: 'ver meu particip', para: [['gcs', 'Lista de GCs'], ['chamada', 'Agenda do seu GC'], ['pessoas', 'Pessoas do seu GC']] },
    { t: 'Fazer a chamada', o: 'chamada presenc frequencia falt', v: 'faz marc registr lanc', para: [['chamada', 'Abra o encontro do dia'], ['gcs', 'Abra o GC e o encontro'], ['cultos', 'Presença no culto']] },
    { t: 'Criar culto ou evento', o: 'culto evento conferencia programac', v: CRIAR, se: 'eventos', para: [['cultos', 'Botão “+ Novo culto ou evento”']] },
    { t: 'Ver a agenda', o: '=agenda calendario culto evento encontro reuniao programac horario', v: 'ver quando proxim', para: [['chamada', 'Encontros e eventos'], ['cultos', 'Cultos e eventos'], ['ministerios', 'Eventos do ministério']] },
    { t: 'Escalas', o: 'escala escalad voluntari indisponib louvor', v: 'ver mont faz confirm troc', para: [['ministerios', 'Equipes e escalas'], ['chamada', 'Escala do encontro'], ['cultos', 'Escala do culto']] },
    { t: 'Kids', o: 'kids crianca filho filha infantil', v: 'cadastr retir entreg busc', para: [['ministerios', 'Abra o Kids']] },
    { t: 'Ministérios', o: 'ministeri equipe servir', v: 'ver entr particip cri', para: [['ministerios', 'Equipes']] },
    { t: 'Lar de Vida', o: 'lar lv casa acompanhament', v: 'ver visit marc agend registr', para: [['lv', 'Visitas'], ['lar', 'Visitas'], ['lvcasas', 'Visitas']] },
    { t: 'Dízimos e ofertas do culto', o: 'dizim ofert', v: 'lanc registr inform', se: 'cultoValores', para: [['cultos', 'Abra o culto e toque em Valores']] },
    { t: 'Financeiro', o: 'financeir dizim ofert despes receit pagament pagar receber conta boleto pix caixa banco reembols compra nota gasto doac campanha convenio', v: 'lanc registr ver pag', para: [['financeiro', 'Lançamentos']] },
    { t: 'Enviar mensagem', o: 'mensage whatsapp zap comunicad convite divulg atendiment robo', v: 'envi mand dispar respond program', para: [['atendimento', 'Atendimento e envios'], ['mensagens', 'Envios']] },
    { t: 'Cursos e treinamentos', o: 'curso treinament aula capacitac', v: 'inscrev cri cadastr ver', para: [['cursos', 'Reuniões e treinamentos'], ['instituto', 'Cursos do Instituto']] },
    { t: 'Gabinete', o: 'gabinete pastor pastoral aconselhament', v: 'agend marc cadastr ver', para: [['gabinete', 'Agenda pastoral']] },
    { t: 'Instituto', o: 'institut psicolog medic consulta saude atendid farmacia remedio mercado cesta pastoral aconselhament', v: 'agend marc cadastr entreg', para: [['instituto', 'Cursos e atendimentos']] },
    { t: 'Planejamento', o: 'planejament meta objetivo estrategi plano', v: 'ver cri acompanh', para: [['planejamento', 'Metas e calendário']] },
    { t: 'Mural e alertas', o: 'mural aviso alerta recado aniversari notificac lembrete', v: 'ver publi post', para: [['@avisos', 'Recados da igreja']] },
    { t: 'Configurações', o: 'configurac ajuste senha usuario permiss acesso logo igreja perfil notificac tema escuro claro lgpd privacidade sair', v: 'troc alter mud redefin liber aprov', para: [['@ajustes', 'Conta, permissões e sistema']] }
  ];
  var VAZIAS = ' quero queria gostaria preciso como onde posso consigo fazer faco para pra um uma o a os as de da do das dos no na em meu minha e ou que me eu por com ';
  function bate(palavra, lista) {
    return lista.split(' ').some(function (k) { if (k.charAt(0) === '=') return palavra === k.slice(1);
      return k.length <= 3 ? palavra === k || palavra === k + 's' : palavra.indexOf(k) === 0; });
  }
  /** até 3 destinos para a frase; q já vem sem acento e em minúsculas */
  function sugerir(q) {
    var palavras = q.split(/[^a-z0-9]+/).filter(function (w) { return w && VAZIAS.indexOf(' ' + w + ' ') < 0; });
    if (!palavras.length || !B()) return [];
    var tem = {};
    principais().concat(modulos()).forEach(function (x) { tem[x.id] = 1; });
    if (tem.lvnovo !== 1 && B().pode('visitantes') && B().cfg().modo !== 'gc') tem.lvnovo = 1;
    if (B().cfg().modo === 'lv' && B().pode('visitantes')) tem.lvmeus = 1;
    var achados = [];
    INTENCOES.forEach(function (it, i) {
      var o = 0, v = 0;
      var obj = it.t === 'Instituto' && tem.gabinete ? it.o.replace(' pastoral aconselhament', '') : it.o;   // GAB-2
      palavras.forEach(function (w) { if (bate(w, obj)) o++; else if (bate(w, it.v)) v++; });
      if (!o || (it.se && !B().pode(it.se))) return;
      var d = it.para.filter(function (p) { return p[0].charAt(0) === '@' || tem[p[0]]; })[0];
      if (d) achados.push({ n: o * 3 + v * 2, i: i, t: it.t, id: d[0] === '@avisos' ? idAvisos() : d[0] === '@ajustes' ? idAjustes() : d[0], dica: d[1] });
    });
    achados.sort(function (a, b) { return b.n - a.n || a.i - b.i; });
    var ja = {};
    return achados.filter(function (x) { if (x.n < achados[0].n - 2 || ja[x.id]) return false; return (ja[x.id] = true); }).slice(0, 3);
  }
  function linhaSugestao(s) {
    var direto = s.id === 'lvnovo' || s.id === 'lvmeus' || s.id === idAvisos() || s.id === idAjustes() || principais().some(function (x) { return x.id === s.id; });
    var k = s.id === idAvisos() ? 'avisos' : s.id === idAjustes() ? 'ajustes' : s.id === 'lvnovo' ? 'visitantes' : s.id === 'lvmeus' ? 'cadastros' : (DE[s.id] || ['mais'])[0];
    var h = linha(direto ? 'nav' : 'modulo', s.id, k, s.t, s.dica, 0);
    return s.id === 'gabinete' && s.dica === 'Agenda pastoral' ? h.replace('<button ', '<button data-gab-agenda ') : h;   // GAB-4: abre a aba Agenda
  }

  function linhaAjuda(a) {
    return '<a class="g2-mod" href="' + a.url + '" data-q="' + esc(sem(a.t)) + '"><span class="g2-chip" data-area="pessoas">' + ic((DE.cursos || ['mais'])[0]) + '</span><span class="g2-t2">' + esc(a.t) + '<small>' + esc(a.d) + '</small></span></a>';
  }

  /* ── busca (embaixo no celular, paleta no computador) ── */
  var busca = el('div', { id: 'g2-busca', 'aria-label': 'Buscar' });
  busca.innerHTML = '<div class="g2-folha"><div class="g2-res" id="g2-res"></div><div class="g2-linha"><label class="g2-filtro">' + ic('busca') + '<input id="g2-q" placeholder="O que você quer fazer?" aria-label="Escreva o que quer fazer ou o nome de um módulo ou pessoa" autocomplete="off" enterkeyhint="search"></label>' +
    '<button type="button" class="g-btn g-btn--ghost g-btn--icon" data-g2n="fechar" aria-label="Fechar busca">' + ic('fechar') + '</button></div></div>';
  app.appendChild(busca);
  function resultados() {
    var q = sem($('g2-q').value.trim()), itens = [], tem = function (t) { return !q || sem(t).indexOf(q) >= 0; };
    var sug = q.length >= 2 ? sugerir(q) : [], sugIds = {};
    sug.forEach(function (x) { sugIds[x.id] = 1; itens.push(['Sugestões', linhaSugestao(x)]); });
    if (B().pode('visitantes') && B().cfg().modo !== 'gc' && !sugIds.lvnovo && tem('cadastrar visitante novo')) itens.push(['Ações', linha('nav', 'lvnovo', 'visitantes', 'Cadastrar visitante', 'Novo cadastro', 0)]);
    var vistos = {};
    principais().forEach(function (x) { vistos[x.id] = 1; if (!sugIds[x.id] && tem(x.nome)) itens.push(['Módulos', linha('nav', x.id, x.ic, x.nome, 'Abrir', 0)]); });
    modulos().forEach(function (m) { var d = DE[m.id] || ['mais', '']; if (!vistos[m.id] && !sugIds[m.id] && tem(m.nome + ' ' + d[1])) itens.push(['Módulos', linha('modulo', m.id, d[0], m.nome, d[1], m.n)]); });
    if (!sugIds[idAvisos()] && tem('mural alertas avisos')) itens.push(['Módulos', linha('nav', idAvisos(), 'avisos', 'Mural e alertas', 'Recados da igreja', 0)]);
    if (!sugIds[idAjustes()] && tem('configurações ajustes conta')) itens.push(['Módulos', linha('nav', idAjustes(), 'ajustes', 'Configurações', 'Conta e sistema', 0)]);
    if (q.length >= 2 && window.G2_AJUDA) {   // AJUDA-1: "Ver tutorial", só do módulo que a pessoa abre
      var temM = {}; principais().concat(modulos()).forEach(function (x) { temM[x.id] = 1; });
      window.G2_AJUDA.buscar(q).forEach(function (a) { if (temM[a.m]) itens.push(['Tutorial', linhaAjuda(a)]); });
    }
    if (q.length >= 2) {
      var ps = []; try { ps = B().pessoas(); } catch (e) { ps = []; }
      var nomes = ps.filter(function (p) { return sem(p.nome).indexOf(q) >= 0; });
      if (!nomes.length && sug.some(function (x) { return x.t === 'Procurar uma pessoa'; })) {
        var resto = q.split(/[^a-z0-9]+/).filter(function (w) { return w.length > 2 && VAZIAS.indexOf(' ' + w + ' ') < 0 && !INTENCOES.some(function (it) { return bate(w, it.o) || bate(w, it.v); }); });
        if (resto.length) nomes = ps.filter(function (p) { var n = sem(p.nome); return resto.every(function (w) { return n.indexOf(w) >= 0; }); });
      }
      nomes.slice(0, 8).forEach(function (p) { itens.push(['Pessoas', linha('fichaPessoa', esc(p.id), 'pessoas', p.nome, p.bairro || 'Ficha', 0)]); });
    }
    var ant = '';
    var dica = q ? '' : '<p class="g-muted g2-dica">Escreva do seu jeito. Ex.: “quero cadastrar um visitante”.</p>';
    $('g2-res').innerHTML = dica + itens.map(function (i) { var t = i[0] !== ant ? '<div class="g2-grp">' + i[0] + '</div>' : ''; ant = i[0]; return t + i[1]; }).join('') || (dica + '<div class="g-empty">Nada encontrado com o seu acesso. Tente outras palavras.</div>');
  }
  function abrirBusca() {
    if (!B()) return;
    if (!aberto()) B().abriu();
    fecharMenu(); $('g2-q').value = ''; resultados(); raiz.classList.add('g2-busca-on');
    $('g2-q').focus();
  }
  function fecharBusca() { raiz.classList.remove('g2-busca-on'); if (document.activeElement && busca.contains(document.activeElement)) document.activeElement.blur(); }
  $('g2-q') && busca.addEventListener('input', resultados);
  busca.addEventListener('keydown', function (e) { if (e.key === 'Enter') { var p = busca.querySelector('.g2-mod'); if (p) p.click(); } });
  /* com o teclado aberto, a folha sobe junto */
  if (window.visualViewport) {
    var teclado = function () { var v = window.visualViewport; busca.style.bottom = Math.max(0, window.innerHeight - v.height - v.offsetTop) + 'px'; };
    window.visualViewport.addEventListener('resize', teclado); window.visualViewport.addEventListener('scroll', teclado);
  }

  /* doVoltar: o histórico já foi consumido · escolheu: um item vai abrir uma tela */
  function fecharSeAberto(doVoltar, escolheu) {
    var a = aberto();
    fecharBusca(); fecharMenu();
    if (a && doVoltar !== true && B()) B().fechou(!!escolheu);
    return a;
  }

  /* ── cliques ── */
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-g2n]');
    if (t) {
      var k = t.getAttribute('data-g2n');
      if (k === 'menu') { if (raiz.classList.contains('g2-gav-on')) fecharMenu(); else abrirMenu(); }
      else if (k === 'busca') abrirBusca();
      else if (k === 'fechar') fecharSeAberto();
      else if (k === 'mural') B().irDoModal(idAvisos());
      return;
    }
    if (ev.target === veu || ev.target === busca) { fecharSeAberto(); return; }
  });
  /* na captura: fecha antes de o app abrir a tela escolhida */
  document.addEventListener('click', function (ev) {
    if (ev.target.closest && ev.target.closest('#g2-gav [data-a], #g2-busca [data-a], #g2-bar [data-a], #nav [data-a]')) fecharSeAberto(false, true);
  }, true);
  /* ícone "pula" ao tocar */
  app.addEventListener('pointerdown', function (ev) {
    var a = ev.target.closest && ev.target.closest('.g2-t,#g2-lupa,#g2-sino,.g-tile,.g2-mod,#nav button'); if (!a) return;
    a.classList.remove('g2-pulo'); void a.offsetWidth; a.classList.add('g2-pulo');
  });
  document.addEventListener('keydown', function (ev) {
    if (app.classList.contains('hide')) return;
    if ((ev.ctrlKey || ev.metaKey) && String(ev.key).toLowerCase() === 'k') {
      var m = $('modal'); if (m && m.classList.contains('on')) return;
      ev.preventDefault(); abrirBusca();
    } else if (ev.key === 'Escape') fecharSeAberto();
  });

  /* ── a barra encolhe ao rolar para baixo e volta ao rolar para cima ── */
  var antes = 0;
  window.addEventListener('scroll', function () {
    var y = window.scrollY || 0; if (Math.abs(y - antes) < 6) return;
    raiz.classList.toggle('g2-mini', y > antes && y > 30); antes = y;
  }, { passive: true });

  /* ── transições: a tela nova entra pela direita e a anterior recua; no voltar, o contrário ── */
  var pendente = null;
  function limparFantasma() { var f = $('g2-fantasma'); if (f) f.remove(); raiz.classList.remove('g2-movendo'); }
  function transicao(sentido) {
    limparFantasma(); pendente = null;
    var c = app.querySelector('.g-content');
    if (!c || !CEL.matches || CALMO.matches || app.classList.contains('hide') || $('g2fin')) return;
    var r = c.getBoundingClientRect(), cab = app.querySelector('.g-apphead').getBoundingClientRect().bottom;
    var f = el('div', { id: 'g2-fantasma', 'aria-hidden': 'true', 'class': 'g2-' + sentido }), copia = c.cloneNode(true);
    copia.style.transform = ''; copia.style.marginTop = (r.top - cab) + 'px'; f.style.top = cab + 'px';
    f.appendChild(copia); pendente = { f: f, sentido: sentido };
  }
  function animar() {
    if (!pendente) return;
    var p = pendente, c = app.querySelector('.g-content'); pendente = null;
    app.appendChild(p.f); raiz.classList.add('g2-movendo');
    c.classList.remove('g2-entra', 'g2-recua'); void c.offsetWidth;
    c.classList.add(p.sentido === 'frente' ? 'g2-entra' : 'g2-recua');
    setTimeout(function () { c.classList.remove('g2-entra', 'g2-recua'); limparFantasma(); }, 340);
  }

  /* ── deslizar para a direita, em qualquer ponto, volta um nível ── */
  var d = null;
  function ocupaGesto(alvo) {
    if (alvo.closest('input,textarea,select,[contenteditable],[draggable="true"],.strip,.gcal,.mmes,.leaflet-container,canvas,#g2-dock,#g2-busca')) return true;
    for (var e = alvo; e && e !== app; e = e.parentElement) {
      if (e.scrollWidth > e.clientWidth + 2 && /(auto|scroll)/.test(getComputedStyle(e).overflowX)) return true;
    }
    return false;
  }
  app.addEventListener('touchstart', function (ev) {
    d = null;
    if (!CEL.matches || ev.touches.length !== 1) return;
    var t = ev.touches[0], menu = raiz.classList.contains('g2-gav-on'), m = $('modal');
    if (t.clientX < 24 || (m && m.classList.contains('on')) || $('g2fin')) return;   // borda: o gesto é do sistema
    var podeVoltar = !$('b-voltar').classList.contains('hide');
    if (!menu && (!podeVoltar || ocupaGesto(ev.target))) return;
    d = { x: t.clientX, y: t.clientY, t: Date.now(), menu: menu, h: false, dx: 0 };
  }, { passive: true });
  app.addEventListener('touchmove', function (ev) {
    if (!d) return;
    var t = ev.touches[0], dx = t.clientX - d.x, dy = t.clientY - d.y;
    if (!d.h) {
      if (Math.abs(dy) > 10 && Math.abs(dy) > Math.abs(dx)) { d = null; return; }
      if (Math.abs(dx) < 12) return;
      d.h = true; if (!d.menu) raiz.classList.add('g2-movendo');
    }
    d.dx = dx; ev.preventDefault();
    if (!d.menu && dx > 0) { var c = app.querySelector('.g-content'); c.style.transition = 'none'; c.style.transform = 'translateX(' + dx + 'px)'; }
  }, { passive: false });
  function soltar() {
    if (!d) return;
    var g = d; d = null; if (!g.h) return;
    if (g.menu) { if (g.dx < -60) fecharSeAberto(); return; }
    var c = app.querySelector('.g-content'), rapido = g.dx / (Date.now() - g.t) > .5;
    c.style.transition = ''; c.style.transform = ''; raiz.classList.remove('g2-movendo');
    if (g.dx > 110 || (rapido && g.dx > 40)) B().voltar();
  }
  app.addEventListener('touchend', soltar);
  app.addEventListener('touchcancel', function () { if (d) { d.dx = 0; soltar(); } });

  if (typeof MutationObserver !== 'undefined') {
    new MutationObserver(function () { if (app.classList.contains('hide')) { fecharBusca(); fecharMenu(); limparFantasma(); } })
      .observe(app, { attributes: true, attributeFilter: ['class'] });
    var nv = $('nav');
    /* contadores e o menu do Financeiro mudam o #nav fora do render */
    var obs = new MutationObserver(function () { obs.disconnect(); desenharBarra(); obs.observe(nv, { childList: true, subtree: true, characterData: true }); });
    obs.observe(nv, { childList: true, subtree: true, characterData: true });
  }

  window.G2_NAV = {
    aposRender: function () { desenharBarra(); animar(); },
    transicao: transicao,
    /* os quadros do Início usam o mesmo desenho do menu: um por destino */
    desenho: function (k) { return P[k] || ''; },
    sugerir: function (frase) { return sugerir(sem(frase)); },
    icone: function (id) { return DE[id] ? P[DE[id][0]] : ''; },
    fecharSeAberto: fecharSeAberto
  };
  raiz.classList.add('g2-nav1');
  if (B() && B().cfg().token) { desenharBarra(); window.__gc.render(); }
  console.log('[2Gather] navegação NAV-1.BUSCA-FRASES-1');
})();
