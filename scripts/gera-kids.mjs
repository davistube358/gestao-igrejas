// Gera app/kids/index.html (porta do 2Gather Kids) a partir de app/index.html. Rode após todo release:
//   node scripts/gera-kids.mjs          grava
//   node scripts/gera-kids.mjs --check  falha se o arquivo estiver desatualizado
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const de = fileURLToPath(new URL('../app/index.html', import.meta.url));
const para = fileURLToPath(new URL('../app/kids/index.html', import.meta.url));
let s = readFileSync(de, 'utf8');

function troca(re, novo) {
  if (!re.test(s)) throw new Error('gera-kids: trecho não encontrado em app/index.html: ' + re);
  s = s.replace(re, novo);
}
troca(/<html lang="pt-BR">/, '<html lang="pt-BR" data-produto="kids">');   // variante lavanda: acrescente data-kids-cor="lavanda"
troca(/<head>/, '<head>\n<!-- GERADO por scripts/gera-kids.mjs a partir de app/index.html. Não edite. -->\n<base href="../">\n<script src="./kids/porta.js?v=KIDS-APP-1"></script>');
troca(/<meta name="theme-color"[^\n]*/, '<meta name="theme-color" content="#FF8168">  <!-- ds-exception: meta theme-color não aceita var(); valor = --g-kids-coral -->');
troca(/(<meta name="apple-mobile-web-app-title" content=")2Gather"/, '$12Gather Kids"');
troca(/(<meta name="application-name" content=")2Gather"/, '$12Gather Kids"');
troca(/<title>2Gather<\/title>/, '<title>2Gather Kids</title>');
troca(/href="manifest\.webmanifest"/, 'href="manifest-kids.webmanifest"');
troca(/href="icons\/apple-touch-icon\.png"/, 'href="kids/icons/apple-touch-icon.png"');
troca(/<link rel="icon" type="image\/svg\+xml"[^\n]*\n/, '');
// "shortcut icon": o app.js troca os link[rel="icon"] pelo ícone da igreja; o do Kids fica
troca(/<link rel="icon" type="image\/png"[^\n]*/, '<link rel="shortcut icon" type="image/png" href="kids/icons/favicon-32.png">');
troca(/<body>(?=\r?\n<div id="erro">)/, '<body>\n<div id="kids-abertura" role="img" aria-label="2Gather Kids — Aprender e brincar juntos"></div>');   // o <body> de verdade, não o citado num comentário
troca(/(<div id="lg-inicio" class="lg-passo">\s*<h1 class="lg-h">)Entrar(<\/h1>\s*<p class="lg-dica">)[^<]*/, '$1Que bom ver você!$2Entre na sua conta para começar');

const normal = (t) => t.replace(/\r\n/g, '\n');
if (process.argv.includes('--check')) {
  if (normal(readFileSync(para, 'utf8')) !== normal(s)) { console.error('app/kids/index.html desatualizado: rode node scripts/gera-kids.mjs'); process.exit(1); }
  console.log('app/kids/index.html em dia');
} else { writeFileSync(para, s); console.log('gerado', para); }
