# 2Gather Design Kit — CHANGELOG

## DS-10 — 04/12/2026 (GC-ESCALA-1)

### Corrigido
- **`.g-attend` no celular (até 520px):** os botões P/F/J/× da chamada iam ao lado do nome e espremiam o texto, que quebrava letra por letra. Agora vão para a linha de baixo, alinhados à direita, e o nome usa a largura toda.

## v1.3 — 03/12/2026 (implantação no app 2Gather)

**Identidade visual: sem mudança.** Mesmas cores, fontes, logo e medidas da v1.2.

### Corrigido
- **Contraste dos badges e alertas de sucesso/perigo.** O texto em `--g-success` (3,80:1) e `--g-danger` (4,48:1) sobre o fundo suave reprovava AA. Novos tokens `--g-success-ink` (#17704A) e `--g-danger-ink` (#B02A34).
- **`reference/components.html`:** havia três botões primários no mesmo card ("Desabilitado" vira secundário e "Conhecer a 2Gather" lg vira outline). Também havia rolagem horizontal no celular (`.c-wrap>*{min-width:0}`).
- **`.g-btn--sm` no celular:** 38px reprovava o alvo de toque de 44px. Agora tem 44px até 768px.
- **`scripts/visual-audit.js`:**
  - o teste da bottom nav só roda quando há `.g-app` visível (antes reprovava o login) e conta `a` e `button`;
  - o alvo de toque ignora elementos invisíveis;
  - o "menu ativo" olha só a sidebar;
  - `ALLOWED` inclui os novos tokens.

### Adicionado
- Componentes e tokens listados no DESIGN.md §13 (`g-nav-item` em botão, `g-count`, `g-apphead`, `g-menu`, `g-tile` em botão, `g-auth`, `g-alert`, `g-fab`, `g-loading`).
- **`scripts/check-tokens.sh` v1.3:**
  - ignora pastas de terceiros (`lib/`, `vendor/`);
  - ignora linhas marcadas com `ds-exception: <motivo>` e lista essas exceções no fim.
- Etapa 1 (Cultos e Usuários): utilitários de lista e card, modal como folha de baixo no celular e `.g-alert--warning` com o token `--g-warning-ink` (era HEX).
- DESIGN.md §12: novas divergências intencionais (busca, bottom nav por permissão, input de 16px, cor da igreja, documentos impressos, rótulo "Início").

## v1.2 — 02/12/2026 (correções de validação)

**Identidade visual: sem mudança.** Cores, fontes (Manrope/Inter), logo, medidas e componentes são os mesmos da v1.1.

### Corrigido
- **`scripts/check-tokens.sh` — falso positivo de fonte.** A regra antiga procurava a palavra "serif" e reprovava declarações corretas como `font-family: 'Inter', sans-serif`. Agora a varredura avalia só a **primeira** fonte da pilha. Ela cobre `font-family`, `font:` (shorthand), `fontFamily` (JS) e `font-family=""` (SVG). Fallbacks não reprovam mais.
  Testes: 6 declarações válidas aprovadas e 5 inválidas reprovadas (Arial, Roboto via `font:`, Poppins, Helvetica em SVG e Montserrat em JS).
- **`scripts/check-tokens.sh` — falso positivo de cor.** Âncoras como `href="#add"` e `href="#cafe"` não são mais confundidas com cores HEX.
- **`scripts/visual-audit.js` — falso negativo de fonte.** `document.fonts.check()` devolve "true" quando a fonte nem foi declarada, então uma tela sem o `<link>` do Google Fonts passava. Agora são 3 provas:
  1. a família está declarada;
  2. ela está carregada no peso exigido (Manrope 800 e Inter 400);
  3. o texto renderiza com largura diferente do fallback.

  Testes simulados: sem `<link>` → FAIL; declarada sem carregar → FAIL; peso ausente → FAIL; carregada sem renderizar → FAIL; tudo certo → PASS.
- **`reference/dashboard.html`:** incluído o `.g-mobile-head`. Antes o painel ficava sem logo em telas ≤768px.

### Adicionado
- **`scripts/screenshot-compare.mjs`:** agora também audita a **referência** em cada largura. Se a referência falhar, o aviso indica problema de ambiente (por exemplo, fontes bloqueadas) e não da tela.
- **`VALIDACAO_VISUAL.md`:** novos itens bloqueantes B0 (referência limpa) e B2 (fontes carregadas e renderizando).
- **`PROMPT_FINAL.md`:** o prompt para o Claude Code agora fica dentro do kit, já atualizado para a v1.2. O passo 0 confirma as fontes antes de qualquer tela.

### Não testado neste ambiente
- Execução real em navegador (Playwright/Chromium indisponível aqui). O `visual-audit.js` foi validado com simulação dos cenários de fonte, e a calibração do passo 0 cobre o teste real.

## v1.1
- Fidelidade ao brand board: medidas, KPIs, gráficos, menu, bottom nav, `mobile.html`, `site.html`, componente `.g-logo`, recortes `board-*.png`, checklist e scripts de validação.

## v1.0
- Versão inicial: DESIGN.md, tokens.css, referências, assets e prompt de migração.
