// Publica o tutorial na Ajuda do app (app/ajuda/). Rodar depois de material.mjs e video.py.
// Os vídeos ficam no YouTube (não vão para o repositório). uso: node ajuda.mjs <pasta privada do tutorial kids>
import { readFileSync, writeFileSync, mkdirSync, copyFileSync, rmSync } from 'node:fs';
import path from 'node:path';
import { RAIZ } from './cdp.mjs';
import { PARTES, PROBLEMAS } from './roteiro.mjs';

const PRIV = process.argv[2];
const passos = JSON.parse(readFileSync(path.join(PRIV, 'telas', 'passos.json'), 'utf8'));
const AJ = path.join(RAIZ, 'app', 'ajuda'), K = path.join(AJ, 'kids'), IMG = path.join(K, 'img');
rmSync(IMG, { recursive: true, force: true }); mkdirSync(IMG, { recursive: true });
for (const p of passos) copyFileSync(path.join(RAIZ, 'docs', 'tutorial', 'kids', '_quadros', p.arq.replace('.png', '.jpg')), path.join(IMG, p.arq.replace('.png', '.jpg')));
copyFileSync(path.join(PRIV, '2Gather_Tutorial_Kids.pdf'), path.join(K, 'tutorial-kids.pdf'));
/* Endereço de cada vídeo no YouTube: preencher depois de subir; vazio = não mostra o botão. */
const YOUTUBE = [['O líder prepara', 'https://youtu.be/U6nXN2Yf2A4'], ['O voluntário usa o app', 'https://youtu.be/ogKcooRymik'], ['No dia do culto', 'https://youtu.be/ynd5MgpC3Aw'], ['Dados em dia', 'https://youtu.be/Kf4KzWuAjWw']];
for (const f of ['tutorial-kids.mp4', 'tutorial-kids-1-lider.mp4', 'tutorial-kids-2-voluntario.mp4', 'tutorial-kids-3-dia-do-culto.mp4', 'tutorial-kids-4-dados-em-dia.mp4']) rmSync(path.join(K, f), { force: true });
const videos = YOUTUBE.filter(v => v[1]);

const inicio = JSON.parse(readFileSync(path.join(PRIV, 'capitulos.json'), 'utf8'));
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
const logo = readFileSync(path.join(RAIZ, 'design', 'reference', 'dashboard.html'), 'utf8').match(/<a class="g-logo ".*?<\/a>/s)[0]
  .replace('href="#"', 'href="APP"');
const pagina = (titulo, raiz, app, corpo) => `<!doctype html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${titulo} · 2Gather</title>
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Manrope:wght@600;700;800&display=swap" rel="stylesheet">
<link rel="stylesheet" href="${raiz}design/tokens.css">
<link rel="stylesheet" href="${app}ajuda/ajuda.css">
</head>
<body>
<header class="aj-topo">${logo.replace('APP', app + 'index.html')}<a class="g-btn g-btn--outline" href="${app}index.html">Voltar ao app</a></header>
<main class="aj">
${corpo}
</main>
</body>
</html>
`;

const caps = [];
for (const p of passos) { let c = caps[caps.length - 1]; if (!c || c.n !== p.cap) caps.push(c = { n: p.cap, t: p.capitulo, quem: p.quem, parte: p.parte, obj: p.obj, fim: p.fim, passos: [] }); c.passos.push(p); }
const mmss = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;

writeFileSync(path.join(AJ, 'ajuda.css'), `body{background:var(--g-canvas);color:var(--g-ink);font-family:var(--g-font-ui)}
.aj-topo{display:flex;justify-content:space-between;align-items:center;gap:var(--g-space-3, 12px);max-width:960px;margin:0 auto;padding:16px}
.aj{max-width:960px;margin:0 auto;padding:0 16px 48px}
.aj p{line-height:1.5}
.aj-sub{color:var(--g-muted);margin:4px 0 16px}
.aj-acoes{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}
.aj-pr dt{font-weight:700;margin-top:14px}
.aj-pr dd{margin:4px 0 0;line-height:1.5}
.aj-parte{font-family:var(--g-font-display);font-size:15px;margin:16px 0 0}
.aj-ind{list-style:none;padding:0;margin:0}
.aj-ind a{display:flex;justify-content:space-between;gap:12px;padding:12px 0;border-bottom:1px solid var(--g-line);color:var(--g-ink);text-decoration:none}
.aj-ind span{color:var(--g-muted);white-space:nowrap}
.aj section{margin-top:32px}
.aj-passos{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:16px;margin-top:12px}
.aj-passos figure{margin:0}
.aj-passos img{width:100%;height:auto;border:1px solid var(--g-line);border-radius:var(--g-r-lg);display:block}
.aj-passos figcaption{font-size:14px;line-height:1.45;margin-top:8px}
`);

writeFileSync(path.join(AJ, 'index.html'), pagina('Ajuda', '../../', '../', `<h1 class="g-h1">Ajuda</h1>
<p class="aj-sub">Treinamento do 2Gather, módulo por módulo.</p>
<div class="g-card"><h2 class="g-h3">Kids</h2><p class="aj-sub">Configuração, equipe, escala, cadastro das crianças, entrada, retirada e atualização de dados.</p>
<a class="g-btn g-btn--primary" href="kids/index.html">Abrir o tutorial</a></div>`));

writeFileSync(path.join(K, 'index.html'), pagina('Tutorial do Kids', '../../../', '../../', `<h1 class="g-h1">Módulo Kids</h1>
<p class="aj-sub">Do ministério configurado à entrega das crianças. As telas mostram pessoas e dados fictícios; o círculo destacado mostra onde tocar.</p>
<div class="aj-acoes"><a class="g-btn g-btn--primary" href="tutorial-kids.pdf" download>Baixar o PDF</a><a class="g-btn g-btn--outline" href="#problemas">Problemas comuns</a><a class="g-btn g-btn--outline" href="../index.html">Outros tutoriais</a></div>
${videos.length ? `<div class="aj-acoes">${videos.map(v => `<a class="g-btn g-btn--outline" href="${v[1]}" target="_blank" rel="noopener">Vídeo: ${v[0]}</a>`).join('')}</div>` : ''}
<section class="g-card"><h2 class="g-h3">Capítulos</h2>${[...new Set(caps.map(c => c.parte))].map(pt => `<h3 class="aj-parte">${esc(PARTES[pt].t)}</h3><ol class="aj-ind">${caps.filter(c => c.parte === pt).map(c => `<li><a href="#c${c.n}">${c.n}. ${esc(c.t)}</a></li>`).join('')}</ol>`).join('')}</section>
<section id="problemas" class="g-card"><h2 class="g-h3">Problemas comuns</h2><dl class="aj-pr">${PROBLEMAS.map(([q, r]) => `<dt>${esc(q)}</dt><dd>${esc(r)}</dd>`).join('')}</dl></section>
${caps.map(c => `<section id="c${c.n}"><h2 class="g-h2">${c.n}. ${esc(c.t)}</h2><p class="aj-sub">${esc(PARTES[c.parte].t)} · Quem faz: ${esc(c.quem)}</p><p><b>Objetivo:</b> ${esc(c.obj)}</p><div class="aj-passos">${c.passos.map(p => `<figure><img loading="lazy" width="520" height="1126" alt="Tela do passo ${p.n}" src="img/${p.arq.replace('.png', '.jpg')}"><figcaption><b>${p.n}.</b> ${esc(p.txt)}</figcaption></figure>`).join('')}</div><p><b>Resultado:</b> ${esc(c.fim)}</p></section>`).join('\n')}`));
/* índice que a barra de busca do app consulta (ajuda/indice.js) */
const CHAVES = { 1: 'kids ministerio inicio abas', 2: 'criar novo ministerio', 3: 'configurar sala idade capacidade funcao', 4: 'equipe time voluntario incluir adicionar', 5: 'restricao junto limite', 6: 'escala gerar publicar automatica', 7: 'ajustar trocar professor avisar confirmacao', 8: 'inicio minhas escalas', 9: 'perfil indisponivel indisponibilidade folga viagem dia', 10: 'responder aceitar recusar troca confirmar escala', 11: 'cadastrar crianca filho familia responsavel foto autorizacao', 12: 'entrada chegada chegou codigo etiqueta checkin', 13: 'mensagem chamar responsavel trocar sala culto', 14: 'saida sair retirada retirar entregar buscar codigo perdeu etiqueta', 15: 'atualizar dados foto autorizacao vencida qrcode telefone completou anos' };
const indice = [
  ...caps.map(c => ({ t: c.t, d: 'Ver o passo a passo · Kids', url: `ajuda/kids/index.html#c${c.n}`, k: CHAVES[c.n] || c.t })),
  ...PROBLEMAS.map(([q]) => ({ t: q, d: 'Problema comum · Kids', url: 'ajuda/kids/index.html#problemas', k: q }))
];
writeFileSync(path.join(AJ, 'indice.js'), `/* Gerado por docs/tutorial/kids/ajuda.mjs. A barra de busca do app consulta este índice (nada é enviado). */
(function (g) {
  var ITENS = ${JSON.stringify(indice.map(i => ({ m: 'ministerios', ...i })))};
  var VAZIAS = ' quero queria gostaria preciso como onde posso consigo fazer faco para pra um uma o a os as de da do das dos no na em meu minha e ou que me eu por com nao esta ';
  var GERAIS = ' kids crianca criancas ministerio cadastrar cadastro ';
  var AJUDA = ' ajuda tutorial duvida duvidas aprender manual ';
  function limpa(s) { return String(s || '').normalize('NFD').replace(/[\\u0300-\\u036f]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(function (w) { return w && VAZIAS.indexOf(' ' + w + ' ') < 0; }); }
  function igual(a, b) { return a === b || (a.length > 3 && b.length > 3 && a.slice(0, 5) === b.slice(0, 5)); }
  /** até 3 capítulos ou problemas para a frase digitada */
  function buscar(q) {
    var ws = limpa(q), pede = false;
    ws = ws.filter(function (w) { if (AJUDA.indexOf(' ' + w + ' ') < 0) return true; pede = true; return false; });
    var achados = ITENS.map(function (it, i) {
      var ks = limpa(it.k), n = 0;
      ws.forEach(function (w) { if (ks.some(function (k) { return igual(w, k); })) n += GERAIS.indexOf(' ' + w + ' ') < 0 ? 2 : 1; });
      return { n: n, i: i, it: it };
    }).filter(function (x) { return x.n > 1; }).sort(function (a, b) { return b.n - a.n || a.i - b.i; });
    if (achados.length) return achados.filter(function (x) { return x.n >= achados[0].n - 1; }).slice(0, 3).map(function (x) { return x.it; });
    var kids = ws.some(function (w) { return ' kids crianca criancas '.indexOf(' ' + w + ' ') >= 0; });
    return pede || kids ? [{ m: 'ministerios', t: 'Tutorial do Kids', d: 'Ver o passo a passo completo', url: 'ajuda/kids/index.html' }] : [];
  }
  g.G2_AJUDA = { buscar: buscar };
})(typeof window !== 'undefined' ? window : globalThis);
`);
console.log('ajuda ok:', passos.length, 'passos,', caps.length, 'capítulos');
