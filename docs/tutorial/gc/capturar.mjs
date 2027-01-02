// Percorre o roteiro na prévia e grava uma imagem por passo. uso: node capturar.mjs <pasta de saída>
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { abrir, espera } from './cdp.mjs';
import { CAPITULOS } from './roteiro.mjs';

const SAIDA = process.argv[2];
mkdirSync(SAIDA, { recursive: true });
const b = await abrir({});
const FUNCOES = `
window.ALVO=function(sel){var vis=function(e){return e.getClientRects().length>0};
 var m=[].find.call(document.querySelectorAll('.g-modal'),vis)||document.querySelector('#modal.on #modal-sheet');
 if(sel.indexOf('txt:')===0){var t=sel.slice(4).toLowerCase(),r=m||document.body;var l=[].filter.call(r.querySelectorAll('button,a,h1,h2,h3,h4,b,label,div,span,p'),function(e){return vis(e)&&(e.innerText||'').toLowerCase().indexOf(t)>=0});
   l.sort(function(a,c){var x=/^(BUTTON|A)$/;return (x.test(c.tagName)-x.test(a.tagName))||(a.innerText.length-c.innerText.length)});return l[0]||null}
 var s=sel.split(',');for(var i=0;i<s.length;i++){var q=s[i].trim();var e=m&&[].find.call(m.querySelectorAll(q),vis);if(!e&&m&&m.matches(q))e=m;if(!e)e=[].find.call(document.querySelectorAll(q),vis);if(e)return e}return null};
window.K=function(s){var e=ALVO(s);if(!e)throw new Error('sem '+s);e.click()};
window.V=function(s,v){var e=ALVO(s);if(!e)throw new Error('sem '+s);e.value=v;e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}))};
window.MARCA=function(sel,toque,pos){var e=ALVO(sel);if(!e)return false;if(pos){e.style.scrollMarginTop='70px';e.style.scrollMarginBottom='14px';}e.scrollIntoView({block:pos||'center'});var r=e.getBoundingClientRect();
 var y=Math.max(r.top,4),h=Math.min(r.height,innerHeight-y-4),x=Math.max(r.left,4),w=Math.min(r.width,innerWidth-x-4);
 var d=document.createElement('div');d.className='__m';d.style.cssText='position:fixed;left:'+(x-4)+'px;top:'+(y-4)+'px;width:'+(w+8)+'px;height:'+(h+8)+'px;border:3px solid var(--g-coral);border-radius:14px;z-index:2147483000;pointer-events:none;box-shadow:0 0 0 4px rgba(255,107,74,.22)';document.body.appendChild(d);
 if(toque){var p=document.createElement('div');p.className='__m';p.style.cssText='position:fixed;left:'+(x+w/2-20)+'px;top:'+(y+h/2-20)+'px;width:40px;height:40px;border-radius:50%;background:rgba(27,31,59,.28);border:2.5px solid white;z-index:2147483001;pointer-events:none';document.body.appendChild(p)}return true};
window.DESMARCA=function(){document.querySelectorAll('.__m').forEach(function(e){e.remove()})};
var st=document.createElement('style');st.textContent='#toast{display:none!important}';document.head.appendChild(st);
0`;
const feitos = [], falhas = [];
let n = 0;
for (let c = 0; c < CAPITULOS.length; c++) {
  const cap = CAPITULOS[c];
  await b.ir('/docs/tutorial/gc/_previa.html?quem=' + cap.quem); await espera(3800);
  await b.js(FUNCOES);
  for (const p of cap.passos) {
    n++;
    for (const js of (p.pre ? p.pre.split(';K(').map((x, i) => (i ? 'K(' : '') + x) : [])) { try { await b.js(`(function(){${js}})();0`); } catch (e) { falhas.push(`${n} [${cap.v} ${cap.t}] pre: ${e.message.split('\n')[0].slice(0, 90)}`); } await espera(700); }
    const toca = p.alvo && (!p.nao || p.toca);
    let arq = `p${String(n).padStart(3, '0')}.png`;
    if (p.alvo) { const ok = await b.js(`MARCA(${JSON.stringify(p.alvo)},${!!toca},${JSON.stringify(p.pos||'')})`); if (!ok) falhas.push(`${n} [${cap.v} ${cap.t}] alvo: ${p.alvo}`); await espera(150); }
    await b.foto(path.join(SAIDA, arq));
    await b.js(`DESMARCA()`);
    if (toca) { try { await b.js(`ALVO(${JSON.stringify(p.alvo)}).click()`); } catch (e) { falhas.push(`${n} toque: ${p.alvo}`); } await espera(800); }
    feitos.push({ n, v: cap.v, cap: c + 1, arq, txt: p.txt, fala: p.fala || p.txt });
  }
}
writeFileSync(path.join(SAIDA, 'passos.json'), JSON.stringify(feitos, null, 1));
console.log('passos:', n);
console.log(falhas.join('\n') || 'sem falhas');
console.log('erros:', b.erros.slice(0, 4).join(' / ').slice(0, 500));
b.fim(); process.exit(0);
