// Gera quadros, narração e os MP4 do tutorial do GC (um por parte e o completo).
// uso: node video.mjs <pasta privada do tutorial gc> <caminho de narrar.py>   (rodar depois de capturar.mjs e material.mjs)
import { readFileSync, writeFileSync, mkdirSync, rmSync, readdirSync, existsSync } from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { abrir, RAIZ } from './cdp.mjs';
import { VIDEOS, CAPITULOS } from './roteiro.mjs';

const [PRIV, NARRAR] = process.argv.slice(2);
const passos = JSON.parse(readFileSync(path.join(PRIV, 'telas', 'passos.json'), 'utf8'));
const TMP = path.join(RAIZ, 'docs', 'tutorial', 'gc', '_quadros');
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
const tokens = readFileSync(path.join(RAIZ, 'design', 'tokens.css'), 'utf8');
const logo = readFileSync(path.join(RAIZ, 'design', 'reference', 'dashboard.html'), 'utf8').match(/<a class="g-logo ".*?<\/a>/s)[0];
const head = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Manrope:wght@600;700;800&display=swap" rel="stylesheet"><style>${tokens}
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1920px;height:1080px;overflow:hidden;background:var(--g-ink);color:var(--g-surface, white);font-family:var(--g-font-ui)}
h1,h2{font-family:var(--g-font-display, Manrope);color:var(--g-surface, white)}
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
.c{height:1080px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:36px;padding:0 160px}
.c h1{font-size:84px;line-height:1.15}.c p{font-size:38px;line-height:1.45;max-width:1300px}.c small{font-size:28px;opacity:.75;max-width:1300px;line-height:1.4}
.c .g-logo{transform:scale(2.4);transform-origin:center;margin-bottom:60px}</style></head><body>`;
const cartao = (titulo, sub, mais) => head + `<div class="c">${logo}<h1>${esc(titulo)}</h1><p>${esc(sub)}</p>${mais ? `<small>${esc(mais)}</small>` : ''}</div></body></html>`;
const PUB = { lider: 'Líder', disc: 'Discípulo' };

// ---------- cenas: cada uma tem fala e quadro; cada vídeo é uma faixa de cenas ----------
const cenas = [], faixas = [];
const nova = (fala, html) => cenas.push({ fala: fala.replace(/\s+/g, ' ').trim(), html });
const num = { lider: 0, disc: 0 };
for (const [i, v] of VIDEOS.entries()) {
  const de = cenas.length;
  nova(`Tutorial do GC. ${v.t}. ${v.sub}`, cartao(v.t, v.sub, `Tutorial do GC · ${PUB[v.publico]}`));
  const caps = CAPITULOS.map((c, k) => ({ ...c, i: k + 1 })).filter(c => c.v === v.id);
  for (const c of caps) {
    const n = ++num[v.publico], ps = passos.filter(p => p.cap === c.i);
    nova(c.ponte, cartao(`${n}. ${c.t}`, c.ponte, `Quando usar: ${c.quando}`));
    ps.forEach((p, k) => nova(p.fala || p.txt, head + `<div class="e">${logo}<div class="cap">${esc(v.t)} · ${PUB[v.publico]}</div><h2>${n}. ${esc(c.t)}</h2><div class="quem">${c.quem === 'pastor' ? 'Tela do pastor' : ''}</div></div>
<div class="cel"><img src="${p.arq.replace('.png', '.jpg')}"></div><div class="d"><div class="n">Passo ${k + 1} de ${ps.length}</div><div class="t">${esc(p.txt)}</div></div>
<div class="barra" style="width:${Math.round(1920 * (k + 1) / ps.length)}px"></div></body></html>`));
    nova(`Deu certo quando: ${c.fim} Se não der: ${c.senao}`, cartao('Deu certo?', c.fim, `Se não der: ${c.senao}`));
  }
  const prox = VIDEOS[i + 1]?.publico === v.publico ? VIDEOS[i + 1].t : '';
  const fim = prox ? `No próximo vídeo: ${prox}.` : 'Como visitar no Lar de Vida você vê no tutorial do Lar de Vida.';
  nova(fim, cartao(prox ? 'Próximo vídeo' : 'Até o Lar de Vida', prox || 'Como visitar e registrar está no tutorial do Lar de Vida.'));
  faixas.push({ nome: v.nome, a: de, b: cenas.length });
}

const roteiro = path.join(PRIV, 'gc_narracao.md');
writeFileSync(roteiro, cenas.map((c, i) => `## Cena ${i + 1}\n\n> ${c.fala}\n`).join('\n'));
console.log('cenas', cenas.length);

const quadros = path.join(PRIV, 'quadros');
if (!process.env.SO_MONTAR) {
  rmSync(quadros, { recursive: true, force: true }); mkdirSync(quadros, { recursive: true });
  const b = await abrir({ largura: 1920, altura: 1080, escala: 1, porta: 9355 });
  for (const [i, c] of cenas.entries()) {
    writeFileSync(path.join(TMP, 'q.html'), c.html);
    await b.ir('/docs/tutorial/gc/_quadros/q.html');
    await b.js('document.fonts.ready.then(()=>Promise.all([...document.images].map(i=>i.decode())))');
    await b.foto(path.join(quadros, `q${String(i + 1).padStart(3, '0')}.png`));
  }
  console.log('quadros ok; erros:', b.erros.slice(0, 3).join(' | '));
  b.fim();
  execFileSync('python', [NARRAR, roteiro], { stdio: 'inherit' });
}
const audio = path.join(path.dirname(path.dirname(NARRAR)), 'privado', 'tutorial', 'audio', 'gc_narracao');
execFileSync('python', [path.join(RAIZ, 'docs', 'tutorial', 'gc', 'montar.py'), PRIV, audio, JSON.stringify(faixas)], { stdio: 'inherit' });
process.exit(0);
