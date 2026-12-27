// Percorre o roteiro na prévia e grava uma imagem por passo. uso: node capturar.mjs <pasta de saída>
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { abrir, espera } from './cdp.mjs';
import { CAPITULOS } from './roteiro.mjs';

const SAIDA = process.argv[2];
mkdirSync(SAIDA, { recursive: true });
const b = await abrir({});
await b.ir('/docs/tutorial/kids/_previa.html');
await b.js(`
window.K=function(s){var e=document.querySelector('#modal.on '+s)||document.querySelector(s);if(!e)throw new Error('sem '+s);e.click()};
window.V=function(s,v){var e=document.querySelector(s);if(!e)throw new Error('sem '+s);e.value=v;e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}))};
window.ALVO=function(sel){var m=document.querySelector('#modal.on #modal-sheet');var l=sel.split(',');for(var i=0;i<l.length;i++){var e=(m||document).querySelector(l[i].trim().replace(/^#modal(-sheet)? /,''));if(e)return e}for(i=0;i<l.length;i++){e=document.querySelector(l[i].trim());if(e)return e}return null};
window.MARCA=function(sel,toque){var e=ALVO(sel);if(!e)return false;e.scrollIntoView({block:'center'});var r=e.getBoundingClientRect();
 var d=document.createElement('div');d.className='__m';d.style.cssText='position:fixed;left:'+(r.left-4)+'px;top:'+(r.top-4)+'px;width:'+(r.width+8)+'px;height:'+(r.height+8)+'px;border:3px solid var(--g-coral);border-radius:14px;z-index:2147483000;pointer-events:none;box-shadow:0 0 0 4px rgba(255,107,74,.22)';document.body.appendChild(d);
 if(toque){var p=document.createElement('div');p.className='__m';p.style.cssText='position:fixed;left:'+(r.left+r.width/2-20)+'px;top:'+(r.top+r.height/2-20)+'px;width:40px;height:40px;border-radius:50%;background:rgba(27,31,59,.28);border:2.5px solid white;box-shadow:0 2px 10px rgba(0,0,0,.25);z-index:2147483001;pointer-events:none';document.body.appendChild(p)}return true};
window.DESMARCA=function(){document.querySelectorAll('.__m').forEach(function(e){e.remove()})};
0`);
const d7 = await b.js(`MOCK.D.eventos[1].data`), d14 = await b.js(`MOCK.D.eventos[2].data`);
const feitos = [], falhas = [];
let n = 0;
for (let c = 0; c < CAPITULOS.length; c++) {
  for (const p of CAPITULOS[c].passos) {
    n++;
    const id = await b.js(`window.ID||''`);
    const lucas = await b.js(`MOCK.D.lucas`);
    const sub = s => s && s.replaceAll('__LUCAS__', lucas).replaceAll('__D7__', d7).replaceAll('__D14__', d14).replaceAll('__ID__', id);
    const roda = async js => { try { await b.js(`(function(){${sub(js)}})();0`); await espera(450); } catch (e) { falhas.push(`${n} pre: ${e.message.split('\n')[0].slice(0, 160)}`); } };
    if (p.pre) await roda(p.pre);
    await espera(p.espera || 700);
    if (p.pre2) await roda(p.pre2);
    const alvo = sub(p.alvo);
    const toca = alvo && (!p.nao || p.toca);
    if (alvo) { const ok = await b.js(`MARCA(${JSON.stringify(alvo)},${!!toca})`); if (!ok) falhas.push(`${n} alvo: ${alvo}\n     ${await b.js(`(function(){var r=document.querySelector('#modal.on #modal-sheet')||document.getElementById('main');return r.innerText.replace(/\\n+/g,'|').slice(0,200)+' BT:'+[].map.call(r.querySelectorAll('button,input,[data-k],[data-m],[data-e],[data-x]'),function(e){return e.tagName[0]+(e.id?'#'+e.id:'')+'.'+[].filter.call(e.attributes,function(a){return /^data-/.test(a.name)}).map(function(a){return a.name.slice(5)+'='+a.value.slice(0,6)}).join(',')}).join(' ').slice(0,420)})()`)}`); await espera(200); }
    const arq = `p${String(n).padStart(3, '0')}.png`;
    await b.foto(path.join(SAIDA, arq));
    await b.js(`DESMARCA()`);
    if (toca) { try { await b.js(`ALVO(${JSON.stringify(alvo)}).click()`); } catch (e) { falhas.push(`${n} toque: ${alvo}`); } await espera(500); }
    if (p.pos) await roda(p.pos);
    feitos.push({ n, cap: c + 1, capitulo: CAPITULOS[c].t, quem: CAPITULOS[c].quem, parte: CAPITULOS[c].parte, obj: CAPITULOS[c].obj, fim: CAPITULOS[c].fim, arq, fala: p.fala, txt: p.txt });
  }
}
writeFileSync(path.join(SAIDA, 'passos.json'), JSON.stringify(feitos, null, 1));
console.log('passos:', n);
console.log(falhas.join('\n') || 'sem falhas');
console.log('erros:', b.erros.slice(0, 6).join(' / ').slice(0, 900));
console.log('rpc sem resposta:', await b.js('Object.keys(MOCK.desconhecidas).join(",")'));
b.fim(); process.exit(0);
