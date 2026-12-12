/* 2Gather v39 · Cadastro de acesso (autocadastro antes do login) · ACESSO-14
   ACESSO-14 (LOGIN-GOOGLE-3, Diogo 13/12/2026): no modo Google o botão "Cadastrar com Google" some na hora; depois do envio,
     window.G2_CADASTRO_ENVIADO = { usuario, email, google, confirmarEmail } (os Próximos passos e o aviso do login usam) e o botão
     vira "Entendi, vou aguardar a liberação".
   ACESSO-13 (LOGIN-GOOGLE-1, Diogo 12/12/2026): "Entrar com Google" sem conta abre este formulário em modo Google
     (G2_ACESSO.abrirGoogle): nome do Google, e-mail da conta Google travado, sem senha e sem e-mail de confirmação.
     Envia pela ação cadastroGoogle, com o JWT da sessão do Google; depois vai para a aprovação. Voltar ao login sai da sessão.
   ACESSO-12 (CAD_LIDER_1, Diogo 08/12/2026): com nível que lidera (Líder, Supervisor, Pastor), a pessoa marca EM CADA ministério se é
     líder (antes o nível Líder virava líder de todos os ministérios marcados) e, com GC escolhido, "Sou líder deste GC". Precisa marcar
     ao menos um (ministério ou GC) quando houver o que marcar. Vai como ministerios[].lider e gcLider (Edge _v5). Voluntário e
     Discípulo seguem participantes (o banco também recusa líder de GC para eles).
   ACESSO-11 (CAD_GC_1, Diogo 05/12/2026): "De qual GC você participa?" liberado para TODOS os níveis (o Voluntário estava
     com o campo desligado porque o banco marcava o nível sem "pede GC"). Funções sem GC da lista antiga seguem como no ACESSO-2.
   ACESSO-10 (PERFIS_FIM_B): sai o bloco "Como você serve?" (perfis soltos). Sem ministério ativo na igreja, o cadastro pede só o nível
     (e o GC); com ministério, segue "Em quais ministérios você serve?". O banco não soma mais perfis pedidos no cadastro.
   ACESSO-6 (PERFIS_2): com o PERFIS_2 no banco, a Edge manda niveis, perfis e listaMinisterios. O campo "Função" vira "Nível na igreja"
     (Voluntário, Discípulo, Líder...: um só) e entra o bloco "Como você serve? (opcional)": a pessoa marca um ou mais perfis da lista
     pré-cadastrada (Músico, Professor, Recepção...) e, nos perfis de ministério, escolhe o ministério. Vai como perfis[] ({codigo,
     ministerioId}); a liderança confirma na liberação. O campo antigo "Serve em algum ministério/função?" não aparece nesse modo.
     O GC segue o nível (pedeGc). Sem o PERFIS_2 (Edge ou banco), tudo como no ACESSO-5.
   ACESSO-5 (CAD_IGREJA_1): campo "Igreja" no topo do Solicitar acesso, com as igrejas que o master liberou (Edge igrejasCadastro;
     só aparecem igrejas com Política de Privacidade publicada). Já vem na igreja padrão da Edge. Ao trocar, GCs, funções,
     ministérios e a política (G2_LGPD) passam a ser os da igreja escolhida; o cadastro vai com igrejaId e a Edge confere no banco.
     Com uma igreja só (ou Edge/banco sem CAD_IGREJA_1), o campo não aparece e tudo segue como antes.
   ACESSO-4 (PERFIS_1): a lista "Função" vem do banco pela Edge auth (ação perfisCadastro, igreja da Edge): nome, ordem, explicação
     e se pede GC são os que o master definiu em Perfis → "No cadastro". Campo novo, opcional, "Serve em algum ministério/função?"
     (só aparece se o master marcou alguma visão para o cadastro); vai como perfilExtra e é confirmado na aprovação.
     Edge antiga, sem PERFIS_1 ou sem internet: fica a lista fixa de sempre (index.html) e o envio de antes (perfil()).
   ACESSO-3 (LGPD-1, Build 63): o cadastro envia politicaV (versão da Política de Privacidade exibida/vigente,
     via G2_LGPD.versaoPublica). A Edge "auth" grava pedido + aceite numa transação. Com a Edge ANTIGA, o
     cadastro segue como antes (sem politicaV). Com a Edge NOVA e sem política publicada, a Edge responde 503
     (por isso a ordem de publicação: master publica a v1 ANTES do deploy da Edge auth).
     QA63-03: se a política mudou (409), o aceite é desmarcado: a pessoa precisa abrir a versão nova e aceitar de novo.
   ACESSO-2: quem escolhe uma função que NÃO é de GC (Secretaria, Tesouraria, Voluntário Lar de Vida, Voluntário Instituto, Profissional de saúde) não escolhe mais GC:
     o campo "De qual GC você participa?" fica desligado ("Esta função não participa de GC") e o GC não é enviado. Evita que o profissional entre num GC na aprovação.
   ACESSO-1 (base)
   Carregar DEPOIS do app.js.
   Antes do login o app.js ainda chamava o Apps Script (gcsPublico e cadastro).
   Este módulo liga a tela "Solicitar acesso" à Edge Function `auth` do Supabase,
   a mesma que o login do v39 já usa (ações gcsPublico e cadastro).
   Não altera o app.js: substitui apenas os dois botões da tela de cadastro. */
(function () {
  'use strict';
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function cfgSb() { var C = window.V39_CONFIG || window.APP_CONFIG || {}; return { url: String(C.supabaseUrl || '').replace(/\/$/, ''), key: C.supabaseAnonKey || '' }; }
  function erroEm(id, msg) { var el = $(id); if (!el) return; el.textContent = msg || ''; el.classList.toggle('hide', !msg); }
  function carregando(on, txt) { var c = $('carregando'), t = $('carregando-txt'); if (t && txt) t.textContent = txt; if (c) c.classList.toggle('hide', !on); }

  var MSG = {
    USERNAME_TAKEN: 'Este usuário já está em uso. Escolha outro.',
    USERNAME_INVALID: 'Usuário inválido: use de 3 a 30 letras, números, ponto, hífen ou _.',
    EMAIL_INVALID: 'Informe um e-mail válido.',
    EMAIL_TAKEN: 'Este e-mail já está cadastrado. Use "Esqueci a senha" ou outro e-mail.',
    PASSWORD_WEAK: 'A senha precisa ter pelo menos 6 caracteres.',
    CONSENT_REQUIRED: 'Para se cadastrar, leia e aceite a Política de Privacidade.',
    ACCESS_REQUEST_LIMIT: 'Há muitos pedidos aguardando aprovação. Tente novamente mais tarde.',
    GC_SCOPE_INVALID: 'O GC escolhido não está disponível. Escolha outro ou deixe em branco.'
  };
  function traduz(t) {
    t = String(t || '');
    for (var c in MSG) if (t.indexOf(c) >= 0) return MSG[c];
    if (/already|já existe|ja existe|em uso|duplicate/i.test(t)) return MSG.USERNAME_TAKEN;
    if (/failed to fetch|network|load failed/i.test(t)) return 'Sem conexão com a internet. Verifique e tente novamente.';
    return t || 'Não foi possível enviar o cadastro. Tente novamente.';
  }

  function edge(acao, dados, jwt) {
    var s = cfgSb();
    if (!s.url || !s.key) return Promise.reject(new Error('Configuração do servidor indisponível. Atualize a página.'));
    var corpo = {}; for (var k in (dados || {})) corpo[k] = dados[k]; corpo.acao = acao;
    if (igrejaSel && acao !== 'igrejasCadastro' && !corpo.igrejaId) corpo.igrejaId = igrejaSel;   // ACESSO-5
    return fetch(s.url + '/functions/v1/auth', {
      method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', apikey: s.key, Authorization: 'Bearer ' + (jwt || s.key) },   // ACESSO-13: jwt do Google
      body: JSON.stringify(corpo)
    }).then(function (r) {
      return r.text().then(function (t) {
        var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (e) {}
        if (!r.ok || j.ok === false) throw Object.assign(new Error(traduz(j.erro || j.message || j.mensagem || j.code || ('Erro ' + r.status))), { status: r.status, codigo: j.codigo || '', sugestoes: Array.isArray(j.sugestoes) ? j.sugestoes : [] });
        return j;
      });
    }, function () { throw new Error('Sem conexão com o servidor. Verifique a internet.'); });
  }

  /* Função escolhida no formulário → código aceito pela Edge Function (igual ao v38). */
  function perfil(v) {
    var n = String(v || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    if (/lar|lv$/.test(n)) return 'voluntarioLV';
    if (/instit|inst$/.test(n)) return 'voluntarioInst';
    if (/profiss|saude/.test(n)) return 'profissional';
    if (/tesour/.test(n)) return 'tesouraria';
    if (/secret/.test(n)) return 'secretaria';
    if (/pastor/.test(n)) return 'pastor';
    if (/supervis/.test(n)) return 'supervisor';
    if (/lider/.test(n)) return 'lider';
    if (/volunt/.test(n)) return 'voluntario';
    return 'discipulo';
  }

  /* ACESSO-5: igreja escolhida ('' = a padrão da Edge) */
  var igrejaSel = '';
  function carregarIgrejas() {
    return edge('igrejasCadastro', {}).then(function (r) {
      var l = (r && Array.isArray(r.igrejas)) ? r.igrejas : [], box = $('c-igreja-box'), form = $('cad-form');
      var link = String(window.G2_IGREJA_LINK || '');   // MULTI-1: igreja do link (?igreja=<slug>), conferida pela Edge
      var noLink = !!link && l.some(function (x) { return x.id === link; });
      if (l.length < 2 || !form) { if (box) box.remove(); igrejaSel = noLink ? link : ''; return false; }
      if (!box) {
        box = document.createElement('div'); box.id = 'c-igreja-box';
        box.innerHTML = '<label for="c-igreja">Igreja *</label><select id="c-igreja"></select>' +
          '<div style="font-size:11.5px;color:var(--g-muted);margin:4px 2px 0;line-height:1.4">Escolha a igreja (ou filial) onde você participa. A liberação é feita pela liderança dela.</div>';
        form.insertBefore(box, form.firstChild);
      }
      var sel = $('c-igreja'), atual = igrejaSel || (noLink ? link : '') || ((l.filter(function (x) { return x.padrao; })[0] || l[0]).id);
      sel.innerHTML = l.map(function (x) { return '<option value="' + esc(x.id) + '">' + esc(x.nome) + '</option>'; }).join('');
      if (l.some(function (x) { return x.id === atual; })) sel.value = atual;
      igrejaSel = sel.value; return true;
    }).catch(function () { return false; });   // Edge antiga: sem o campo
  }
  function trocarIgreja() {
    var sel = $('c-igreja'); igrejaSel = sel ? sel.value : '';
    var L = window.G2_LGPD; if (L && typeof L.esquecerVersaoPublica === 'function') L.esquecerVersaoPublica();
    if ($('c-gc')) { $('c-gc').dataset.antes = ''; $('c-gc').value = ''; }
    if ($('c-aceite')) $('c-aceite').checked = false;   // a política pode ser outra: aceite de novo
    carregarGcs(); carregarListas();
  }
  document.addEventListener('change', function (ev) { if (ev.target && ev.target.id === 'c-igreja') trocarIgreja(); });

  var SEM_GC_FUNCAO = ['secretaria', 'tesouraria', 'voluntarioLV', 'voluntarioInst', 'profissional'];
  /* ACESSO-4: lista vinda do banco (null = lista fixa do index.html) */
  var listaDb = null, pedeGcDb = {}, explicaDb = {};
  /* ACESSO-11 (CAD_GC_1): no modo PERFIS_2 a lista é de NÍVEIS e todo nível escolhe o GC (Voluntário inclusive) */
  function semGc(valor) { if (modoP2) return false; return listaDb ? pedeGcDb[valor] === false : SEM_GC_FUNCAO.indexOf(perfil(valor)) >= 0; }
  function dicaFuncao() {
    var pap = $('c-papel'); if (!pap) return;
    var d = $('c-papel-dica');
    if (!d) { d = document.createElement('div'); d.id = 'c-papel-dica'; d.style.cssText = 'font-size:11.5px;color:var(--g-muted);margin:4px 2px 0;line-height:1.4'; pap.parentNode.insertBefore(d, pap.nextSibling); }
    d.textContent = (listaDb && explicaDb[pap.value]) || '';
  }
  /* ACESSO-6 (PERFIS_2): nível + perfis com ministério */
  var modoP2 = false, perfisDb = [], minsDb = [];
  function rotuloPapel(txt) {
    var pap = $('c-papel'), l = pap && pap.previousElementSibling;
    if (l && l.tagName === 'LABEL') { if (!l.dataset.orig) l.dataset.orig = l.textContent; l.textContent = txt || l.dataset.orig; }
  }
  function sairP2() { modoP2 = false; porMin = false; perfisDb = []; minsDb = []; if ($('c-perfis-box')) $('c-perfis-box').remove(); rotuloPapel(''); }
  var ESC_TXT = { ministry: 'escolha o ministério', both: 'na igreja toda ou num ministério' };
  function montarPerfis() {
    var box = $('c-perfis-box'), pap = $('c-papel');
    var lista = perfisDb.filter(function (p) { return p.escopo !== 'ministry' || minsDb.length; });
    if (!lista.length) { if (box) box.remove(); return; }
    if (!box) {
      box = document.createElement('div'); box.id = 'c-perfis-box';
      var ref = $('c-papel-dica') || pap; ref.parentNode.insertBefore(box, ref.nextSibling);
    }
    var optsMin = function (e0) {
      return '<option value="">' + (e0 === 'both' ? 'Na igreja toda' : 'Escolha o ministério...') + '</option>' +
        minsDb.map(function (m) { return '<option value="' + esc(m.id) + '">' + esc(m.nome) + '</option>'; }).join('');
    };
    box.innerHTML = '<label>Como você serve? <span style="font-weight:500;color:var(--g-muted)">(opcional, marque um ou mais)</span></label>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin:0 2px 6px;line-height:1.4">A liderança confirma na liberação do acesso.</div>' +
      lista.map(function (p) {
        var comMin = (p.escopo === 'ministry' || p.escopo === 'both') && minsDb.length;
        return '<div class="c-perf" style="border:1px solid var(--g-line);border-radius:10px;padding:9px 11px;margin-bottom:6px">' +
          '<label style="display:flex;gap:10px;align-items:flex-start;margin:0;font-weight:600;cursor:pointer;min-height:24px">' +
          '<input type="checkbox" data-perf="' + esc(p.codigo) + '" data-nome="' + esc(p.nome) + '" style="width:20px;height:20px;flex:0 0 20px;margin:1px 0 0">' +
          '<span style="flex:1;font-size:14px">' + esc(p.nome) + (p.explicacao ? '<br><span style="font-size:11.5px;color:var(--g-muted);font-weight:500">' + esc(p.explicacao) + '</span>' : '') +
          (comMin ? '<br><span style="font-size:11.5px;color:var(--g-warning-ink);font-weight:500">' + ESC_TXT[p.escopo] + '</span>' : '') + '</span></label>' +
          (comMin ? '<select data-min="' + esc(p.codigo) + '" data-esc="' + esc(p.escopo) + '" style="display:none;margin:8px 0 0">' + optsMin(p.escopo) + '</select>' : '') + '</div>';
      }).join('');
  }
  document.addEventListener('change', function (ev) {
    var c = ev.target; if (!c || !c.getAttribute || !c.getAttribute('data-perf')) return;
    var s = c.closest('.c-perf').querySelector('select[data-min]'); if (s) s.style.display = c.checked ? '' : 'none';
  });
  /* CAD-MIN-1: cadastro por ministério. A pessoa marca onde serve; os perfis vêm dos "perfis padrão" de cada
     ministério (configurados na tela do ministério) e a liderança confirma na liberação.
     CAD-MIN-2: o nível define se é líder ou participante dos ministérios marcados (Líder, Supervisor e Pastor = líder;
     Voluntário e Discípulo = participante). Sem a pergunta "Sou líder" em cada ministério. */
  var porMin = false;
  var NIVEL_LIDER = { leader: 1, supervisor: 1, pastor: 1 };
  function nivelEhLider() { var p = $('c-papel'); return !!(p && NIVEL_LIDER[p.value]); }
  function dicaMinisterios() {
    var d = $('c-min-nivel'), lid = nivelEhLider();
    if (d) d.textContent = lid ? 'Marque em cada ministério se você é líder dele. Nos outros você entra como participante.' : 'Com este nível, você entra como participante dos ministérios marcados.';
    // ACESSO-12 (CAD_LIDER_1): "Sou líder" aparece em cada ministério marcado, só com nível que lidera
    document.querySelectorAll('#c-perfis-box .c-min-item').forEach(function (it) {
      var c = it.querySelector('input[data-min-id]'), l = it.querySelector('.c-min-lider');
      if (l) l.style.display = lid && c && c.checked ? 'flex' : 'none';
    });
    ajustarGcLider();
  }
  function montarMinisterios() {
    var box = $('c-perfis-box'), pap = $('c-papel');
    if (!minsDb.length) { if (box) box.remove(); return; }
    if (!box) {
      box = document.createElement('div'); box.id = 'c-perfis-box';
      var ref = $('c-papel-dica') || pap; ref.parentNode.insertBefore(box, ref.nextSibling);
    }
    box.innerHTML = '<label>Em quais ministérios você serve? <span style="font-weight:500;color:var(--g-muted)">(marque um ou mais)</span></label>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin:0 2px 2px;line-height:1.4">Os acessos vêm de cada ministério. A liderança confirma na liberação.</div>' +
      '<div id="c-min-nivel" style="font-size:11.5px;color:var(--g-warning-ink);margin:0 2px 6px;line-height:1.4"></div>' +
      minsDb.map(function (m) {
        return '<div class="c-min-item" style="border:1px solid var(--g-line);border-radius:10px;padding:9px 11px;margin-bottom:6px">' +
          '<label style="display:flex;gap:10px;align-items:center;margin:0;font-weight:600;cursor:pointer;min-height:24px">' +
          '<input type="checkbox" data-min-id="' + esc(m.id) + '" data-nome="' + esc(m.nome) + '" style="width:20px;height:20px;flex:0 0 20px;margin:0">' +
          '<span style="flex:1;font-size:14px">' + esc(m.nome) + '</span></label>' +
          '<label class="c-min-lider" style="display:none;gap:8px;align-items:center;margin:6px 0 0 30px;font-weight:500;font-size:13px;cursor:pointer;color:var(--g-muted)">' +   // ACESSO-12
          '<input type="checkbox" data-min-lider="' + esc(m.id) + '" style="width:18px;height:18px;flex:0 0 18px;margin:0">Sou líder deste ministério</label></div>';
      }).join('');
    dicaMinisterios();
  }
  document.addEventListener('change', function (ev) {
    var t = ev.target; if (!t) return;
    if ((t.id === 'c-papel' || (t.hasAttribute && t.hasAttribute('data-min-id'))) && porMin) dicaMinisterios();
    if (t.id === 'c-papel' || t.id === 'c-gc') ajustarGcLider();
  });
  function ministeriosEscolhidos() {
    var l = [], lider = nivelEhLider();
    document.querySelectorAll('#c-perfis-box .c-min-item').forEach(function (it) {
      var c = it.querySelector('input[data-min-id]'), ld = it.querySelector('input[data-min-lider]');
      if (c && c.checked) l.push({ ministerioId: c.getAttribute('data-min-id'), lider: !!(lider && ld && ld.checked) });   // ACESSO-12: por ministério
    });
    return l;
  }
  /* ACESSO-12 (CAD_LIDER_1): "Sou líder deste GC" logo abaixo do GC, só com nível que lidera e GC escolhido */
  function ajustarGcLider() {
    var sel = $('c-gc'); if (!sel) return;
    var box = $('c-gc-lider-box');
    if (!box) {
      box = document.createElement('label'); box.id = 'c-gc-lider-box';
      box.style.cssText = 'display:none;gap:8px;align-items:center;margin:8px 2px 0;font-weight:500;font-size:13px;cursor:pointer;color:var(--g-muted)';
      box.innerHTML = '<input type="checkbox" id="c-gc-lider" style="width:18px;height:18px;flex:0 0 18px;margin:0">Sou líder deste GC';
      var ref = $('c-gc-dica') || sel; ref.parentNode.insertBefore(box, ref.nextSibling);
    }
    var mostra = modoP2 && nivelEhLider() && !!sel.value && !sel.disabled;
    box.style.display = mostra ? 'flex' : 'none';
  }
  function gcLiderMarcado() { var c = $('c-gc-lider'), b = $('c-gc-lider-box'); return !!(c && c.checked && b && b.style.display !== 'none'); }
  function perfisEscolhidos() {
    var l = [], falta = '';
    document.querySelectorAll('#c-perfis-box input[data-perf]').forEach(function (c) {
      if (!c.checked) return;
      var s = c.closest('.c-perf').querySelector('select[data-min]'), mid = s ? s.value : '';
      if (s && s.getAttribute('data-esc') === 'ministry' && !mid) { falta = falta || c.getAttribute('data-nome'); return; }
      l.push({ codigo: c.getAttribute('data-perf'), ministerioId: mid || null });
    });
    return { lista: l, falta: falta };
  }
  function montarListas(r) {
    var pap = $('c-papel');
    if (pap && r && Array.isArray(r.niveis) && r.niveis.length) {   // ACESSO-6: PERFIS_2
      var antesN = pap.value; listaDb = true; modoP2 = true; pedeGcDb = {}; explicaDb = {};
      pap.innerHTML = r.niveis.map(function (p) {
        pedeGcDb[p.codigo] = p.pedeGc !== false; explicaDb[p.codigo] = p.explicacao || '';
        return '<option value="' + esc(p.codigo) + '">' + esc(p.nome) + '</option>';
      }).join('');
      porMin = r.porMinisterio === true;   // CAD-MIN-1
      // CAD-MIN-1: o nível básico de todos é o Voluntário; antes o padrão era Discípulo
      var nivelPadrao = porMin && pedeGcDb.hasOwnProperty('volunteer_level') ? 'volunteer_level' : (pedeGcDb.hasOwnProperty('disciple') ? 'disciple' : r.niveis[0].codigo);
      pap.value = pedeGcDb.hasOwnProperty(antesN) ? antesN : nivelPadrao;
      rotuloPapel('Nível na igreja');
      if ($('c-min-box')) $('c-min-box').remove();
      perfisDb = Array.isArray(r.perfis) ? r.perfis : []; minsDb = Array.isArray(r.listaMinisterios) ? r.listaMinisterios : [];
      if (porMin) montarMinisterios(); else if ($('c-perfis-box')) $('c-perfis-box').remove();   // ACESSO-10 (PERFIS_FIM_B): sem "Como você serve?"
      dicaFuncao(); ajustarGcPorFuncao(); ajustarGcLider();
      return;
    }
    sairP2();
    if (!pap || !r || !Array.isArray(r.principais) || !r.principais.length) { if ($('c-min-box')) $('c-min-box').remove(); return; }   // ACESSO-5: não deixa ministérios de outra igreja
    var antes = pap.value; listaDb = true; pedeGcDb = {}; explicaDb = {};
    pap.innerHTML = r.principais.map(function (p) {
      pedeGcDb[p.codigo] = p.pedeGc !== false; explicaDb[p.codigo] = p.explicacao || '';
      return '<option value="' + esc(p.codigo) + '">' + esc(p.nome) + '</option>';
    }).join('');
    if (antes && pedeGcDb.hasOwnProperty(antes)) pap.value = antes;
    var mins = Array.isArray(r.ministerios) ? r.ministerios : [], box = $('c-min-box');
    if (!mins.length) { if (box) box.remove(); }
    else {
      if (!box) {
        box = document.createElement('div'); box.id = 'c-min-box';
        box.innerHTML = '<label for="c-min">Serve em algum ministério/função? (opcional)</label><select id="c-min"></select>' +
          '<div id="c-min-dica" style="font-size:11.5px;color:var(--g-muted);margin:4px 2px 0;line-height:1.4">A liderança confirma na liberação do acesso.</div>';
        var ref = $('c-papel-dica') || pap; ref.parentNode.insertBefore(box, ref.nextSibling);
      }
      var sel = $('c-min'); sel.innerHTML = '<option value="">Não sirvo / não sei</option>' +
        mins.map(function (m) { return '<option value="' + esc(m.codigo) + '"' + (m.explicacao ? ' title="' + esc(m.explicacao) + '"' : '') + '>' + esc(m.nome) + '</option>'; }).join('');
    }
    dicaFuncao(); ajustarGcPorFuncao();
  }
  function carregarListas() {
    edge('perfisCadastro', {}).then(montarListas).catch(function () { sairP2(); /* Edge antiga ou sem PERFIS_1: fica a lista fixa */ });
  }
  function ajustarGcPorFuncao() {
    var sel = $('c-gc'), pap = $('c-papel'); if (!sel || !pap) return;
    var sem = semGc(pap.value), dica = $('c-gc-dica');
    if (!dica) { dica = document.createElement('div'); dica.id = 'c-gc-dica'; dica.style.cssText = 'font-size:11.5px;color:var(--g-warning-ink);margin:4px 2px 0;line-height:1.4'; sel.parentNode.insertBefore(dica, sel.nextSibling); }
    if (sem) { sel.dataset.antes = sel.value || sel.dataset.antes || ''; sel.value = ''; sel.disabled = true; dica.textContent = 'Esta função não participa de GC: não precisa escolher.'; }
    else { sel.disabled = false; if (sel.dataset.antes && !sel.value) sel.value = sel.dataset.antes; dica.textContent = ''; }
  }
  document.addEventListener('change', function (ev) { if (ev.target && ev.target.id === 'c-papel') { ajustarGcPorFuncao(); dicaFuncao(); } });
  /* ACESSO-13 (LOGIN-GOOGLE-1): modo Google do formulário */
  var google = null;   // { email, nome } enquanto o formulário é o do Google
  function modoGoogle(g) {
    google = g || null;
    ['c-senha', 'c-senha2'].forEach(function (id) { var el = $(id), box = el && el.parentNode; if (box) box.style.display = google ? 'none' : ''; });
    var em = $('c-email');
    if (em) { em.readOnly = !!google; if (google) em.value = google.email; else if (em.dataset.google) em.value = ''; em.dataset.google = google ? '1' : ''; }
    var aviso = $('c-google-aviso'), form = $('cad-form');
    if (google && form) {
      if (!aviso) { aviso = document.createElement('div'); aviso.id = 'c-google-aviso'; aviso.className = 'g-alert g-alert--success'; aviso.style.margin = '0 0 12px'; var h = form.querySelector('h1'); form.insertBefore(aviso, h ? h.nextSibling : form.firstChild); }
      aviso.innerHTML = 'Conectado com o Google como <b>' + esc(google.email) + '</b>. Complete os dados abaixo: não precisa criar senha nem confirmar o e-mail.';
    } else if (aviso) aviso.remove();
    var gb = $('c-google-box'); if (gb) gb.style.display = google ? 'none' : '';   // ACESSO-14: some na hora (antes só no próximo clique)
  }
  function sairGoogle() {
    if (!google) return;
    modoGoogle(null);
    var V = window.G2_V39 || {};
    if (V.client && V.client.auth) V.client.auth.signOut({ scope: 'local' }).catch(function () {});
  }
  document.addEventListener('click', function (ev) {
    var t = ev.target && ev.target.closest ? ev.target.closest('#b-ir-login,#b-cad-voltar') : null;
    if (t && google) sairGoogle();
  }, true);
  function jwtGoogle() {
    var V = window.G2_V39 || {};
    if (!V.client || !V.client.auth) return Promise.reject(new Error('Sessão do Google expirada. Toque em “Entrar com Google” de novo.'));
    return V.client.auth.getSession().then(function (r) {
      var tk = r && r.data && r.data.session && r.data.session.access_token;
      if (!tk) throw new Error('Sessão do Google expirada. Toque em “Entrar com Google” de novo.');
      return tk;
    });
  }
  function abrirGoogle(g) {
    abrirCadastro(true);
    modoGoogle({ email: String(g && g.email || ''), nome: String(g && g.nome || '') });
    if ($('c-nome') && !$('c-nome').value && google.nome) $('c-nome').value = google.nome;
    var cu = $('c-usuario');
    if (cu && !cu.value) {   // sugestão a partir do e-mail; a pessoa pode trocar
      cu.value = google.email.split('@')[0].normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9._-]/g, '').slice(0, 30);
      ultUser = ''; conferirUsuario();
    }
  }
  function abrirCadastro(viaGoogle) {
    if (viaGoogle !== true) sairGoogle();
    ['s-login', 's-cadastro', 's-app'].forEach(function (x) { var el = $(x); if (el) el.classList.toggle('hide', x !== 's-cadastro'); });
    window.scrollTo(0, 0);
    if ($('cad-form')) $('cad-form').classList.remove('hide');
    if ($('cad-ok')) $('cad-ok').classList.add('hide');
    erroEm('c-erro', '');
    carregarIgrejas().then(function () { carregarListas(); carregarGcs(); });
  }
  function carregarGcs() {
    var sel = $('c-gc'); if (!sel) return;
    sel.innerHTML = '<option value="">Carregando...</option>';
    edge('gcsPublico', {}).then(function (r) {
      var gs = (r && r.gcs) || [];
      sel.innerHTML = '<option value="">Ainda não participo / não sei</option>' +
        gs.map(function (g) { return '<option value="' + esc(g.id) + '">' + esc(g.nome || g.name) + '</option>'; }).join('');
      if (!gs.length) console.warn('[2Gather][cadastro] a lista pública de GCs voltou vazia');
      ajustarGcPorFuncao();
    }).catch(function () { sel.innerHTML = '<option value="">Ainda não participo / não sei</option>'; });
  }

  /* EMAIL-1: o usuário pedido já existe? Confere enquanto a pessoa digita (Edge usuarioDisponivel) e mostra até 3
     sugestões livres para tocar. Edge antiga (sem a ação): não mostra nada; o envio continua conferindo. */
  var tUser = null, ultUser = '';
  function dicaUsuario(html, cor) {
    var inp = $('c-usuario'); if (!inp) return;
    var d = $('c-usuario-dica');
    if (!d) { d = document.createElement('div'); d.id = 'c-usuario-dica'; d.setAttribute('aria-live', 'polite'); d.style.cssText = 'font-size:12.5px;margin:5px 2px 0;line-height:1.5'; inp.parentNode.insertBefore(d, inp.nextSibling); }
    d.style.color = cor || 'var(--g-muted)'; d.innerHTML = html || '';
  }
  function botoesSugestao(l) {
    return (l || []).map(function (s) {
      return '<button type="button" class="g2-sug" data-u="' + esc(s) + '" style="display:inline-block;margin:4px 6px 0 0;padding:5px 11px;border-radius:999px;border:1px solid var(--pri);background:var(--g-surface);color:var(--pri);font-weight:700;font-size:12.5px;cursor:pointer">' + esc(s) + '</button>';
    }).join('');
  }
  function avisoOcupado(l) {
    dicaUsuario('Este usuário já está em uso.' + ((l && l.length) ? ' Toque em uma sugestão livre:<br>' + botoesSugestao(l) : ' Escolha outro.'), 'var(--g-danger)');
  }
  function conferirUsuario() {
    var inp = $('c-usuario'); if (!inp) return;
    var u = String(inp.value || '').trim().toLowerCase();
    if (u === ultUser) return; ultUser = u;
    if (!u) return dicaUsuario('');
    if (!/^[a-z0-9._-]{3,30}$/.test(u)) return dicaUsuario('Use de 3 a 30 letras minúsculas, números, ponto, hífen ou _ (sem espaço e sem acento).', 'var(--g-warning-ink)');
    dicaUsuario('Conferindo...', 'var(--g-muted)');
    edge('usuarioDisponivel', { usuario: u, nome: $('c-nome') ? $('c-nome').value : '' }).then(function (r) {
      if (String(inp.value || '').trim().toLowerCase() !== u) return;
      if (r && r.disponivel === true) dicaUsuario('✓ Usuário disponível', 'var(--g-success)');
      else if (r && r.disponivel === false) avisoOcupado(r.sugestoes);
      else dicaUsuario('');
    }).catch(function () { dicaUsuario(''); });
  }
  document.addEventListener('input', function (ev) {
    if (ev.target && ev.target.id === 'c-usuario') { clearTimeout(tUser); tUser = setTimeout(conferirUsuario, 600); }
  });
  document.addEventListener('click', function (ev) {
    var b = ev.target && ev.target.closest ? ev.target.closest('.g2-sug') : null; if (!b) return;
    ev.preventDefault(); var inp = $('c-usuario'); if (!inp) return;
    inp.value = b.getAttribute('data-u'); ultUser = ''; conferirUsuario();
  });

  function cadastrar() {
    var v = function (id) { var el = $(id); return el ? String(el.value || '').trim() : ''; };
    var u = v('c-usuario').toLowerCase(), senha = $('c-senha') ? $('c-senha').value : '';
    if (!v('c-nome')) return erroEm('c-erro', 'Informe o nome completo.');
    if (!/^[a-z0-9._-]{3,30}$/.test(u)) return erroEm('c-erro', 'Usuário: de 3 a 30 caracteres, sem espaços ou acentos (letras, números, ponto, hífen).');
    if (!google && senha.length < 6) return erroEm('c-erro', 'A senha precisa ter pelo menos 6 caracteres.');   // ACESSO-13: Google sem senha
    if (!google && $('c-senha2') && senha !== $('c-senha2').value) return erroEm('c-erro', 'As senhas não conferem.');
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v('c-email'))) return erroEm('c-erro', 'Informe um e-mail válido. Ele é usado para recuperar a senha.');
    if ($('c-aceite') && !$('c-aceite').checked) return erroEm('c-erro', 'Para se cadastrar, leia e aceite a Política de Privacidade.');
    if ($('c-igreja') && !v('c-igreja')) return erroEm('c-erro', 'Escolha a igreja.');
    var d = { nome: v('c-nome'), usuario: u, email: google ? google.email : v('c-email'), fone: v('c-fone'), senha: google ? '' : senha,
              perfil: listaDb ? v('c-papel') : perfil(v('c-papel')), aceite: true, obs: v('c-obs') };
    if (v('c-gc') && !semGc(listaDb ? d.perfil : v('c-papel'))) d.gcId = v('c-gc');
    if (listaDb && !modoP2 && v('c-min')) d.perfilExtra = v('c-min');
    if (modoP2 && porMin) {   // CAD-MIN-1: ministérios em que serve (os perfis vêm do ministério)
      var ms = ministeriosEscolhidos(); if (ms.length) d.ministerios = ms;
      // ACESSO-12 (CAD_LIDER_1): nível que lidera precisa dizer de qual ministério ou GC é líder
      if (nivelEhLider() && (ms.length || d.gcId) && !gcLiderMarcado() && !ms.some(function (m) { return m.lider; }))
        return erroEm('c-erro', 'Você escolheu um nível de liderança: marque de qual ministério ou GC você é líder (ou escolha outro nível).');
    } else if (modoP2) {   // ACESSO-6
      var pe = perfisEscolhidos(); if (pe.falta) return erroEm('c-erro', 'Escolha o ministério em "' + pe.falta + '".');
      if (pe.lista.length) d.perfis = pe.lista;
    }
    if (modoP2 && !porMin && nivelEhLider() && d.gcId && !gcLiderMarcado())   // ACESSO-12: igreja sem ministérios, só o GC
      return erroEm('c-erro', 'Você escolheu um nível de liderança: marque "Sou líder deste GC" (ou escolha outro nível).');
    if (modoP2 && d.gcId) d.gcLider = nivelEhLider() && gcLiderMarcado();   // ACESSO-12 (CAD_LIDER_1)
    erroEm('c-erro', ''); var b = $('b-cadastrar'); if (b) b.disabled = true;
    carregando(true, 'Enviando cadastro...');
    var L = window.G2_LGPD;
    (L && typeof L.versaoPublica === 'function' ? L.versaoPublica().catch(function () { return null; }) : Promise.resolve(null)).then(function (ver) {
      if (ver) d.politicaV = ver;
      if (google) return jwtGoogle().then(function (tk) { delete d.senha; return edge('cadastroGoogle', d, tk); });   // ACESSO-13
      return edge('cadastro', d);
    }).then(function (res) {
      window.G2_CADASTRO_ENVIADO = { usuario: u, email: d.email, google: !!(res && res.google), confirmarEmail: !!(res && res.confirmarEmail) };   // ACESSO-14
      if ($('b-cad-voltar')) $('b-cad-voltar').textContent = 'Entendi, vou aguardar a liberação';
      if ($('cad-form')) $('cad-form').classList.add('hide');
      if ($('cad-ok')) $('cad-ok').classList.remove('hide');
      // EMAIL-1: com a confirmação de e-mail, o aviso explica o passo do e-mail antes da aprovação
      var okBox = document.querySelector('#cad-ok .ok-box') || document.querySelector('#cad-ok .g-alert');   // ACESSO-13: no Design Kit a caixa é .g-alert
      if (okBox && res && res.confirmarEmail) {
        okBox.innerHTML = 'Enviamos um e-mail para <b>' + esc(d.email) + '</b>. Abra a mensagem e toque no link para <b>confirmar o seu e-mail</b> (confira também o spam).<br><br>' +
          'Depois disso a liderança analisa o seu cadastro. Quando o acesso for liberado, você recebe outro e-mail e já pode entrar com o usuário <b>' + esc(u) + '</b> e a senha que criou.';
      }
      if (okBox && res && res.google) {   // ACESSO-13: sem senha e sem confirmação de e-mail
        okBox.innerHTML = 'Pronto! Seu cadastro foi para a <b>aprovação da liderança</b>. Quando o acesso for liberado, toque em <b>Entrar com Google</b> na tela de login, com a conta <b>' + esc(d.email) + '</b>.';
        sairGoogle();
      }
      dicaUsuario(''); ultUser = '';
      if ($('c-aceite')) $('c-aceite').checked = false;
      ['c-nome', 'c-usuario', 'c-fone', 'c-email', 'c-senha', 'c-senha2', 'c-obs', 'c-min'].forEach(function (id) { if ($(id)) $(id).value = ''; });
      if ($('c-gc-lider')) $('c-gc-lider').checked = false;   // ACESSO-12
      if (modoP2 && porMin) montarMinisterios();   // ACESSO-10   // ACESSO-6 / CAD-MIN-1: desmarca
      if ($('l-usuario')) $('l-usuario').value = u;
    }).catch(function (e) {
      if (L && typeof L.esquecerVersaoPublica === 'function') L.esquecerVersaoPublica();   // política pode ter mudado: busca de novo no próximo envio
      var mudou = !!(e && e.codigo === 'PRIVACY_VERSION_NOT_CURRENT');
      if (mudou && $('c-aceite')) $('c-aceite').checked = false;   // QA63-03: não reenvia aceite de versão que a pessoa não viu
      erroEm('c-erro', ((e && e.message) || 'Não foi possível enviar o cadastro.') + (mudou ? ' Abra a Política de Privacidade, leia a versão atual e marque o aceite de novo.' : ''));
      if (e && e.codigo === 'USERNAME_TAKEN') { ultUser = u; avisoOcupado(e.sugestoes); }   // EMAIL-1
    })
      .then(function () { if (b) b.disabled = false; carregando(false); });
  }

  /* Troca os botões (remove o listener antigo, que chamava o Apps Script). */
  function religar(id, fn) {
    var el = $(id); if (!el || el.__g2acesso) return !!el;
    var novo = el.cloneNode(true); novo.__g2acesso = true;
    el.parentNode.replaceChild(novo, el);
    novo.addEventListener('click', function (ev) { ev.preventDefault(); fn(); });
    return true;
  }
  function instalar() { var a = religar('b-ir-cadastro', abrirCadastro), b = religar('b-cadastrar', cadastrar); return a && b; }
  if (!instalar()) { var n = 0, t = setInterval(function () { if (instalar() || ++n > 40) clearInterval(t); }, 250); }
  window.G2_ACESSO = { versao: 'ACESSO-14', abrirGoogle: abrirGoogle, modoGoogle: function () { return !!google; }, modoPerfis: function () { return modoP2; }, perfil: perfil, listaDoBanco: function () { return !!listaDb; }, igrejaCadastro: function () { return igrejaSel; } };
})();
