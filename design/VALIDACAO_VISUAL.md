# 2Gather — Checklist de Validação Visual (v1.2)

> Use em **toda tela** migrada. Uma tela só está pronta com as **3 camadas aprovadas**.
> Status: ✅ ok · ❌ falhou (corrigir) · ➖ não se aplica.
> Ao final de cada tela, cole o bloco do **Relatório** (seção E) na resposta.

---

## A. Camada 1 — Varredura estática (automática)

```bash
bash design/scripts/check-tokens.sh .
```

- [ ] A1. Resultado **APROVADO**, sem nenhum `[FAIL]`.
- [ ] A2. Os `[WARN]` foram revisados e os que restaram têm justificativa no relatório.

Regra de fontes (v1.2): a varredura olha a **primeira** fonte de cada declaração (`font-family`, `font:`, `fontFamily`, `font-family=""` em SVG). São aceitas `var(--g-font-*)`, `Manrope`, `Inter` e `inherit`. Fallbacks depois da primeira (como `system-ui` e `sans-serif`) **não** reprovam.

## B. Camada 2 — Auditoria em tela (automática)

```bash
node design/scripts/screenshot-compare.mjs <url-da-tela> design/reference/<ref>.html <nome>
```

Sem Playwright, abra a tela, espere carregar e cole `design/scripts/visual-audit.js` no console em 1440, 1024 e 390px.

- [ ] B0. A **referência** também foi auditada e está sem FAIL. Se tiver FAIL, o problema é do ambiente (fontes ou rede), não da tela.
- [ ] B1. **FAIL = 0** na tela nas três larguras.
- [ ] B2. Manrope 800 e Inter 400 aparecem como "carregada e renderizando". Isso só passa se as três provas forem atendidas:
  - fonte declarada;
  - fonte carregada no peso certo;
  - texto renderizando diferente do fallback.
- [ ] B3. Nenhuma cor fora da paleta.
- [ ] B4. Contraste AA em todos os textos.
- [ ] B5. Medidas de botão, card, input, sidebar e topbar conferem.
- [ ] B6. Mobile sem rolagem horizontal, com alvos ≥44px e bottom nav visível.

## C. Camada 3 — Comparação visual lado a lado (manual, pelos prints)

Compare `design/_qa/<nome>/app-*.png` com `ref-*.png` e com `reference/board-*.png`.

### C1. Global
- [ ] Fundo do conteúdo creme-claro (#F7F6F2), sidebar um tom mais escuro (#F0EEE9), cards brancos.
- [ ] Cards com **borda fina** e sem sombra aparente; nada "flutuando".
- [ ] Títulos visivelmente em Manrope (geométrica, pesada, compacta) e textos em Inter. **Se o "G" e o "a" de "2Gather" parecerem Arial ou DejaVu, a fonte não carregou.**
- [ ] Coral aparece só no CTA, nos ícones de KPI, nos deltas, no item ativo e nos ícones de lista (≤10% da tela).
- [ ] Nenhum azul, verde-limão, roxo saturado, gradiente ou emoji.
- [ ] Ícones em traço fino e uniforme, todos da mesma família.

### C2. Logo
- [ ] Símbolo "2" de duas peças + "2Gather" em Manrope 800, com espaçamento apertado.
- [ ] Logo Ink sobre fundo claro e negativo (símbolo coral + texto branco) sobre Ink.
- [ ] Sem distorção; área de proteção respeitada.
- [ ] No mobile, o logo aparece no `.g-mobile-head`.

### C3. Sidebar (desktop)
- [ ] Logo no topo com cerca de 28px de espaço abaixo.
- [ ] Itens na ordem do board, ícone Ink 20px + texto 15px.
- [ ] **Item ativo:** fundo rosado (#FFE7E1), texto Ink, raio 10. **Não** fica coral sólido.
- [ ] Usuário fixado no rodapé (avatar, nome em negrito, perfil em cinza) com divisor acima.

### C4. Topbar e cabeçalho da página
- [ ] Busca larga com borda, ícone de lupa e placeholder "Buscar pessoas, eventos, grupos...".
- [ ] Sino à direita. No painel, **sem** botão na topbar.
- [ ] Ícone 52×52 Ink com ícone branco + título 28px Manrope + subtítulo cinza.
- [ ] Select de período ("Este mês") branco, com borda, alinhado à direita.

### C5. KPIs
- [ ] 4 cards iguais lado a lado (2 por linha abaixo de 1100px).
- [ ] Ícone **coral em traço, sem fundo**, acima do número.
- [ ] Número grande em Manrope 800 Ink, label cinza e delta "↑ 12%" coral escuro.

### C6. Gráficos
- [ ] Barras **todas Ink**, finas, com cantos levemente arredondados e grade horizontal clara (0–400).
- [ ] "+ 32%" grande em coral no canto superior direito, com "no último trimestre" pequeno abaixo.
- [ ] Rosca espessa em Ink, coral claro, lavanda clara e lavanda, com a legenda (bolinha, nome e %) à direita.

### C7. Mobile (390px) — comparar com `board-mobile.png`
- [ ] Cabeçalho com logo à esquerda e avatar à direita; fundo branco.
- [ ] "Olá, Ana!" grande + "Que bom te ver por aqui." em cinza.
- [ ] Grade 2×2 de tiles cinza-claros (ícone Ink, label e número).
- [ ] "Próximos eventos" + "Ver todos" (Ink, não coral).
- [ ] Itens de lista cinza-claros com ícone em quadrado rosado.
- [ ] Bottom nav com **4 itens** (Início, Pessoas, Eventos, Mais); ativo com ícone preenchido e label coral.
- [ ] Modal abre como folha inferior; toast fica acima do bottom nav.

### C8. Formulários, tabelas e estados
- [ ] Inputs de 44px, raio 10, borda fina e label acima; foco com borda Ink + halo coral.
- [ ] Erro: borda vermelha + mensagem humana abaixo.
- [ ] Tabela em card com borda, cabeçalho em caixa alta cinza 12px e números alinhados à direita.
- [ ] Status usando o mapa de badges do DESIGN.md §8.
- [ ] Estado vazio com ícone, frase humana e 1 botão primário.
- [ ] Carregamento com skeleton no formato do conteúdo.

### C9. Site (comparar com `board-site.png`)
- [ ] Nav: logo, links (Produtos, Soluções, Recursos, Preços, Contato), "Entrar" com contorno e "Começar agora" coral.
- [ ] Hero em 3 linhas: "Sua comunidade / mais próxima. / Sua gestão mais simples." em Manrope 800.
- [ ] CTA grande coral com texto Ink e seta.
- [ ] Bento: bloco Ink com o símbolo coral grande, 2 fotos com cantos arredondados, card lavanda e 2 cards brancos (124 e 28).
- [ ] Faixa branca com 3 benefícios e ícones em círculo Ink.

### C10. Tom de voz
- [ ] Textos curtos, tratamento por "você", verbos de ação; sem "OK", "Submeter" ou códigos de erro.

## D. Critérios de aprovação

- **Bloqueiam (❌ = não publicar):** A1, B0, B1, B2, C1, C3, C5 e C7. Também bloqueia qualquer alteração em regra de negócio.
- **Toleráveis (registrar e corrigir na próxima rodada):** diferenças de até ±4px em espaçamento, textos de exemplo e fotos.
- **Não corrigir:** as divergências intencionais do DESIGN.md §12.

## E. Relatório (colar ao final de cada tela)

```
TELA: <nome>            ETAPA: <n>          DATA: <aaaa-mm-dd>
Arquivos alterados: <lista>
A. check-tokens: APROVADO/REPROVADO (WARN justificados: ...)
B. visual-audit: referência OK? S/N · 1440 FAIL x · 1024 FAIL x · 390 FAIL x · Fontes: Manrope ✅ Inter ✅
C. Lado a lado: C1 ✅ C2 ✅ C3 ✅ C4 ✅ C5 ✅ C6 ✅ C7 ✅ C8 ✅ C9 ➖ C10 ✅
Divergências restantes: <item → motivo → plano>
Regra de negócio alterada? NÃO
Prints: design/_qa/<nome>/
```
