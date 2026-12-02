/* 2Gather v39 · Acessos do GC · GC-ACESSOS-1 (GC_PERM_1 no banco)
   Carregar DEPOIS do app.js e do app_v39_usuarios_acesso.js. Não altera nenhum deles.
   1) Botão "Acessos dos participantes" no painel do GC (só para quem muda a situação das pessoas do GC: liderança,
      supervisor, pastor, master). O líder liga ou desliga, para cada participante, as funções que podem ser liberadas
      (Fazer a chamada, Editar o encontro, Abrir encontro, Mudar a situação das pessoas, Dízimos e ofertas, Alterar dados do GC).
      Sempre com motivo; a exceção vale só neste GC. RPCs: v39_gc_member_access_get / v39_gc_member_access_set.
   2) Na tela Perfis (master e pastor): cartão "Padrão do módulo GC" — o que a liderança e os participantes fazem quando o
      líder não mexeu. Só o master altera (com motivo). Criar, encerrar e excluir GC não se liberam por aqui.
      RPCs: v39_gc_role_defaults_get / v39_gc_role_defaults_set.
   O banco é quem decide (private.v39_gc_pode); esta tela só mostra e grava. */
(function () {
  'use strict';
  if (window.G2_GC_ACESSOS) return;
  window.G2_GC_ACESSOS = 'GC-ACESSOS-1';

  var MSG = {
    PERMISSION_DENIED: 'Você não tem permissão para esta ação.',
    MODE_INVALID: 'Opção inválida.',
    REASON_REQUIRED: 'Informe o motivo (mínimo de 3 letras).',
    PERMISSION_INVALID: 'Permissão do GC inválida.',
    PERMISSION_NOT_DELEGABLE: 'Esta permissão não pode ser liberada pelo líder.',
    PERSON_NOT_IN_GC: 'Esta pessoa não participa deste GC.',
    PERSON_IS_LEADER: 'A liderança do GC segue o padrão da liderança.',
    SELF_CHANGE_DENIED: 'Você não pode alterar o seu próprio acesso.',
    USER_NOT_IN_CHURCH: 'Esta pessoa ainda não tem acesso ao app.',
    CRITICAL_PERMISSION: 'Criar, encerrar e excluir GC ficam só com master e pastor.'
  };
  function traduz(e) {
    var t = String((e && (e.details || e.message || e.code)) || e || '');
    for (var k in MSG) if (t.indexOf(k) >= 0) return MSG[k];
    return 'Não foi possível concluir. Tente novamente.';
  }
  function cfgApp() { try { return typeof cfg !== 'undefined' ? cfg : {}; } catch (e) { return {}; } }
  function igreja() { var c = cfgApp(); return c.usuario && c.usuario.igrejaId; }
  function rpc(nome, args) { return v39RpcApp(nome, args); }
  function e$(s) { return typeof esc === 'function' ? esc(s) : String(s == null ? '' : s); }
  function aviso(t, ms) { if (typeof toast === 'function') toast(t, ms || 3500); }
  function motivo(txt) {
    var m = window.prompt(txt + '\n\nMotivo (obrigatório):', '');
    if (m === null) return null;
    m = m.trim(); if (m.length < 3) { aviso(MSG.REASON_REQUIRED); return null; }
    return m;
  }

  /* ── janela própria (acima das janelas do app e da tela Perfis) ── */
  function janela(html) {
    fechar();
    var o = document.createElement('div'); o.id = 'g2-gca-modal';
    o.style.cssText = 'position:fixed;inset:0;background:rgba(0,0,0,.45);z-index:10001;display:flex;align-items:flex-end;justify-content:center';
    o.innerHTML = '<div style="background:var(--bg,#fff);color:inherit;width:100%;max-width:600px;max-height:90vh;overflow:auto;border-radius:16px 16px 0 0;padding:18px 16px calc(18px + env(safe-area-inset-bottom))">' + html + '</div>';
    o.addEventListener('click', function (ev) { if (ev.target === o || (ev.target.closest && ev.target.closest('[data-gcx="fechar"]'))) fechar(); });
    document.body.appendChild(o);
    return o;
  }
  function fechar() { var o = document.getElementById('g2-gca-modal'); if (o) o.remove(); }

  /* ═══════════ 1) Acessos dos participantes (líder do GC) ═══════════ */
  var OP = { padrao: 'Padrão', liberar: 'Liberado', bloquear: 'Bloqueado' };
  function abrirAcessos(gcId) {
    var nomeGC = typeof gcNome === 'function' ? gcNome(gcId) : '';
    var o = janela('<h2 style="margin:0 0 4px">Acessos dos participantes</h2><div style="font-size:12.5px;color:#888;margin-bottom:10px">' + e$(nomeGC) +
      '. Todo participante segue o padrão do GC. Aqui você libera ou bloqueia uma função para uma pessoa, só neste GC. Mudar a situação de alguém, excluir ou alterar o GC e abrir encontro ficam com a liderança, a não ser que você libere.</div>' +
      '<div id="g2gca-corpo"><div class="empty">Carregando...</div></div><button class="btn gh" data-gcx="fechar" style="width:100%;margin-top:10px">Fechar</button>');
    var alvo = o.querySelector('#g2gca-corpo');
    rpc('v39_gc_member_access_get', { p_growth_group_id: gcId }).then(function (r) {
      var perms = (r && r.permissoes) || [], pessoas = (r && r.pessoas) || [];
      var fixas = perms.filter(function (p) { return !p.delegavel; }), deleg = perms.filter(function (p) { return p.delegavel; });
      var h = '<div class="card" style="font-size:12.5px;line-height:1.6"><b>Todo participante sempre pode:</b> ' + fixas.map(function (p) { return e$(p.nome); }).join(', ') + '.<br>' +
        '<b>Padrão do GC para participante:</b> ' + deleg.map(function (p) { return e$(p.nome) + ' <b style="color:' + (p.padrao ? 'var(--verde,#16A36A)">sim' : '#C2262B">não') + '</b>'; }).join(' · ') + '</div>';
      if (!pessoas.length) h += '<div class="empty">Nenhum participante ativo neste GC.</div>';
      pessoas.forEach(function (ps) {
        h += '<div class="card" style="margin-top:8px"><b>' + e$(ps.nome) + '</b>';
        if (!ps.temAcesso) { h += '<div style="font-size:12px;color:#999;margin-top:2px">Ainda não tem acesso ao app. Quando tiver, segue o padrão do GC.</div></div>'; return; }
        h += deleg.map(function (p) {
          var ex = (ps.excecoes || {})[p.code], atual = ex === 'allow' ? 'liberar' : ex === 'deny' ? 'bloquear' : 'padrao';
          var efetivo = atual === 'liberar' ? true : atual === 'bloquear' ? false : !!p.padrao;
          return '<div style="display:flex;align-items:center;gap:8px;margin-top:8px"><div style="flex:1;min-width:0"><div style="font-size:13px">' + e$(p.nome) + '</div>' +
            '<div style="font-size:11px;color:#999">' + e$(p.descricao || '') + '</div></div>' +
            '<span class="pill ' + (efetivo ? 'p-verde' : 'p-cinza') + '" style="white-space:nowrap">' + (efetivo ? 'pode' : 'não pode') + '</span>' +
            '<select data-gcp="' + e$(ps.pessoaId) + '|' + e$(p.code) + '" data-atual="' + atual + '" style="width:auto;margin:0">' +
            Object.keys(OP).map(function (k) { return '<option value="' + k + '"' + (k === atual ? ' selected' : '') + '>' + OP[k] + (k === 'padrao' ? ' (' + (p.padrao ? 'sim' : 'não') + ')' : '') + '</option>'; }).join('') +
            '</select></div>';
        }).join('') + '</div>';
      });
      alvo.innerHTML = h;
      alvo.addEventListener('change', function (ev) {
        var s = ev.target.closest && ev.target.closest('select[data-gcp]'); if (!s) return;
        var par = s.getAttribute('data-gcp').split('|'), modo = s.value, ps = pessoas.filter(function (x) { return x.pessoaId === par[0]; })[0] || {};
        var perm = deleg.filter(function (x) { return x.code === par[1]; })[0] || {};
        var m = motivo((modo === 'padrao' ? 'Voltar ao padrão' : OP[modo]) + ': "' + (perm.nome || par[1]) + '" para ' + (ps.nome || 'esta pessoa') + '.');
        if (!m) { s.value = s.getAttribute('data-atual'); return; }
        s.disabled = true;
        rpc('v39_gc_member_access_set', { p_growth_group_id: gcId, p_person_id: par[0], p_permission_code: par[1], p_mode: modo, p_reason: m })
          .then(function () { aviso('Acesso atualizado ✓'); abrirAcessos(gcId); })
          .catch(function (e) { s.disabled = false; s.value = s.getAttribute('data-atual'); aviso(traduz(e), 5000); });
      });
    }).catch(function (e) { alvo.innerHTML = '<div class="empty">' + e$(traduz(e)) + '</div>'; });
  }

  /* ═══════════ 2) Padrão do módulo GC (tela Perfis) ═══════════ */
  function ehMaster() { var c = cfgApp(); return !!(c.usuario && c.usuario.papel === 'master'); }
  function abrirPadrao() {
    var master = ehMaster();
    var o = janela('<h2 style="margin:0 0 4px">Padrão do módulo GC</h2><div style="font-size:12.5px;color:#888;margin-bottom:10px">O que a liderança (líder, co-líder e supervisor do GC) e os participantes fazem no GC quando o líder não mexeu. ' +
      'Vale para todos os GCs da igreja. O líder ainda pode liberar ou bloquear funções para uma pessoa no próprio GC.' + (master ? '' : ' <b>Só o master altera.</b>') + '</div>' +
      '<div id="g2gcd-corpo"><div class="empty">Carregando...</div></div><button class="btn gh" data-gcx="fechar" style="width:100%;margin-top:10px">Fechar</button>');
    var alvo = o.querySelector('#g2gcd-corpo');
    rpc('v39_gc_role_defaults_get', { p_church_id: igreja() }).then(function (l) {
      l = Array.isArray(l) ? l : [];
      var ORD = ['gcs.view', 'gcs.meetings.view', 'gcs.attendance.manage', 'gcs.meetings.update', 'gcs.assignments.manage', 'gcs.meetings.create', 'gcs.manage_memberships', 'gcs.financial.report', 'gcs.update', 'gcs.create', 'gcs.status', 'gcs.delete'];
      l.sort(function (a, b) { return ORD.indexOf(a.code) - ORD.indexOf(b.code); });
      var cx = function (p, papel) {
        var trava = !master || p.critica || p.code === 'gcs.assignments.manage';
        return '<input type="checkbox" data-gcd="' + e$(p.code) + '|' + papel + '"' + (p[papel] ? ' checked' : '') + (trava ? ' disabled' : '') + ' style="width:20px;height:20px">';
      };
      alvo.innerHTML = '<div class="card" style="padding:8px 10px;overflow-x:auto"><table class="tbl"><tr><th>Função</th><th style="text-align:center">Liderança</th><th style="text-align:center">Participante</th></tr>' +
        l.map(function (p) {
          return '<tr><td><b>' + e$(p.nome) + '</b>' + (p.ajustado ? ' <span class="pill p-dour">ajustado</span>' : '') +
            '<div style="font-size:11px;color:#999">' + e$(p.descricao || '') + (p.critica ? ' Não se libera por aqui.' : '') + (p.delegavel ? ' O líder pode liberar ou bloquear por pessoa.' : '') + '</div></td>' +
            '<td style="text-align:center">' + cx(p, 'lideranca') + '</td><td style="text-align:center">' + cx(p, 'participante') + '</td></tr>';
        }).join('') + '</table></div>' +
        '<div style="font-size:11.5px;color:#888;margin-top:6px;line-height:1.5">Master e pastor sempre podem tudo no GC (excluir GC: só o master). Criar GC: master, pastor e supervisor. "Montar a escala" segue "Editar o encontro".</div>';
      alvo.addEventListener('change', function (ev) {
        var c = ev.target.closest && ev.target.closest('input[data-gcd]'); if (!c) return;
        var par = c.getAttribute('data-gcd').split('|'), p = l.filter(function (x) { return x.code === par[0]; })[0] || {};
        var m = motivo((c.checked ? 'Ligar' : 'Desligar') + ' "' + (p.nome || par[0]) + '" para ' + (par[1] === 'lideranca' ? 'a liderança' : 'os participantes') + ' de todos os GCs.');
        if (!m) { c.checked = !c.checked; return; }
        c.disabled = true;
        rpc('v39_gc_role_defaults_set', { p_church_id: igreja(), p_role: par[1], p_permission_code: par[0], p_allowed: c.checked, p_reason: m })
          .then(function () { aviso('Padrão do GC atualizado ✓'); if (typeof ACESSO_GC === 'object') Object.keys(ACESSO_GC).forEach(function (k) { if (typeof carregarAcessoGC === 'function') carregarAcessoGC(k, true); }); abrirPadrao(); })
          .catch(function (e) { c.disabled = false; c.checked = !c.checked; aviso(traduz(e), 5000); });
      });
    }).catch(function (e) { alvo.innerHTML = '<div class="empty">' + e$(traduz(e)) + '</div>'; });
  }
  /* cartão na tela Perfis (aparece para master e pastor; o banco confere) */
  function cartaoPadrao() {
    var nv = document.getElementById('g2p-novop') || document.getElementById('g2p-nova');
    if (!nv || document.getElementById('g2gcd-cartao')) return;
    var c = document.getElementById('g2p-lista'); if (!c) return;
    var u = cfgApp().usuario || {}; if (u.papel !== 'master' && u.papel !== 'pastor') return;
    var d = document.createElement('div'); d.id = 'g2gcd-cartao';
    d.innerHTML = '<div style="font-weight:700;margin:16px 0 2px">Módulo GC</div><div style="font-size:12px;color:#888;margin-bottom:6px">O que a liderança e os participantes fazem no GC por padrão.</div>' +
      '<div class="card" style="margin-bottom:8px;cursor:pointer;display:flex;align-items:center;gap:10px" data-gcx-padrao="1"><div style="flex:1"><b>Padrão do módulo GC</b>' +
      '<div style="font-size:12px;color:#999">liderança e participante · liga e desliga por função</div></div><div style="color:#aaa">›</div></div>';
    c.appendChild(d);
    d.querySelector('[data-gcx-padrao]').addEventListener('click', function (ev) { ev.stopPropagation(); abrirPadrao(); });
  }

  document.addEventListener('click', function (ev) {
    var b = ev.target && ev.target.closest ? ev.target.closest('[data-gca]') : null; if (!b) return;
    ev.preventDefault();
    if (b.getAttribute('data-gca') === 'abrir') abrirAcessos(b.getAttribute('data-v'));
  });
  new MutationObserver(cartaoPadrao).observe(document.documentElement, { childList: true, subtree: true });
  window.G2GC = { abrirAcessos: abrirAcessos, abrirPadrao: abrirPadrao };
  console.info('[2Gather] acessos do GC ' + window.G2_GC_ACESSOS);
})();
