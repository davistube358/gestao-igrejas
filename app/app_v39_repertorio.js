/* 2Gather — REP-1: repertório do ministério de música e cadastro da música.
   Dados pelas RPCs v39_min_repertoire / v39_min_song_save / v39_min_song_set_status (ESCALA_EV_2).
   Nome, artista, álbum, capa e duração vêm da busca (Edge "musica"); BPM e tom quando a fonte tiver. */
(function () {
  'use strict';
  var VERSAO = 'REP-1';
  var S = { rep: {}, carregando: {}, q: '', ed: null, achados: [] };
  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function msg(e) { return U().traduz ? U().traduz(e) : (e && e.message) || 'Erro'; }
  function mmss(s) { s = Number(s) || 0; return s ? Math.floor(s / 60) + ':' + ('0' + (s % 60)).slice(-2) : ''; }
  function seg(t) { var p = String(t || '').trim().split(':'); if (!p[0]) return null; return p.length > 1 ? Number(p[0]) * 60 + Number(p[1]) : Number(p[0]); }
  var LINKS = [['letra', 'Letra'], ['cifra', 'Cifra'], ['audio', 'Áudio / VS'], ['video', 'Vídeo']];

  var TIPOS = ['Louvor', 'Adoração', 'Worship'];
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
  function linha(s) {
    var tom = s.tomAlterado || s.tomOriginal;
    var lk = LINKS.filter(function (l) { return /^https?:\/\//i.test(s[l[0]] || ''); }).map(function (l) {
      return '<a href="' + esc(s[l[0]]) + '" target="_blank" rel="noopener noreferrer">' + l[1].split(' ')[0] + '</a>';
    }).join(' · ');
    return '<div class="rp-linha" data-tipo="' + esc(s.classificacao || '') + '" data-nome="' + esc((s.nome + ' ' + s.artista).toLowerCase()) + '">' + capa(s) +
      '<div class="info"><div class="nm">' + esc(s.nome) + (s.status === 'inactive' ? ' <span class="sb">(inativa)</span>' : '') + '</div>' +
      '<div class="sb">' + esc(s.artista) + (s.classificacao ? ' · ' + esc(s.classificacao) : '') + (s.bpm ? ' · ' + s.bpm + ' BPM' : '') + (s.duracao ? ' · ' + mmss(s.duracao) : '') + '</div>' +
      (lk ? '<div class="sb">' + lk + '</div>' : '') + '</div>' + (tom ? '<span class="rp-tom">' + esc(tom) + '</span>' : '') +
      ((S.rep[S.mid] || {}).podeEditar ? '<button class="g-btn g-btn--outline g-btn--sm" data-rp="editar" data-v="' + esc(s.id) + '">Editar</button>' : '') + '</div>';
  }
  function filtrar() {
    var q = S.q.toLowerCase();
    Array.prototype.forEach.call(document.querySelectorAll('.rp-linha[data-nome]'), function (el) { el.hidden = el.getAttribute('data-nome').indexOf(q) < 0 || !!(S.tipo && el.getAttribute('data-tipo') !== S.tipo); });
  }
  function tela(m) {
    S.mid = m.id; estilos();
    var r = S.rep[m.id];
    if (!r) { carregar(m.id); return '<div class="g-card"><div class="g-empty">Carregando o repertório…</div></div>'; }
    if (r.erro) return '<div class="g-alert g-alert--danger">' + esc(r.erro) + '</div><button class="g-btn g-btn--outline" data-rp="recarregar">Tentar de novo</button>';
    var h = '<input class="rp-busca" id="rp-filtro" placeholder="Título ou artista" value="' + esc(S.q) + '">';
    h += '<div class="mn-chips">' + [''].concat(TIPOS).map(function (t) {
      return '<button type="button" data-rp="tipo" data-v="' + esc(t) + '" class="' + ((S.tipo || '') === t ? 'on' : '') + '">' + (t || 'Todos') + '</button>'; }).join('') + '</div>';
    h += r.musicas.length ? '<div class="g-card" style="padding:4px 16px">' + r.musicas.map(linha).join('') + '</div>'
      : '<div class="g-card"><div class="g-empty">Nenhuma música no repertório ainda.</div></div>';
    if (r.podeEditar) h += '<button class="g-btn g-btn--primary" style="width:100%" data-rp="nova">+ Cadastrar música</button>';
    if (S.q || S.tipo) setTimeout(filtrar, 0);
    return h;
  }

  /* ───────── cadastro ───────── */
  function campo(id, rot, v, extra) { return '<label>' + rot + '</label><input id="' + id + '" value="' + esc(v == null ? '' : v) + '" ' + (extra || '') + '>'; }
  function form(s) {
    S.ed = s || {}; S.achados = [];
    var e = S.ed;
    U().modal('<h2 class="g-h2">' + (e.id ? 'Editar música' : 'Nova música') + '</h2>' +
      '<label>Buscar (nome e artista) para preencher sozinho</label><div class="rp-2 rp-2--busca"><input id="rp-q" placeholder="Ex.: Te Agradeço Diante do Trono">' +
      '<button class="g-btn g-btn--outline" data-rp="buscar">Buscar</button></div><div id="rp-achados"></div>' +
      campo('rp-nome', 'Nome *', e.nome, 'maxlength="200"') + campo('rp-artista', 'Grupo ou banda *', e.artista, 'maxlength="200"') +
      campo('rp-album', 'Álbum', e.album, 'maxlength="200"') +
      '<div class="rp-2"><div>' + campo('rp-tom', 'Tom original', e.tomOriginal, 'maxlength="12"') + '</div><div>' + campo('rp-tom2', 'Tom alterado', e.tomAlterado, 'maxlength="12"') + '</div>' +
      '<div>' + campo('rp-bpm', 'BPM', e.bpm, 'type="number" min="20" max="300" inputmode="numeric"') + '</div><div>' + campo('rp-dur', 'Duração (min:seg)', mmss(e.duracao), 'placeholder="05:05"') + '</div></div>' +
      '<div class="rp-consulta"><span id="rp-fonte"></span><button type="button" class="rp-mt" data-rp="multitracks">Consultar tom e BPM no MultiTracks ↗</button></div>' +
      '<label>Tipo</label><select id="rp-class"><option value="">Sem tipo</option>' + tipos(e.classificacao).map(function (t) { return '<option' + (t === e.classificacao ? ' selected' : '') + '>' + esc(t) + '</option>'; }).join('') + '</select>' + campo('rp-pasta', 'Pasta', e.pasta, 'maxlength="80"') +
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
    var p = { id: S.ed.id || null, ministerioId: S.mid, nome: $('rp-nome').value.trim(), artista: $('rp-artista').value.trim(), album: $('rp-album').value.trim(),
      capa: S.ed.capa || '', tomOriginal: $('rp-tom').value.trim(), tomAlterado: $('rp-tom2').value.trim(), bpm: $('rp-bpm').value, duracao: seg($('rp-dur').value),
      classificacao: $('rp-class').value.trim(), pasta: $('rp-pasta').value.trim() };
    LINKS.forEach(function (l) { p[l[0]] = $('rp-' + l[0]).value.trim(); });
    if (!p.nome || !p.artista) return U().toast('Informe o nome e o grupo ou banda.', true);
    if (p.duracao !== null && !(p.duracao > 0)) return U().toast('Duração no formato minutos:segundos.', true);
    if (S.salvando) return; S.salvando = true;
    U().rpc('v39_min_song_save', { p: p }).then(function () { depois('Música salva.'); })
      .catch(function (e) { U().toast(msg(e), true); }).then(function () { S.salvando = false; });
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

  var ACOES = {
    nova: function () { form(null); },
    editar: function (v) { var s = ((S.rep[S.mid] || {}).musicas || []).filter(function (x) { return x.id === v; })[0]; if (s) form(JSON.parse(JSON.stringify(s))); },
    buscar: buscar, usar: usar, multitracks: multitracks, salvar: salvar, situacao: situacao,
    tipo: function (v) { S.tipo = v; U().pintar(); },
    recarregar: function () { delete S.rep[S.mid]; U().pintar(); }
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
    st.textContent = '.rp-busca{width:100%;margin-bottom:8px}.rp-linha{display:flex;gap:12px;align-items:center;padding:10px 0;border-top:1px solid var(--g-line)}.rp-linha[hidden]{display:none}' +
      '.rp-linha:first-child{border-top:0}.rp-linha .info{flex:1;min-width:0}.rp-capa{width:48px;height:48px;flex:none;border-radius:12px;background:var(--g-cloud) center/cover no-repeat}' +
      '.rp-tom{border:1px solid var(--g-line);border-radius:var(--g-r-full);padding:2px 10px;font:700 13px var(--g-font-ui)}' +
      '.rp-2{display:grid;grid-template-columns:1fr 1fr;gap:0 8px}.rp-2--busca{grid-template-columns:1fr auto;align-items:center;gap:8px}' +
      '.rp-achado{display:flex;gap:10px;align-items:center;width:100%;text-align:left;background:none;border:0;border-top:1px solid var(--g-line);padding:8px 0;min-height:44px;color:var(--g-ink);font:14px var(--g-font-ui);cursor:pointer}' +
      '.rp-achado span span{display:block}' +
      '.rp-consulta{display:flex;flex-wrap:wrap;justify-content:space-between;gap:8px;margin:4px 0 8px;font:12px var(--g-font-ui);color:var(--g-muted)}' +
      '.rp-mt{margin-left:auto;background:none;border:0;padding:6px 0;font:12px var(--g-font-ui);color:var(--g-muted);text-decoration:underline;cursor:pointer}';
    document.head.appendChild(st);
  }

  window.G2_REP = { versao: VERSAO, tela: tela, limpar: function () { S.rep = {}; } };
  try { console.info('[2Gather] repertório ' + VERSAO); } catch (e) { /* sem console */ }
})();
