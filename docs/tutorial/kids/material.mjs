// Gera o PDF passo a passo, o roteiro da narração e os quadros 1920x1080 do vídeo a partir das capturas.
// uso: node material.mjs <pasta privada do tutorial kids>   (a pasta tem telas/ com passos.json)
import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { abrir, espera, RAIZ } from './cdp.mjs';
import { ABERTURA, FIM, PARTES, PROBLEMAS } from './roteiro.mjs';

const PRIV = process.argv[2];
const passos = JSON.parse(readFileSync(path.join(PRIV, 'telas', 'passos.json'), 'utf8'));
const TMP = path.join(AQUIDIR(), '_quadros'); mkdirSync(TMP, { recursive: true });
function AQUIDIR() { return path.join(RAIZ, 'docs', 'tutorial', 'kids'); }
mkdirSync(path.join(PRIV, 'quadros'), { recursive: true });

// miniaturas JPEG (PDF leve)
execFileSync('python', ['-c', `
import sys,glob,os
from PIL import Image
o=sys.argv[2]
for f in glob.glob(os.path.join(sys.argv[1],'p*.png')):
    Image.open(f).convert('RGB').resize((520,1126),Image.LANCZOS).save(os.path.join(o,os.path.basename(f)[:-4]+'.jpg'),quality=82)
`, path.join(PRIV, 'telas'), TMP]);

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
const tokens = readFileSync(path.join(RAIZ, 'design', 'tokens.css'), 'utf8');
const ref = readFileSync(path.join(RAIZ, 'design', 'reference', 'dashboard.html'), 'utf8');
const logo = ref.match(/<a class="g-logo ".*?<\/a>/s)[0];
const head = css => `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Manrope:wght@600;700;800&display=swap" rel="stylesheet">
<style>${tokens}
*{box-sizing:border-box;margin:0;padding:0;-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:var(--g-font-ui);color:var(--g-ink)}
h1,h2,h3{font-family:var(--g-font-display, Manrope)}
${css}</style></head><body>`;

// capítulos
const caps = [];
for (const p of passos) { let c = caps[caps.length - 1]; if (!c || c.n !== p.cap) caps.push(c = { n: p.cap, t: p.capitulo, quem: p.quem, parte: p.parte, obj: p.obj, fim: p.fim, passos: [] }); c.passos.push(p); }

// ---------- PDF ----------
const paginas = [];
for (const c of caps) for (let i = 0; i < c.passos.length; i += 6) paginas.push({ c, cont: i > 0, l: c.passos.slice(i, i + 6) });
const total = paginas.length + 2;
let html = head(`
@page{size:A4;margin:0}
.pg{width:210mm;height:296.6mm;padding:11mm 12mm 9mm;position:relative;overflow:hidden;page-break-after:always;background:var(--g-surface, white)}
.g-logo{text-decoration:none}
.topo{display:flex;justify-content:space-between;align-items:center;font-size:9pt;color:var(--g-muted, gray)}
h2{font-size:15pt;margin:4mm 0 0.6mm}
.quem{font-size:9pt;color:var(--g-muted, gray);margin-bottom:3.5mm}
.gr{display:grid;grid-template-columns:repeat(3,1fr);gap:4mm}
.it img{display:block;width:42.5mm;margin:0 auto;border:0.3mm solid var(--g-line, lightgray);border-radius:3mm}
.it p{font-size:8.6pt;line-height:1.32;margin-top:1.6mm;display:flex;gap:1.6mm}
.it b{flex:0 0 auto;width:5.4mm;height:5.4mm;border-radius:50%;background:var(--g-coral);color:var(--g-ink);font-size:7.6pt;display:flex;align-items:center;justify-content:center}
.pe{position:absolute;bottom:4mm;left:12mm;right:12mm;display:flex;justify-content:space-between;font-size:8pt;color:var(--g-muted, gray)}
.capa h1{font-size:34pt;margin:9mm 0 2mm}
.capa .sub{font-size:13pt;color:var(--g-muted, gray);margin-bottom:5mm}
.ind{list-style:none;font-size:10.5pt}
.ind li.pt{display:block;font-weight:700;font-family:var(--g-font-display);border:0;padding:4mm 0 0.5mm}
.ind li{display:flex;justify-content:space-between;padding:1.5mm 0;border-bottom:0.3mm solid var(--g-line, lightgray)}
.ind span{color:var(--g-muted, gray);font-size:9.5pt}
.obj{font-size:9.5pt;margin-bottom:3mm;line-height:1.35}
.fim{font-size:9.5pt;margin-top:3mm;font-weight:600}
.pr{border-bottom:0.3mm solid var(--g-line, lightgray);padding:3.6mm 0;font-size:10.5pt;line-height:1.45}
.pr b{display:block;font-family:var(--g-font-display);font-size:11.5pt;margin-bottom:0.8mm}
.nota{margin-top:5mm;font-size:9pt;color:var(--g-muted, gray);line-height:1.45}
`);
html += `<section class="pg capa">${logo}<h1>${esc(ABERTURA.titulo)}</h1><div class="sub">${esc(ABERTURA.sub)}</div><ol class="ind">` +
  caps.map((c, i) => (i === 0 || caps[i - 1].parte !== c.parte ? `<li class="pt">${esc(PARTES[c.parte].t)}</li>` : '') + `<li>${c.n}. ${esc(c.t)}<span>${esc(c.quem)} · pág. ${paginas.findIndex(p => p.c === c) + 2}</span></li>`).join('') +
  `<li class="pt">Consulta rápida</li><li>Problemas comuns<span>pág. ${total}</span></li></ol><p class="nota">As telas são do 2Gather com pessoas e dados fictícios de demonstração. O círculo destacado mostra onde tocar.</p><div class="pe"><span>2Gather · Tutorial Kids</span><span>1 de ${total}</span></div></section>`;
paginas.forEach((pg, i) => {
  html += `<section class="pg"><div class="topo">${logo}<span>Capítulo ${pg.c.n} de ${caps.length}</span></div><h2>${pg.c.n}. ${esc(pg.c.t)}${pg.cont ? ' (continuação)' : ''}</h2><div class="quem">${esc(PARTES[pg.c.parte].t)} · Quem faz: ${esc(pg.c.quem)}</div>${pg.cont ? '' : `<div class="obj"><b>Objetivo:</b> ${esc(pg.c.obj)}</div>`}<div class="gr">` +
    pg.l.map(p => `<div class="it"><img src="${p.arq.replace('.png', '.jpg')}"><p><b>${p.n}</b><span>${esc(p.txt)}</span></p></div>`).join('') +
    `</div>${paginas[i + 1]?.c === pg.c ? '' : `<div class="fim">Resultado: ${esc(pg.c.fim)}</div>`}<div class="pe"><span>2Gather · Tutorial Kids</span><span>${i + 2} de ${total}</span></div></section>`;
});
html += `<section class="pg"><div class="topo">${logo}<span>Consulta rápida</span></div><h2>Problemas comuns</h2><div class="quem">O que fazer quando…</div>` +
  PROBLEMAS.map(([q, r]) => `<div class="pr"><b>${esc(q)}</b>${esc(r)}</div>`).join('') +
  `<div class="pe"><span>2Gather · Tutorial Kids</span><span>${total} de ${total}</span></div></section>`;
writeFileSync(path.join(TMP, 'pdf.html'), html + '</body></html>');

// ---------- quadros do vídeo ----------
const b = await abrir({ largura: 1920, altura: 1080, escala: 1, porta: 9353 });
const rel = '/docs/tutorial/kids/_quadros/';
await b.ir(rel + 'pdf.html');
await b.js('document.fonts.ready.then(()=>Promise.all([...document.images].map(i=>i.decode())))');
const pdf = await b.cdp('Page.printToPDF', { printBackground: true, preferCSSPageSize: true });
writeFileSync(path.join(PRIV, '2Gather_Tutorial_Kids.pdf'), Buffer.from(pdf.data, 'base64'));
console.log('pdf', total, 'páginas');
if (process.env.SO_PDF) { b.fim(); process.exit(0); }

const cssQ = `
html,body{width:1920px;height:1080px;overflow:hidden;background:var(--g-ink);color:var(--g-surface, white)}
.g-logo,.g-logo__word{color:var(--g-surface, white);text-decoration:none}
.e{position:absolute;left:80px;top:70px;width:560px}
.g-logo{transform:scale(1.6);transform-origin:left top;display:inline-flex}
.cap{margin-top:190px;font-size:26px;font-weight:600;color:var(--g-coral)}
h2{font-size:52px;line-height:1.15;margin:14px 0 24px}
.quem{font-size:24px;opacity:.75}
.cel{position:absolute;left:737px;top:57px;width:446px;height:966px;border-radius:30px;border:8px solid var(--g-surface, white);overflow:hidden}
.cel img{width:430px;height:950px;display:block;object-fit:cover;object-position:top}
.d{position:absolute;left:1270px;top:0;height:1080px;width:570px;display:flex;flex-direction:column;justify-content:center;gap:28px}
.n{font-size:28px;font-weight:700;color:var(--g-coral)}
.t{font-size:40px;line-height:1.4;font-weight:500}
.barra{position:absolute;left:0;bottom:0;height:8px;background:var(--g-coral)}
.c{height:1080px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:36px}
.c h1{font-size:96px;line-height:1.15}h1,h2{color:var(--g-surface, white)}.c p{font-size:36px;opacity:.8;max-width:1200px}
.c .g-logo{transform:scale(2.4);transform-origin:center;margin-bottom:60px}`;
const cartao = x => head(cssQ) + `<div class="c">${logo}<h1>${esc(x.titulo)}</h1><p>${esc(x.sub)}</p></div></body></html>`;
const cenas = [ABERTURA.fala], quadros = [cartao(ABERTURA)], inicio = {};
let parte = -1;
for (const c of caps) {
  if (c.parte !== parte) { parte = c.parte; cenas.push(PARTES[parte].fala); quadros.push(cartao({ titulo: PARTES[parte].t, sub: PARTES[parte].sub })); }
  inicio[c.n] = quadros.length;
  cenas.push(`Capítulo ${c.n}. ${c.t}. ${c.obj}`);
  quadros.push(cartao({ titulo: `${c.n}. ${c.t}`, sub: `${c.obj} Quem faz: ${c.quem}.` }));
  for (const p of c.passos) {
    cenas.push(p.fala);
    quadros.push(head(cssQ) + `<div class="e">${logo}<div class="cap">${esc(PARTES[p.parte].t)}</div><h2>${p.cap}. ${esc(p.capitulo)}</h2><div class="quem">Quem faz: ${esc(p.quem)}</div></div>
<div class="cel"><img src="${p.arq.replace('.png', '.jpg')}"></div><div class="d"><div class="n">Passo ${p.n} de ${passos.length}</div><div class="t">${esc(p.txt)}</div></div>
<div class="barra" style="width:${Math.round(1920 * p.n / passos.length)}px"></div></body></html>`);
  }
}
cenas.push(FIM.fala); quadros.push(cartao(FIM));
writeFileSync(path.join(PRIV, 'capitulos.json'), JSON.stringify(inicio));
writeFileSync(path.join(AQUIDIR(), 'tutorial_kids.md'), '# Tutorial Kids: narração\n\nGerado por material.mjs a partir de roteiro.mjs.\n\n' +
  cenas.map((f, i) => `## Cena ${i + 1}\n\n> ${f}\n`).join('\n'));
writeFileSync(path.join(AQUIDIR(), 'ROTEIRO.md'), '# Roteiro do tutorial do Kids\n\nGerado por material.mjs. Para mudar o texto, edite roteiro.mjs.\n' +
  caps.map((c, i) => (i === 0 || caps[i - 1].parte !== c.parte ? `\n## ${PARTES[c.parte].t}\n` : '') +
    `\n### ${c.n}. ${c.t}\n\nQuem faz: ${c.quem}. Objetivo: ${c.obj}\n\n` + c.passos.map(p => `${p.n}. ${p.txt}`).join('\n') + `\n\nResultado: ${c.fim}\n`).join(''));
rmSync(path.join(PRIV, 'quadros'), { recursive: true, force: true }); mkdirSync(path.join(PRIV, 'quadros'), { recursive: true });
for (let i = 0; i < quadros.length; i++) {
  writeFileSync(path.join(TMP, 'q.html'), quadros[i]);
  await b.ir(rel + 'q.html?' + i);
  await b.js('document.fonts.ready.then(()=>Promise.all([...document.images].map(i=>i.decode())))');
  await espera(150);
  await b.foto(path.join(PRIV, 'quadros', `q${String(i + 1).padStart(3, '0')}.png`));
}
console.log('quadros', quadros.length, 'erros:', b.erros.slice(0, 3).join(' | '));
b.fim();
process.exit(0);
