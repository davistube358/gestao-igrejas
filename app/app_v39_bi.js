/* BI-1: Relatórios > Indicadores e Análises. Só leitura: calcula no aparelho sobre as pessoas e os GCs que o banco já
   entregou a este usuário (v39_list_people). Não cria RPC, não grava nada e não amplia acesso.
   Carregar DEPOIS do app.js (usa a ponte window.__gc). */
(function () {
  'use strict';
  if (window.G2_BI) return;
  var B = window.G2_BI = { versao: 'BI-1' };
  var S = { publico: 'ativos', lin: 'bairro', col: 'faixa', medida: 'qtd', celula: null, lista: '', limiteGC: 15, todos: false };
  var MIN = 5;   // menor grupo que vira "leitura automática": abaixo disso o percentual engana
  var FAIXAS = ['0–11', '12–17', '18–24', '25–34', '35–49', '50–64', '65+'];
  var ND = 'Não informado';

  function G() { return window.__gc || null; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function pc(n, t) { return t ? Math.round(n / t * 100) : 0; }
  function num(n) { return Number(n).toLocaleString('pt-BR'); }
  function norm(s) { return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim(); }
  function hojeD() { var d = new Date(); return new Date(d.getFullYear(), d.getMonth(), d.getDate()); }
  function dataDe(s) { var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(s || '')); return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null; }

  /* ── base ── */
  function idade(p) {
    var n = dataDe(p.nasc); if (!n) return null;
    var h = hojeD(), a = h.getFullYear() - n.getFullYear();
    if (h.getMonth() < n.getMonth() || (h.getMonth() === n.getMonth() && h.getDate() < n.getDate())) a--;
    return a >= 0 && a < 120 ? a : null;
  }
  function faixa(p) {
    var a = idade(p); if (a === null) return ND;
    return FAIXAS[a < 12 ? 0 : a < 18 ? 1 : a < 25 ? 2 : a < 35 ? 3 : a < 50 ? 4 : a < 65 ? 5 : 6];
  }
  function sexo(p) { var s = norm(p.sexo).charAt(0); return s === 'm' ? 'Masculino' : s === 'f' ? 'Feminino' : ND; }
  function situacao(p) { return p.status === 'Inativo' ? 'Inativo' : p.status === 'Em visita' ? 'Visitante' : 'Membro'; }
  function gcsAtivos() { return (G().db().gcs || []).filter(function (g) { return !g.deleted && g.status !== 'Inativo'; }); }
  /* gente da igreja: quem é só atendido pelo Instituto fica de fora */
  function todas() { return G().pessoas().filter(function (p) { return p.tipo !== 'Instituto' && p.status !== 'Instituto'; }); }
  function base() {
    var l = todas();
    if (S.publico === 'membros') return l.filter(function (p) { return situacao(p) === 'Membro'; });
    if (S.publico === 'visitantes') return l.filter(function (p) { return situacao(p) === 'Visitante'; });
    if (S.publico === 'inativos') return l.filter(function (p) { return situacao(p) === 'Inativo'; });
    if (S.publico === 'todos') return l;
    return l.filter(function (p) { return situacao(p) !== 'Inativo'; });
  }
  function contexto() {
    var mapa = {}; gcsAtivos().forEach(function (g) { mapa[g.id] = g; });
    return { gc: mapa, noGC: function (p) { return !!(mapa[p.gcId] || mapa[p.gcLiderId]); } };
  }
  /* bairros escritos de formas diferentes (acento, maiúscula, "Bairro - Cidade") contam como um só */
  function bairroLimpo(p) {
    var b = String(p.bairro || '').trim();
    if (!p.cidade) { var m = b.match(/^(.+?)\s+[-–]\s+(.{3,})$/); if (m) b = m[1].trim(); }
    return b;
  }
  function rotulos(lista, fn) {
    var v = {};
    lista.forEach(function (x) { var r = fn(x); if (!r) return; var k = norm(r); (v[k] = v[k] || {})[r] = (v[k][r] || 0) + 1; });
    var out = {};
    Object.keys(v).forEach(function (k) { out[k] = Object.keys(v[k]).sort(function (a, b) { return v[k][b] - v[k][a]; })[0]; });
    return function (x) { var r = fn(x); return r ? out[norm(r)] || r : ND; };
  }

  /* ── dimensões dos cruzamentos ── */
  var DIMS = [['bairro', 'Bairro'], ['cidade', 'Cidade'], ['faixa', 'Faixa etária'], ['sexo', 'Sexo'], ['situacao', 'Situação'], ['etapa', 'Etapa da jornada'],
    ['temgc', 'Participa de GC'], ['gc', 'GC'], ['canal', 'Como conheceu'], ['ano', 'Ano de chegada']];
  function nomeDim(k) { var d = DIMS.filter(function (x) { return x[0] === k; })[0]; return d ? d[1] : k; }
  function dimensao(k, lista, cx) {
    var fn = {
      bairro: rotulos(lista, bairroLimpo),
      cidade: rotulos(lista, function (p) { return String(p.cidade || '').trim(); }),
      faixa: faixa, sexo: sexo, situacao: situacao,
      etapa: function (p) { return p.jornada || ND; },
      temgc: function (p) { return cx.noGC(p) ? 'Em GC' : 'Sem GC'; },
      gc: function (p) { var g = cx.gc[p.gcId] || cx.gc[p.gcLiderId]; return g ? g.nome : 'Sem GC'; },
      canal: function (p) { return p.canal === 'kids' ? 'Kids' : p.canal || ND; },
      ano: function (p) { return String(p.prim || p.criadoEm || '').slice(0, 4) || ND; }
    }[k];
    var cont = {}; lista.forEach(function (p) { var r = fn(p); cont[r] = (cont[r] || 0) + 1; });
    var ordem = Object.keys(cont).sort(function (a, b) {
      if (a === ND) return 1; if (b === ND) return -1;
      if (k === 'faixa') return FAIXAS.indexOf(a) - FAIXAS.indexOf(b);
      if (k === 'ano') return a < b ? -1 : 1;
      return cont[b] - cont[a] || a.localeCompare(b, 'pt-BR');
    });
    return { de: fn, ordem: ordem, cont: cont };
  }

  /* ── peças ── */
  function kpi(v, rot, det, cls) { return '<div class="bi-kpi ' + (cls || '') + '"><span class="bi-v">' + v + '</span><span class="bi-l">' + rot + '</span>' + (det ? '<span class="bi-d">' + det + '</span>' : '') + '</div>'; }
  function titulo(t, sub) { return '<h2 class="g-section-title">' + t + '</h2>' + (sub ? '<p class="bi-sub">' + sub + '</p>' : ''); }
  function barraH(rot, n, max, det) {
    return '<div class="bi-barra"><span class="bi-br">' + esc(rot) + '</span><span class="bi-bt"><i style="width:' + (max ? Math.max(n ? 2 : 0, n / max * 100) : 0) + '%"></i></span><span class="bi-bn">' + num(n) + (det ? ' <small>' + det + '</small>' : '') + '</span></div>';
  }
  function vazio(t) { return '<div class="g-card"><div class="g-empty">' + t + '</div></div>'; }
  function seletor(k, val, ops, rot) {
    return '<label class="bi-sel"><span>' + rot + '</span><select class="g-select g-select--compact" data-bi-sel="' + k + '">' + ops.map(function (o) {
      return '<option value="' + esc(o[0]) + '"' + (String(val) === String(o[0]) ? ' selected' : '') + '>' + esc(o[1]) + '</option>'; }).join('') + '</select></label>';
  }
  function listaPessoas(l) {
    var max = 60;
    return '<div class="bi-pessoas">' + l.slice().sort(function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); }).slice(0, max).map(function (p) {
      var a = idade(p);
      return '<button type="button" data-bi="ficha|' + esc(p.id) + '"><b>' + esc(p.nome) + '</b><span>' + esc([situacao(p), a === null ? '' : a + ' anos', bairroLimpo(p)].filter(Boolean).join(' · ')) + '</span></button>';
    }).join('') + '</div>' + (l.length > max ? '<p class="bi-sub">Mostrando ' + max + ' de ' + l.length + '.</p>' : '');
  }

  /* ── indicadores ── */
  function grupos(l, cx) {
    var h = hojeD().getTime(), dias = function (p) { var d = dataDe(p.prim || p.criadoEm); return d ? Math.round((h - d.getTime()) / 864e5) : null; };
    return [
      { id: 'semgc', t: 'Membros sem GC', d: 'Fora da rede de cuidado', l: l.filter(function (p) { return situacao(p) === 'Membro' && !cx.noGC(p) && p.canal !== 'kids' && !(idade(p) !== null && idade(p) < 12); }) },
      { id: 'vis30', t: 'Visitantes há mais de 30 dias sem GC', d: 'Risco de não voltar', l: l.filter(function (p) { return situacao(p) === 'Visitante' && !cx.noGC(p) && p.canal !== 'kids' && dias(p) > 30; }) },
      { id: 'inat', t: 'Pessoas inativas', d: 'Candidatas a um contato de retorno', l: l.filter(function (p) { return situacao(p) === 'Inativo'; }) },
      { id: 'cad', t: 'Cadastros incompletos', d: 'Sem nascimento, sexo ou bairro', l: l.filter(function (p) { return situacao(p) !== 'Inativo' && (idade(p) === null || sexo(p) === ND || !bairroLimpo(p)); }) }
    ];
  }
  function bairros(l, cx) {
    var nome = rotulos(l, bairroLimpo), com = {}, m = {};
    gcsAtivos().forEach(function (g) { if (g.bairro) com[norm(g.bairro)] = (com[norm(g.bairro)] || 0) + 1; });
    l.forEach(function (p) {
      var r = nome(p); if (r === ND) return;
      var x = m[r] = m[r] || { nome: r, n: 0, gc: 0, mem: 0, vis: 0, gcs: com[norm(r)] || 0 };
      x.n++; if (cx.noGC(p)) x.gc++; if (situacao(p) === 'Visitante') x.vis++; else x.mem++;
    });
    return Object.keys(m).map(function (k) { return m[k]; }).sort(function (a, b) { return b.n - a.n || a.nome.localeCompare(b.nome, 'pt-BR'); });
  }
  function temBairroGC() { return gcsAtivos().some(function (g) { return g.bairro; }); }

  function leituras(l, cx, br, P) {
    var o = [], n = l.length, emGC = l.filter(cx.noGC).length;
    if (n < MIN) return o;
    if (P) {
      var no = todas().filter(function (p) { return P.noPer(p.prim); }).length, an = todas().filter(function (p) { return P.noAnt(p.prim); }).length;
      if (no || an) o.push([no >= an ? 'success' : 'warning', 'Chegaram <b>' + no + '</b> pessoas no período (' + esc(P.rot) + '), contra ' + an + ' no período anterior.']);
    }
    var alvo = br.filter(function (b) { return !b.gcs && b.n - b.gc >= 3; }).sort(function (a, b) { return (b.n - b.gc) - (a.n - a.gc); })[0];
    if (alvo && temBairroGC()) o.push(['info', '<b>' + esc(alvo.nome) + '</b> tem ' + (alvo.n - alvo.gc) + ' pessoas sem GC e nenhum GC no bairro: candidato a um novo GC.']);
    var porF = FAIXAS.map(function (f) { var g = l.filter(function (p) { return faixa(p) === f; }); return { f: f, n: g.length, p: pc(g.filter(cx.noGC).length, g.length) }; })
      .filter(function (x) { return x.n >= MIN && x.f !== FAIXAS[0]; }).sort(function (a, b) { return a.p - b.p; });
    if (porF.length > 1 && pc(emGC, n) - porF[0].p >= 10) o.push(['warning', 'Entre ' + porF[0].f + ' anos, só <b>' + porF[0].p + '%</b> estão em GC (a média é ' + pc(emGC, n) + '%).']);
    var fx = FAIXAS.map(function (f) { return [f, l.filter(function (p) { return faixa(p) === f; }).length]; }).sort(function (a, b) { return b[1] - a[1]; });
    var comI = l.filter(function (p) { return idade(p) !== null; }).length;
    if (comI >= MIN) o.push(['info', 'A maior faixa etária é <b>' + fx[0][0] + ' anos</b>: ' + pc(fx[0][1], comI) + '% de quem tem nascimento informado.']);
    var can = {}; todas().forEach(function (p) { if (p.canal && p.canal !== 'kids') { var c = can[p.canal] = can[p.canal] || [0, 0]; c[0]++; if (situacao(p) === 'Membro') c[1]++; } });
    var mc = Object.keys(can).filter(function (k) { return can[k][0] >= MIN; }).sort(function (a, b) { return can[b][1] / can[b][0] - can[a][1] / can[a][0]; });
    if (mc.length > 1) o.push(['success', '<b>' + esc(mc[0]) + '</b> é o canal que mais retém: ' + pc(can[mc[0]][1], can[mc[0]][0]) + '% de quem chegou por ele é membro hoje.']);
    var semI = n - comI;
    if (pc(semI, n) >= 20) o.push(['warning', '<b>' + pc(semI, n) + '%</b> estão sem data de nascimento: as análises por idade ainda mostram só parte da igreja.']);
    return o;
  }

  function piramide(l) {
    var d = FAIXAS.map(function (f) { var g = l.filter(function (p) { return faixa(p) === f; }); return { f: f, h: g.filter(function (p) { return sexo(p) === 'Masculino'; }).length, m: g.filter(function (p) { return sexo(p) === 'Feminino'; }).length }; });
    var max = Math.max.apply(null, d.map(function (x) { return Math.max(x.h, x.m); }));
    if (!max) return vazio('Informe nascimento e sexo nos cadastros para ver a pirâmide etária.');
    var fora = l.filter(function (p) { return faixa(p) === ND || sexo(p) === ND; }).length;
    return '<div class="g-card"><div class="bi-leg"><span><i class="bi-h"></i>Homens</span><span><i class="bi-m"></i>Mulheres</span></div>' + d.slice().reverse().map(function (x) {
      return '<div class="bi-pir" title="' + x.f + ' anos: ' + x.h + ' homens, ' + x.m + ' mulheres"><span class="bi-pn">' + x.h + '</span><span class="bi-pe"><i class="bi-h" style="width:' + (x.h / max * 100) + '%"></i></span><span class="bi-pf">' + x.f + '</span><span class="bi-pd"><i class="bi-m" style="width:' + (x.m / max * 100) + '%"></i></span><span class="bi-pn">' + x.m + '</span></div>';
    }).join('') + (fora ? '<p class="bi-sub">' + fora + ' pessoa(s) sem nascimento ou sexo ficaram fora do desenho.</p>' : '') + '</div>';
  }
  function caminho(l, cx) {
    var vivos = l.filter(function (p) { return situacao(p) !== 'Inativo'; });
    var mem = vivos.filter(function (p) { return situacao(p) === 'Membro'; }), gc = mem.filter(cx.noGC), lid = gc.filter(function (p) { return cx.gc[p.gcLiderId]; });
    var passos = [['Pessoas na igreja', vivos.length], ['São membros', mem.length], ['Membros em GC', gc.length], ['Lideram um GC', lid.length]];
    return '<div class="g-card">' + passos.map(function (x, i) { return barraH(x[0], x[1], vivos.length, i && passos[i - 1][1] ? pc(x[1], passos[i - 1][1]) + '% da etapa anterior' : ''); }).join('') + '</div>';
  }
  function chegadas(l) {
    var h = hojeD(), meses = [], i;
    for (i = 11; i >= 0; i--) { var d = new Date(h.getFullYear(), h.getMonth() - i, 1); meses.push({ k: d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2), r: ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'][d.getMonth()], n: 0, m: 0 }); }
    l.forEach(function (p) { var k = String(p.prim || '').slice(0, 7); meses.forEach(function (x) { if (x.k === k) { x.n++; if (situacao(p) === 'Membro') x.m++; } }); });
    var max = Math.max.apply(null, meses.map(function (x) { return x.n; }));
    if (!max) return vazio('Sem datas de chegada nos últimos 12 meses.');
    return '<div class="g-card"><div class="bi-cols">' + meses.map(function (x) {
      return '<div class="bi-col" title="' + x.r + '/' + x.k.slice(0, 4) + ': ' + x.n + ' chegaram, ' + x.m + ' são membros hoje"><b>' + (x.n || '') + '</b><span class="bi-ct"><i style="height:' + (x.n / max * 100) + '%"></i></span><small>' + x.r + '</small></div>';
    }).join('') + '</div><p class="bi-sub">Data da 1ª visita; em cadastros antigos, a data do cadastro.</p></div>';
  }
  function tabela(cab, linhas) {
    return '<div class="g-card bi-rolar"><table class="bi-tab"><thead><tr>' + cab.map(function (c) { return '<th>' + c + '</th>'; }).join('') + '</tr></thead><tbody>' +
      linhas.map(function (r) { return '<tr>' + r.map(function (c, i) { return i ? '<td>' + c + '</td>' : '<th scope="row">' + c + '</th>'; }).join('') + '</tr>'; }).join('') + '</tbody></table></div>';
  }
  function canais(cx) {
    var l = todas(), d = dimensao('canal', l, cx);
    var linhas = d.ordem.filter(function (k) { return k !== ND && k !== 'Kids'; }).map(function (k) {
      var g = l.filter(function (p) { return d.de(p) === k; });
      return [esc(k), g.length, pc(g.filter(function (p) { return situacao(p) === 'Membro'; }).length, g.length) + '%', pc(g.filter(cx.noGC).length, g.length) + '%'];
    });
    return linhas.length ? tabela(['Como conheceu', 'Chegaram', 'São membros', 'Estão em GC'], linhas) : vazio('Nenhum cadastro com "como conheceu" informado.');
  }
  function saudeGC() {
    var l = todas().filter(function (p) { return situacao(p) !== 'Inativo'; }), gcs = gcsAtivos();
    if (!gcs.length) return vazio('Nenhum GC ativo.');
    var t = gcs.map(function (g) { return { g: g, n: l.filter(function (p) { return p.gcId === g.id; }).length }; }).sort(function (a, b) { return b.n - a.n; });
    var multi = t.filter(function (x) { return x.n >= S.limiteGC; }), peq = t.filter(function (x) { return x.n < 4; }), soma = t.reduce(function (s, x) { return s + x.n; }, 0);
    var chip = function (x) { return '<button type="button" class="g-btn g-btn--sm g-btn--outline" data-bi="gc|' + esc(x.g.id) + '">' + esc(x.g.nome) + ' · ' + x.n + '</button>'; };
    return '<div class="g-card">' + seletor('limiteGC', S.limiteGC, [[10, '10 participantes'], [12, '12 participantes'], [15, '15 participantes'], [20, '20 participantes']], 'Hora de multiplicar a partir de') +
      '<div class="bi-kpis">' + kpi((soma / gcs.length).toLocaleString('pt-BR', { maximumFractionDigits: 1 }), 'Participantes por GC') + kpi(multi.length, 'Prontos para multiplicar') + kpi(peq.length, 'Com menos de 4 pessoas') + '</div>' +
      (multi.length ? '<p class="bi-sub">Para multiplicar</p><div class="bi-chips">' + multi.map(chip).join('') + '</div>' : '') +
      (peq.length ? '<p class="bi-sub">Precisam de reforço</p><div class="bi-chips">' + peq.map(chip).join('') + '</div>' : '') + '</div>';
  }

  function painel() {
    var l = todas(), cx = contexto(), vivos = l.filter(function (p) { return situacao(p) !== 'Inativo'; }), P = G().periodo ? G().periodo() : null;
    var mem = vivos.filter(function (p) { return situacao(p) === 'Membro'; }).length, emGC = vivos.filter(cx.noGC).length;
    var ids = vivos.map(idade).filter(function (a) { return a !== null; }).sort(function (a, b) { return a - b; });
    var mediana = ids.length ? ids[Math.floor(ids.length / 2)] : null;
    var fem = vivos.filter(function (p) { return sexo(p) === 'Feminino'; }).length, mas = vivos.filter(function (p) { return sexo(p) === 'Masculino'; }).length;
    var ok = vivos.filter(function (p) { return idade(p) !== null && sexo(p) !== ND && bairroLimpo(p); }).length;
    var novos = P ? l.filter(function (p) { return P.noPer(p.prim); }).length : 0, ant = P ? l.filter(function (p) { return P.noAnt(p.prim); }).length : 0;
    var br = bairros(vivos, cx), lt = leituras(vivos, cx, br, P), gr = grupos(l, cx);
    var h = '<div class="bi-kpis">' +
      kpi(num(vivos.length), 'Pessoas na igreja', num(mem) + ' membros · ' + num(vivos.length - mem) + ' visitantes') +
      (P ? kpi(num(novos), 'Chegaram no período', (novos >= ant ? '▲ ' : '▼ ') + Math.abs(novos - ant) + ' vs. anterior') : '') +
      kpi(pc(emGC, vivos.length) + '%', 'Participam de GC', num(vivos.length - emGC) + ' sem GC') +
      kpi(mediana === null ? '—' : mediana, 'Idade mediana', ids.length + ' com nascimento') +
      kpi(fem + mas ? pc(fem, fem + mas) + '%' : '—', 'Mulheres', fem + mas ? pc(mas, fem + mas) + '% homens' : '') +
      kpi(pc(ok, vivos.length) + '%', 'Cadastros completos', 'nascimento, sexo e bairro') + '</div>';
    if (lt.length) h += titulo('Leituras automáticas', 'Calculadas agora sobre os cadastros. Grupos com menos de ' + MIN + ' pessoas não entram.') +
      '<div class="bi-leituras">' + lt.map(function (x) { return '<div class="g-alert g-alert--' + x[0] + '"><span>' + x[1] + '</span></div>'; }).join('') + '</div>';
    h += titulo('Quem precisa de cuidado') + '<div class="bi-kpis">' + gr.map(function (g) {
      return '<button type="button" class="bi-kpi bi-bt-kpi' + (S.lista === g.id ? ' bi-on' : '') + '" aria-expanded="' + (S.lista === g.id) + '" data-bi="lista|' + g.id + '"><span class="bi-v">' + g.l.length + '</span><span class="bi-l">' + g.t + '</span><span class="bi-d">' + g.d + '</span></button>'; }).join('') + '</div>';
    var ab = gr.filter(function (g) { return g.id === S.lista; })[0];
    if (ab) h += '<div class="g-card"><b>' + ab.t + '</b>' + (ab.l.length ? listaPessoas(ab.l) : '<div class="g-empty">Ninguém nesta lista.</div>') + '</div>';
    h += '<div class="bi-duas"><section>' + titulo('Idade e sexo') + piramide(vivos) + '</section><section>' + titulo('Caminho de integração') + caminho(l, cx) +
      titulo('Chegadas nos últimos 12 meses') + chegadas(l) + '</section></div>';
    h += titulo('Bairros', temBairroGC() ? 'Onde as pessoas moram, quantas estão em GC e quantos GCs há em cada bairro.' : 'Informe o bairro nos GCs para cruzar com a moradia das pessoas.');
    h += br.length ? tabela(['Bairro', 'Pessoas', 'Membros', 'Visitantes', 'Em GC', 'GCs no bairro'], br.slice(0, S.todos ? br.length : 10).map(function (b) {
      return [esc(b.nome), b.n, b.mem, b.vis, pc(b.gc, b.n) + '%', b.gcs || (b.n - b.gc >= 3 ? '<span class="g-badge g-badge--warning">nenhum</span>' : '0')]; })) +
      (br.length > 10 ? '<button type="button" class="g-btn g-btn--ghost" data-bi="todos|">' + (S.todos ? 'Mostrar os 10 maiores' : 'Ver todos os ' + br.length + ' bairros') + '</button>' : '') : vazio('Nenhum cadastro com bairro.');
    h += titulo('Como chegaram e quem ficou') + canais(cx);
    h += titulo('Saúde da rede de GCs') + saudeGC();
    return h;
  }

  /* ── cruzamentos ── */
  var PRONTOS = [['bairro', 'faixa', 'Bairro × idade'], ['bairro', 'sexo', 'Bairro × sexo'], ['faixa', 'temgc', 'Idade × GC'], ['bairro', 'temgc', 'Bairro × GC'], ['canal', 'situacao', 'Canal × situação'], ['etapa', 'faixa', 'Jornada × idade']];
  function cruzar() {
    var l = base(), cx = contexto(), L = dimensao(S.lin, l, cx), C = dimensao(S.col, l, cx), m = {}, max = 0;
    l.forEach(function (p) { var k = L.de(p) + '\u0001' + C.de(p); (m[k] = m[k] || []).push(p); if (m[k].length > max) max = m[k].length; });
    return { l: l, L: L, C: C, m: m, max: max };
  }
  /* concentrações: célula muito acima do que se esperaria pela média da coluna */
  function destaques(x) {
    var o = [], n = x.l.length;
    x.L.ordem.forEach(function (a) {
      x.C.ordem.forEach(function (b) {
        var q = (x.m[a + '\u0001' + b] || []).length; if (a === ND || b === ND || q < MIN) return;
        var naLinha = q / x.L.cont[a], geral = x.C.cont[b] / n;
        if (geral && naLinha / geral >= 1.3) o.push({ a: a, b: b, q: q, v: naLinha / geral, p: Math.round(naLinha * 100), g: Math.round(geral * 100) });
      });
    });
    return o.sort(function (a, b) { return b.v - a.v; }).slice(0, 4);
  }
  function analises() {
    var x = cruzar(), ops = DIMS;
    var h = '<div class="g-card"><div class="bi-chips">' + PRONTOS.map(function (p) {
      return '<button type="button" class="g-btn g-btn--sm ' + (S.lin === p[0] && S.col === p[1] ? 'g-btn--primary' : 'g-btn--outline') + '" data-bi="pronto|' + p[0] + '|' + p[1] + '">' + p[2] + '</button>'; }).join('') + '</div>' +
      '<div class="bi-filtros">' + seletor('lin', S.lin, ops, 'Linhas') + seletor('col', S.col, ops, 'Colunas') +
      seletor('publico', S.publico, [['ativos', 'Membros e visitantes'], ['membros', 'Só membros'], ['visitantes', 'Só visitantes'], ['inativos', 'Só inativos'], ['todos', 'Todos os cadastros']], 'Quem entra') +
      seletor('medida', S.medida, [['qtd', 'Quantidade'], ['pct', '% da linha']], 'Mostrar') + '</div></div>';
    if (!x.l.length) return h + vazio('Ninguém neste filtro.');
    var d = destaques(x);
    if (d.length) h += titulo('O que chama atenção') + '<div class="bi-leituras">' + d.map(function (r) {
      return '<div class="g-alert g-alert--info"><span><b>' + esc(r.a) + '</b> × <b>' + esc(r.b) + '</b>: ' + r.p + '% do grupo (' + r.q + ' pessoas), contra ' + r.g + '% no geral.</span></div>'; }).join('') + '</div>';
    h += titulo(esc(nomeDim(S.lin)) + ' × ' + esc(nomeDim(S.col)), num(x.l.length) + ' pessoas. Toque em um número para ver os nomes.');
    h += '<div class="g-card bi-rolar"><table class="bi-tab bi-calor"><thead><tr><th>' + esc(nomeDim(S.lin)) + '</th>' + x.C.ordem.map(function (c) { return '<th>' + esc(c) + '</th>'; }).join('') + '<th>Total</th></tr></thead><tbody>' +
      x.L.ordem.map(function (a, i) {
        return '<tr><th scope="row">' + esc(a) + '</th>' + x.C.ordem.map(function (b, j) {
          var q = (x.m[a + '\u0001' + b] || []).length; if (!q) return '<td class="bi-z">·</td>';
          var f = S.medida === 'pct' ? q / x.L.cont[a] : q / x.max, forca = Math.round(12 + f * 80);
          return '<td><button type="button" class="' + (forca > 55 ? 'bi-forte' : '') + '" style="--bi-f:' + forca + '%" data-bi="cel|' + i + '|' + j + '" title="' + esc(a) + ' · ' + esc(b) + ': ' + q + '">' + (S.medida === 'pct' ? pc(q, x.L.cont[a]) + '%' : q) + '</button></td>';
        }).join('') + '<td class="bi-tot">' + x.L.cont[a] + '</td></tr>';
      }).join('') + '<tr><th scope="row">Total</th>' + x.C.ordem.map(function (c) { return '<td class="bi-tot">' + x.C.cont[c] + '</td>'; }).join('') + '<td class="bi-tot">' + x.l.length + '</td></tr></tbody></table></div>';
    if (S.celula) {
      var a = x.L.ordem[S.celula[0]], b = x.C.ordem[S.celula[1]], lp = x.m[a + '\u0001' + b];
      if (lp) h += '<div class="g-card"><b>' + esc(a) + ' · ' + esc(b) + '</b> (' + lp.length + ')' + listaPessoas(lp) + '</div>';
    }
    return h + '<button type="button" class="g-btn g-btn--outline" data-bi="csv|">Baixar esta tabela (CSV)</button>';
  }
  function baixar() {
    var x = cruzar(), cel = function (v) { v = String(v); if (/^[=+\-@]/.test(v)) v = "'" + v; return /[;"\n\r]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v; };
    var linhas = [[nomeDim(S.lin) + ' x ' + nomeDim(S.col)].concat(x.C.ordem, ['Total'])].concat(x.L.ordem.map(function (a) {
      return [a].concat(x.C.ordem.map(function (b) { return (x.m[a + '\u0001' + b] || []).length; }), [x.L.cont[a]]); }));
    var blob = new Blob(['\ufeff' + linhas.map(function (r) { return r.map(cel).join(';'); }).join('\r\n')], { type: 'text/csv;charset=utf-8' });
    var a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'analise-' + S.lin + '-' + S.col + '.csv';
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(function () { URL.revokeObjectURL(a.href); }, 2000);
  }

  B.html = function (aba) {
    if (!G() || !G().pessoas) return '';
    if (aba !== 'modulos' && !G().pessoas().length) return vazio('Carregando os cadastros. Se não aparecer, seu acesso não inclui a lista de pessoas.');
    estilo();
    return '<div class="bi">' + (aba === 'modulos' && window.G2_BIMOD ? window.G2_BIMOD.html() : aba === 'analises' ? analises() : painel()) + '</div>';
  };

  /* BI-3: exportação. completo = a aba sem os cortes da tela; extras = as listas com nomes, para a planilha */
  B.completo = function (aba) { var antes = S.todos, lista = S.lista, cel = S.celula; S.todos = true; S.lista = ''; S.celula = null; try { return B.html(aba); } finally { S.todos = antes; S.lista = lista; S.celula = cel; } };
  B.extras = function (aba) {
    if (aba !== 'painel' && aba !== 'analises') return [];
    var cx = contexto(), cab = ['Nome', 'Situação', 'Idade', 'Sexo', 'Bairro', 'Cidade', 'GC', 'Etapa da jornada', 'Como conheceu', 'Telefone'];
    var linhas = function (l) {
      return [cab].concat(l.slice().sort(function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); }).map(function (p) {
        var g = cx.gc[p.gcId] || cx.gc[p.gcLiderId], a = idade(p);
        return [p.nome, situacao(p), a === null ? '' : String(a), sexo(p) === ND ? '' : sexo(p), bairroLimpo(p), p.cidade || '', g ? g.nome : '', p.jornada || '', p.canal || '', p.fone || ''];
      }));
    };
    if (aba === 'analises') return [{ nome: 'Pessoas', linhas: linhas(base()) }];
    return grupos(todas(), cx).filter(function (g) { return g.l.length; }).map(function (g) { return { nome: g.t, linhas: linhas(g.l) }; });
  };

  B.ui = { esc: esc, kpi: kpi, barraH: barraH, tabela: tabela, titulo: titulo, vazio: vazio, pc: pc, num: num };

  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-bi]'); if (!t) return;
    var v = t.getAttribute('data-bi').split('|'), ac = v[0];
    if (ac === 'ficha') { if (G().abrirPessoa) G().abrirPessoa(v[1]); return; }
    if (ac === 'gc') { if (G().abrirGC) G().abrirGC(v[1]); return; }
    if (ac === 'csv') { baixar(); return; }
    if (ac === 'lista') S.lista = S.lista === v[1] ? '' : v[1];
    else if (ac === 'todos') S.todos = !S.todos;
    else if (ac === 'pronto') { S.lin = v[1]; S.col = v[2]; S.celula = null; }
    else if (ac === 'cel') S.celula = [+v[1], +v[2]];
    G().render();
  });
  document.addEventListener('change', function (ev) {
    var k = ev.target.getAttribute && ev.target.getAttribute('data-bi-sel'); if (!k) return;
    S[k] = k === 'limiteGC' ? +ev.target.value : ev.target.value; S.celula = null; G().render();
  });

  function estilo() {
    if (document.getElementById('bi-css')) return;
    var s = document.createElement('style'); s.id = 'bi-css';
    s.textContent = [
      '.bi{display:flex;flex-direction:column;gap:12px;min-width:0}.bi section{min-width:0}',
      '.bi-kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px}',
      '.bi-kpi{display:flex;flex-direction:column;gap:2px;text-align:left;background:var(--g-surface);border:var(--g-border);border-radius:14px;padding:14px;box-shadow:var(--g-shadow);color:var(--g-graphite);font:inherit;min-width:0}',
      '.bi-v{font-family:var(--g-font-display,Manrope);font-size:26px;font-weight:800;color:var(--g-ink);font-variant-numeric:tabular-nums}.bi-l{font-size:13px;font-weight:600}.bi-d{font-size:11.5px;color:var(--g-muted)}',
      '.bi-kpi.bi-al .bi-v{color:var(--g-danger-ink)}.bi-bt-kpi{cursor:pointer}.bi-bt-kpi.bi-on{border-color:var(--g-coral);background:var(--g-coral-soft)}',
      '.bi button:focus-visible,.bi select:focus-visible{outline:none;box-shadow:var(--g-focus)}',
      '.bi-sub{font-size:12px;color:var(--g-muted);margin:2px 0;line-height:1.5}.bi-leituras{display:flex;flex-direction:column;gap:8px}',
      '.bi-duas{display:grid;grid-template-columns:minmax(0,1fr);gap:12px}@media(min-width:1100px){.bi-duas{grid-template-columns:minmax(0,1fr) minmax(0,1fr)}}',
      '.bi-barra{display:grid;grid-template-columns:minmax(90px,150px) minmax(0,1fr) auto;gap:10px;align-items:center;font-size:13px;padding:5px 0}',
      '.bi-bt{background:var(--g-cloud);border-radius:4px;height:12px;overflow:hidden}.bi-bt i{display:block;height:100%;background:var(--g-chart-1);border-radius:0 4px 4px 0}',
      '.bi-bn{font-weight:700;font-variant-numeric:tabular-nums;text-align:right}.bi-bn small{display:block;font-weight:400;font-size:10.5px;color:var(--g-muted)}',
      '.bi-leg{display:flex;justify-content:center;gap:18px;font-size:12px;margin-bottom:8px}.bi-leg i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-right:5px}',
      '.bi i.bi-h{background:var(--g-chart-1)}.bi i.bi-m{background:var(--g-chart-5)}',
      '.bi-pir{display:grid;grid-template-columns:28px minmax(0,1fr) 46px minmax(0,1fr) 28px;gap:4px;align-items:center;font-size:12px;padding:3px 0}',
      '.bi-pe,.bi-pd{display:flex;height:14px}.bi-pe{justify-content:flex-end}.bi-pe i{border-radius:4px 0 0 4px}.bi-pd i{border-radius:0 4px 4px 0}',
      '.bi-pf{text-align:center;color:var(--g-muted)}.bi-pn{text-align:center;font-variant-numeric:tabular-nums}',
      '.bi-cols{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:2px}.bi-col{display:flex;flex-direction:column;align-items:center;gap:3px;font-size:11px}',
      '.bi-col b{height:14px}.bi-ct{display:flex;align-items:flex-end;height:90px;width:100%;justify-content:center}.bi-ct i{display:block;width:70%;max-width:22px;background:var(--g-chart-1);border-radius:4px 4px 0 0}.bi-col small{color:var(--g-muted)}',
      '.bi-rolar{overflow-x:auto;padding:8px}.bi-tab{width:100%;border-collapse:collapse;font-size:12.5px;font-variant-numeric:tabular-nums}',
      '.bi-tab th,.bi-tab td{padding:7px 8px;border-bottom:var(--g-border);text-align:center}.bi-tab thead th{color:var(--g-muted);font-weight:600;font-size:11.5px;white-space:nowrap}',
      '.bi-tab tr>:first-child{text-align:left;position:sticky;left:0;background:var(--g-surface);font-weight:600}',
      '.bi-calor td{padding:1px}.bi-calor td button{width:100%;min-width:44px;min-height:34px;border:0;border-radius:6px;cursor:pointer;font:inherit;background:color-mix(in srgb,var(--g-chart-1) var(--bi-f),var(--g-surface));color:var(--g-graphite)}',
      '.bi-calor td button.bi-forte{color:var(--g-surface)}.bi-z{color:var(--g-muted)}.bi-tot{font-weight:700}',
      '.bi-chips{display:flex;flex-wrap:wrap;gap:6px}.bi-filtros{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:10px;margin-top:10px}',
      '.bi-sel{display:flex;flex-direction:column;gap:3px;font-size:11.5px;color:var(--g-muted);margin:0}',
      '.bi-pessoas{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:6px;margin-top:8px}',
      '.bi-pessoas button{display:flex;flex-direction:column;text-align:left;background:var(--g-surface);border:var(--g-border);border-radius:10px;padding:8px 10px;cursor:pointer;font:inherit;color:var(--g-graphite);min-width:0}.bi-pessoas span{font-size:11.5px;color:var(--g-muted)}'
    ].join('\n');
    document.head.appendChild(s);
  }
})();
