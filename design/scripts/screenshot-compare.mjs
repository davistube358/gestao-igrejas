// 2Gather — screenshot-compare.mjs (v1.2)
// Tira prints da referência e da tela implementada nas 3 larguras e roda o visual-audit.
// Pré-requisito (uma vez): npm i -D playwright && npx playwright install chromium
// Uso:
//   node design/scripts/screenshot-compare.mjs <url-da-tela> <referencia.html> [nome]
// Ex.:
//   node design/scripts/screenshot-compare.mjs http://localhost:5173/#inicio design/reference/dashboard.html dashboard
// Saída: design/_qa/<nome>/{ref,app}-{1440,1024,390}.png + audit-<largura>.json
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';

const [url, ref, name = 'tela'] = process.argv.slice(2);
if (!url || !ref) { console.error('Uso: node screenshot-compare.mjs <url> <reference.html> [nome]'); process.exit(2); }
const out = path.resolve('design/_qa', name); fs.mkdirSync(out, { recursive: true });
const audit = path.resolve('design/scripts/visual-audit.js');
const refUrl = 'file://' + path.resolve(ref);
const widths = [[1440, 900], [1024, 768], [390, 844]];

const browser = await chromium.launch();
let totalFail = 0;
for (const [w, h] of widths) {
  for (const [kind, target] of [['ref', refUrl], ['app', url]]) {
    const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
    await page.goto(target, { waitUntil: 'networkidle' });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(400);
    await page.screenshot({ path: `${out}/${kind}-${w}.png`, fullPage: true });
    // v1.2: a referência também é auditada (calibração) — se ela falhar, o problema é do ambiente/kit, não da tela
    await page.addScriptTag({ path: audit });
    const r = await page.evaluate(() => window.__g_audit);
    fs.writeFileSync(`${out}/audit-${kind}-${w}.json`, JSON.stringify(r, null, 2));
    const fails = r.items.filter(i => i.status === 'FAIL');
    if (kind === 'ref') {
      if (fails.length) {
        console.log(`⚠ REFERÊNCIA ${w}px com ${fails.length} FAIL — corrija o ambiente/kit antes de avaliar a tela:`);
        fails.forEach(i => console.log(`   ! ${i.rule}: ${i.detail} ${i.el || ''}`));
      }
    } else {
      totalFail += r.fail;
      console.log(`${w}px → PASS ${r.pass} · FAIL ${r.fail} · WARN ${r.warn}`);
      fails.forEach(i => console.log(`   ✗ ${i.rule}: ${i.detail} ${i.el || ''}`));
    }
    await page.close();
  }
}
await browser.close();
console.log(`\nPrints em ${out}. Compare ref-*.png x app-*.png lado a lado.`);
console.log(totalFail ? 'RESULTADO: REPROVADO' : 'RESULTADO: APROVADO (falta a revisão visual manual do checklist)');
process.exit(totalFail ? 1 : 0);
