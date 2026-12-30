/* 2Gather Kids · KIDS-PRIM-1: primeiro acesso, só na porta /app/kids/ (o Início do 2Gather não é tocado).
   - Liderança do Kids com configuração pendente (sem política publicada ou sem nenhum culto no Kids): boas-vindas + passos.
   - Voluntário da equipe: três telas curtas, uma vez.
   O que falta vem do banco, então quem para no meio continua depois. Gravações só pelas RPCs que as telas já usam
   (v39_privacy_policy_publish, v39_kids_room_save, v39_min_event_save). "Já vi" fica no aparelho (localStorage). */
(function () {
  'use strict';
  if (window.G2_KIDS_PRIMEIRO) return;
  var H = document.documentElement;
  window.G2_KIDS_PRIMEIRO = { versao: 'KIDS-PRIM-1' };
  if (H.getAttribute('data-produto') !== 'kids') return;

  function $(id) { return document.getElementById(id); }
  function G() { return window.__gc || {}; }
  function M() { return window.G2_MIN || null; }
  function U() { var m = M(); return (m && m._u) || null; }
  function cfg() { try { return (G().cfg && G().cfg()) || {}; } catch (e) { return {}; } }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function rpc(n, a) { return U().rpc(n, a); }
  function msg(e) { try { return U().traduz(e) || String(e && e.message || e); } catch (x) { return String(e && e.message || e); } }

  var P = {
    certo: '<path d="m5 12 5 5 9-10"/>',
    etiqueta: '<path d="M3 12V4h8l10 10-8 8Z"/><circle cx="8" cy="9" r="1.5"/>',
    escudo: '<path d="M12 3 5 6v6c0 4 3 7 7 9 4-2 7-5 7-9V6Z"/><path d="m9 12 2 2 4-4"/>',
    qr: '<path d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h3v3h-3zM20 14v6h-3"/>',
    agenda: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M8 3v4M16 3v4M3 10h18"/>',
    avisos: '<path d="M6 16V10a6 6 0 0 1 12 0v6l2 2H4l2-2ZM10 21h4"/>',
    equipe: '<circle cx="9" cy="8" r="3.5"/><path d="M3 20a6 6 0 0 1 12 0M16 5a3.5 3.5 0 0 1 0 6.5M18 14.5a6 6 0 0 1 3 5.5"/>',
    conversa: '<path d="M21 12a8 8 0 0 1-8 8H4l2-3a8 8 0 1 1 15-5Z"/>'
  };
  function ico(k) { return '<svg viewBox="0 0 24 24" aria-hidden="true">' + P[k] + '</svg>'; }

  /* ───────── telas ───────── */
  var BOAS = [
    { ic: 'etiqueta', h: 'Entrada em poucos toques', p: 'Encontre a família, confirme a criança e imprima a etiqueta.', c: ['Sala sugerida pela idade', 'Etiqueta na hora'] },
    { ic: 'escudo', h: 'Saída segura', p: 'Só quem está autorizado retira, conferindo o código de retirada.', c: ['Código por entrada', 'Aviso aos pais'] },
    { ic: 'qr', h: 'Os pais preenchem', p: 'Envie o link ou o QR e a família completa os próprios dados.', c: ['Com aceite de privacidade', 'A equipe confere'] },
    { ic: 'agenda', h: 'Equipe escalada', p: 'Monte a escala do culto e veja quem confirmou.', c: ['Confirmar ou recusar', 'Indisponibilidade'] }
  ];
  var VOL = [
    { ic: 'etiqueta', h: 'Na chegada', p: 'Busque a criança, confirme a entrada e cole a etiqueta.', c: ['Confirmar entrada', 'Alergias à vista'] },
    { ic: 'escudo', h: 'Na saída', p: 'Peça o código, confira quem retira e confirme a retirada.', c: ['Nunca entregue sem autorização', 'Código por entrada'] },
    { ic: 'avisos', h: 'Não perca sua escala', p: 'Ative os avisos do celular e responda em um toque.', c: ['Aceitar ou recusar', 'Informar dias que não pode'] }
  ];
  var DIAS = ['Domingo', 'Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira', 'Sexta-feira', 'Sábado'];
  var E = null;   // estado do que está aberto

  function chave(tipo) { var u = cfg().usuario || {}; return 'g2KidsPrim:' + tipo + ':' + (U() ? U().igrejaId() : '') + ':' + (u.usuario || u.id || u.nome || ''); }
  function visto(tipo) { try { return !!localStorage.getItem(chave(tipo)); } catch (e) { return true; } }
  function marcarVisto(tipo) { try { localStorage.setItem(chave(tipo), '1'); } catch (e) { /* ok */ } }

  function raiz() {
    var o = $('kp');
    if (!o) {
      o = document.createElement('div'); o.id = 'kp'; o.setAttribute('role', 'dialog'); o.setAttribute('aria-modal', 'true'); o.setAttribute('aria-label', 'Primeiro acesso do Kids');
      document.body.appendChild(o);
      o.addEventListener('click', clicar);
    }
    return o;
  }
  function fechar() { var o = $('kp'); if (o) o.remove(); E = null; }
  function por(cls, html) { var o = raiz(); o.className = cls || ''; o.innerHTML = '<div class="kp-tela">' + html + '</div>'; o.scrollTop = 0; var f = o.querySelector('[data-kp-foco]'); if (f) f.focus({ preventScroll: true }); }
  function cabeca(titulo) { return '<header><img src="kids/img/logo-horizontal.webp" alt="2Gather Kids"><span>' + titulo + '</span></header>'; }
  function botao(acao, texto, tipo, extra) { return '<button type="button" class="g-btn g-btn--' + (tipo || 'primary') + '" data-kp="' + acao + '"' + (extra || '') + '>' + texto + '</button>'; }

  function capa(titulo, texto) {
    por('kp-capa', '<div class="kp-foto"><img src="kids/img/capa.webp" alt="2Gather Kids"></div><div class="kp-base"><h1>' + titulo + '</h1><p>' + texto + '</p>' +
      botao('comecar', 'Começar', 'primary', ' data-kp-foco') + botao('depois', 'Agora não', 'ghost') + '</div>');
  }
  function slide() {
    var lista = E.tipo === 'vol' ? VOL : BOAS, s = lista[E.i], fim = E.i === lista.length - 1;
    por('', cabeca(E.tipo === 'vol' ? 'Primeiros passos' : 'Conheça o Kids') +
      '<div class="kp-arte' + (E.i % 2 ? ' kp-lav' : '') + '"><img src="kids/img/mascote.webp" alt=""><b>' + ico(s.ic) + '</b></div>' +
      '<h1>' + s.h + '</h1><p>' + s.p + '</p><div class="kp-chips">' + s.c.map(function (c) { return '<span>' + ico('certo') + c + '</span>'; }).join('') + '</div>' +
      '<footer><div class="kp-dots">' + lista.map(function (x, i) { return '<i' + (i === E.i ? ' class="on"' : '') + '></i>'; }).join('') + '</div>' +
      botao('prox', fim ? (E.tipo === 'vol' ? 'Começar a usar' : 'Montar meu Kids') : 'Próximo', 'primary', ' data-kp-foco') + '</footer>' +
      (fim ? '' : botao('pular', 'Pular', 'ghost')));
  }

  /* ───────── passos da liderança ───────── */
  function passo() {
    var id = E.passos[E.n], n = E.n + 1, t = E.passos.length;
    var topo = cabeca('Seu Kids') + '<div class="kp-prog"><span>Essencial para funcionar</span><span>' + n + ' de ' + t + '</span></div><div class="kp-barra">' +
      E.passos.map(function (x, i) { return '<i' + (i <= E.n ? ' class="on"' : '') + '></i>'; }).join('') + '</div>';
    var voltar = E.n ? botao('voltar', 'Voltar', 'outline') : botao('depois', 'Fazer depois', 'outline');
    var rodape = function (rot) { return '<div class="kp-erro" id="kp-erro" role="alert"></div><footer>' + voltar + botao('salvar', rot, 'primary', ' data-kp-foco') + '</footer>'; };
    if (id === 'politica') {
      por('kp-form', topo + '<h2>Proteção das crianças</h2><p class="kp-sub">Sem a política publicada, as famílias não conseguem dar o aceite.</p>' +
        '<div class="kp-card"><span class="kp-ic">' + ico('escudo') + '</span><div><b>Política de privacidade</b><small>Modelo pronto, com os dados da sua igreja</small></div></div>' +
        '<details class="kp-texto"><summary>Ler o modelo</summary><pre>' + esc(E.modelo || 'Carregando…') + '</pre></details>' +
        '<label class="kp-aceite"><input type="checkbox" id="kp-li"><span>Li e publico esta política. Vale para famílias e equipe.</span></label>' +
        '<div class="kp-nota">Nome, CNPJ e responsável pelos dados vêm de Configurações da igreja. Ao preencher lá, o texto se atualiza. Vale a revisão de quem cuida do jurídico.</div>' +
        rodape('Publicar e avançar'));
    } else if (id === 'salas') {
      var salas = E.salas.filter(function (r) { return r.status === 'active'; });
      por('kp-form', topo + '<h2>Suas salas</h2><p class="kp-sub">' + (salas.length ? 'Confira. Dá para ajustar depois em Salas.' : 'Cadastre ao menos uma sala.') + '</p>' +
        salas.map(function (r) { return '<div class="kp-card on"><div><b>' + esc(r.nome) + '</b><small>' + esc(r.idadeMin) + ' a ' + esc(r.idadeMax) + (r.unidade === 'meses' ? ' meses' : ' anos') + '</small></div><span class="kp-ic">' + ico('certo') + '</span></div>'; }).join('') +
        '<details class="kp-nova"' + (salas.length ? '' : ' open') + '><summary>+ Outra sala</summary><label class="g-field-label" for="kp-sn">Nome</label><input class="g-input" id="kp-sn" maxlength="80">' +
        '<div class="kp-2"><div><label class="g-field-label" for="kp-smin">Idade mínima</label><input class="g-input" id="kp-smin" type="number" min="0" inputmode="numeric"></div>' +
        '<div><label class="g-field-label" for="kp-smax">Idade máxima</label><input class="g-input" id="kp-smax" type="number" min="0" inputmode="numeric"></div></div>' +
        botao('sala', 'Cadastrar sala', 'outline') + '</details>' + rodape('Avançar'));
    } else if (id === 'culto') {
      por('kp-form', topo + '<h2>Quando é o culto?</h2><p class="kp-sub">É o que libera o check-in.</p>' +
        '<label class="g-field-label" for="kp-cn">Nome</label><input class="g-input" id="kp-cn" value="Culto de domingo" maxlength="120">' +
        '<div class="kp-2"><div><label class="g-field-label" for="kp-cd">Dia da semana</label><select class="g-select" id="kp-cd">' + DIAS.map(function (d, i) { return '<option value="' + i + '">' + d + '</option>'; }).join('') + '</select></div>' +
        '<div><label class="g-field-label" for="kp-ch">Horário</label><input class="g-input" id="kp-ch" type="time" value="19:00"></div></div>' +
        '<label class="kp-aceite"><input type="checkbox" id="kp-rep" checked><span>Criar as próximas 8 semanas. Dá para cancelar um dia específico.</span></label>' +
        '<div class="kp-nota">Tem mais de um culto? Inclua depois na Agenda.</div>' + rodape('Salvar e avançar'));
    } else {
      por('kp-form', topo + '<h2>Chame sua equipe</h2><p class="kp-sub">Cada um entra com o próprio usuário.</p>' +
        '<div class="kp-card"><span class="kp-ic">' + ico('equipe') + '</span><div><b>Líder do Kids</b><small>Escalas, salas e famílias</small></div></div>' +
        '<div class="kp-card"><span class="kp-ic">' + ico('equipe') + '</span><div><b>Voluntário</b><small>Check-in e sua escala</small></div></div>' +
        '<div class="kp-nota">A inclusão e o convite são feitos na aba Equipe. Dá para fazer agora ou depois.</div>' +
        botao('equipe', 'Abrir a Equipe', 'outline', ' style="width:100%"') + rodape('Ativar meu Kids'));
    }
  }
  function final() {
    var zap = window.G2_ATEND && G2_ATEND.pode && G2_ATEND.pode();
    var card = function (acao, ic, t, d) { return '<button type="button" class="kp-card" data-kp="' + acao + '"><span class="kp-ic">' + ico(ic) + '</span><div><b>' + t + '</b><small>' + d + '</small></div></button>'; };
    por('kp-form', cabeca('Essencial concluído') + '<div class="kp-arte"><img src="kids/img/mascote.webp" alt=""><b>' + ico('certo') + '</b></div><h1>Seu Kids já funciona</h1><p>Se quiser, deixe pronto também:</p>' +
      (zap ? card('zap', 'conversa', 'WhatsApp do Kids', 'Conectar o número') : '') +
      card('criancas', 'qr', 'Convidar as famílias', 'Na aba Crianças') +
      card('checkin', 'etiqueta', 'Testar a etiqueta', 'Na impressora da recepção') +
      '<footer>' + botao('fim', 'Ir para o início', 'primary', ' data-kp-foco style="width:100%"') + '</footer>');
  }
  function avancar() { if (E.n + 1 >= E.passos.length) return final(); E.n++; passo(); }

  function erro(t) { var e = $('kp-erro'); if (e) e.textContent = t; }
  function ocupado(sim) { Array.prototype.forEach.call(raiz().querySelectorAll('button[data-kp]'), function (b) { b.disabled = sim; }); }
  function gravar(promessa) { erro(''); ocupado(true); return promessa.catch(function (e) { ocupado(false); erro(msg(e)); throw e; }); }

  function proximasDatas(dia, hora, quantas) {
    var d = new Date(), r = [], h = hora.split(':');
    d.setDate(d.getDate() + ((dia - d.getDay() + 7) % 7));
    var hoje = new Date(); if (d.toDateString() === hoje.toDateString() && (hoje.getHours() * 60 + hoje.getMinutes()) > (+h[0] * 60 + +h[1])) d.setDate(d.getDate() + 7);
    for (var i = 0; i < quantas; i++) {
      r.push(d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2));
      d.setDate(d.getDate() + 7);
    }
    return r;
  }
  function salvar() {
    var id = E.passos[E.n], m = E.min;
    if (id === 'politica') {
      if (E.publicada) return avancar();
      if (!E.modelo) return erro('O modelo não carregou. Verifique a conexão e tente de novo.');
      if (!$('kp-li').checked) return erro('Marque que você leu para publicar.');
      return gravar(rpc('v39_privacy_policy_publish', { p_version: '1', p_text: E.modelo })).then(function () { E.publicada = true; avancar(); }, function () {});
    }
    if (id === 'salas') {
      if (!E.salas.some(function (r) { return r.status === 'active'; })) return erro('Cadastre ao menos uma sala.');
      return avancar();
    }
    if (id === 'culto') {
      if (E.temCulto) return avancar();
      var nome = $('kp-cn').value.trim(), hora = $('kp-ch').value;
      if (!nome || !hora) return erro('Informe o nome e o horário.');
      var datas = proximasDatas(+$('kp-cd').value, hora, $('kp-rep').checked ? 8 : 1), feitas = 0;
      return gravar(datas.reduce(function (p, data) {
        return p.then(function () { return rpc('v39_min_event_save', { p: { ministerioId: m.id, nome: nome, data: data, inicio: hora, status: 'planned' } }); }).then(function () { feitas++; });
      }, Promise.resolve())).then(function () { E.temCulto = true; avancar(); }, function () {
        if (feitas) { E.temCulto = true; erro(feitas + ' de ' + datas.length + ' datas criadas. Toque de novo para seguir e complete na Agenda.'); }
      });
    }
    avancar();
  }
  function novaSala() {
    var nome = $('kp-sn').value.trim(), min = $('kp-smin').value, max = $('kp-smax').value;
    if (!nome || max === '') return erro('Informe o nome e a idade máxima.');
    var p = { ministerioId: E.min.id, nome: nome, unidade: 'anos', idadeMin: min || 0, idadeMax: max, ordem: (E.salas.length + 1) * 10 };
    gravar(rpc('v39_kids_room_save', { p: p }).then(function () { return rpc('v39_kids_rooms', { p_ministry_id: E.min.id }); }))
      .then(function (l) { E.salas = l || []; passo(); }, function () {});
  }
  function sair(aba) { var m = E.min; marcarVisto(E.tipo); fechar(); if (aba && M()) M().abrir(m.id, aba); }
  function clicar(ev) {
    var b = ev.target.closest && ev.target.closest('[data-kp]'); if (!b || !E) return;
    var a = b.getAttribute('data-kp');
    if (a === 'comecar') { if (E.vaiSlides) return slide(); return passo(); }
    if (a === 'prox' || a === 'pular') {
      var lista = E.tipo === 'vol' ? VOL : BOAS;
      if (a === 'prox' && E.i < lista.length - 1) { E.i++; return slide(); }
      if (E.tipo === 'vol') return sair();
      marcarVisto('boas'); return passo();
    }
    if (a === 'voltar') { E.n--; return passo(); }
    if (a === 'depois') { if (E.tipo === 'vol') marcarVisto('vol'); return fechar(); }
    if (a === 'salvar') return salvar();
    if (a === 'sala') return novaSala();
    if (a === 'equipe') return sair('equipe');
    if (a === 'criancas') return sair('criancas');
    if (a === 'checkin') return sair('sala');
    if (a === 'zap') { marcarVisto(E.tipo); fechar(); return G().irAba && G().irAba('atendimento'); }
    if (a === 'fim') return sair('inicio');
  }

  /* ───────── quando abrir ───────── */
  function iniciarLider(m) {
    Promise.all([
      rpc('v39_privacy_policy_current'),
      rpc('v39_min_events', { p_ministry_id: m.id, p_de: null, p_ate: null }),
      rpc('v39_kids_rooms', { p_ministry_id: m.id })
    ]).then(function (r) {
      var temPolitica = !!(r[0] && r[0].versao), temCulto = (r[1] || []).length > 0;
      if (temPolitica && temCulto) return;   // já configurado: nada aparece
      var passos = [];
      // publicar a política é só de quem tem privacy.manage (master)
      var u = cfg().usuario || {}, podePol = u.papel === 'master' || u.perfil === 'master' || (u.permissoes || []).indexOf('privacy.manage') >= 0;
      if (!temPolitica && podePol) passos.push('politica');
      passos.push('salas');
      if (!temCulto) passos.push('culto');
      passos.push('equipe');
      if (temCulto && passos.indexOf('politica') < 0) return;
      E = { tipo: 'setup', min: m, passos: passos, n: 0, i: 0, salas: r[2] || [], temCulto: temCulto, modelo: '', vaiSlides: !visto('boas') };
      if (passos[0] === 'politica') {
        fetch('./politica_modelo_v1.txt?v=CONFIG-1b', { cache: 'no-cache' }).then(function (x) { if (!x.ok) throw new Error(x.status); return x.text(); })
          .then(function (t) { if (E) E.modelo = t; }).catch(function (e) { console.warn('[2Gather Kids] modelo da política', e); });
      }
      capa(E.vaiSlides ? 'Que bom ter você aqui' : 'Vamos montar o seu Kids', E.vaiSlides ? 'Em poucos minutos o seu Kids fica pronto para receber as crianças.' : 'Faltam poucos passos. Dá para parar e continuar depois.');
    }).catch(function (e) { console.warn('[2Gather Kids] primeiro acesso', e); });
  }
  function iniciarVoluntario(m) {
    if (visto('vol')) return;
    E = { tipo: 'vol', min: m, i: 0, vaiSlides: true };
    capa('Que bom ter você na equipe', 'Em 1 minuto você aprende a receber e entregar as crianças.');
  }

  var tentativas = 0;
  var relogio = setInterval(function () {
    var c = cfg(), app = $('s-app');
    if (!c.token || !c.usuario || !app || app.classList.contains('hide')) return;
    if (c.token !== 'supabase-v39') return clearInterval(relogio);
    var ab = $('kids-abertura'); if (ab && ab.classList.contains('on')) return;
    var mm = M(), S = mm && mm._s, el = $('g2min');
    if (!S || !el || !S.atual || !U()) { if (++tentativas > 120) clearInterval(relogio); return; }
    var m = (S.lista || []).filter(function (x) { return x.id === S.atual && x.tipo === 'kids'; })[0];
    if (!m || S.aba !== 'inicio') return;
    clearInterval(relogio);
    if (m.meuPapel === 'admin' || m.meuPapel === 'leader') iniciarLider(m); else if (m.meuPapel) iniciarVoluntario(m);
  }, 500);
})();
