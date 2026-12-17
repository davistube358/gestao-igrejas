/* 2Gather v39 · Convite para o app · CONVITE-APP-1 (CONVITE_APP_1, Diogo 17/12/2026 — opção A)
   - Ficha da pessoa (Pessoas › Editar), membro ativo SEM usuário: quadro "Acesso ao app" com "Convidar para o app".
     Só aparece para quem libera acessos (o banco diz: app.v39_invite_status → pode; access.request.approve).
     A janela escolhe o nível (vem do nível na igreja, NIVEL-PESSOA-1) e gera o link (app.v39_invite_create): Enviar pelo
     WhatsApp do cadastro, Copiar link. Convite novo cancela o anterior; "Cancelar convite" pede o motivo.
   - Link https://.../app/?convite=<token> (72 h, uso único): tela própria antes do login (Edge auth conviteVer/conviteAceitar):
     a pessoa vê o nome, a igreja e o nível, escolhe usuário, e-mail e senha e aceita a Política de Privacidade.
     O usuário nasce ligado ao cadastro que já existe (sem pessoa nova, sem fila de aprovação). Depois confirma o e-mail e entra.
   - Sem o CONVITE_APP_1 no banco: o quadro não aparece (status falha) e o link responde "serviço indisponível".
   Carregar DEPOIS do app.js. */
(function () {
  'use strict';
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function cfgSb() {
    var C = window.V39_CONFIG || window.APP_CONFIG || {}, A = window.APP_CONFIG || {};
    return { url: String(C.supabaseUrl || '').replace(/\/$/, ''), key: C.supabaseAnonKey || '', app: A.appUrl || C.appUrl || (location.origin + location.pathname) };   // link sempre no endereço oficial
  }
  // CONVITE-APP-2: o app.js roda dentro de uma função; o que o módulo usa vem pela ponte window.__gcConvite
  function A() { return window.__gcConvite || {}; }
  function toast(t, ms) { if (typeof A().toast === 'function') A().toast(t, ms || 4500); else alert(t); }
  function rpc(fn, args) { return A().v39RpcApp(fn, args); }
  function igrejaId() { var c = typeof A().cfg === 'function' ? A().cfg() || {} : {}; return (c.usuario && c.usuario.igrejaId) || ''; }
  function codigo(e) { return String((e && (e.message || e.code)) || ''); }
  function dataHora(iso) { var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR') + ' às ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  var ERR = {
    PERMISSION_DENIED: 'Você não tem permissão para convidar.', PERSON_HAS_USER: 'Esta pessoa já tem usuário no app.',
    PERSON_NOT_MEMBER: 'Só membros ativos recebem convite (o visitante vira membro com as presenças no GC ou pelo Lar de Vida).',
    PERSON_NOT_FOUND: 'Pessoa não encontrada.', LEVEL_NOT_AVAILABLE: 'Escolha o nível.',
    PROFILE_CHANGE_RESTRICTED: 'Somente o master convida com o nível Pastor.', REASON_REQUIRED: 'Informe o motivo.'
  };

  /* janela simples por cima da ficha */
  function janela(titulo, corpo, rodape) {
    var ant = $('g-convite'); if (ant) ant.remove();
    var ov = document.createElement('div');
    ov.id = 'g-convite'; ov.className = 'g-overlay g-overlay--sheet'; ov.style.zIndex = '10050';
    ov.setAttribute('role', 'dialog'); ov.setAttribute('aria-modal', 'true');
    ov.innerHTML = '<div class="g-modal"><div class="g-modal__head"><h3 class="g-h3">' + esc(titulo) + '</h3></div>' +
      '<div class="g-modal__body">' + corpo + '</div><div class="g-modal__foot">' + rodape + '</div></div>';
    ov.addEventListener('click', function (ev) { if (ev.target === ov || (ev.target.closest && ev.target.closest('[data-fechar]'))) ov.remove(); });
    document.body.appendChild(ov);
    return ov;
  }

  /* ---------- ficha da pessoa ---------- */
  function pintar(box, p) {
    if (!box || !p || !p.id || !igrejaId() || typeof A().v39RpcApp !== 'function') return;
    rpc('v39_invite_status', { p_church_id: igrejaId(), p_person_id: p.id }).then(function (s) {
      if (!s || !s.pode || s.barreira || !document.body.contains(box)) { box.innerHTML = ''; return; }
      var pe = s.pendente;
      box.innerHTML = '<div class="g-card" style="padding:10px 12px;margin-top:10px"><b style="font-size:13.5px">Acesso ao app</b>' +
        '<div class="g-hint" style="margin:4px 0 8px">' + (pe ? (pe.vencido ? 'O último convite venceu em ' + esc(dataHora(pe.expira)) + '.'
          : 'Convite enviado' + (pe.por ? ' por ' + esc(pe.por) : '') + '; vale até ' + esc(dataHora(pe.expira)) + '.')
          : 'Sem usuário no app. O convite manda um link para a própria pessoa criar o acesso, já ligado a este cadastro.') + '</div>' +
        '<div style="display:flex;gap:8px;flex-wrap:wrap"><button type="button" class="g-btn g-btn--primary g-btn--sm" id="cv-novo">' + (pe ? 'Gerar novo convite' : 'Convidar para o app') + '</button>' +
        (pe && !pe.vencido ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" id="cv-cancelar">Cancelar convite</button>' : '') + '</div></div>';
      box.querySelector('#cv-novo').addEventListener('click', function () { abrirConvite(p, box); });
      var bc = box.querySelector('#cv-cancelar');
      if (bc) bc.addEventListener('click', function () { cancelar(p, box); });
    }).catch(function () { box.innerHTML = ''; });   // banco sem CONVITE_APP_1: nada aparece
  }
  function abrirConvite(p, box) {
    var lista = (typeof A().carregarNiveisApp === 'function' ? A().carregarNiveisApp() : Promise.resolve([]));
    lista.then(function (l) {
      var souMaster = typeof A().papel === 'function' && A().papel() === 'master';
      var niv = (l || []).filter(function (n) { return n.code !== 'master' && (n.code !== 'pastor' || souMaster); });
      var atual = typeof A().nivelDaPessoa === 'function' ? A().nivelDaPessoa(p) : '';
      if (!niv.some(function (n) { return n.code === atual; })) atual = 'volunteer_level';
      var ov = janela('Convidar ' + (p.nome || '').split(' ')[0] + ' para o app',
        '<label class="g-label" for="cv-nivel">Nível no app</label><select id="cv-nivel" class="g-input">' +
        niv.map(function (n) { return '<option value="' + esc(n.code) + '"' + (n.code === atual ? ' selected' : '') + '>' + esc(n.name || n.code) + '</option>'; }).join('') +
        '</select><div class="g-hint" style="margin-top:6px">O link vale 72 horas e só pode ser usado uma vez. A pessoa escolhe o usuário e a senha; o acesso já sai liberado com este nível.' +
        ' Um convite novo cancela o anterior.</div><div id="cv-erro" class="g-alert g-alert--danger" style="display:none;margin-top:8px"></div>',
        '<button type="button" class="g-btn g-btn--outline" data-fechar="1">Cancelar</button><button type="button" class="g-btn g-btn--primary" id="cv-gerar">Gerar convite</button>');
      ov.querySelector('#cv-gerar').addEventListener('click', function () {
        var btn = this; btn.disabled = true; btn.textContent = 'Gerando...';
        rpc('v39_invite_create', { p_church_id: igrejaId(), p_person_id: p.id, p_level_code: ov.querySelector('#cv-nivel').value, p_channel: 'whatsapp' })
          .then(function (r) { ov.remove(); mostrarLink(p, r); pintar(box, p); })
          .catch(function (e) { btn.disabled = false; btn.textContent = 'Gerar convite'; var el = ov.querySelector('#cv-erro'); el.textContent = ERR[codigo(e)] || codigo(e) || 'Não foi possível gerar o convite.'; el.style.display = 'block'; });
      });
    });
  }
  function mostrarLink(p, r) {
    var link = cfgSb().app.replace(/[?#].*$/, '') + '?convite=' + encodeURIComponent(r.token);
    var igr = typeof A().igrNome === 'function' ? A().igrNome() : 'igreja';
    var msg = 'Olá, ' + (r.nome || '') + '! Você foi convidado(a) para usar o app da ' + igr + ' como ' + (r.nivelNome || '') + '.\n' +
      'Toque no link para criar seu usuário e sua senha (vale até ' + dataHora(r.expira) + '):\n' + link;
    var f = String(r.fone || '').replace(/\D/g, '');
    var wa = f.length >= 10 ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent(msg) : '';
    var ov = janela('Convite pronto',
      '<div class="g-hint" style="margin-bottom:8px">' + (wa ? 'Envie pelo WhatsApp do cadastro de ' + esc(r.nome || '') + '.' : 'Este cadastro não tem WhatsApp: copie o link e envie para a própria pessoa.') +
      ' O link só aparece agora; se perder, gere um novo.</div>' +
      '<textarea class="g-input" id="cv-msg" rows="5" readonly style="font-size:12.5px">' + esc(msg) + '</textarea>' +
      '<div style="display:flex;flex-direction:column;gap:8px;margin-top:10px">' +
      (wa ? '<a class="g-btn g-btn--primary" style="text-decoration:none;text-align:center;width:100%" target="_blank" rel="noopener" href="' + esc(wa) + '">Enviar pelo WhatsApp</a>' : '') +
      '<button type="button" class="g-btn g-btn--outline" style="width:100%" id="cv-copiar">Copiar mensagem</button></div>',
      '<button type="button" class="g-btn g-btn--outline" data-fechar="1">Fechar</button>');
    ov.querySelector('#cv-copiar').addEventListener('click', function () {
      var t = ov.querySelector('#cv-msg');
      (navigator.clipboard && navigator.clipboard.writeText ? navigator.clipboard.writeText(msg) : Promise.reject()).then(function () { toast('Convite copiado ✓', 2500); },
        function () { t.select(); try { document.execCommand('copy'); toast('Convite copiado ✓', 2500); } catch (e) { toast('Selecione o texto e copie.', 3000); } });
    });
  }
  function cancelar(p, box) {
    var pedir = window.gPedirTexto;
    if (typeof pedir !== 'function') return;
    pedir({ texto: 'Motivo para cancelar o convite de ' + (p.nome || '').split(' ')[0] + ':', valor: '',
      erro: function (v) { return String(v || '').trim().length < 3 ? 'Informe o motivo (mínimo de 3 caracteres).' : ''; } }).then(function (m) {
      if (m === null) return;
      rpc('v39_invite_cancel', { p_church_id: igrejaId(), p_person_id: p.id, p_reason: m.trim() })
        .then(function () { toast('Convite cancelado ✓', 3000); pintar(box, p); })
        .catch(function (e) { toast(ERR[codigo(e)] || codigo(e) || 'Não foi possível cancelar.', 5000); });
    });
  }

  /* ---------- link do convite (antes do login) ---------- */
  function edge(acao, dados) {
    var s = cfgSb();
    var corpo = {}; for (var k in (dados || {})) corpo[k] = dados[k]; corpo.acao = acao;
    return fetch(s.url + '/functions/v1/auth', {
      method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', apikey: s.key, Authorization: 'Bearer ' + s.key }, body: JSON.stringify(corpo)
    }).then(function (r) {
      return r.text().then(function (t) {
        var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (e) { /* ok */ }
        if (!r.ok || j.ok === false) throw Object.assign(new Error(j.erro || ('Erro ' + r.status)), { codigo: j.codigo || '', sugestoes: Array.isArray(j.sugestoes) ? j.sugestoes : [] });
        return j;
      });
    }, function () { throw new Error('Sem conexão com o servidor. Verifique a internet.'); });
  }
  function sairDoConvite() {
    var ov = $('g-convite-tela'); if (ov) ov.remove();
    try { history.replaceState(null, '', location.pathname); } catch (e) { /* ok */ }
  }
  function telaConvite(token) {
    var ov = document.createElement('div');
    ov.id = 'g-convite-tela'; ov.className = 'g-overlay'; ov.style.zIndex = '10060'; ov.style.overflowY = 'auto';
    ov.innerHTML = '<div class="g-modal" style="max-width:440px;margin:24px auto"><div class="g-modal__body" id="cvt-corpo"><p>Abrindo o convite...</p></div></div>';
    document.body.appendChild(ov);
    var corpo = ov.querySelector('#cvt-corpo');
    function erroFinal(msg) {
      corpo.innerHTML = '<h3 class="g-h3">Convite</h3><div class="g-alert g-alert--warning" style="margin:10px 0">' + esc(msg) + '</div>' +
        '<button type="button" class="g-btn g-btn--primary" style="width:100%" id="cvt-login">Ir para o login</button>';
      corpo.querySelector('#cvt-login').addEventListener('click', sairDoConvite);
    }
    edge('conviteVer', { token: token }).then(function (c) {
      return edge('politica', { igrejaId: c.igrejaId }).catch(function () { return { versao: null, texto: '' }; }).then(function (pol) { return { c: c, pol: pol }; });
    }).then(function (x) {
      var c = x.c, pol = x.pol || {};
      if (!pol.versao) return erroFinal('O cadastro está temporariamente indisponível: a Política de Privacidade da igreja ainda não foi publicada. Fale com a liderança.');
      corpo.innerHTML = '<h3 class="g-h3">Olá, ' + esc(c.nome) + '!</h3>' +
        '<p style="margin:6px 0 12px">Você foi convidado(a) para o app da <b>' + esc(c.igreja) + '</b> como <b>' + esc(c.nivel) + '</b>. Crie seu acesso:</p>' +
        '<label class="g-label" for="cvt-usuario">Usuário</label><input class="g-input" id="cvt-usuario" autocomplete="username" autocapitalize="none" autocorrect="off" spellcheck="false" placeholder="ex.: ana.silva">' +
        '<div class="g-hint" id="cvt-sug"></div>' +
        '<label class="g-label" for="cvt-email" style="margin-top:8px">E-mail</label><input class="g-input" id="cvt-email" type="email" autocomplete="email" placeholder="seu@email.com">' +
        '<div class="g-hint">Usado para confirmar o acesso e recuperar a senha.</div>' +
        '<label class="g-label" for="cvt-senha" style="margin-top:8px">Senha</label><input class="g-input" id="cvt-senha" type="password" autocomplete="new-password" placeholder="mínimo 6 caracteres">' +
        '<label class="g-label" for="cvt-senha2" style="margin-top:8px">Repita a senha</label><input class="g-input" id="cvt-senha2" type="password" autocomplete="new-password">' +
        '<details style="margin-top:12px"><summary style="cursor:pointer;font-weight:600">Ler a Política de Privacidade</summary>' +
        '<div style="white-space:pre-wrap;max-height:220px;overflow:auto;font-size:12.5px;border:1px solid var(--g-line,#ddd);border-radius:8px;padding:8px;margin-top:6px">' + esc(pol.texto || '') + '</div></details>' +
        '<label style="display:flex;gap:8px;align-items:flex-start;margin-top:10px;font-weight:600"><input type="checkbox" id="cvt-aceite" style="width:18px;height:18px;margin-top:2px">Li e aceito a Política de Privacidade</label>' +
        '<div id="cvt-erro" class="g-alert g-alert--danger" style="display:none;margin-top:10px" role="alert"></div>' +
        '<button type="button" class="g-btn g-btn--primary" style="width:100%;margin-top:12px" id="cvt-ok">Criar meu acesso</button>' +
        '<button type="button" class="g-btn g-btn--outline" style="width:100%;margin-top:8px" id="cvt-sair">Já tenho acesso — ir para o login</button>';
      corpo.querySelector('#cvt-sair').addEventListener('click', sairDoConvite);
      corpo.querySelector('#cvt-ok').addEventListener('click', function () {
        var v = function (id) { return corpo.querySelector(id).value.trim(); }, er = corpo.querySelector('#cvt-erro');
        var falha = function (m) { er.textContent = m; er.style.display = 'block'; };
        er.style.display = 'none';
        var usuario = v('#cvt-usuario').toLowerCase(), email = v('#cvt-email').toLowerCase(), senha = corpo.querySelector('#cvt-senha').value;
        if (!/^[a-z0-9._-]{3,30}$/.test(usuario)) return falha('Usuário: 3 a 30 caracteres, só letras sem acento, números, ponto, hífen ou _.');
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return falha('Informe um e-mail válido.');
        if (senha.length < 6) return falha('A senha precisa ter pelo menos 6 caracteres.');
        if (senha !== corpo.querySelector('#cvt-senha2').value) return falha('As duas senhas não são iguais.');
        if (!corpo.querySelector('#cvt-aceite').checked) return falha('Para continuar é preciso ler e aceitar a Política de Privacidade.');
        var btn = this; btn.disabled = true; btn.textContent = 'Criando...';
        edge('conviteAceitar', { token: token, usuario: usuario, email: email, senha: senha, aceite: true, politicaV: pol.versao }).then(function (r) {
          corpo.innerHTML = '<h3 class="g-h3">Acesso criado ✓</h3>' +
            '<p style="margin:8px 0">Seu usuário é <b>' + esc(r.usuario || usuario) + '</b>.</p>' +
            '<div class="g-alert g-alert--warning" style="margin:8px 0">' + (r.emailEnviado ? 'Enviamos um e-mail para <b>' + esc(email) + '</b>. Abra a mensagem e toque no link para confirmar; depois entre com seu usuário e senha. Confira também o spam.'
              : 'Confirme o e-mail <b>' + esc(email) + '</b> pela mensagem que vai chegar; depois entre com seu usuário e senha. Se não chegar, use “Reenviar” na tela de login.') + '</div>' +
            '<button type="button" class="g-btn g-btn--primary" style="width:100%" id="cvt-login">Ir para o login</button>';
          corpo.querySelector('#cvt-login').addEventListener('click', function () { sairDoConvite(); var u = $('l-usuario'); if (u) u.value = r.usuario || usuario; });
        }).catch(function (e) {
          btn.disabled = false; btn.textContent = 'Criar meu acesso';
          if (/^INVITE_/.test(e.codigo || '')) return erroFinal(e.message);
          if (e.codigo === 'USERNAME_TAKEN' && e.sugestoes && e.sugestoes.length) corpo.querySelector('#cvt-sug').textContent = 'Sugestões livres: ' + e.sugestoes.join(', ');
          falha(e.message || 'Não foi possível criar o acesso.');
        });
      });
    }).catch(function (e) { erroFinal((e && e.message) || 'Não foi possível abrir o convite.'); });
  }

  window.G2_CONVITE = { pintar: pintar };
  try {
    var tk = new URLSearchParams(location.search).get('convite');
    if (tk && /^[0-9a-f]{64}$/i.test(tk)) {
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', function () { telaConvite(tk.toLowerCase()); });
      else telaConvite(tk.toLowerCase());
    }
  } catch (e) { /* navegador sem URLSearchParams: segue o login normal */ }
})();
