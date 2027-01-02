// Servidor local + Edge headless controlado por DevTools (Node 22+, sem dependências).
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { readFileSync, existsSync, statSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const AQUI = path.dirname(fileURLToPath(import.meta.url));
export const RAIZ = path.resolve(AQUI, '..', '..', '..');
export const espera = ms => new Promise(r => setTimeout(r, ms));
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg' };

export async function abrir({ largura = 390, altura = 844, escala = 2, porta = 9351 } = {}) {
  const srv = createServer((q, r) => {
    let p = decodeURIComponent(q.url.split('?')[0]);
    const arq = path.join(RAIZ, p);
    if (!arq.startsWith(RAIZ) || !existsSync(arq) || statSync(arq).isDirectory()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': TIPOS[path.extname(arq)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    r.end(readFileSync(arq));
  });
  await new Promise(ok => srv.listen(0, '127.0.0.1', ok));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const perfil = mkdtempSync(path.join(tmpdir(), 'edge-gc-'));
  const edge = spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
    ['--headless=new', `--remote-debugging-port=${porta}`, `--user-data-dir=${perfil}`, '--hide-scrollbars', '--no-first-run', '--lang=pt-BR', 'about:blank'], { stdio: 'ignore' });
  let alvo;
  for (let i = 0; i < 80 && !alvo; i++) {
    await espera(250);
    try { alvo = (await (await fetch(`http://127.0.0.1:${porta}/json`)).json()).find(t => t.type === 'page'); } catch {}
  }
  const ws = new WebSocket(alvo.webSocketDebuggerUrl);
  await new Promise(r => ws.addEventListener('open', r));
  let id = 0; const pend = new Map(); const erros = [];
  ws.addEventListener('message', e => {
    const m = JSON.parse(e.data);
    if (m.method === 'Runtime.exceptionThrown') erros.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') erros.push(m.params.args.map(a => a.value || a.description).join(' '));
    if (pend.has(m.id)) { pend.get(m.id)(m); pend.delete(m.id); }
  });
  const cdp = (method, params = {}) => new Promise((ok, no) => {
    pend.set(++id, m => m.error ? no(new Error(m.error.message)) : ok(m.result));
    ws.send(JSON.stringify({ id, method, params }));
  });
  const js = async expression => {
    const r = await cdp('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
    return r.result.value;
  };
  await cdp('Runtime.enable'); await cdp('Page.enable');
  await cdp('Emulation.setDeviceMetricsOverride', { width: largura, height: altura, deviceScaleFactor: escala, mobile: largura < 700 });
  await cdp('Emulation.setTimezoneOverride', { timezoneId: 'America/Sao_Paulo' });
  const ir = async url => { await cdp('Page.navigate', { url: url.startsWith('http') || url.startsWith('file') ? url : base + url }); await espera(1500); };
  /* só aceita a foto quando duas seguidas saem iguais (evita quadro "em faixas") */
  const foto = async (arquivo) => {
    const tira = async () => (await cdp('Page.captureScreenshot', { format: 'png' })).data;
    let ant = await tira(), atual = ant;
    for (let i = 0; i < 8; i++) { await espera(350); atual = await tira(); if (atual === ant && i > 0) break; ant = atual; }
    writeFileSync(arquivo, Buffer.from(atual, 'base64'));
  };
  const fim = () => { try { ws.close(); } catch {} edge.kill(); srv.close(); };
  return { cdp, js, ir, foto, fim, erros, base };
}
