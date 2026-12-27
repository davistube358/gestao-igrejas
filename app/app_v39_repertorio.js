/* 2Gather — REP-1: repertório do ministério de música e cadastro da música.
   Dados pelas RPCs v39_min_repertoire / v39_min_song_save / v39_min_song_set_status (ESCALA_EV_2).
   Nome, artista, álbum, capa e duração vêm da busca (Edge "musica"); BPM e tom quando a fonte tiver.
   REP-3 (MIN_SUG_1): sugestões dos participantes, tema da música, trocar e ordem no gerador.
   REP-4: tela da música (capa, tom, BPM, duração, referências e passar de música).
   REP-5 (MIN_DEST_1): funções em destaque por música.
   REP-6: visões por pasta e artista, incluir com tom e quem ministra, ouvir o evento no YouTube. */
(function () {
  'use strict';
  var VERSAO = 'REP-7';
  var S = { rep: {}, carregando: {}, q: '', ed: null, achados: [], ev: {}, evCarga: {}, sugs: {}, sugCarga: {} };
  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function msg(e) { return U().traduz ? U().traduz(e) : (e && e.message) || 'Erro'; }
  function mmss(s) { s = Number(s) || 0; return s ? Math.floor(s / 60) + ':' + ('0' + (s % 60)).slice(-2) : ''; }
  function seg(t) { var p = String(t || '').trim().split(':'); if (!p[0]) return null; return p.length > 1 ? Number(p[0]) * 60 + Number(p[1]) : Number(p[0]); }
  var LINKS = [['letra', 'Letra'], ['cifra', 'Cifra'], ['audio', 'Áudio / VS'], ['video', 'Vídeo']];

  var TIPOS = ['Louvor', 'Adoração', 'Worship'];
  var TEMAS = ['Ceia', 'Missões', 'Gratidão', 'Batismo', 'Natal', 'Páscoa'];
  var SIT = { pending: 'Aguardando', approved: 'Aprovada', rejected: 'Não aprovada' };
  function tipos(atual) { return atual && TIPOS.indexOf(atual) < 0 ? TIPOS.concat(atual) : TIPOS; }
  function carregar(mid) {
    if (S.carregando[mid]) return; S.carregando[mid] = true;
    U().rpc('v39_min_repertoire', { p_ministry_id: mid }).then(function (r) { S.rep[mid] = r || { musicas: [] }; })
      .catch(function (e) { S.rep[mid] = { erro: msg(e), musicas: [] }; })
      .then(function () { S.carregando[mid] = false; U().pintar(); });
  }
  function capa(s) {
    return '<span class="rp-capa"' + (s.capa ? ' style="background-image:url(\'' + esc(encodeURI(s.capa)) + '\')"' : '') + ' aria-hidden="true"></span>';
  }
  function abrir(acao, id, s, classe) {   // nome e capa abrem a tela da música
    return '<button type="button" class="' + classe + '" data-rp="' + acao + '" data-v="' + esc(id) + '"' + (classe === 'rp-ver' ? ' aria-label="Abrir ' + esc(s.nome) + '">' + capa(s) : '>' + esc(s.nome)) + '</button>';
  }
  function linha(s) {
    var tom = s.tomAlterado || s.tomOriginal;
    var lk = LINKS.filter(function (l) { return /^https?:\/\//i.test(s[l[0]] || ''); }).map(function (l) {
      return '<a href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer">' + l[1].split(' ')[0] + '</a>';
    }).join(' · ');
    return '<div class="rp-linha" data-tipo="' + esc(s.classificacao || '') + '" data-nome="' + esc((s.nome + ' ' + s.artista).toLowerCase()) + '" data-id="' + esc(s.id) + '">' + abrir('verRep', s.id, s, 'rp-ver') +
      '<div class="info"><div class="nm">' + abrir('verRep', s.id, s, 'rp-nm') + (s.status === 'inactive' ? ' <span class="sb">(inativa)</span>' : '') + '</div>' +
      '<div class="sb">' + esc(s.artista) + (s.classificacao ? ' · ' + esc(s.classificacao) : '') + (s.bpm ? ' · ' + s.bpm + ' BPM' : '') + (s.duracao ? ' · ' + mmss(s.duracao) : '') + (s.tema ? ' · ' + esc(s.tema) : '') + '</div>' +
      (lk ? '<div class="sb">' + lk + '</div>' : '') + '</div>' + (tom ? '<span class="rp-tom">' + esc(tom) + '</span>' : '') +
      ((S.rep[S.mid] || {}).podeEditar ? '<button class="g-btn g-btn--outline g-btn--sm" data-rp="editar" data-v="' + esc(s.id) + '">Editar</button>' : '') + '</div>';
  }
  function filtrar() {
    var q = S.q.toLowerCase();
    Array.prototype.forEach.call(document.querySelectorAll('.rp-linha[data-nome]'), function (el) { el.hidden = el.getAttribute('data-nome').indexOf(q) < 0 || !!(S.tipo && el.getAttribute('data-tipo') !== S.tipo); });
  }
  function carregarSug(mid) {
    if (S.sugCarga[mid]) return; S.sugCarga[mid] = true;
    U().rpc('v39_min_suggestions', { p_ministry_id: mid }).then(function (r) { S.sugs[mid] = r || { itens: [] }; })
      .catch(function (e) { S.sugs[mid] = { erro: msg(e), itens: [] }; })
      .then(function () { S.sugCarga[mid] = false; U().pintar(); });
  }
  function sugestao(x, decide) {
    var link = /^https?:\/\//i.test(x.link || '') ? '<a href="' + esc(x.link) + '" target="_blank" rel="noopener noreferrer">Ouvir</a>' : '';
    return '<div class="rp-linha"><div class="info"><div class="nm">' + esc(x.nome) + '</div><div class="sb">' + esc(x.artista) + (decide ? ' · sugerida por ' + esc(x.por) : '') + '</div>' +
      '<div class="sb">' + link + (x.motivo ? ' · ' + esc(x.motivo) : '') + '</div>' +
      (decide ? '<div class="rp-acoes"><button class="g-btn g-btn--primary g-btn--sm" data-rp="aprovar" data-v="' + esc(x.id) + '">Aprovar</button>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-rp="recusar" data-v="' + esc(x.id) + '">Recusar</button></div>' : '') + '</div>' +
      (decide ? '' : '<span class="g-badge g-badge--' + (x.situacao === 'approved' ? 'lavender' : 'neutral') + '">' + SIT[x.situacao] + '</span>') + '</div>';
  }
  function sugestoes(mid) {
    var d = S.sugs[mid];
    if (!d) { carregarSug(mid); return ''; }
    if (d.erro) return '<div class="g-alert g-alert--warning">Sugestões indisponíveis: ' + esc(d.erro) + '</div>';
    var lista = d.podeDecidir ? d.itens.filter(function (x) { return x.situacao === 'pending'; }) : d.itens.filter(function (x) { return x.minha; });
    var h = lista.length ? '<div class="g-card" style="padding:12px 16px 4px"><b>' + (d.podeDecidir ? 'Sugestões para avaliar (' + lista.length + ')' : 'Minhas sugestões') + '</b>' +
      lista.map(function (x) { return sugestao(x, d.podeDecidir); }).join('') + '</div>' : '';
    if (!d.podeDecidir) h = '<button class="g-btn g-btn--primary g-btn-pc" style="width:100%" data-rp="sugerirNova">+ Sugerir música</button><div class="gap"></div>' + h;
    return h;
  }
  function formSugestao() {
    U().modal('<h2 class="g-h2">Sugerir música</h2><div class="ini-sub">O líder ouve, avalia e você é avisado se ela entrar no repertório.</div>' +
      campo('rp-s-nome', 'Música *', '', 'maxlength="200"') + campo('rp-s-artista', 'Cantor ou banda *', '', 'maxlength="200"') +
      campo('rp-s-link', 'Link de vídeo ou áudio *', '', 'type="url" placeholder="https://…" maxlength="500"') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-rp="enviarSug">Enviar sugestão</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function enviarSug() {
    var p = { ministerioId: S.mid, nome: $('rp-s-nome').value.trim(), artista: $('rp-s-artista').value.trim(), link: $('rp-s-link').value.trim() };
    if (!p.nome || !p.artista || !p.link) return U().toast('Informe a música, o cantor e o link.', true);
    if (!/^https?:\/\/[^ ]+$/i.test(p.link)) return U().toast('O link precisa começar com http:// ou https://', true);
    if (S.salvando) return; S.salvando = true;
    U().rpc('v39_min_suggestion_add', { p: p }).then(function () { U().fecharModal(); U().toast('Sugestão enviada ao líder.'); delete S.sugs[S.mid]; carregarSug(S.mid); })
      .catch(function (e) { U().toast(msg(e), true); }).then(function () { S.salvando = false; });
  }
  function decidir(id, decisao, motivo) {
    var mid = S.mid; if (S.salvando) return; S.salvando = true;
    U().rpc('v39_min_suggestion_decide', { p: { id: id, decisao: decisao, motivo: motivo || null } })
      .then(function () { U().toast(decisao === 'approved' ? 'Música no repertório. Quem sugeriu foi avisado.' : 'Sugestão recusada. Quem sugeriu foi avisado.'); })
      .catch(function (e) { U().toast(msg(e), true); })
      .then(function () { S.salvando = false; delete S.sugs[mid]; delete S.rep[mid]; carregar(mid); carregarSug(mid); });
  }
  function recusar(id) {
    if (!window.gPedirTexto) return U().toast('Atualize o app para recusar.', true);
    window.gPedirTexto({ titulo: 'Motivo (quem sugeriu vê)', ok: 'Recusar' }).then(function (m) { if (m && String(m).trim()) decidir(id, 'rejected', String(m).trim().slice(0, 300)); });
  }

  /* REP-6: o repertório visto por música, pasta ou artista */
  var ROTULO = { musicas: 'Músicas', pasta: 'Pastas', artista: 'Artistas' };
  function doGrupo(lista, campo, valor) { return lista.filter(function (s) { return String(s[campo] || '').trim() === valor; }); }
  function nomes(lista, campo) {
    var n = {}; lista.forEach(function (s) { var v = String(s[campo] || '').trim(); if (v) n[v] = (n[v] || 0) + 1; });
    return Object.keys(n).sort(function (a, b) { return a.localeCompare(b, 'pt-BR'); }).map(function (k) { return [k, n[k]]; });
  }
  function abasRep(acao, lista, atual) {
    return '<div class="mn-chips">' + Object.keys(ROTULO).map(function (k) {
      return '<button type="button" data-rp="' + acao + '" data-v="' + k + '" class="' + (atual === k ? 'on' : '') + '">' + ROTULO[k] + ' ' + (k === 'musicas' ? lista.length : nomes(lista, k).length) + '</button>'; }).join('') + '</div>';
  }
  function grupos(lista, campo, acao) {
    var l = nomes(lista, campo);
    if (!l.length) return '<div class="g-card"><div class="g-empty">' + (campo === 'pasta' ? 'Nenhuma pasta ainda. Preencha o campo Pasta no cadastro da música.' : 'Nenhum artista ainda.') + '</div></div>';
    return '<div class="g-card" style="padding:4px 16px">' + l.map(function (g) {
      return '<div class="rp-linha" data-tipo="" data-nome="' + esc(g[0].toLowerCase()) + '"><div class="info"><button type="button" class="rp-nm" data-rp="' + acao + '" data-v="' + esc(g[0]) + '">' + esc(g[0]) + '</button><div class="sb">' + g[1] + (g[1] === 1 ? ' música' : ' músicas') + '</div></div><span aria-hidden="true">›</span></div>';
    }).join('') + '</div>';
  }

  function tela(m) {
    S.mid = m.id; estilos();
    var r = S.rep[m.id];
    if (!r) { carregar(m.id); return '<div class="g-card"><div class="g-empty">Carregando o repertório…</div></div>'; }
    if (r.erro) return '<div class="g-alert g-alert--danger">' + esc(r.erro) + '</div><button class="g-btn g-btn--outline" data-rp="recarregar">Tentar de novo</button>';
    var h = sugestoes(m.id) + '<input class="rp-busca" id="rp-filtro" placeholder="Título ou artista" value="' + esc(S.q) + '">';
    var vis = S.vis || 'musicas';
    h += abasRep('vis', r.musicas, vis);
    if (vis !== 'musicas' && !S.grupo) h += grupos(r.musicas, vis, 'grupo');
    else {
      var lista = vis === 'musicas' ? r.musicas : doGrupo(r.musicas, vis, S.grupo);
      if (vis !== 'musicas') h += '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-rp="grupo" data-v="">‹ ' + ROTULO[vis] + '</button> <b>' + esc(S.grupo) + '</b><div class="gap"></div>';
      h += '<div class="mn-chips">' + [''].concat(TIPOS).map(function (t) {
        return '<button type="button" data-rp="tipo" data-v="' + esc(t) + '" class="' + ((S.tipo || '') === t ? 'on' : '') + '">' + (t || 'Todos') + '</button>'; }).join('') + '</div>';
      h += lista.length ? '<div class="g-card" style="padding:4px 16px">' + lista.map(linha).join('') + '</div>'
        : '<div class="g-card"><div class="g-empty">Nenhuma música no repertório ainda.</div></div>';
    }
    if (r.podeEditar) h += '<button class="g-btn g-btn--primary g-btn-pc" style="width:100%" data-rp="nova">+ Cadastrar música</button>';
    if (S.q || S.tipo) setTimeout(filtrar, 0);
    return h;
  }

  /* ───────── cadastro ───────── */
  function funcoesMin() { var m = (U().minAtual && U().minAtual()) || {}; return (m.funcoes || []).filter(function (f) { return f.ativa !== false && f.status !== 'inactive'; }); }
  function campoDestaque(e) {
    var l = funcoesMin(); if (!l.length) return '';
    var marcadas = e.destaque || [];
    return '<label>Funções em destaque</label><div class="mn-chips" id="rp-dest">' + l.map(function (f) {
      var on = marcadas.indexOf(f.id) >= 0;
      return '<button type="button" data-rp="dest" data-v="' + esc(f.id) + '" class="' + (on ? 'on' : '') + '" aria-pressed="' + on + '">' + esc(f.nome) + '</button>'; }).join('') + '</div>';
  }
  /* marcadas de função inativa não aparecem como botão, mas continuam gravadas */
  function lerDestaque() {
    var ativas = funcoesMin().map(function (f) { return f.id; });
    return (S.ed.destaque || []).filter(function (id) { return ativas.indexOf(id) < 0; })
      .concat(Array.prototype.map.call(document.querySelectorAll('#rp-dest .on'), function (b) { return b.getAttribute('data-v'); }));
  }
  function marcarDestaque(v) {
    var b = document.querySelector('#rp-dest [data-v="' + v + '"]'); if (!b) return;
    b.setAttribute('aria-pressed', b.classList.toggle('on'));
  }
  function campo(id, rot, v, extra) { return '<label>' + rot + '</label><input id="' + id + '" value="' + esc(v == null ? '' : v) + '" ' + (extra || '') + '>'; }
  function form(s) {
    S.ed = s || {}; S.achados = [];
    var e = S.ed;
    U().modal('<h2 class="g-h2">' + (e.id ? 'Editar música' : 'Nova música') + '</h2>' +
      '<label>Buscar (nome e artista) para preencher sozinho</label><div class="rp-2 rp-2--busca"><input id="rp-q" placeholder="Ex.: Te Agradeço Diante do Trono">' +
      '<button class="g-btn g-btn--outline" data-rp="buscar">Buscar</button></div><div id="rp-achados"></div>' +
      campo('rp-nome', 'Nome *', e.nome, 'maxlength="200"') + campo('rp-artista', 'Grupo ou banda *', e.artista, 'maxlength="200"') +
      campo('rp-album', 'Álbum', e.album, 'maxlength="200"') +
      campo('rp-versao', 'Versão', e.versao, 'maxlength="60" list="rp-versoes" placeholder="Original"') + '<datalist id="rp-versoes"><option value="Original"><option value="Ao vivo"><option value="Acústica"></datalist>' +
      '<div class="rp-2"><div>' + campo('rp-tom', 'Tom original', e.tomOriginal, 'maxlength="12"') + '</div><div>' + campo('rp-tom2', 'Tom alterado', e.tomAlterado, 'maxlength="12"') + '</div>' +
      '<div>' + campo('rp-bpm', 'BPM', e.bpm, 'type="number" min="20" max="300" inputmode="numeric"') + '</div><div>' + campo('rp-dur', 'Duração (min:seg)', mmss(e.duracao), 'placeholder="05:05"') + '</div></div>' +
      '<div class="rp-consulta"><span id="rp-fonte"></span><button type="button" class="rp-mt" data-rp="multitracks">Consultar tom e BPM no MultiTracks ↗</button></div>' +
      '<label>Tipo</label><select id="rp-class"><option value="">Sem tipo</option>' + tipos(e.classificacao).map(function (t) { return '<option' + (t === e.classificacao ? ' selected' : '') + '>' + esc(t) + '</option>'; }).join('') + '</select>' + campo('rp-tema', 'Tema (opcional)', e.tema, 'maxlength="80" list="rp-temas"') +
      '<datalist id="rp-temas">' + TEMAS.map(function (t) { return '<option value="' + t + '">'; }).join('') + '</datalist>' + campo('rp-pasta', 'Pasta', e.pasta, 'maxlength="80"') +
      campoDestaque(e) +
      LINKS.map(function (l) { return campo('rp-' + l[0], 'Link: ' + l[1], e[l[0]], 'type="url" placeholder="https://…" maxlength="500"'); }).join('') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-rp="salvar">Salvar</button>' +
      (e.id ? '<div class="gap"></div><button class="g-btn g-btn--outline" data-rp="situacao">' + (e.status === 'inactive' ? 'Reativar música' : 'Inativar música') + '</button>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function invocar(body) {
    var V = window.G2_V39 || {};
    if (!V.client) return Promise.reject(new Error('Sem conexão com o servidor.'));
    return V.client.functions.invoke('musica', { body: body }).then(function (r) { if (r.error) throw r.error; return r.data || {}; });
  }
  function buscar() {
    var q = $('rp-q').value.trim(), box = $('rp-achados'); if (q.length < 3) return;
    box.innerHTML = '<div class="sb">Buscando…</div>';
    invocar({ q: q }).then(function (d) {
      S.achados = d.itens || [];
      box.innerHTML = S.achados.length ? S.achados.map(function (x, i) {
        return '<button type="button" class="rp-achado" data-rp="usar" data-v="' + i + '">' + capa(x) + '<span><b>' + esc(x.nome) + '</b><span class="sb">' + esc(x.artista) +
          (x.duracao ? ' · ' + mmss(x.duracao) : '') + '</span></span></button>';
      }).join('') : '<div class="sb">Nada encontrado. Preencha à mão.</div>';
    }).catch(function () { box.innerHTML = '<div class="sb">A busca não respondeu. Preencha à mão.</div>'; });
  }
  function usar(i) {
    var x = S.achados[Number(i)]; if (!x) return;
    $('rp-nome').value = x.nome || ''; $('rp-artista').value = x.artista || ''; $('rp-album').value = x.album || '';
    if (x.duracao) $('rp-dur').value = mmss(x.duracao);
    S.ed.capa = x.capa || '';
    $('rp-achados').innerHTML = '';
    var f = $('rp-fonte'); f.textContent = 'Procurando tom e BPM…';
    invocar({ nome: x.nome, artista: x.artista }).then(function (d) {
      if (!$('rp-bpm') || $('rp-nome').value !== x.nome) return;
      // nunca sobrescreve o que o líder já digitou
      if (d.bpm && !$('rp-bpm').value) $('rp-bpm').value = d.bpm;
      if (d.tom && !$('rp-tom').value) $('rp-tom').value = d.tom;
      f.textContent = d.bpm || d.tom ? 'Vindo de ' + d.fonte + '. Confira antes de salvar.' : 'Tom e BPM não encontrados.';
      // o GetSongBPM exige o crédito com link
      if (d.fonte === 'GetSongBPM') f.innerHTML = 'Vindo de <a href="https://getsongbpm.com" target="_blank" rel="noopener">GetSongBPM</a>. Confira antes de salvar.';
    }).catch(function () { if ($('rp-fonte')) $('rp-fonte').textContent = ''; });
  }
  function multitracks() {
    var q = ($('rp-nome').value + ' ' + $('rp-artista').value).trim() || $('rp-q').value.trim();
    window.open('https://www.multitracks.com.br/songs/' + (q ? '?search=' + encodeURIComponent(q) : ''), '_blank', 'noopener');
  }
  function depois(texto) {
    U().fecharModal(); U().toast(texto); delete S.rep[S.mid]; carregar(S.mid);
  }
  function salvar() {
    var p = { id: S.ed.id || null, ministerioId: S.mid, nome: $('rp-nome').value.trim(), artista: $('rp-artista').value.trim(), album: $('rp-album').value.trim(), versao: $('rp-versao').value.trim(),
      capa: S.ed.capa || '', tomOriginal: $('rp-tom').value.trim(), tomAlterado: $('rp-tom2').value.trim(), bpm: $('rp-bpm').value, duracao: seg($('rp-dur').value),
      classificacao: $('rp-class').value.trim(), tema: $('rp-tema').value.trim(), pasta: $('rp-pasta').value.trim() };
    LINKS.forEach(function (l) { p[l[0]] = $('rp-' + l[0]).value.trim(); });
    if ($('rp-dest')) p.destaque = lerDestaque();
    if (!p.nome || !p.artista) return U().toast('Informe o nome e o grupo ou banda.', true);
    if (p.duracao !== null && !(p.duracao > 0)) return U().toast('Duração no formato minutos:segundos.', true);
    if (S.salvando) return; S.salvando = true;
    var noCulto = S.novaNoEvento && !p.id ? S.evAtual : null;
    U().rpc('v39_min_song_save', { p: p }).then(function (r) { if (noCulto) return incluirNova(noCulto, p, r); depois('Música salva.'); })
      .catch(function (e) { U().toast(msg(e), true); }).then(function () { S.salvando = false; });
  }
  /* REP-5: música cadastrada de dentro do culto já entra nele */
  function incluirNova(ev, p, r) {
    var mid = S.mid, id = r && (r.id || r.musicaId);
    var achar = id ? Promise.resolve(id) : U().rpc('v39_min_repertoire', { p_ministry_id: mid }).then(function (x) {
      var m = ((x && x.musicas) || []).filter(function (s) { return s.nome === p.nome && s.artista === p.artista; })[0]; return m && m.id; });
    return achar.then(function (sid) {
      if (!sid) return depois('Música salva no repertório.');
      return U().rpc('v39_min_event_song_set', { p: { ministerioId: mid, eventoId: ev.id, musicaId: sid } }).then(function () {
        S.novaNoEvento = false; delete S.ev[ev.id]; depois('Música salva e incluída no culto.'); carregarEv(mid, ev.id); });
    });
  }
  function situacao() {
    var e = S.ed, inativar = e.status !== 'inactive';
    var seguir = function (mot) {
      U().rpc('v39_min_song_set_status', { p: { id: e.id, status: inativar ? 'inactive' : 'active', motivo: mot } })
        .then(function () { depois(inativar ? 'Música inativada.' : 'Música reativada.'); }).catch(function (x) { U().toast(msg(x), true); });
    };
    if (!inativar) return seguir(null);
    if (!window.gPedirTexto) return U().toast('Atualize o app para inativar.', true);
    window.gPedirTexto({ titulo: 'Motivo para inativar', ok: 'Inativar' }).then(function (m) { if (m && String(m).trim()) seguir(String(m).trim()); });
  }

  /* ───────── MUS-EV-1: músicas e roteiro do evento; gerador (renovação, sem repetir em 3 semanas) ───────── */
  var SEMANAS = 3;
  function carregarEv(mid, eid) {
    if (S.evCarga[eid]) return; S.evCarga[eid] = true;
    U().rpc('v39_min_event_extra', { p_ministry_id: mid, p_event_id: eid }).then(function (r) { S.ev[eid] = r || { musicas: [] }; })
      .catch(function (e) { S.ev[eid] = { erro: msg(e), musicas: [] }; }).then(function () { S.evCarga[eid] = false; U().pintar(); });
  }
  function dadosEv(m, e) { S.mid = m.id; S.evAtual = e; estilos(); var d = S.ev[e.id]; if (!d) carregarEv(m.id, e.id); return d; }
  function aviso(d) {
    if (!d) return '<div class="g-card"><div class="g-empty">Carregando…</div></div>';
    return d.erro ? '<div class="g-alert g-alert--danger">' + esc(d.erro) + '</div><button class="g-btn g-btn--outline" data-rp="recarregarEv">Tentar de novo</button>' : '';
  }
  function podeMexer(d, e) { return d.podeEditar && e.status !== 'completed' && e.status !== 'cancelled' && !e.travado; }
  function total(m, eid) { var d = S.ev[eid]; return d && !d.erro ? d.musicas.length : null; }
  function idYoutube(u) { var x = String(u || '').match(/(?:youtu\.be\/|youtube\.com\/(?:watch\?(?:[^#]*&)?v=|shorts\/|live\/|embed\/))([A-Za-z0-9_-]{11})/); return x ? x[1] : ''; }
  function abaEvento(m, e) {
    var d = dadosEv(m, e), a = aviso(d); if (a) return a;
    var lid = podeMexer(d, e);
    var yt = d.musicas.map(function (s) { return idYoutube(s.video); }).filter(Boolean);
    var h = yt.length ? '<a class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" target="_blank" rel="noopener noreferrer" href="https://www.youtube.com/watch_videos?video_ids=' + yt.join(',') + '">Ouvir no YouTube · ' + yt.length + '</a>' : '';
    h += d.musicas.length ? '<div class="g-card" style="padding:4px 16px">' + d.musicas.map(function (s, i) {
      var lk = LINKS.filter(function (l) { return /^https?:\/\//i.test(s[l[0]] || ''); }).map(function (l) {
        return '<a href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer">' + l[1].split(' ')[0] + '</a>'; }).join(' · ');
      return '<div class="rp-linha"><b>' + (i + 1) + '</b>' + abrir('verEv', s.musicaId, s, 'rp-ver') + '<div class="info"><div class="nm">' + abrir('verEv', s.musicaId, s, 'rp-nm') + '</div><div class="sb">' + esc(s.artista) + (s.classificacao ? ' · ' + esc(s.classificacao) : '') +
        (s.bpm ? ' · ' + s.bpm + ' BPM' : '') + (s.pessoa ? ' · ' + esc(s.pessoa) : '') + '</div>' + (lk ? '<div class="sb">' + lk + '</div>' : '') +
        (lid ? '<button type="button" class="rp-mt" data-rp="tirar" data-v="' + esc(s.musicaId) + '">Tirar da escala</button>' : '') + '</div>' +
        (lid ? '<button type="button" class="rp-tom" data-rp="tom" data-v="' + esc(s.musicaId) + '" aria-label="Mudar o tom">' + esc(s.tom || 'Tom') + '</button>' : (s.tom ? '<span class="rp-tom">' + esc(s.tom) + '</span>' : '')) + '</div>';
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhuma música neste evento ainda.</div></div>';
    if (lid) h += '<button class="g-btn g-btn--primary" style="width:100%" data-rp="gerar">Gerar repertório</button><div class="gap"></div><button class="g-btn g-btn--outline" style="width:100%" data-rp="incluir">+ Incluir música</button>';
    return h;
  }
  function roteiro(m, e) {
    var d = dadosEv(m, e), a = aviso(d); if (a) return a;
    if (!d.musicas.length) return '<div class="g-card"><div class="g-empty">O roteiro aparece quando o evento tiver músicas.</div></div>';
    var t = new Date(e.inicio).getTime(), ini = t, semDur = 0, hm = function (x) { return new Date(x).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); };
    var linhas = d.musicas.map(function (s, i) {
      var dur = Number(s.duracao) || 0, h = '<div class="rp-linha"><b class="rp-hora">' + hm(t) + '</b>' + abrir('verEv', s.musicaId, s, 'rp-ver') + '<div class="info"><div class="nm">' + abrir('verEv', s.musicaId, s, 'rp-nm') + '</div><div class="sb">Música ' + (i + 1) + (s.tom ? ' · Tom ' + esc(s.tom) : '') + '</div></div><span class="sb">' + (dur ? mmss(dur) : '5:00*') + '</span></div>';
      if (!dur) semDur++; t += (dur || 300) * 1000; return h;
    }).join('');
    return '<div class="rp-3"><div><b>' + hm(ini) + '</b>início</div><div><b>' + Math.round((t - ini) / 60000) + ' min</b>duração</div><div><b>' + hm(t) + '</b>término</div></div>' +
      '<div class="g-card" style="padding:4px 16px">' + linhas + '</div>' + (semDur ? '<div class="sb">* sem duração no repertório: contamos 5 minutos.</div>' : '');
  }
  function mudarMusica(musicaId, extra, texto) {
    var eid = S.evAtual.id, p = { ministerioId: S.mid, eventoId: eid, musicaId: musicaId };
    Object.keys(extra || {}).forEach(function (k) { p[k] = extra[k]; });
    return U().rpc('v39_min_event_song_set', { p: p }).then(function () { if (texto) U().toast(texto); delete S.ev[eid]; carregarEv(S.mid, eid); })
      .catch(function (x) { U().toast(msg(x), true); });
  }
  function tom(v) {
    var s = S.ev[S.evAtual.id].musicas.filter(function (x) { return x.musicaId === v; })[0]; if (!s || !window.gPedirTexto) return;
    window.gPedirTexto({ titulo: 'Tom neste evento: ' + s.nome, valor: s.tom || '', ok: 'Salvar' }).then(function (t) { if (t !== null && t !== undefined) mudarMusica(v, { tom: String(t).trim().slice(0, 12) }, 'Tom atualizado.'); });
  }
  function comRepertorio(f) {
    if (S.rep[S.mid] && !S.rep[S.mid].erro) return f(S.rep[S.mid].musicas);
    U().rpc('v39_min_repertoire', { p_ministry_id: S.mid }).then(function (r) { S.rep[S.mid] = r; f((r && r.musicas) || []); }).catch(function (x) { U().toast(msg(x), true); });
  }
  function noEvento() { var ja = {}; ((S.ev[S.evAtual.id] || {}).musicas || []).forEach(function (x) { ja[x.musicaId] = 1; }); return ja; }
  function incluir() {
    comRepertorio(function () {
      S.q = ''; S.tipo = ''; S.inc = { vis: 'musicas', grupo: '', sel: '' };
      U().modal('<h2 class="g-h2">Incluir na escala</h2><input class="rp-busca" id="rp-filtro" placeholder="Buscar no repertório"><div id="rp-inc"></div>' +
        ((S.rep[S.mid] || {}).podeEditar ? '<div class="gap"></div><button class="g-btn g-btn--outline" style="width:100%" data-rp="nova">+ Cadastrar música nova</button>' : '') +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
      pintarIncluir();
    });
  }
  function pintarIncluir() {
    var box = $('rp-inc'); if (!box) return;
    var v = S.inc, ja = noEvento(), todas = ((S.rep[S.mid] || {}).musicas || []).filter(function (s) { return s.status !== 'inactive'; });
    var h = abasRep('incVis', todas, v.vis);
    if (v.vis !== 'musicas' && !v.grupo) h += grupos(todas, v.vis, 'incGrupo');
    else {
      var l = v.vis === 'musicas' ? todas : doGrupo(todas, v.vis, v.grupo);
      if (v.vis !== 'musicas') h += '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-rp="incGrupo" data-v="">‹ ' + ROTULO[v.vis] + '</button> <b>' + esc(v.grupo) + '</b>';
      h += l.length ? l.map(function (s) {
        var tom = s.tomAlterado || s.tomOriginal;
        return '<div class="rp-linha" data-tipo="" data-nome="' + esc((s.nome + ' ' + s.artista).toLowerCase()) + '">' + capa(s) + '<div class="info"><div class="nm">' + esc(s.nome) + '</div><div class="sb">' + esc(s.artista) + (ja[s.id] ? ' · já na lista' : '') + '</div>' +
          (v.sel === s.id ? formIncluir(s, tom) : '') + '</div>' + (tom ? '<span class="rp-tom">' + esc(tom) + '</span>' : '') +
          (ja[s.id] || v.sel === s.id ? '' : '<button class="g-btn g-btn--outline g-btn--sm" data-rp="incSel" data-v="' + esc(s.id) + '">Incluir</button>') + '</div>';
      }).join('') : '<div class="g-empty">Não há músicas no repertório. Cadastre a primeira.</div>';
    }
    box.innerHTML = h;
    var f = $('rp-filtro'); if (f) { S.q = f.value; filtrar(); }
  }
  function formIncluir(s, tom) {
    var membros = ((U().membros && U().membros(S.mid)) || []);
    membros = Array.isArray(membros) ? membros.filter(function (p) { return p.status === 'active'; }) : [];
    return '<label>Tom neste culto' + (tom ? ' (no repertório: ' + esc(tom) + ')' : '') + '</label><input id="rp-i-tom" maxlength="12" value="' + esc(tom || '') + '" data-antes="' + esc(tom || '') + '">' +
      '<label>Quem ministra</label><select id="rp-i-quem"><option value="">Ninguém definido</option>' + membros.map(function (p) { return '<option value="' + esc(p.pessoaId) + '">' + esc(p.nome) + '</option>'; }).join('') + '</select>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-rp="por" data-v="' + esc(s.id) + '">Incluir</button>';
  }
  function gerar() {
    var campos = TIPOS.map(function (t, i) { return '<div><label>' + t + '</label><input type="number" min="0" max="10" inputmode="numeric" id="rp-q' + i + '" value="' + (i < 2 ? 2 : 0) + '"></div>'; }).join('');
    comRepertorio(function (lista) {
      var temas = lista.map(function (s) { return s.tema; }).filter(function (t, i, a) { return t && a.indexOf(t) === i; }).sort();
      S.sug = [];
      U().modal('<h2 class="g-h2">Gerar repertório</h2><div class="ini-sub">Escolhe entre as músicas que estão há mais tempo sem tocar e deixa de fora o que tocou nas últimas ' + SEMANAS + ' semanas. Você confere antes de incluir.</div>' +
        '<div class="rp-3">' + campos + '</div>' +
        (temas.length ? '<label>Tema</label><select id="rp-g-tema"><option value="">Qualquer tema</option>' + temas.map(function (t) { return '<option>' + esc(t) + '</option>'; }).join('') + '</select>' : '') +
        '<label>Dar preferência a</label><select id="rp-g-pref"><option value="">As que estão há mais tempo sem tocar</option><option value="culto">As mais cantadas neste dia e horário</option><option value="pop">As mais ouvidas no Deezer</option></select>' +
        '<div id="rp-sug"></div><div class="gap"></div><button class="g-btn g-btn--primary" data-rp="sugerir">Sugerir</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    });
  }
  /* ordem do culto: Louvor, Worship e depois Adoração; em cada bloco, do BPM mais alto para o mais baixo (sem BPM no fim) */
  var ORDEM = { 'Louvor': 0, 'Worship': 1, 'Adoração': 2 };
  function ordenar() {
    S.sug.sort(function (a, b) { return (ORDEM[a.classificacao] - ORDEM[b.classificacao]) || ((Number(b.bpm) || 0) - (Number(a.bpm) || 0)); });
  }
  function mostrarSug() {
    var box = $('rp-sug'); if (!box) return;
    ordenar();
    box.innerHTML = (S.sug.length ? S.sug.map(function (s, i) {
      var u = s.ultima ? 'última vez em ' + new Date(s.ultima).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' }) : 'ainda sem registro';
      return '<div class="rp-linha"><b>' + (i + 1) + '</b>' + capa(s) + '<div class="info"><div class="nm">' + esc(s.nome) + '</div><div class="sb">' + esc(s.classificacao) +
        (s.bpm ? ' · ' + s.bpm + ' BPM' : '') + ' · ' + u + (s.vezes ? ' · ' + s.vezes + 'x em 6 meses' : '') + '</div></div><button class="g-btn g-btn--outline g-btn--sm" data-rp="trocar" data-v="' + esc(s.id) + '">Trocar</button></div>';
    }).join('') + '<button class="g-btn g-btn--primary" style="width:100%" data-rp="aceitar">Incluir estas ' + S.sug.length + '</button>' : '<div class="g-empty">Nenhuma música disponível com esses filtros.</div>') +
      (S.falta.length ? '<div class="g-alert g-alert--warning">Faltaram músicas (' + esc(S.falta.join(' · ')) + '). Confira o tipo e o tema no Repertório.</div>' : '');
  }
  function sugerir() {
    var pedidos = TIPOS.map(function (t, i) { return [t, Math.max(0, Math.min(10, Number($('rp-q' + i).value) || 0))]; }).filter(function (p) { return p[1]; });
    var box = $('rp-sug'); if (!pedidos.length) return U().toast('Informe quantas músicas de cada tipo.', true);
    var tema = $('rp-g-tema') ? $('rp-g-tema').value : '', pref = $('rp-g-pref') ? $('rp-g-pref').value : '';
    box.innerHTML = '<div class="sb">Montando…</div>';
    U().rpc('v39_min_gen_context', { p_ministry_id: S.mid, p_event_id: S.evAtual.id }).then(function (d) {
      if (pref !== 'pop') return d;
      var l = ((d && d.musicas) || []).filter(function (s) { return !s.recente && !s.noEvento; }).slice(0, 40);
      return invocar({ pop: l.map(function (s) { return { nome: s.nome, artista: s.artista }; }) }).then(function (x) {
        if (!x || !x.ranks) throw new Error('sem ranks');
        l.forEach(function (s, i) { s.pop = Number(x.ranks[i]) || 0; }); return d;
      }).catch(function () { pref = ''; U().toast('Não consegui consultar o Deezer. Usei o tempo sem tocar.', true); return d; });
    }).then(function (d) {
      var livres = ((d && d.musicas) || []).filter(function (s) { return !s.recente && !s.noEvento && (!tema || s.tema === tema); });
      var quando = function (s) { return s.ultima ? new Date(s.ultima).getTime() : 0; };
      S.sug = []; S.falta = []; S.fila = {};
      pedidos.forEach(function (p) {
        var l = livres.filter(function (s) { return s.classificacao === p[0]; })
          .map(function (s) { return { s: s, r: Math.random() }; })
          .sort(function (a, b) {
            var p = pref === 'culto' ? (Number(b.s.vezesCulto) || 0) - (Number(a.s.vezesCulto) || 0) : pref === 'pop' ? (b.s.pop || 0) - (a.s.pop || 0) : 0;
            return p || quando(a.s) - quando(b.s) || a.r - b.r; }).map(function (x) { return x.s; });
        if (l.length < p[1]) S.falta.push(p[0] + ': ' + l.length + ' de ' + p[1]);
        S.sug = S.sug.concat(l.slice(0, p[1])); S.fila[p[0]] = l.slice(p[1]);
      });
      mostrarSug();
    }).catch(function (x) { if ($('rp-sug')) $('rp-sug').innerHTML = '<div class="g-alert g-alert--danger">' + esc(msg(x)) + '</div>'; });
  }
  /* troca pela próxima da fila do mesmo tipo; a que sai volta para o fim */
  function trocar(id) {
    var i = S.sug.map(function (s) { return s.id; }).indexOf(id); if (i < 0) return;
    var atual = S.sug[i], fila = S.fila[atual.classificacao] || [];
    if (!fila.length) return U().toast('Não há outra música desse tipo disponível.', true);
    S.sug[i] = fila.shift(); fila.push(atual); mostrarSug();
  }
  function aceitar() {
    var ids = (S.sug || []).map(function (s) { return s.id; }), eid = S.evAtual.id; if (!ids.length || S.salvando) return; S.salvando = true;
    ids.reduce(function (p, id) { return p.then(function () { return U().rpc('v39_min_event_song_set', { p: { ministerioId: S.mid, eventoId: eid, musicaId: id } }); }); }, Promise.resolve())
      .then(function () { U().fecharModal(); U().toast('Músicas incluídas.'); }).catch(function (x) { U().toast(msg(x), true); })
      .then(function () { S.salvando = false; delete S.ev[eid]; carregarEv(S.mid, eid); });
  }

  /* ───────── REP-4: tela da música ───────── */
  function site(u) { try { return new URL(u).hostname.replace(/^www\./, ''); } catch (e) { return 'link'; } }
  function verRep(id) {
    var ids = Array.prototype.map.call(document.querySelectorAll('.rp-linha[data-id]:not([hidden])'), function (el) { return el.getAttribute('data-id'); });
    var lista = (S.rep[S.mid] || {}).musicas || [];
    S.ver = { voltar: 'Repertório', itens: ids.map(function (i) { return lista.filter(function (s) { return s.id === i; })[0]; }).filter(Boolean) };
    S.ver.i = Math.max(0, S.ver.itens.map(function (s) { return s.id; }).indexOf(id));
    mostrarMusica();
  }
  function verEv(id) {
    var l = (S.ev[S.evAtual.id] || {}).musicas || [];
    comRepertorio(function (rep) {   // tema e dados do cadastro completam o que veio do evento
      var por = {}; (rep || []).forEach(function (s) { por[s.id] = s; });
      S.ver = { voltar: S.evAtual.nome || 'Evento', itens: l.map(function (x) {
        var c = por[x.musicaId] || {}, o = {}; Object.keys(c).forEach(function (k) { o[k] = c[k]; }); Object.keys(x).forEach(function (k) { o[k] = x[k]; });
        o.id = x.musicaId; o.noEvento = true; return o; }) };
      S.ver.i = Math.max(0, S.ver.itens.map(function (s) { return s.id; }).indexOf(id));
      mostrarMusica();
    });
  }
  function mostrarMusica() {
    var v = S.ver, s = v.itens[v.i]; if (!s) return;
    var tom = s.noEvento ? s.tom : (s.tomAlterado || s.tomOriginal);
    var lk = LINKS.filter(function (l) { return /^https?:\/\//i.test(s[l[0]] || ''); });
    var caixa = function (rot, val) { return '<div><b>' + esc(val || '—') + '</b>' + rot + '</div>'; };
    var h = '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="fechar">‹ ' + esc(v.voltar) + '</button>' +
      '<div class="rp-topo">' + capa(s) + '<div><h2 class="g-h2">' + esc(s.nome) + '</h2><div class="sb">' + esc(s.artista) + '</div>' + (s.album ? '<div class="sb">Álbum: ' + esc(s.album) + '</div>' : '') +
      (s.versao ? '<div class="sb">Versão: ' + esc(s.versao) + '</div>' : '') + (s.pessoa ? '<div class="sb">Com ' + esc(s.pessoa) + '</div>' : '') + '</div></div>';
    if (lk.length) h += '<div class="rp-atalhos">' + lk.map(function (l) { return '<a class="g-btn g-btn--outline g-btn--sm" href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer">' + l[1].split(' ')[0] + '</a>'; }).join('') + '</div>';
    h += '<div class="rp-3">' + caixa(s.noEvento ? 'Tom neste evento' : 'Tom', tom) + caixa('BPM', s.bpm) + caixa('Duração', mmss(s.duracao)) + '</div>';
    if (s.tomOriginal && s.tomOriginal !== tom) h += '<div class="sb">Tom original: ' + esc(s.tomOriginal) + '</div>';
    var marcas = [['Classificação', s.classificacao], ['Tema', s.tema], ['Pasta', s.pasta]].filter(function (x) { return x[1]; });
    var dest = s.destaqueNomes || [];
    if (dest.length) h += '<button type="button" class="rp-ref rp-ref--btn" data-rp="destaques"><span>Funções em destaque (' + dest.length + ')<span class="sb">' + esc(dest.join(', ')) + '</span></span><b aria-hidden="true">›</b></button>';
    h += marcas.map(function (x) { return '<div class="rp-ref"><span>' + x[0] + '</span><b>' + esc(x[1]) + '</b></div>'; }).join('');
    h += lk.length ? lk.map(function (l) { return '<a class="rp-ref" href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer"><span>' + l[1] + '<span class="sb">' + esc(site(s[l[0]])) + '</span></span><b>abrir ↗</b></a>'; }).join('')
      : '<div class="g-empty">Nenhum link cadastrado.</div>';
    if (v.itens.length > 1) h += '<div class="rp-nav"><button type="button" class="g-btn g-btn--outline" data-rp="passar" data-v="-1" aria-label="Música anterior"' + (v.i ? '' : ' disabled') + '>‹</button>' +
      '<span class="sb">Música ' + (v.i + 1) + ' de ' + v.itens.length + '</span>' +
      '<button type="button" class="g-btn g-btn--outline" data-rp="passar" data-v="1" aria-label="Próxima música"' + (v.i < v.itens.length - 1 ? '' : ' disabled') + '>›</button></div>';
    if ((S.rep[S.mid] || {}).podeEditar) h += '<div class="gap"></div><button type="button" class="g-btn g-btn--outline" data-rp="editar" data-v="' + esc(s.id) + '">Editar música</button>';
    U().modal(h);
  }
  function destaques() {
    var v = S.ver, s = v.itens[v.i], rs = (s.noEvento && S.evAtual && U().escalados && U().escalados(S.evAtual.id)) || [];
    U().modal('<button type="button" class="g-btn g-btn--outline g-btn--sm" data-rp="voltarMusica">‹ ' + esc(s.nome) + '</button><h2 class="g-h2">Funções em destaque</h2>' +
      (s.destaqueNomes || []).map(function (f) {
        var quem = rs.filter(function (q) { return q.funcao === f; }).map(function (q) { return q.nome; }).join(', ');
        return '<div class="rp-ref"><span>' + esc(f) + (s.noEvento ? '<span class="sb">' + esc(quem || 'Ninguém escalado neste evento') + '</span>' : '') + '</span></div>';
      }).join(''));
  }
  function passar(d) { var n = S.ver.i + Number(d); if (n >= 0 && n < S.ver.itens.length) { S.ver.i = n; mostrarMusica(); } }

  var ACOES = {
    destaques: destaques, voltarMusica: mostrarMusica, verRep: verRep, verEv: verEv, passar: passar, dest: marcarDestaque,
    nova: function () { S.novaNoEvento = !!$('rp-inc'); form(null); },
    editar: function (v) { var s = ((S.rep[S.mid] || {}).musicas || []).filter(function (x) { return x.id === v; })[0]; if (s) form(JSON.parse(JSON.stringify(s))); },
    buscar: buscar, usar: usar, multitracks: multitracks, salvar: salvar, situacao: situacao,
    tipo: function (v) { S.tipo = v; U().pintar(); },
    gerar: gerar, sugerir: sugerir, aceitar: aceitar, incluir: incluir, tom: tom, trocar: trocar,
    sugerirNova: formSugestao, enviarSug: enviarSug, aprovar: function (v) { decidir(v, 'approved'); }, recusar: recusar,
    por: function (v) {
      var extra = {}, t = $('rp-i-tom'), q = $('rp-i-quem');
      if (t && t.value.trim() !== t.getAttribute('data-antes')) extra.tom = t.value.trim();   // igual ao repertório: não fixa o tom no evento
      if (q && q.value) extra.pessoaId = q.value;
      U().fecharModal(); mudarMusica(v, extra, 'Música incluída.');
    },
    incVis: function (v) { S.inc = { vis: v, grupo: '', sel: '' }; pintarIncluir(); },
    incGrupo: function (v) { S.inc.grupo = v; S.inc.sel = ''; pintarIncluir(); },
    incSel: function (v) { S.inc.sel = v; pintarIncluir(); },
    vis: function (v) { S.vis = v; S.grupo = ''; S.tipo = ''; U().pintar(); },
    grupo: function (v) { S.grupo = v; S.q = ''; S.tipo = ''; U().pintar(); },
    tirar: function (v) { mudarMusica(v, { remover: true }, 'Música retirada.'); },
    recarregarEv: function () { delete S.ev[S.evAtual.id]; U().pintar(); },
    recarregar: function () { delete S.rep[S.mid]; delete S.sugs[S.mid]; U().pintar(); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-rp]'); if (!t || !U()) return;
    var a = t.getAttribute('data-rp'); if (!ACOES[a]) return;
    ev.preventDefault(); ev.stopPropagation(); ACOES[a](t.getAttribute('data-v'));
  }, true);
  document.addEventListener('input', function (ev) { if (ev.target && ev.target.id === 'rp-filtro') { S.q = ev.target.value; filtrar(); } });

  function estilos() {
    if ($('rp-css')) return;
    var st = document.createElement('style'); st.id = 'rp-css';
    st.textContent = '.rp-ver,.rp-nm{background:none;border:0;padding:0;color:var(--g-ink);cursor:pointer;text-align:left}.rp-ver{flex:none}.rp-nm{font:inherit;min-height:28px}' +
      '.rp-topo{display:flex;gap:14px;align-items:center;margin:12px 0}.rp-topo .rp-capa{width:96px;height:96px}.rp-atalhos{display:flex;flex-wrap:wrap;gap:8px}' +
      '.rp-ref{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:10px 0;border-top:1px solid var(--g-line);color:var(--g-ink);text-decoration:none;font:14px var(--g-font-ui)}.rp-ref .sb{display:block}' +
      '.rp-ref--btn{width:100%;background:none;border:0;border-top:1px solid var(--g-line);text-align:left;cursor:pointer}.rp-nav{display:flex;justify-content:space-between;align-items:center;margin-top:12px}.rp-nav .g-btn{min-width:56px}' +
      '.rp-acoes{display:flex;gap:8px;margin-top:6px}.rp-busca{width:100%;margin-bottom:8px}.rp-linha{display:flex;gap:12px;align-items:center;padding:10px 0;border-top:1px solid var(--g-line)}.rp-linha[hidden]{display:none}' +
      '.rp-linha:first-child{border-top:0}.rp-linha .info{flex:1;min-width:0}.rp-capa{width:48px;height:48px;flex:none;border-radius:12px;background:var(--g-cloud) center/cover no-repeat}' +
      '.rp-tom{border:1px solid var(--g-line);border-radius:var(--g-r-full);padding:2px 10px;font:700 13px var(--g-font-ui)}' +
      '.rp-2{display:grid;grid-template-columns:1fr 1fr;gap:0 8px}.rp-2--busca{grid-template-columns:1fr auto;align-items:center;gap:8px}' +
      '.rp-achado{display:flex;gap:10px;align-items:center;width:100%;text-align:left;background:none;border:0;border-top:1px solid var(--g-line);padding:8px 0;min-height:44px;color:var(--g-ink);font:14px var(--g-font-ui);cursor:pointer}' +
      '.rp-achado span span{display:block}' +
      '.rp-3{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin:8px 0}.rp-3>div{background:var(--g-cloud);border-radius:14px;padding:10px;font:12px var(--g-font-ui)}.rp-3 b{display:block;font-size:17px}.rp-3 input{width:100%}.rp-hora{min-width:44px;font-size:13px}button.rp-tom{background:var(--g-surface);color:var(--g-ink);min-height:36px;cursor:pointer}' +
      '.rp-consulta{display:flex;flex-wrap:wrap;justify-content:space-between;gap:8px;margin:4px 0 8px;font:12px var(--g-font-ui);color:var(--g-muted)}' +
      '.rp-mt{margin-left:auto;background:none;border:0;padding:6px 0;font:12px var(--g-font-ui);color:var(--g-muted);text-decoration:underline;cursor:pointer}';
    document.head.appendChild(st);
  }

  window.G2_REP = { versao: VERSAO, gerarPara: function (m, e) { dadosEv(m, e); gerar(); }, dados: dadosEv, guardar: function (eid, r) { S.ev[eid] = r || { musicas: [] }; }, esquecer: function (eid) { delete S.ev[eid]; }, tela: tela, evento: abaEvento, roteiro: roteiro, total: total, limpar: function () { S.rep = {}; S.ev = {}; S.sugs = {}; } };
  try { console.info('[2Gather] repertório ' + VERSAO); } catch (e) { /* sem console */ }
})();
