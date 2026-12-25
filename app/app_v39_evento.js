/* 2Gather — EVT-1: telas do evento que faltavam (mockup aprovado).
   Detalhes (horário e equipe, minha agenda, histórico, comentários), Salas do Kids (orientações),
   Local (onde, sobre a atividade, mapa) e cadastro de locais do ministério.
   Dados: v39_min_event_extra (mesmo cache do repertório), v39_min_event_comment, v39_min_event_info_set,
   v39_min_location_note_set, v39_kids_room_guidance_set e v39_min_locations (MIN_SALAS_1). */
(function () {
  'use strict';
  var VERSAO = 'EVT-5';   // EVT-5: cores prontas para tocar
  var S = { m: null, e: null, pend: [], loc: {}, locCarga: {}, aba: 'active', q: '', salvando: false };
  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function msg(e) { return U().traduz ? U().traduz(e) : (e && e.message) || 'Erro'; }
  function quando(iso) { var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' }) + ' ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function hora(iso) { var d = new Date(iso); return iso && !isNaN(d) ? d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) : ''; }
  function texto(t) { return esc(t).replace(/\r?\n/g, '<br>'); }
  function aberto(e) { return e.status !== 'completed' && e.status !== 'cancelled' && !e.travado; }

  var IC = {
    time: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    cal: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
    hist: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5M12 8v5l3 2"/>',
    cor: '<circle cx="12" cy="12" r="9"/><circle cx="8" cy="10" r="1"/><circle cx="12" cy="8" r="1"/><circle cx="16" cy="10" r="1"/>',
    chat: '<path d="M21 12a8 8 0 0 1-11.7 7L3 21l2-6.3A8 8 0 1 1 21 12z"/>'
  };
  function icone(n) { return '<span class="evx-ic" aria-hidden="true"><svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' + IC[n] + '</svg></span>'; }
  function item(ic, titulo, sub, attrs) {
    return '<button type="button" class="evx-item" ' + attrs + '>' + icone(ic) + '<span class="info"><b>' + titulo + '</b><span class="sb">' + sub + '</span></span><span aria-hidden="true">›</span></button>';
  }
  function guardar(m, e) { S.m = m; S.e = e; estilos(); }
  function dados(m, e) { guardar(m, e); return window.G2_REP ? G2_REP.dados(m, e) : null; }

  /* ───────── Detalhes ───────── */
  function detalhes(m, e, rs) {
    var d = dados(m, e), n = d && !d.erro ? (d.comentarios || []).length : 0;
    var eq = rs && rs.total ? rs.confirmados + ' de ' + rs.total + ' confirmados' : 'Ninguém escalado ainda';
    var h = '<div class="g-card evx-lista">' +
      item('time', 'Horário e equipe', esc(hora(e.inicio)) + (e.fim ? ' às ' + esc(hora(e.fim)) : '') + ' · ' + eq, 'data-m="abaEv" data-v="e"') +
      item('cal', 'Minha agenda', 'Adicionar ao calendário do celular', 'data-m="agendaCel" data-v="' + esc(e.id) + '"');
    if (d && !d.erro) h += item('hist', 'Histórico de alterações', 'Quem mudou o quê', 'data-evx="historico"') +
      item('chat', 'Comentários', n ? n + (n === 1 ? ' recado' : ' recados') : 'Recados da equipe', 'data-evx="comentarios"');
    var info = (d && !d.erro && d.info) || {}, cores = info.cores || [];
    if (d && !d.erro && (cores.length || info.paleta || (d.podeEditar && aberto(e)))) h += item('cor', 'Paleta de cores', (info.paleta ? esc(info.paleta) + ' ' : '') + (cores.length ? bolinhas(cores) : info.paleta ? '' : 'Definir as cores da roupa'), 'data-evx="paleta"');
    return h + '</div>';
  }
  /* as cores são escolhidas pela igreja: vêm do banco, não do tema */
  function corOk(c) { return /^#[0-9A-Fa-f]{6}$/.test(c); }
  function bolinhas(cores) { return '<span class="evx-cores">' + cores.filter(corOk).map(function (c) { return '<i style="background:' + c + '" title="' + c + '"></i>'; }).join('') + '</span>'; }
  function paleta() {
    fresco(function (d) {
      var info = d.info || {}, cores = (info.cores || []).filter(corOk), pode = d.podeEditar && aberto(S.e);
      if (!pode) return U().modal('<h2 class="g-h2">Paleta de cores</h2>' + (info.paleta ? '<div class="nm">' + esc(info.paleta) + '</div>' : '') + bolinhas(cores) + fechar());
      S.cores = cores.slice();
      if (S.m.tipo !== 'kids') {   // PALETA-2: cores prontas para tocar (antes o "+ Cor" nascia cinza e era salvo assim)
        U().modal('<h2 class="g-h2">Paleta de cores</h2><div class="sb">Toque em até 5 cores.</div><div class="evx-grid" id="evx-grid"></div>' +
          '<label for="evx-outra">Outra cor</label><div class="evx-lado" style="justify-content:flex-start"><input type="color" id="evx-outra" value="#2F6BD8"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-evx="outraCor">Adicionar</button></div>' +   // ds-exception: cor inicial do seletor da igreja
          '<label>Escolhidas</label><div id="evx-pal-l"></div><label for="evx-pal">Nome (opcional)</label><input id="evx-pal" maxlength="80" placeholder="Ex.: tons terrosos" value="' + esc(info.paleta) + '"><div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarPaleta">Salvar</button>' + fechar());
        return pintarCores();
      }
      U().modal('<h2 class="g-h2">Paleta de cores</h2><label>Nome (opcional)</label><input id="evx-pal" maxlength="80" placeholder="Ex.: tons terrosos" value="' + esc(info.paleta) + '"><label>Cores (até 5)</label><div id="evx-pal-l"></div>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-evx="maisCor">+ Cor</button><div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarPaleta">Salvar</button>' + fechar());
      pintarCores();
    });
  }
  var PRONTAS = [['Preto', '#111111'], ['Branco', '#FFFFFF'], ['Cinza', '#808080'], ['Marinho', '#1B2A5B'], ['Azul', '#2F6BD8'], ['Roxo', '#6B3FA0'], ['Lilás', '#9B72CF'], ['Vinho', '#8E1F2F'],   // ds-exception: cores de roupa
    ['Vermelho', '#D33A2C'], ['Laranja', '#F08A2E'], ['Amarelo', '#E8C23A'], ['Verde', '#2E7D4F'], ['Oliva', '#5C6B3A'], ['Marrom', '#8C5A3C'], ['Bege', '#C9A27E'], ['Rosa', '#E88FB0']];   // ds-exception: cores de roupa
  function posCor(c) { return S.cores.map(function (x) { return x.toUpperCase(); }).indexOf(String(c).toUpperCase()); }
  function porCor(c) { if (posCor(c) >= 0) return; if (S.cores.length >= 5) return U().toast('São até 5 cores.', true); S.cores.push(c); }
  function corTocar(c) { lerCores(); var i = posCor(c); if (i >= 0) S.cores.splice(i, 1); else porCor(c); pintarCores(); }
  function outraCor() { lerCores(); porCor($('evx-outra').value); pintarCores(); }
  function pintarCores() {
    var box = $('evx-pal-l'); if (!box) return;
    var g = $('evx-grid');
    if (g) g.innerHTML = PRONTAS.map(function (p) { var on = posCor(p[1]) >= 0; return '<button type="button" class="evx-sw' + (on ? ' on' : '') + '" aria-pressed="' + on + '" data-evx="corTocar" data-v="' + p[1] + '"><i style="background:' + p[1] + '"></i>' + p[0] + '</button>'; }).join('');
    box.innerHTML = S.cores.map(function (c, i) { return '<div class="evx-reg evx-lado"><input type="color" class="evx-cor" data-i="' + i + '" value="' + c + '" aria-label="Cor ' + (i + 1) + '"><button type="button" class="evx-link" data-evx="tirarCor" data-v="' + i + '">Tirar</button></div>'; }).join('');
  }
  function lerCores() { Array.prototype.forEach.call(document.querySelectorAll('.evx-cor'), function (el) { S.cores[Number(el.getAttribute('data-i'))] = el.value; }); }
  function maisCor() { lerCores(); if (S.cores.length >= 5) return U().toast('São até 5 cores.', true); S.cores.push('#808080'); pintarCores(); } // ds-exception: cor inicial do seletor da igreja
  function tirarCor(i) { lerCores(); S.cores.splice(Number(i), 1); pintarCores(); }
  function salvarPaleta() {
    lerCores();
    gravar('v39_min_event_info_set', { ministerioId: S.m.id, eventoId: S.e.id, paleta: $('evx-pal').value.trim(), cores: S.cores }, 'Paleta salva.',
      function () { var depois = S.depois; S.depois = null; U().fecharModal(); G2_REP.esquecer(S.e.id); U().pintar(); if (depois) depois(); });
  }

  /* lê de novo antes de abrir: outra pessoa pode ter escrito */
  function fresco(f) {
    var m = S.m, e = S.e;
    U().rpc('v39_min_event_extra', { p_ministry_id: m.id, p_event_id: e.id })
      .then(function (r) { G2_REP.guardar(e.id, r); f(r || {}); U().pintar(); })
      .catch(function (x) { U().toast(msg(x), true); });
  }
  function fechar() { return '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>'; }
  function historico() {
    fresco(function (d) {
      var l = d.historico || [];
      U().modal('<h2 class="g-h2">Histórico de alterações</h2>' + (l.length ? l.map(function (x) {
        return '<div class="evx-reg"><div><b>' + esc(x.por || 'Sistema') + '</b> ' + esc(x.acao) + (x.detalhe ? ': ' + esc(x.detalhe) : '') + '</div><div class="sb">' + esc(quando(x.em)) + '</div></div>';
      }).join('') : '<div class="g-empty">Nenhuma alteração registrada.</div>') + fechar());
    });
  }
  function telaComentarios(d) {
    var l = d.comentarios || [];
    U().modal('<h2 class="g-h2">Comentários</h2>' + (l.length ? l.map(function (c) {
      return '<div class="evx-reg"><div><b>' + esc(c.nome) + '</b> <span class="sb">' + esc(quando(c.em)) + '</span></div><div>' + texto(c.texto) + '</div>' +
        (c.meu || d.podeEditar ? '<button type="button" class="evx-link" data-evx="apagar" data-v="' + esc(c.id) + '">Remover</button>' : '') + '</div>';
    }).join('') : '<div class="g-empty">Nenhum recado ainda.</div>') +
      (S.e.status === 'cancelled' ? '' : '<label>Novo recado</label><textarea id="evx-com" rows="3" maxlength="1000"></textarea><div class="gap"></div><button class="g-btn g-btn--primary" data-evx="comentar">Enviar</button>') + fechar());
  }
  function comentarios() { fresco(telaComentarios); }
  function gravar(nome, p, ok, depois) {
    if (S.salvando) return; S.salvando = true;
    U().rpc(nome, { p: p }).then(function () { if (ok) U().toast(ok); depois(); })
      .catch(function (x) { U().toast(msg(x), true); }).then(function () { S.salvando = false; });
  }
  function comentar() {
    var t = $('evx-com').value.trim(); if (!t) return U().toast('Escreva o recado.', true);
    gravar('v39_min_event_comment', { ministerioId: S.m.id, eventoId: S.e.id, texto: t }, 'Recado enviado.', comentarios);
  }
  function apagar(id) {
    if (!window.__gc.gPerguntar('Remover recado?', 'Remover este recado?', 'Remover', function () { apagar(id); })) return;
    gravar('v39_min_event_comment', { ministerioId: S.m.id, eventoId: S.e.id, removerId: id }, 'Recado removido.', comentarios);
  }

  /* ───────── Escala: lembrar quem não respondeu (abre o WhatsApp de cada pessoa) ───────── */
  function botaoLembrar(m, e, rs) {
    guardar(m, e);
    var vistos = {};
    S.pend = ((rs && rs.escalados) || []).filter(function (q) { if (q.resposta !== 'pending' || q.rascunho || vistos[q.pessoaId]) return false; vistos[q.pessoaId] = 1; return true; });
    return S.pend.length && aberto(e) ? '<div class="gap"></div><button type="button" class="g-btn g-btn--outline" style="width:100%" data-evx="lembrar">Lembrar quem não respondeu (' + S.pend.length + ')</button>' : '';
  }
  function lembrar() {
    var d = new Date(S.e.inicio), dia = d.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
    U().modal('<h2 class="g-h2">Lembrar quem não respondeu</h2><button type="button" class="g-btn g-btn--primary" style="width:100%" data-evx="lembrarTodos">Enviar lembrete a todos pelo 2Gather (' + S.pend.length + ')</button><div class="sb" style="margin:8px 0">Ou chame um por um:</div>' + S.pend.map(function (q) {
      var tel = U().telefone ? U().telefone(q.pessoaId) : '';
      if (tel && tel.length <= 11) tel = '55' + tel;
      var t = 'Oi, ' + String(q.nome).split(' ')[0] + '! Você está na escala de ' + S.e.nome + ' (' + dia + ' ' + hora(S.e.inicio) + '). Pode confirmar no 2Gather?';
      return '<div class="evx-reg evx-lado"><b>' + esc(q.nome) + '</b>' + (tel ? '<a class="g-btn g-btn--outline g-btn--sm" target="_blank" rel="noopener noreferrer" href="https://wa.me/' + esc(tel) + '?text=' + encodeURIComponent(t) + '">WhatsApp</a>' : '<span class="sb">sem WhatsApp cadastrado</span>') + '</div>';
    }).join('') + fechar());
  }

  function lembrarTodos() {
    if (S.salvando) return; S.salvando = true;
    U().rpc('v39_min_event_remind', { p: { ministerioId: S.m.id, eventoId: S.e.id } }).then(function (r) {
      r = r || {}; U().fecharModal();
      U().toast('Lembrete enviado a ' + (r.avisados || 0) + '.' + (r.jaAvisados ? ' ' + r.jaAvisados + ' já tinham recebido há pouco.' : '') + (r.semApp ? ' ' + r.semApp + ' sem acesso ao app.' : ''));
    }).catch(function (x) { U().toast(msg(x), true); }).then(function () { S.salvando = false; });
  }

  /* ───────── Kids: Salas do culto ───────── */
  function idades(r) { return r.idadeMax == null ? '' : r.idadeMin + ' a ' + r.idadeMax + (r.unidade === 'meses' ? ' meses' : ' anos'); }
  function salas(m, e, rs) {
    var d = dados(m, e);
    if (!d) return '<div class="g-card"><div class="g-empty">Carregando as salas…</div></div>';
    if (d.erro) return '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>';
    var l = d.salas || [], esc_ = (rs && rs.escalados) || [], aviso = d.info && d.info.orientacoes;
    var h = aviso ? '<div class="g-card"><div class="g-eyebrow">Aviso deste culto</div>' + texto(aviso) + '</div>' : '';
    h += l.length ? l.map(function (r) {
      var equipe = esc_.filter(function (q) { return q.sala === r.nome; }).map(function (q) { return (q.funcao ? esc(q.funcao) + ': ' : '') + esc(q.nome); }).join(' · ');
      return '<div class="g-card"><div class="nm">' + esc(r.nome) + (idades(r) ? ' · ' + esc(idades(r)) : '') + '</div><div class="sb">' + (equipe || 'Sem professor escalado') + '</div>' +
        '<div class="evx-ori"><b>Orientações da sala</b>' + (r.doCulto ? '<p style="margin:0 0 4px">' + texto(r.doCulto) + '</p>' : '') + (r.orientacoes ? texto(r.orientacoes) : r.doCulto ? '' : '<span class="sb">Sem orientações cadastradas.</span>') + '</div></div>';
    }).join('') : '<div class="g-card"><div class="g-empty">Salas ainda não montadas.</div></div>';
    if (d.podeEditar) h += '<button type="button" class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" data-evx="editarSalas">Editar orientações</button>';
    return h;
  }
  function editarSalas() {
    fresco(function (d) {
      var ev = aberto(S.e);
      U().modal('<h2 class="g-h2">Orientações</h2>' +
        (ev && d.info && d.info.orientacoes ? '<label>Aviso deste culto para todas as salas</label><textarea id="evx-aviso" rows="3" maxlength="2000">' + esc(d.info && d.info.orientacoes) + '</textarea>' : '') +
        (d.salas || []).map(function (r) {
          return '<div class="evx-reg"><b>' + esc(r.nome) + '</b>' +
            (ev && r.salaEventoId ? '<label>Só neste culto (lição, lanche…)</label><textarea class="evx-culto" rows="3" maxlength="2000" data-sala="' + esc(r.salaEventoId) + '" data-antes="' + esc(r.doCulto) + '">' + esc(r.doCulto) + '</textarea>' : '') +
            (r.salaId ? '<label>Em todos os cultos</label><textarea class="evx-sala" rows="2" maxlength="2000" data-sala="' + esc(r.salaId) + '" data-antes="' + esc(r.orientacoes) + '">' + esc(r.orientacoes) + '</textarea>' : '') + '</div>';
        }).join('') +
        '<div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarSalas">Salvar</button>' + fechar());
      S.antes = (d.info && d.info.orientacoes) || '';
    });
  }
  function salvarSalas() {
    if (S.salvando) return; S.salvando = true;
    var passos = [], av = $('evx-aviso');
    if (av && av.value.trim() !== S.antes) passos.push(['v39_min_event_info_set', { ministerioId: S.m.id, eventoId: S.e.id, orientacoes: av.value.trim() }]);
    Array.prototype.forEach.call(document.querySelectorAll('.evx-sala'), function (t) {
      if (t.value.trim() !== t.getAttribute('data-antes')) passos.push(['v39_kids_room_guidance_set', { salaId: t.getAttribute('data-sala'), orientacoes: t.value.trim() }]);
    });
    Array.prototype.forEach.call(document.querySelectorAll('.evx-culto'), function (t) {
      if (t.value.trim() !== t.getAttribute('data-antes')) passos.push(['v39_kids_event_room_guidance_set', { ministerioId: S.m.id, eventoId: S.e.id, salaEventoId: t.getAttribute('data-sala'), orientacoes: t.value.trim() }]);
    });
    passos.reduce(function (p, x) { return p.then(function () { return U().rpc(x[0], { p: x[1] }); }); }, Promise.resolve())
      .then(function () { U().fecharModal(); U().toast('Orientações salvas.'); }).catch(function (x) { U().toast(msg(x), true); })
      .then(function () { S.salvando = false; G2_REP.esquecer(S.e.id); U().pintar(); });
  }

  /* ───────── Demais ministérios: Local ───────── */
  function mapa(nome) {
    var g = window.__gc || {}, c = {}; try { c = (g.cfg && g.cfg()) || {}; } catch (x) { c = {}; }
    return 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent([nome, c.endereco].filter(Boolean).join(', '));
  }
  function local(m, e) {
    var d = dados(m, e), info = (d && !d.erro && d.info) || {}, loc = d && !d.erro ? d.local : null, nome = (loc && loc.nome) || e.local;
    var pts = (d && !d.erro && d.pontos) || [], onde = [nome].concat(pts.map(function (p) { return p.nome; })).filter(Boolean).join(' · ');
    var h = '<div class="g-card"><div class="g-eyebrow">Onde</div>' + (onde ? '<div class="nm">' + esc(onde) + '</div>' : '<div class="g-empty">Local ainda não informado.</div>') +
      (info.chegada ? '<div class="sb">' + esc(info.chegada) + '</div>' : '') +
      (window.G2_LOC ? '<div style="margin-top:8px">' + G2_LOC.seloAprovacao(e) + '</div>' : '') + '</div>';
    if (!d) return h + '<div class="g-card"><div class="g-empty">Carregando as orientações…</div></div>';
    if (d.erro) return h + '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div>';
    var sobre = [info.orientacoes].concat(pts.map(function (p) { return p.orientacoes ? p.nome + ': ' + p.orientacoes : ''; }), [loc && loc.orientacoes]).filter(Boolean);
    h += '<div class="g-card"><div class="g-eyebrow">Sobre a atividade</div>' + (sobre.length ? sobre.map(function (t) { return '<p style="margin:4px 0">' + texto(t) + '</p>'; }).join('') : '<div class="sb">Sem orientações ainda.</div>') + '</div>';
    if (nome || (pts[0] && pts[0].localNome)) h += '<a class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" target="_blank" rel="noopener noreferrer" href="' + esc(mapa(nome || pts[0].localNome)) + '">Abrir no mapa</a>';
    if (d.podeEditar && aberto(e)) h += '<button type="button" class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" data-evx="editarLocal">Editar local e orientações</button>';
    return h;
  }
  function editarLocal() {
    U().rpc('v39_min_locations', { p_ministry_id: S.m.id }).then(function (l) {
      fresco(function (d) {
        var info = d.info || {}, loc = d.local, marc = (d.pontos || []).map(function (p) { return p.id; });
        var ativos = ((l && l.pontos) || []).filter(function (p) { return p.status === 'active'; });
        S.antes = { chegada: info.chegada || '', ori: info.orientacoes || '', nota: (loc && loc.orientacoes) || '', loc: loc && loc.id, pts: marc.slice().sort().join() };
        U().modal('<h2 class="g-h2">Local e orientações</h2><div class="sb">' + esc((loc && loc.nome) || S.e.local || 'Sem local da igreja') + '</div>' +
          '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-m="ajustarEv" data-v="' + esc(S.e.id) + '">Trocar o local da igreja</button>' +
          '<label>Onde a equipe atua</label>' + (ativos.length ? '<div class="mn-chips" id="evx-pts">' + ativos.map(function (p) {
            var on = marc.indexOf(p.id) >= 0;
            return '<button type="button" data-evx="ponto" data-v="' + esc(p.id) + '" class="' + (on ? 'on' : '') + '" aria-pressed="' + on + '">' + esc(p.nome) + '</button>'; }).join('') + '</div>'
            : '<div class="sb">Nenhum local do ministério ainda. Cadastre em Mais, Locais.</div>') +
          '<label>Chegada (só neste evento)</label><input id="evx-cheg" maxlength="200" placeholder="Ex.: chegar 30 minutos antes" value="' + esc(S.antes.chegada) + '">' +
          '<label>Sobre a atividade (só neste evento)</label><textarea id="evx-ori" rows="3" maxlength="2000">' + esc(S.antes.ori) + '</textarea>' +
          (loc ? '<label>Orientações do local da igreja (todos os eventos)</label><textarea id="evx-nota" rows="3" maxlength="2000">' + esc(S.antes.nota) + '</textarea>' : '') +
          '<div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarLocal">Salvar</button>' + fechar());
      });
    }).catch(function (x) { U().toast(msg(x), true); });
  }
  function marcarPonto(id) { var b = document.querySelector('#evx-pts [data-v="' + id + '"]'); if (b) b.setAttribute('aria-pressed', b.classList.toggle('on')); }
  function salvarLocal() {
    if (S.salvando) return; S.salvando = true;
    var a = S.antes, c = $('evx-cheg').value.trim(), o = $('evx-ori').value.trim(), n = $('evx-nota'), p = Promise.resolve();
    var pts = Array.prototype.map.call(document.querySelectorAll('#evx-pts .on'), function (b) { return b.getAttribute('data-v'); });
    var envio = { ministerioId: S.m.id, eventoId: S.e.id, chegada: c, orientacoes: o };
    var mudouPts = !!$('evx-pts') && pts.slice().sort().join() !== a.pts;
    if (mudouPts) envio.pontos = pts;
    if (c !== a.chegada || o !== a.ori || mudouPts) p = U().rpc('v39_min_event_info_set', { p: envio });
    if (n && n.value.trim() !== a.nota) p = p.then(function () { return U().rpc('v39_min_location_note_set', { p: { ministerioId: S.m.id, localId: a.loc, orientacoes: n.value.trim() } }); });
    p.then(function () { U().fecharModal(); U().toast('Salvo.'); delete S.loc[S.m.id]; }).catch(function (x) { U().toast(msg(x), true); })
      .then(function () { S.salvando = false; G2_REP.esquecer(S.e.id); U().pintar(); });
  }

  /* ───────── cadastro de locais do ministério ───────── */
  function carregarLocais(mid) {
    if (S.locCarga[mid]) return; S.locCarga[mid] = true;
    if (window.G2_LOC && G2_LOC.carregar) G2_LOC.carregar().then(function () { U().pintar(); });   // para saber se pode cadastrar local
    U().rpc('v39_min_locations', { p_ministry_id: mid }).then(function (r) { S.loc[mid] = r || { locais: [] }; })
      .catch(function (x) { S.loc[mid] = { erro: msg(x), locais: [] }; }).then(function () { S.locCarga[mid] = false; U().pintar(); });
  }
  function filtrar() {
    var q = S.q.toLowerCase();
    Array.prototype.forEach.call(document.querySelectorAll('.evx-item[data-nome]'), function (el) { el.hidden = el.getAttribute('data-nome').indexOf(q) < 0; });
  }
  function linhaLocal(acao, l, sub) {
    return '<button type="button" class="evx-item" data-evx="' + acao + '" data-v="' + esc(l.id) + '" data-nome="' + esc(String(l.nome).toLowerCase()) + '"><span class="info"><b>' + esc(l.nome) + '</b><span class="sb">' + sub + '</span></span><span aria-hidden="true">›</span></button>';
  }
  function resumoTexto(t) { return t ? esc(String(t).split('\n')[0].slice(0, 80)) : 'Orientações e materiais'; }
  function locais(m) {
    S.m = m; estilos();
    var d = S.loc[m.id];
    if (!d) { carregarLocais(m.id); return '<div class="g-card"><div class="g-empty">Carregando os locais…</div></div>'; }
    if (d.erro) return '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div><button class="g-btn g-btn--outline" data-evx="recarregarLocais">Tentar de novo</button>';
    var pts = d.pontos || [];
    var ativos = pts.filter(function (l) { return l.status === 'active'; }), inat = pts.filter(function (l) { return l.status !== 'active'; });
    var chip = function (v, t) { return '<button type="button" data-evx="abaLoc" data-v="' + v + '" class="' + (S.aba === v ? 'on' : '') + '">' + t + '</button>'; };
    var lista = S.aba === 'active' ? ativos : inat;
    var h = '<input type="search" class="evx-busca" id="evx-busca" placeholder="Nome do local" aria-label="Buscar local" value="' + esc(S.q) + '">' +
      '<div class="mn-chips">' + chip('active', 'Locais ' + ativos.length) + chip('inactive', 'Inativos ' + inat.length) + '</div>';
    h += lista.length ? '<div class="g-card evx-lista">' + lista.map(function (l) {
      return linhaLocal('verPonto', l, (l.pessoas ? l.pessoas + (l.pessoas > 1 ? ' pessoas · ' : ' pessoa · ') : '') + (l.localNome ? esc(l.localNome) + ' · ' : '') + resumoTexto(l.orientacoes));
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">' + (S.aba === 'active' ? 'Nenhum local do ministério ainda.' : 'Nenhum local inativo.') + '</div></div>';
    if (d.podeEditar) h += '<button type="button" class="g-btn g-btn--primary" style="width:100%" data-evx="novoLocal">+ Cadastrar local</button>';
    var igreja = d.locais.filter(function (l) { return l.status === 'active'; });
    if (igreja.length) h += '<div class="g-eyebrow" style="margin-top:16px">Locais da igreja</div><div class="g-card evx-lista">' + igreja.map(function (l) { return linhaLocal('verLocal', l, resumoTexto(l.orientacoes)); }).join('') + '</div>';
    if (S.q) setTimeout(filtrar, 0);
    return h;
  }
  function formPonto(l) {
    l = l || {};
    var d = S.loc[S.m.id], igreja = d.locais.filter(function (x) { return x.status === 'active' || x.id === l.localId; });
    S.ponto = l;
    U().modal('<h2 class="g-h2">' + (l.id ? 'Editar local' : 'Novo local') + '</h2><label>Nome *</label><input id="evx-p-nome" maxlength="80" placeholder="Ex.: mesa de transmissão" value="' + esc(l.nome) + '">' +
      '<label>Fica em (local da igreja, opcional)</label><select id="evx-p-loc"><option value="">Não informado</option>' + igreja.map(function (x) { return '<option value="' + esc(x.id) + '"' + (x.id === l.localId ? ' selected' : '') + '>' + esc(x.nome) + '</option>'; }).join('') + '</select>' +
      '<label for="evx-p-qtd">Quantas pessoas são necessárias</label><input id="evx-p-qtd" type="number" min="1" max="50" inputmode="numeric" value="' + esc(l.pessoas || 1) + '">' +
      '<label>Orientações e materiais</label><textarea id="evx-p-ori" rows="4" maxlength="2000">' + esc(l.orientacoes) + '</textarea>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarPonto">Salvar</button>' +
      (l.id ? '<div class="gap"></div><button class="g-btn g-btn--outline" data-evx="situacaoPonto">' + (l.status === 'inactive' ? 'Reativar local' : 'Inativar local') + '</button>' : '') + fechar());
  }
  function novoLocal() { formPonto(null); }
  function verPonto(id) {
    var d = S.loc[S.m.id], l = (d.pontos || []).filter(function (x) { return x.id === id; })[0]; if (!l) return;
    if (d.podeEditar) return formPonto(l);
    U().modal('<h2 class="g-h2">' + esc(l.nome) + '</h2>' + (l.localNome ? '<div class="sb">' + esc(l.localNome) + '</div>' : '') +
      '<div class="evx-ori"><b>Orientações e materiais</b>' + (l.orientacoes ? texto(l.orientacoes) : '<span class="sb">Sem orientações ainda.</span>') + '</div>' + fechar());
  }
  function gravarPonto(p, ok) {
    var mid = S.m.id;
    gravar('v39_min_spot_save', p, ok, function () { U().fecharModal(); delete S.loc[mid]; carregarLocais(mid); });
  }
  function dadosPonto() { return { ministerioId: S.m.id, id: S.ponto.id || null, nome: $('evx-p-nome').value.trim(), localId: $('evx-p-loc').value || null, orientacoes: $('evx-p-ori').value.trim(), pessoas: $('evx-p-qtd') ? Math.max(1, Math.min(50, parseInt($('evx-p-qtd').value, 10) || 1)) : null, status: S.ponto.status || 'active' }; }
  function salvarPonto() { var p = dadosPonto(); if (!p.nome) return U().toast('Informe o nome do local.', true); gravarPonto(p, 'Local salvo.'); }
  function situacaoPonto() {
    var p = dadosPonto(); if (S.ponto.status === 'inactive') { p.status = 'active'; return gravarPonto(p, 'Local reativado.'); }
    if (!window.gPedirTexto) return U().toast('Atualize o app para inativar.', true);
    window.gPedirTexto({ titulo: 'Motivo para inativar', ok: 'Inativar' }).then(function (m) { if (m && String(m).trim()) { p.status = 'inactive'; p.motivo = String(m).trim(); gravarPonto(p, 'Local inativado.'); } });
  }
  function verLocal(id) {
    var d = S.loc[S.m.id], l = d.locais.filter(function (x) { return x.id === id; })[0]; if (!l) return;
    var h = '<h2 class="g-h2">' + esc(l.nome) + '</h2>' + (l.capacidade ? '<div class="sb">Até ' + esc(l.capacidade) + ' pessoas</div>' : '') + (l.obs ? '<div class="sb">' + texto(l.obs) + '</div>' : '');
    h += d.podeEditar ? '<label>Orientações e materiais deste ministério</label><textarea id="evx-nota" rows="5" maxlength="2000">' + esc(l.orientacoes) + '</textarea><div class="gap"></div><button class="g-btn g-btn--primary" data-evx="salvarNota" data-v="' + esc(l.id) + '">Salvar</button>'
      : '<div class="evx-ori"><b>Orientações e materiais</b>' + (l.orientacoes ? texto(l.orientacoes) : '<span class="sb">Sem orientações ainda.</span>') + '</div>';
    U().modal(h + '<div class="gap"></div><a class="g-btn g-btn--outline" style="width:100%" target="_blank" rel="noopener noreferrer" href="' + esc(mapa(l.nome)) + '">Abrir no mapa</a>' + fechar());
  }
  function salvarNota(id) {
    var mid = S.m.id;
    gravar('v39_min_location_note_set', { ministerioId: mid, localId: id, orientacoes: $('evx-nota').value.trim() }, 'Orientações salvas.',
      function () { U().fecharModal(); delete S.loc[mid]; carregarLocais(mid); });
  }

  var ACOES = {
    paleta: function () { S.depois = null; paleta(); }, maisCor: maisCor, corTocar: corTocar, outraCor: outraCor, tirarCor: tirarCor, salvarPaleta: salvarPaleta, lembrarTodos: lembrarTodos, novoLocal: novoLocal, ponto: marcarPonto, verPonto: verPonto, salvarPonto: salvarPonto, situacaoPonto: situacaoPonto,
    historico: historico, comentarios: comentarios, comentar: comentar, apagar: apagar, lembrar: lembrar,
    editarSalas: editarSalas, salvarSalas: salvarSalas, editarLocal: editarLocal, salvarLocal: salvarLocal,
    abaLoc: function (v) { S.aba = v; U().pintar(); }, verLocal: verLocal, salvarNota: salvarNota,
    recarregarLocais: function () { delete S.loc[S.m.id]; U().pintar(); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-evx]'); if (!t || !U()) return;
    var a = t.getAttribute('data-evx'); if (!ACOES[a]) return;
    ev.preventDefault(); ev.stopPropagation(); ACOES[a](t.getAttribute('data-v'));
  }, true);
  /* ao entrar em Locais, ou ir ao cadastro da igreja, a lista é lida de novo */
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-loc],[data-m="abaMin"][data-v="locais"]'); if (t) S.loc = {};
  }, true);
  document.addEventListener('input', function (ev) { if (ev.target && ev.target.id === 'evx-busca') { S.q = ev.target.value; filtrar(); } });

  function estilos() {
    if ($('evx-css')) return;
    var st = document.createElement('style'); st.id = 'evx-css';
    st.textContent = '.evx-lista{padding:4px 16px}.evx-item{display:flex;gap:12px;align-items:center;width:100%;min-height:56px;padding:10px 0;background:none;border:0;border-top:1px solid var(--g-line);color:var(--g-ink);text-align:left;font:14px var(--g-font-ui);cursor:pointer}' +
      '.evx-item:first-child{border-top:0}.evx-item[hidden]{display:none}.evx-item .info{flex:1;min-width:0}.evx-item .info span,.evx-item .info b{display:block}.evx-ic{width:44px;height:44px;flex:none;border-radius:12px;background:var(--g-cloud);display:flex;align-items:center;justify-content:center}' +
      '.evx-reg{padding:10px 0;border-top:1px solid var(--g-line);font:14px var(--g-font-ui)}.evx-lado{display:flex;justify-content:space-between;align-items:center;gap:12px}' +
      '.evx-link{background:none;border:0;padding:6px 0;font:12px var(--g-font-ui);color:var(--g-muted);text-decoration:underline;cursor:pointer}' +
      '.evx-grid{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin:12px 0}.evx-sw{display:flex;flex-direction:column;align-items:center;gap:4px;background:none;border:0;padding:0;font:600 12px var(--g-font-ui);color:var(--g-ink);cursor:pointer}.evx-sw i{display:block;width:48px;height:48px;border-radius:var(--g-r-full);border:1px solid var(--g-muted)}.evx-sw.on i{outline:3px solid var(--g-coral);outline-offset:2px}' +
      '.evx-cores{display:inline-flex;gap:4px;vertical-align:middle}.evx-cores i{width:18px;height:18px;border-radius:var(--g-r-full);border:1px solid var(--g-line)}.evx-cor{width:64px;height:44px;border:0;background:none}.evx-ori{background:var(--g-cloud);border-radius:14px;padding:10px 12px;margin-top:8px}.evx-ori b,.evx-ori span{display:block}.evx-busca{width:100%;min-height:44px;margin-bottom:8px;padding:8px 14px;border:1px solid var(--g-line);border-radius:14px;background:var(--g-surface);color:var(--g-ink);font:14px var(--g-font-ui)}';
    document.head.appendChild(st);
  }

  window.G2_EVX = { paletaDe: function (m, e, depois) { guardar(m, e); S.depois = depois; paleta(); }, versao: VERSAO, detalhes: detalhes, lembrar: botaoLembrar, salas: salas, local: local, locais: locais, limpar: function () { S.loc = {}; } };
  try { console.info('[2Gather] evento ' + VERSAO); } catch (e) { /* sem console */ }
})();
