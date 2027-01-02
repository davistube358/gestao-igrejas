// Gera os PDFs passo a passo (um do líder, um do discípulo) a partir das capturas.
// uso: node material.mjs <pasta privada do tutorial gc>   (a pasta tem telas/ com passos.json)
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { abrir, RAIZ } from './cdp.mjs';
import { VIDEOS, CAPITULOS, PROBLEMAS } from './roteiro.mjs';

const PRIV = process.argv[2];
const passos = JSON.parse(readFileSync(path.join(PRIV, 'telas', 'passos.json'), 'utf8'));
const AQUI = path.join(RAIZ, 'docs', 'tutorial', 'gc');
const TMP = path.join(AQUI, '_quadros'); mkdirSync(TMP, { recursive: true });
execFileSync('python', ['-c', `
import sys,glob,os
from PIL import Image
for f in glob.glob(os.path.join(sys.argv[1],'p*.png')):
    Image.open(f).convert('RGB').resize((520,1126),Image.LANCZOS).save(os.path.join(sys.argv[2],os.path.basename(f)[:-4]+'.jpg'),quality=82)
`, path.join(PRIV, 'telas'), TMP]);

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
const tokens = readFileSync(path.join(RAIZ, 'design', 'tokens.css'), 'utf8');
const logo = readFileSync(path.join(RAIZ, 'design', 'reference', 'dashboard.html'), 'utf8').match(/<a class="g-logo ".*?<\/a>/s)[0];
const CSS = `${tokens}
*{box-sizing:border-box;margin:0;padding:0;-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:var(--g-font-ui);color:var(--g-ink)}
h1,h2,h3{font-family:var(--g-font-display, Manrope)}
@page{size:A4;margin:0}
.pg{width:210mm;height:296.6mm;padding:11mm 12mm 9mm;position:relative;overflow:hidden;page-break-after:always;background:var(--g-surface, white)}
.g-logo{text-decoration:none}
.topo{display:flex;justify-content:space-between;align-items:center;font-size:9pt;color:var(--g-muted, gray)}
h2{font-size:15pt;margin:4mm 0 1.5mm}
.obj{font-size:9.5pt;margin-bottom:3.5mm;line-height:1.4}
.ponte{font-size:10.5pt;line-height:1.45;margin-bottom:2.5mm;padding-left:3mm;border-left:1.2mm solid var(--g-coral)}
.gr{display:grid;grid-template-columns:repeat(3,1fr);gap:4mm}
.it img{display:block;width:40.4mm;margin:0 auto;border:0.3mm solid var(--g-line, lightgray);border-radius:3mm}
.it p{font-size:8.6pt;line-height:1.32;margin-top:1.6mm;display:flex;gap:1.6mm}
.it b{flex:0 0 auto;width:5.4mm;height:5.4mm;border-radius:50%;background:var(--g-coral);color:var(--g-ink);font-size:7.6pt;display:flex;align-items:center;justify-content:center}
.pe{position:absolute;bottom:4mm;left:12mm;right:12mm;display:flex;justify-content:space-between;font-size:8pt;color:var(--g-muted, gray)}
.capa h1{font-size:34pt;margin:9mm 0 2mm}
.capa .sub{font-size:13pt;color:var(--g-muted, gray);margin-bottom:5mm}
.ind{list-style:none;font-size:10.5pt}
.ind li.pt{display:block;font-weight:700;font-family:var(--g-font-display);border:0;padding:4mm 0 0.5mm}
.ind li{display:flex;justify-content:space-between;padding:1.5mm 0;border-bottom:0.3mm solid var(--g-line, lightgray)}
.ind span{color:var(--g-muted, gray);font-size:9.5pt}
.pr{border-bottom:0.3mm solid var(--g-line, lightgray);padding:3.6mm 0;font-size:10.5pt;line-height:1.45}
.pr b{display:block;font-family:var(--g-font-display);font-size:11.5pt;margin-bottom:0.8mm}
.nota{margin-top:5mm;font-size:9pt;color:var(--g-muted, gray);line-height:1.45}`;
const PUB = { lider: ['Tutorial do GC · Líder', 'Para quem lidera o grupo de crescimento.', 'Lider'], disc: ['Tutorial do GC · Discípulo', 'Para o discípulo ou voluntário do GC.', 'Discipulo'] };

const b = await abrir({ porta: 9353 });
for (const [pub, [titulo, sub, arq]] of Object.entries(PUB)) {
  const vids = VIDEOS.filter(v => v.publico === pub);
  const caps = CAPITULOS.map((c, i) => ({ ...c, i: i + 1 })).filter(c => vids.some(v => v.id === c.v)).map((c, k) => ({ ...c, n: k + 1, passos: passos.filter(p => p.cap === c.i) }));
  const paginas = [];
  for (const c of caps) for (let i = 0; i < c.passos.length; i += 6) paginas.push({ c, cont: i > 0, l: c.passos.slice(i, i + 6) });
  const total = paginas.length + 2;
  const pe = n => `<div class="pe"><span>2Gather · ${esc(titulo)}</span><span>${n} de ${total}</span></div>`;
  let html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Manrope:wght@600;700;800&display=swap" rel="stylesheet"><style>${CSS}</style></head><body>`;
  html += `<section class="pg capa">${logo}<h1>${esc(titulo)}</h1><div class="sub">${esc(sub)}</div><ol class="ind">` +
    caps.map((c, i) => (i === 0 || caps[i - 1].v !== c.v ? `<li class="pt">${esc(vids.find(v => v.id === c.v).t)}</li>` : '') + `<li>${c.n}. ${esc(c.t)}<span>pág. ${paginas.findIndex(p => p.c === c) + 2}</span></li>`).join('') +
    `<li class="pt">Consulta rápida</li><li>Problemas comuns<span>pág. ${total}</span></li></ol><p class="nota">As telas são do 2Gather com pessoas e dados fictícios. O círculo destacado mostra onde tocar.</p>${pe(1)}</section>`;
  let num = 0;
  paginas.forEach((pg, i) => {
    const c = pg.c, ultima = paginas[i + 1]?.c !== c;
    html += `<section class="pg"><div class="topo">${logo}<span>${esc(vids.find(v => v.id === c.v).t)}</span></div><h2>${c.n}. ${esc(c.t)}${pg.cont ? ' (continuação)' : ''}</h2>` +
      (pg.cont ? '' : `<p class="ponte">${esc(c.ponte)}</p><div class="obj">${c.quem === 'pastor' ? 'Tela do pastor. ' : ''}<b>Quando usar:</b> ${esc(c.quando)}</div>`) +
      `<div class="gr">` + pg.l.map(p => `<div class="it"><img src="${p.arq.replace('.png', '.jpg')}"><p><b>${++num}</b><span>${esc(p.txt)}</span></p></div>`).join('') + `</div>` +
      (ultima ? `<div class="obj" style="margin-top:3mm"><b>Deu certo quando:</b> ${esc(c.fim)}<br><b>Se não der:</b> ${esc(c.senao)}</div>` : '') + pe(i + 2) + `</section>`;
  });
  html += `<section class="pg"><div class="topo">${logo}<span>Consulta rápida</span></div><h2>Problemas comuns</h2>` + PROBLEMAS[pub].map(([q, r]) => `<div class="pr"><b>${esc(q)}</b>${esc(r)}</div>`).join('') + pe(total) + `</section></body></html>`;
  writeFileSync(path.join(TMP, `pdf-${pub}.html`), html);
  await b.ir(`/docs/tutorial/gc/_quadros/pdf-${pub}.html`);
  await b.js('document.fonts.ready.then(()=>Promise.all([...document.images].map(i=>i.decode())))');
  const pdf = await b.cdp('Page.printToPDF', { printBackground: true, preferCSSPageSize: true });
  writeFileSync(path.join(PRIV, `2Gather_Tutorial_GC_${arq}.pdf`), Buffer.from(pdf.data, 'base64'));
  console.log(arq, total, 'páginas,', num, 'passos');
}
b.fim();
process.exit(0);
