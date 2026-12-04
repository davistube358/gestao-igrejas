## Design System (obrigatório) — 2Gather Design Kit v1.2

- Toda interface segue `design/DESIGN.md` e usa apenas `design/tokens.css` (classes `.g-*`, variáveis `--g-*`).
- Alvo visual: `design/reference/board-*.png`. Referência de código: `design/reference/*.html`.
- Fontes: Manrope + Inter via Google Fonts em toda página; a 1ª fonte de qualquer declaração é `var(--g-font-*)`, Manrope ou Inter.
- Logo sempre via componente `.g-logo` (símbolo SVG inline + "2Gather" em Manrope); `.g-mobile-head` em toda tela no mobile.
- Proibido: HEX/rgb literais, outras fontes, gradientes, emojis como ícone, texto branco em botão coral.
- Mudanças visuais nunca alteram regras de negócio, `chamar(...)`, RPCs, SQL ou RLS.
- Uma tela só está pronta quando passar por `design/VALIDACAO_VISUAL.md`:
  `bash design/scripts/check-tokens.sh .` = APROVADO, `visual-audit` com FAIL = 0 em 1440/1024/390
  (incluindo "Fonte carregada" PASS) e checklist C sem ❌ bloqueante.
- Ao concluir cada tela, entregar o Relatório (seção E do checklist).
