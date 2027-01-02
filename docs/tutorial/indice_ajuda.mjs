// Junta a Ajuda de todos os módulos: cada módulo grava docs/tutorial/<módulo>/indice.json e este arquivo
// regera a busca central (app/ajuda/indice.js) e a capa (app/ajuda/index.html). Assim um módulo não apaga o outro.
import { readFileSync, writeFileSync, readdirSync, existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
const AJ = path.join(AQUI, '..', '..', 'app', 'ajuda');

/** dados = { ordem, nome, resumo, modulos (ids de módulo do app que podem ver), nomes (palavras que citam o módulo), gerais, itens: [{t,d,url,k}] } */
export function publicar(mod, dados, pagina) {
  writeFileSync(path.join(AQUI, mod, 'indice.json'), JSON.stringify(dados, null, 1) + '\n');
  const mods = readdirSync(AQUI, { withFileTypes: true })
    .filter(d => d.isDirectory() && existsSync(path.join(AQUI, d.name, 'indice.json')))
    .map(d => ({ id: d.name, ...JSON.parse(readFileSync(path.join(AQUI, d.name, 'indice.json'), 'utf8')) }))
    .sort((a, b) => a.ordem - b.ordem);
  writeFileSync(path.join(AJ, 'index.html'), pagina('Ajuda', '../../', '../', `<h1 class="g-h1">Ajuda</h1>
<p class="aj-sub">Treinamento do 2Gather, módulo por módulo.</p>
${mods.map(m => `<div class="g-card"><h2 class="g-h3">${m.nome}</h2><p class="aj-sub">${m.resumo}</p>
<a class="g-btn g-btn--primary" href="${m.id}/index.html">Abrir o tutorial</a></div>`).join('\n')}`));
  const M = mods.map(m => ({ id: m.id, nome: m.nome, modulos: m.modulos, nomes: m.nomes, gerais: m.gerais, itens: m.itens }));
  writeFileSync(path.join(AJ, 'indice.js'), `/* Gerado por docs/tutorial/indice_ajuda.mjs. A barra de busca do app consulta este índice (nada é enviado). */
(function (g) {
  var MODS = ${JSON.stringify(M)};
  var VAZIAS = ' quero queria gostaria preciso como onde posso consigo fazer faco para pra um uma o a os as de da do das dos no na em meu minha e ou que me eu por com nao esta ';
  var AJUDA = ' ajuda tutorial duvida duvidas aprender manual ';
  function limpa(s) { return String(s || '').normalize('NFD').replace(/[\\u0300-\\u036f]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(function (w) { return w && VAZIAS.indexOf(' ' + w + ' ') < 0; }); }
  function igual(a, b) { return a === b || (a.length > 3 && b.length > 3 && a.slice(0, 5) === b.slice(0, 5)); }
  function tem(lista, w) { return (' ' + lista + ' ').indexOf(' ' + w + ' ') >= 0; }
  /** até 3 capítulos ou problemas por módulo; o app mostra só os do módulo que a pessoa abre */
  function buscar(q) {
    var ws = limpa(q), pede = false, r = [];
    ws = ws.filter(function (w) { if (!tem(AJUDA, w)) return true; pede = true; return false; });
    var citados = MODS.filter(function (m) { return ws.some(function (w) { return tem(m.nomes, w); }); });
    (citados.length ? citados : MODS).forEach(function (m) {
      var achados = m.itens.map(function (it, i) {
        var ks = limpa(it.k), n = 0;
        ws.forEach(function (w) { if (ks.some(function (k) { return igual(w, k); })) n += tem(m.gerais, w) ? 1 : 2; });
        return { n: n, i: i, it: it };
      }).filter(function (x) { return x.n > 1; }).sort(function (a, b) { return b.n - a.n || a.i - b.i; });
      var lista = achados.filter(function (x) { return x.n >= achados[0].n - 1; }).slice(0, 3).map(function (x) { return x.it; });
      if (!lista.length && (pede || citados.length)) lista = [{ t: 'Tutorial do ' + m.nome, d: 'Ver o passo a passo completo', url: 'ajuda/' + m.id + '/index.html' }];
      lista.forEach(function (it) { m.modulos.forEach(function (k) { r.push({ m: k, t: it.t, d: it.d, url: it.url }); }); });
    });
    return r;
  }
  g.G2_AJUDA = { buscar: buscar };
})(typeof window !== 'undefined' ? window : globalThis);
`);
  return mods.length;
}
