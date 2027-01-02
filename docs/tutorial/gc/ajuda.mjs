// Publica o tutorial do GC na Ajuda do app (app/ajuda/gc/). Rodar depois de material.mjs.
// Os vídeos ficam no YouTube (não vão para o repositório). uso: node ajuda.mjs <pasta privada do tutorial gc>
import { readFileSync, writeFileSync, mkdirSync, copyFileSync, rmSync } from 'node:fs';
import path from 'node:path';
import { RAIZ } from './cdp.mjs';
import { VIDEOS, CAPITULOS, PROBLEMAS } from './roteiro.mjs';
import { publicar } from '../indice_ajuda.mjs';

const PRIV = process.argv[2];
const passos = JSON.parse(readFileSync(path.join(PRIV, 'telas', 'passos.json'), 'utf8'));
const AJ = path.join(RAIZ, 'app', 'ajuda'), G = path.join(AJ, 'gc'), IMG = path.join(G, 'img');
rmSync(IMG, { recursive: true, force: true }); mkdirSync(IMG, { recursive: true });
const jpg = a => a.replace('.png', '.jpg');
for (const p of passos) copyFileSync(path.join(RAIZ, 'docs', 'tutorial', 'gc', '_quadros', jpg(p.arq)), path.join(IMG, jpg(p.arq)));
const PUB = { lider: ['Líder', 'tutorial-gc-lider.pdf', 'Lider'], disc: ['Discípulo ou voluntário', 'tutorial-gc-discipulo.pdf', 'Discipulo'] };
for (const [, pdf, arq] of Object.values(PUB)) copyFileSync(path.join(PRIV, `2Gather_Tutorial_GC_${arq}.pdf`), path.join(G, pdf));

/* Endereço de cada vídeo no YouTube: preencher depois de subir; vazio = não mostra o botão. Chave = id do vídeo no roteiro. */
const YOUTUBE = { L1: 'https://youtu.be/xSa6GtAErq8', L2: 'https://youtu.be/kUmYaYiJtj8', L3: 'https://youtu.be/Ic4n3m2KKUs',
  D1: 'https://youtu.be/pYQMTWvwpZg', D2: 'https://youtu.be/OuaDRQ-U5r8', completo: 'https://youtu.be/w0WMxiLHLtc' };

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

/* capítulo e passo numerados por público, como nos PDFs; a âncora usa o número do roteiro */
const publicos = Object.entries(PUB).map(([pub, [rotulo, pdf]]) => {
  const vids = VIDEOS.filter(v => v.publico === pub);
  let num = 0;
  const caps = CAPITULOS.map((c, i) => ({ ...c, i: i + 1 })).filter(c => vids.some(v => v.id === c.v))
    .map((c, k) => ({ ...c, n: k + 1, passos: passos.filter(p => p.cap === c.i).map(p => ({ ...p, num: ++num })) }));
  return { pub, rotulo, pdf, vids, caps };
});

const botaoVideo = v => YOUTUBE[v.id] ? `<div class="aj-acoes"><a class="g-btn g-btn--outline" href="${YOUTUBE[v.id]}" target="_blank" rel="noopener">Vídeo: ${esc(v.t)}</a></div>` : '';

writeFileSync(path.join(G, 'index.html'), pagina('Tutorial do GC', '../../../', '../../', `<h1 class="g-h1">Módulo GC</h1>
<p class="aj-sub">Uma semana no GC Esperança, com o líder Rafael e o discípulo Daniel. As telas mostram pessoas e dados fictícios; o círculo destacado mostra onde tocar.</p>
<div class="aj-acoes">${publicos.map(p => `<a class="g-btn g-btn--primary" href="#${p.pub}">${p.rotulo}</a>`).join('')}${YOUTUBE.completo ? `<a class="g-btn g-btn--outline" href="${YOUTUBE.completo}" target="_blank" rel="noopener">Vídeo completo</a>` : ''}<a class="g-btn g-btn--outline" href="../index.html">Outros tutoriais</a></div>
${publicos.map(p => `<section id="${p.pub}" class="g-card"><h2 class="g-h2">${p.rotulo}</h2>
<div class="aj-acoes"><a class="g-btn g-btn--primary" href="${p.pdf}" download>Baixar o PDF</a><a class="g-btn g-btn--outline" href="#problemas-${p.pub}">Problemas comuns</a></div>
${p.vids.map(v => `<h3 class="aj-parte">${esc(v.t)}</h3>${botaoVideo(v)}<ol class="aj-ind">${p.caps.filter(c => c.v === v.id).map(c => `<li><a href="#c${c.i}">${c.n}. ${esc(c.t)}</a></li>`).join('')}</ol>`).join('')}</section>`).join('\n')}
${publicos.map(p => `${p.caps.map(c => `<section id="c${c.i}"><h2 class="g-h2">${c.n}. ${esc(c.t)}</h2><p class="aj-sub">${p.rotulo}${c.quem === 'pastor' ? ' · Tela do pastor' : ''}</p><p>${esc(c.ponte)}</p><p><b>Quando usar:</b> ${esc(c.quando)}</p><div class="aj-passos">${c.passos.map(s => `<figure><img loading="lazy" width="520" height="1126" alt="Tela do passo ${s.num}" src="img/${jpg(s.arq)}"><figcaption><b>${s.num}.</b> ${esc(s.txt)}</figcaption></figure>`).join('')}</div><p><b>Deu certo quando:</b> ${esc(c.fim)}<br><b>Se não der:</b> ${esc(c.senao)}</p></section>`).join('\n')}
<section id="problemas-${p.pub}" class="g-card"><h2 class="g-h3">Problemas comuns · ${p.rotulo}</h2><dl class="aj-pr">${PROBLEMAS[p.pub].map(([q, r]) => `<dt>${esc(q)}</dt><dd>${esc(r)}</dd>`).join('')}</dl></section>`).join('\n')}`));

/* palavras de busca, por título de capítulo */
const CHAVES = {
  'Conheça sua tela': 'inicio tela fila atencao barra menu configuracoes primeiro acesso',
  'Como o GC nasce': 'criar novo gc grupo lider setor pastor supervisor',
  'Conferir os dados do GC': 'editar dados gc endereco cep dia horario frequencia mudou',
  'Sua equipe': 'equipe discipulo acesso liberar delegacao permissao colider',
  'Cadastrar quem já participa': 'cadastrar pessoa participante membro novo lista whatsapp',
  'Criar o encontro e a escala': 'criar agendar novo encontro escala funcoes louvor agenda',
  'Abrir o encontro': 'abrir encontro tema pregador recados valores lembrete',
  'Fazer a chamada': 'chamada presenca falta justificada marcar internet sincronizar',
  'Receber um visitante': 'visitante novo primeira vez chamada boas vindas',
  'Encerrar e reabrir': 'encerrar finalizar reabrir travado trava prazo 48 horas',
  'Evento do GC': 'evento confraternizacao especial gc',
  'Quem faltou': 'faltou falta ausente mensagem faltas',
  'A ponte para o Lar de Vida': 'lar vida visita direcionar faltoso ponte',
  'Manter os dados em dia': 'atualizar ficha dados pessoa situacao endereco telefone aniversario',
  'Acompanhar o GC': 'acompanhar historico exportar relatorio frequencia indicadores',
  'Entrar no app': 'entrar login senha acesso convite instalar',
  'Sua tela inicial': 'inicio tela primeiro acesso barra menu',
  'Sua escala': 'escala minha funcao aviso confirmar',
  'Consultar o GC': 'consultar ver gc pessoas endereco dia',
  'Ajudar na chamada': 'ajudar chamada presenca falta marcar discipulo',
  'Ajudar quem faltou': 'faltou falta ausente mensagem discipulo',
  'Sua casa no Lar de Vida': 'casa lar vida anfitriao visita discipulo'
};
const sem = CAPITULOS.filter(c => !CHAVES[c.t]);
if (sem.length) console.log('capítulos sem palavras de busca:', sem.map(c => c.t).join(', '));
const itens = publicos.flatMap(p => [
  ...p.caps.map(c => ({ t: c.t, d: `Ver o passo a passo · GC · ${p.rotulo}`, url: `ajuda/gc/index.html#c${c.i}`, k: 'gc ' + (CHAVES[c.t] || c.t) })),
  ...PROBLEMAS[p.pub].map(([q]) => ({ t: q, d: `Problema comum · GC · ${p.rotulo}`, url: `ajuda/gc/index.html#problemas-${p.pub}`, k: 'gc ' + q }))
]);
const n = publicar('gc', { ordem: 2, nome: 'GC', resumo: 'Para o líder e para o discípulo: dados do GC, equipe, encontro, chamada, visitantes e quem faltou.',
  modulos: ['chamada', 'gcs'], nomes: 'gc gcs celula grupo', gerais: 'gc gcs celula grupo encontro cadastrar cadastro', itens }, pagina);
console.log('ajuda ok:', passos.length, 'passos,', CAPITULOS.length, 'capítulos,', n, 'módulos no índice');
