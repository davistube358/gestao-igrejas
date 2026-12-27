/* 2Gather · Painel do administrador da plataforma (PAINEL-1).
   Quem pode entrar é decidido no banco (private.plat_admins + 2 etapas). Esta página só mostra o que o banco devolve.
   Sessão separada da do app (mesmo domínio): guardada só nesta aba. */
(function () {
  'use strict';
  var cfg = window.V39_CONFIG;
  var tela = document.getElementById('tela');
  var aviso = document.getElementById('aviso');
  var sb = window.__painelSb || window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, {
    auth: { storageKey: 'g2-painel-auth', storage: window.sessionStorage, detectSessionInUrl: false }
  });
  var dados = null, aba = 'licencas';

  var ESTADOS = {
    sem_licenca: ['Sem licença', 'neutral'], teste: ['Em teste', 'lavender'], cortesia: ['Cortesia', 'lavender'],
    ativa: ['Ativa', 'success'], carencia: ['Carência', 'warning'], somente_leitura: ['Somente leitura', 'warning'],
    bloqueada: ['Bloqueada', 'danger'], cancelada: ['Cancelada', 'danger']
  };
  var SITUACOES = [['active', 'Ativa'], ['trial', 'Teste'], ['courtesy', 'Cortesia'], ['read_only', 'Somente leitura'],
    ['blocked', 'Bloqueada'], ['canceled', 'Cancelada']];
  var COMPRAS = { pending: ['Aguardando pagamento', 'warning'], paid: ['Liberada', 'success'], refunded: ['Estornada', 'neutral'],
    canceled: ['Cancelada', 'neutral'], expired: ['Vencida', 'neutral'] };
  var ACOES = { license_saved: 'Licença salva', purchase_released: 'Compra liberada', church_created: 'Igreja criada' };

  // ---------- utilidades ----------
  function h(tag, attrs) {
    var el = document.createElement(tag), i, k;
    for (k in (attrs || {})) {
      var v = attrs[k];
      if (v === null || v === undefined || v === false) continue;
      if (k.slice(0, 2) === 'on') el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (i = 2; i < arguments.length; i++) juntar(el, arguments[i]);
    return el;
  }
  function juntar(el, filho) {
    if (filho === null || filho === undefined || filho === false) return;
    if (Array.isArray(filho)) return filho.forEach(function (f) { juntar(el, f); });
    el.appendChild(typeof filho === 'object' ? filho : document.createTextNode(String(filho)));
  }
  function trocar(el) { el.textContent = ''; juntar(el, Array.prototype.slice.call(arguments, 1)); }
  function data(s) { if (!s) return '—'; var p = String(s).slice(0, 10).split('-'); return p[2] + '/' + p[1] + '/' + p[0]; }
  function selo(par, cru) { par = par || [cru, 'neutral']; return h('span', { 'class': 'g-badge g-badge--' + par[1] }, par[0]); }
  function msgErro(e) {
    var d = e && (e.details || e.detail);
    if (d) { try { var j = JSON.parse(d); if (j.message) return j.message; } catch (x) { /* texto comum */ } }
    var m = (e && e.message) || 'Não foi possível concluir';
    if (/invalid login credentials/i.test(m)) return 'E-mail ou senha não conferem';
    if (/invalid totp/i.test(m)) return 'Código errado ou vencido. Digite o código atual do aplicativo.';
    if (/failed to fetch/i.test(m)) return 'Sem conexão. Tente de novo.';
    return m;
  }
  function toast(texto) {
    trocar(aviso, h('div', { 'class': 'g-toast' }, texto));
    setTimeout(function () { trocar(aviso); }, 3500);
  }
  function rpc(nome, args) {
    return sb.schema('app').rpc(nome, args).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function marca(classe) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    s.setAttribute('class', 'g-logo__mark'); s.setAttribute('viewBox', '0 0 92 104'); s.setAttribute('aria-hidden', 'true');
    var u = document.createElementNS('http://www.w3.org/2000/svg', 'use'); u.setAttribute('href', '#p-logo'); s.appendChild(u);
    return h('span', { 'class': 'g-logo' + (classe || '') }, s, h('span', { 'class': 'g-logo__word' }, '2Gather'));
  }
  function campo(rotulo, controle, ajuda) {
    return h('div', { 'class': 'g-field' }, h('label', { 'class': 'g-label', 'for': controle.id }, rotulo), controle,
      ajuda ? h('span', { 'class': 'g-help' }, ajuda) : null);
  }
  function entrada(id, attrs) { attrs = attrs || {}; attrs.id = id; attrs['class'] = 'g-input'; return h('input', attrs); }
  function lista(id, opcoes, valor) {
    var s = h('select', { id: id, 'class': 'g-select' }, opcoes.map(function (o) { return h('option', { value: o[0] }, o[1]); }));
    s.value = valor;
    return s;
  }
  function botao(texto, classe, attrs) {
    attrs = attrs || {}; attrs['class'] = 'g-btn g-btn--' + classe; attrs.type = attrs.type || 'button';
    return h('button', attrs, texto);
  }
  // confirmação no padrão do app (sem a caixa do navegador)
  function confirmar(texto) {
    return new Promise(function (ok) {
      function fim(v) { fundo.remove(); ok(v); }
      var fundo = h('div', { 'class': 'g-overlay' }, h('div', { 'class': 'g-modal', role: 'alertdialog', 'aria-modal': 'true', 'aria-label': 'Confirmar' },
        h('div', { 'class': 'g-modal__body' }, h('p', {}, texto)),
        h('div', { 'class': 'g-modal__foot' }, botao('Voltar', 'outline', { onclick: function () { fim(false); } }),
          botao('Confirmar', 'primary', { onclick: function () { fim(true); } }))));
      document.body.appendChild(fundo);
    });
  }
  // envia o formulário uma vez, mostrando o erro dentro dele
  function formulario(filhos, textoBotao, acao) {
    var erro = h('p', { 'class': 'p-erro', role: 'alert' });
    var enviar = botao(textoBotao, 'primary', { type: 'submit' });
    return h('form', {
      novalidate: true,
      onsubmit: function (ev) {
        ev.preventDefault();
        erro.textContent = ''; enviar.disabled = true;
        Promise.resolve().then(acao).catch(function (e) { erro.textContent = msgErro(e); })
          .then(function () { enviar.disabled = false; });
      }
    }, filhos, erro, h('div', { 'class': 'g-actions g-actions--form' }, enviar));
  }

  // ---------- entrada ----------
  function cartaoEntrada() {
    trocar(tela, h('div', { 'class': 'g-auth' }, h('div', { 'class': 'g-auth__brand' }, marca(' g-logo--lg'), h('span', { 'class': 'g-muted' }, 'Painel do administrador')),
      h('div', { 'class': 'g-auth__card' }, h('div', { 'class': 'p-cartao' }, Array.prototype.slice.call(arguments))),
      h('div', { 'class': 'g-auth__links' }, h('span', { 'class': 'g-muted' }, 'Acesso restrito. Entrada com 2 etapas.'))));
  }
  function telaLogin() {
    var email = entrada('p-email', { type: 'email', autocomplete: 'username', required: true });
    var senha = entrada('p-senha', { type: 'password', autocomplete: 'current-password', required: true });
    cartaoEntrada(formulario([campo('E-mail', email), campo('Senha', senha)], 'Entrar', function () {
      return sb.auth.signInWithPassword({ email: email.value.trim(), password: senha.value }).then(function (r) {
        if (r.error) throw r.error;
        return abrir();
      });
    }));
  }
  function sair() {
    // 'local' encerra só a sessão do painel; o app continua aberto nos aparelhos
    return sb.auth.signOut({ scope: 'local' }).then(function () { dados = null; telaLogin(); });
  }
  function telaSemAcesso(texto) {
    cartaoEntrada(h('p', {}, texto), botao('Sair', 'outline', { onclick: sair }));
  }
  function campoCodigo() {
    return entrada('p-codigo', { inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: '6', required: true });
  }
  function conferirCodigo(fatorId, codigo) {
    return sb.auth.mfa.challengeAndVerify({ factorId: fatorId, code: codigo.value.trim() }).then(function (r) {
      if (r.error) throw r.error;
      return abrir();
    });
  }
  function telaSegundaEtapa() {
    return sb.auth.mfa.listFactors().then(function (r) {
      if (r.error) throw r.error;
      var prontos = r.data.totp || [];
      var codigo = campoCodigo();
      if (prontos.length) {
        cartaoEntrada(formulario([campo('Código de 6 dígitos', codigo, 'Abra o aplicativo autenticador no celular.')], 'Confirmar',
          function () { return conferirCodigo(prontos[0].id, codigo); }), botao('Sair', 'ghost', { onclick: sair }));
        return;
      }
      // primeira vez: apaga tentativa incompleta e gera um QR novo
      var sobras = (r.data.all || []).filter(function (f) { return f.status !== 'verified'; });
      return Promise.all(sobras.map(function (f) { return sb.auth.mfa.unenroll({ factorId: f.id }); })).then(function () {
        return sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'Painel 2Gather ' + Date.now() });
      }).then(function (e) {
        if (e.error) throw e.error;
        cartaoEntrada(
          h('h2', { 'class': 'g-h3' }, 'Ligar a verificação em 2 etapas'),
          h('p', {}, 'No celular, abra um aplicativo autenticador (Google Authenticator, Microsoft Authenticator ou Senhas do iPhone) e leia o código abaixo.'),
          h('img', { 'class': 'p-qr', src: e.data.totp.qr_code, alt: 'QR code para o aplicativo autenticador' }),
          h('p', { 'class': 'g-help p-chave' }, 'Sem câmera? Digite esta chave: ', e.data.totp.secret),
          formulario([campo('Código de 6 dígitos', codigo)], 'Ligar e entrar', function () { return conferirCodigo(e.data.id, codigo); }),
          botao('Sair', 'ghost', { onclick: sair }));
      });
    });
  }
  // o banco diz quem é a pessoa: não é administrador, falta a 2ª etapa, ou devolve o painel
  function abrir() {
    return rpc('v39_plat_painel').then(function (d) { dados = d; desenhar(); }).catch(function (e) {
      var cod = e && e.message;
      if (cod === 'MFA_REQUIRED') return telaSegundaEtapa();
      if (cod === 'NOT_PLATFORM_ADMIN') return telaSemAcesso('Esta conta não é do administrador da plataforma.');
      telaSemAcesso(msgErro(e));
    });
  }

  // ---------- painel ----------
  var ABAS = [['licencas', 'Licenças'], ['liberacoes', 'Liberações'], ['historico', 'Histórico']];
  function menu(classe, classeAtiva) {
    return ABAS.map(function (a) {
      return h('button', { type: 'button', 'class': classe + (aba === a[0] ? ' ' + classeAtiva : ''), 'aria-current': aba === a[0] ? 'page' : null,
        onclick: function () { aba = a[0]; desenhar(); } }, a[1]);
    });
  }
  function desenhar() {
    var conteudo = { licencas: abaLicencas, liberacoes: abaLiberacoes, historico: abaHistorico }[aba]();
    trocar(tela, h('div', { 'class': 'g-app' },
      h('aside', { 'class': 'g-sidebar', 'aria-label': 'Menu do painel' }, marca(),
        h('nav', { 'class': 'g-sidebar__nav' }, menu('g-nav-item p-nav-botao', 'is-active')),
        h('div', { 'class': 'g-sidebar__user' }, botao('Sair', 'outline', { onclick: sair }))),
      h('main', { 'class': 'g-main' },
        h('div', { 'class': 'g-mobile-head' }, marca(' g-logo--sm'), botao('Sair', 'ghost', { onclick: sair })),
        h('div', { 'class': 'g-content' },
          h('nav', { 'class': 'p-nav-mob', 'aria-label': 'Seções' }, menu('g-chip', 'is-active')),
          h('h1', { 'class': 'p-titulo' }, ABAS.filter(function (a) { return a[0] === aba; })[0][1]), conteudo))));
  }
  function recarregar() { return rpc('v39_plat_painel').then(function (d) { dados = d; desenhar(); }); }
  function nomeModulo(c) { var m = dados.modulos.filter(function (x) { return x.codigo === c; })[0]; return m ? m.nome : c; }
  function nomePlano(c) { var p = dados.planos.filter(function (x) { return x.codigo === c; })[0]; return p ? p.nome : (c || '—'); }
  function tabela(colunas, linhas, vazio) {
    if (!linhas.length) return h('div', { 'class': 'p-cartao g-muted' }, vazio);
    return h('div', { 'class': 'g-table-wrap' }, h('table', { 'class': 'g-table' },
      h('thead', {}, h('tr', {}, colunas.map(function (c) { return h('th', {}, c); }))),
      h('tbody', {}, linhas.map(function (l) { return h('tr', {}, l.map(function (v) { return h('td', {}, v); })); }))));
  }
  function abaLicencas() {
    return tabela(['Igreja', 'Plano', 'Módulos', 'Usuários', 'Vale até', 'Situação', ''], dados.licencas.map(function (l) {
      var extras = l.contratados.filter(function (c) { return !dados.modulos.some(function (m) { return m.codigo === c && m.base; }); });
      var total = dados.modulos.filter(function (m) { return !m.base; }).length;
      var resumo = !extras.length ? 'Só a base' : extras.length === total ? 'Todos (' + total + ')'
        : extras.length > 3 ? extras.length + ' de ' + total : extras.map(nomeModulo).join(', ');
      return [l.igreja, nomePlano(l.plano), resumo, l.usuarios,
        l.valeAte ? data(l.valeAte) : 'Sem prazo', selo(ESTADOS[l.estado], l.estado),
        botao('Editar', 'outline', { onclick: function () { editar(l); } })];
    }), 'Nenhuma igreja ativa.');
  }
  // caixas de módulo: marcar um marca o que ele exige; desmarcar desmarca quem depende dele
  function caixasModulos(marcados) {
    var caixas = {};
    var el = h('div', { 'class': 'p-mods' }, dados.modulos.filter(function (m) { return !m.base; }).map(function (m) {
      var c = h('input', { type: 'checkbox', value: m.codigo });
      c.checked = marcados.indexOf(m.codigo) >= 0;
      caixas[m.codigo] = c;
      c.addEventListener('change', function () {
        if (c.checked) m.exige.forEach(function (r) { if (caixas[r]) caixas[r].checked = true; });
        else dados.modulos.forEach(function (o) { if (o.exige.indexOf(m.codigo) >= 0 && caixas[o.codigo]) caixas[o.codigo].checked = false; });
      });
      return h('label', { 'class': 'g-check' }, c, m.nome);
    }));
    return {
      el: el,
      caixas: caixas,
      marcados: function () { return Object.keys(caixas).filter(function (k) { return caixas[k].checked; }); }
    };
  }
  function doPlano(codigo) { var p = dados.planos.filter(function (x) { return x.codigo === codigo; })[0]; return p ? p.modulos : []; }
  function listaPlanos(id, valor) { return lista(id, dados.planos.map(function (p) { return [p.codigo, p.nome]; }), valor); }
  function editar(l) {
    var nova = !l.situacao;
    var plano = listaPlanos('e-plano', l.plano || 'completo');
    var situacao = lista('e-sit', SITUACOES, l.situacao || 'courtesy');
    var vale = entrada('e-vale', { type: 'date' }); vale.value = l.valeAte || '';
    var carencia = entrada('e-car', { type: 'number', min: '0', inputmode: 'numeric' }); carencia.value = l.carenciaDias === null ? 7 : l.carenciaDias;
    var leitura = entrada('e-lei', { type: 'number', min: '0', inputmode: 'numeric' }); leitura.value = l.leituraDias === null ? '' : l.leituraDias;
    var mods = caixasModulos(nova ? dados.modulos.map(function (m) { return m.codigo; }) : l.contratados);
    var motivo = h('textarea', { id: 'e-mot', 'class': 'g-textarea', maxlength: '500', required: true });
    var fundo;
    function fechar() { fundo.remove(); document.removeEventListener('keydown', tecla); }
    function tecla(ev) { if (ev.key === 'Escape') fechar(); }
    plano.addEventListener('change', function () {
      var inclui = doPlano(plano.value);
      Object.keys(mods.caixas).forEach(function (k) { mods.caixas[k].checked = inclui.indexOf(k) >= 0; });
    });
    var form = formulario([
      h('div', { 'class': 'p-grade' }, campo('Plano', plano, 'Trocar o plano remarca os módulos.'), campo('Situação', situacao),
        campo('Vale até', vale, 'Vazio = sem prazo.'), campo('Carência (dias)', carencia),
        campo('Somente leitura antes de bloquear (dias)', leitura, 'Vazio = nunca bloqueia sozinho.')),
      h('span', { 'class': 'g-field-label' }, 'Módulos (a Base está sempre ligada)'), mods.el,
      h('p', { 'class': 'g-help' }, 'Desligar um módulo não apaga nada: o que foi lançado volta se ele for religado.'),
      campo('Motivo da mudança', motivo)
    ], 'Salvar', function () {
      if (!motivo.value.trim()) throw new Error('Informe o motivo');
      var trava = situacao.value === 'blocked' || situacao.value === 'canceled' || situacao.value === 'read_only';
      var pergunta = trava && situacao.value !== l.situacao
        ? confirmar('Mudar ' + l.igreja + ' para "' + situacao.options[situacao.selectedIndex].text + '"? Os usuários da igreja sentem na hora.')
        : Promise.resolve(true);
      return pergunta.then(function (sim) { return sim && salvar(); });
    });
    function salvar() {
      return rpc('v39_plat_licenca_salvar', {
        p_church_id: l.igrejaId, p_plan: plano.value, p_status: situacao.value, p_valid_until: vale.value || null,
        p_grace_days: Number(carencia.value) || 0, p_read_only_days: leitura.value === '' ? null : Number(leitura.value),
        p_modules: dados.modulos.filter(function (m) { return m.base; }).map(function (m) { return m.codigo; }).concat(mods.marcados()),
        p_reason: motivo.value.trim()
      }).then(function () { fechar(); toast('Licença salva'); return recarregar(); });
    }
    fundo = h('div', { 'class': 'g-overlay' }, h('div', { 'class': 'g-modal', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'Licença de ' + l.igreja },
      h('div', { 'class': 'g-modal__head' }, h('h2', { 'class': 'g-h3' }, l.igreja), botao('Fechar', 'ghost', { onclick: fechar })),
      h('div', { 'class': 'g-modal__body' }, form)));
    tela.appendChild(fundo);
    document.addEventListener('keydown', tecla);
    plano.focus();
  }
  function abaLiberacoes() {
    var email = entrada('l-email', { type: 'email', autocomplete: 'off', required: true });
    var plano = listaPlanos('l-plano', 'essencial');
    var meses = entrada('l-meses', { type: 'number', min: '1', max: '36', inputmode: 'numeric' }); meses.value = 1;
    var mods = caixasModulos([]);
    var motivo = h('textarea', { id: 'l-mot', 'class': 'g-textarea', maxlength: '500', required: true });
    var form = formulario([
      h('div', { 'class': 'p-grade' }, campo('E-mail do comprador', email, 'O mesmo que a pessoa vai usar na conta.'), campo('Plano', plano), campo('Meses', meses)),
      h('span', { 'class': 'g-field-label' }, 'Módulos além do plano'), mods.el,
      campo('Motivo', motivo, 'Ex.: pagamento por Pix conferido.')
    ], 'Liberar compra', function () {
      var n = Number(meses.value);
      if (!email.value.trim()) throw new Error('Informe o e-mail');
      if (!(n >= 1 && n <= 36 && Math.floor(n) === n)) throw new Error('Meses: número inteiro de 1 a 36');
      if (!motivo.value.trim()) throw new Error('Informe o motivo');
      return rpc('v39_plat_compra_liberar', { p_email: email.value.trim(), p_plan: plano.value, p_modules: mods.marcados(), p_months: n, p_reason: motivo.value.trim() })
        .then(function () { toast('Compra liberada'); return recarregar(); });
    });
    return [h('div', { 'class': 'p-cartao' }, form),
      h('h2', { 'class': 'g-h3' }, 'Compras'),
      tabela(['Comprador', 'Plano', 'Meses', 'Liberada em', 'Situação', 'Igreja criada'], dados.compras.map(function (c) {
        return [c.email, nomePlano(c.plano), c.meses || '—', data(c.criada), selo(COMPRAS[c.situacao], c.situacao), c.igreja || 'Ainda não'];
      }), 'Nenhuma compra ainda.')];
  }
  function abaHistorico() {
    return tabela(['Quando', 'O que', 'Igreja', 'Motivo'], dados.eventos.map(function (e) {
      return [data(e.quando), ACOES[e.acao] || e.acao, e.igreja || '—', e.motivo || '—'];
    }), 'Nada registrado ainda.');
  }

  sb.auth.getSession().then(function (r) { return r.data.session ? abrir() : telaLogin(); })
    .catch(function (e) { telaSemAcesso(msgErro(e)); });
})();
