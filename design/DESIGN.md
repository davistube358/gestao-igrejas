# 2Gather — DESIGN.md (Design System v1.3 · Ink + Coral)

> **Especificação obrigatória** de interface do 2Gather.
> **Alvo visual:** `reference/board-dashboard.png`, `board-mobile.png`, `board-site.png` e `board-brand.png`, recortados do brand board aprovado.
> **Implementação de referência:** `tokens.css` e `reference/dashboard.html`, `mobile.html`, `site.html` e `components.html`.
> **Validação:** `VALIDACAO_VISUAL.md` + `scripts/`.
> Ordem de precedência em caso de conflito: **regras deste documento → reference/*.html → board-*.png**.
> Não invente estilo. Se algo não existe aqui, copie de `reference/` ou crie em `tokens.css` e registre na seção 12.

---

## 1. Regras inegociáveis

1. **Só tokens.** Nenhuma cor HEX/rgb, fonte, raio ou sombra literal fora de `tokens.css`. Use `var(--g-*)` e classes `.g-*`.
2. **Duas fontes:**
   - **Manrope** (600, 700 e 800): logotipo, títulos e números de KPI.
   - **Inter** (400, 500 e 600): todo o resto.
   - Em qualquer declaração, a **primeira** fonte da pilha deve ser `var(--g-font-display)`, `var(--g-font-ui)`, `Manrope` ou `Inter`. Fallbacks do sistema depois dela são permitidos (ex.: `'Inter', system-ui, sans-serif`).
   - As duas fontes precisam ser carregadas pelo `<link>` do Google Fonts (ver topo do `tokens.css`) em **toda** página.
3. **Fundos:**
   - Área de conteúdo do app desktop e site: `--g-canvas` #F7F6F2.
   - Sidebar e tiles: `--g-cloud` #F0EEE9.
   - Cards: branco.
   - Página inteira no mobile: branca.
4. **Cards = borda 1px `--g-line` + sombra quase invisível.** É o visual do board. Proibido usar sombras grandes em cards.
5. **Coral é acento:**
   - Coral em ≤10% da tela.
   - Um botão primário por área.
   - O botão primário coral tem **texto Ink**, nunca branco.
6. **Texto coral pequeno usa `--g-coral-deep`** (#B9381E). Texto coral grande (≥24px bold) pode usar `--g-coral-600`. `--g-coral` puro só em fundos, ícones e formas.
7. **Ícones** no estilo Lucide: traço 1,6, `stroke="currentColor"`, cantos arredondados. Copie os SVGs de `reference/`.
8. **Proibido:** gradientes (exceto `.g-skeleton`), glassmorphism, emojis como ícones, sombras coloridas e cores fora da paleta.
9. **O logo é sempre o componente `.g-logo`** (SVG do símbolo inline + texto em Manrope). Não use `<img src="logo-*.svg">` enquanto o vetor final não existir.
10. **Não alterar:** `chamar(...)`, RPCs, SQL, RLS, nomes de campos, validações ou permissões. A mudança é só de markup, CSS e textos de interface.

## 2. Marca

| Uso | Como |
|---|---|
| Logo na interface | `<a class="g-logo">` + SVG do símbolo + `<span class="g-logo__word">2Gather</span>` (copiar de `reference/dashboard.html`) |
| Negativo (fundo Ink) | `.g-logo.g-logo--negative` (símbolo coral + texto branco) |
| Tamanhos | Sidebar e site: 24–26px (`font-size`). Mobile: 24px. Hero/capas: `.g-logo--lg` 40px |
| Símbolo isolado | `assets/symbol-{ink,coral,white}.svg` |
| Favicon / PWA | `assets/favicon.svg`, `app-icon-{1024,512,192,180,32}.png` |

O símbolo é composto por duas formas iguais giradas 180° que formam o "2". O path está em `reference/*.html`.
**⚠️ Vetor provisório.** Quando o designer entregar o vetor final, substitua apenas o `path` e os arquivos, mantendo os mesmos nomes.

## 3. Cores

| Token | HEX | Onde aparece no board |
|---|---|---|
| `--g-ink` | #1B1F3B | Títulos, valores, barras do gráfico, ícone do cabeçalho, botão secundário |
| `--g-coral` | #FF6B4A | CTA, ícones dos KPIs, símbolo negativo, ícones de lista |
| `--g-coral-600` | #E8492A | "+ 32%" grande, hover |
| `--g-coral-deep` | #B9381E | Deltas "↑ 12%", links, label ativo do bottom nav |
| `--g-coral-soft` | #FFE7E1 | Item ativo do menu, fundo do ícone de lista |
| `--g-lavender` | #C9C3F2 | Card "Organizar / Conectar / Fazer acontecer", avatar |
| `--g-canvas` | #F7F6F2 | Fundo do conteúdo/site |
| `--g-cloud` | #F0EEE9 | Sidebar, tiles e itens de lista no mobile |
| `--g-graphite` | #2B2A33 | Texto |
| `--g-muted` | #6B6A75 | Subtítulos, labels |
| `--g-line` | #E8E5DE | Bordas e divisores |
| Gráficos | `--g-chart-1..4`: #1B1F3B, #FFA48F, #DCD7F7, #B3AAEE | Barras **todas Ink**. Rosca: Ink, coral claro, lavanda clara, lavanda |

## 4. Tipografia

| Elemento | Estilo |
|---|---|
| Hero do site | Manrope 800, 60/62, −0,04em |
| Título de página (app) `.g-h2` | Manrope 800, 28/34 |
| Saudação mobile ("Olá, Ana!") | Manrope 800, 30/36 |
| Título de card `.g-card__title` | Inter 600, 16/24, Ink |
| Valor KPI | Manrope 800, 28/34 (mobile 24/30), números tabulares |
| Corpo | Inter 400, 16/24 |
| Menu lateral | Inter 400, 15px (ativo 500) |
| Subtítulo e label | Inter 400, 14/20, muted |
| Legenda e eixo | Inter 400, 12/16, muted |

## 5. Medidas (medidas no board)

| Item | Valor |
|---|---|
| Sidebar | 232px, fundo cloud, sem borda, padding 28/16 |
| Item de menu | altura 44, raio 10, ícone 20, gap 12 |
| Topbar | 72px, busca com borda branca (até 640px) + sino à direita. **Sem botão na topbar do painel** |
| Conteúdo | padding 28/32, máximo 1240px |
| Ícone do cabeçalho de página | 52×52, raio 12, Ink, ícone branco 24 |
| Gap entre cards | 16px |
| Card | raio 14, padding 20, borda 1px |
| Ícone KPI | 28px coral, **sem fundo**, 14px acima do valor |
| Delta KPI | seta ↑ + %, coral-deep, Inter 600 14, 12px abaixo do label |
| Botão | 44px (sm 38, lg 52), raio 10, Inter 600 15 |
| Input/select | 44px, raio 10, borda 1px; select compacto 40px |
| Tile mobile | cloud, raio 14, padding 16, mínimo 112px, ícone Ink 28 |
| Item de lista mobile | cloud, raio 14, padding 12, ícone 44 coral-soft com ícone coral |
| Bottom nav | 68px, **4 itens: Início, Pessoas, Eventos, Mais**. Ativo: ícone preenchido Ink + label coral-deep |

## 6. Shell do app

```
.g-app
 ├─ aside.g-sidebar  → .g-logo · nav (.g-nav-item / .is-active) · .g-sidebar__user (rodapé)
 └─ main.g-main
     ├─ header.g-topbar  → .g-search · .g-topbar__actions (sino)
     ├─ .g-mobile-head   → .g-logo + avatar (só ≤768px; obrigatório em TODAS as telas)
     └─ .g-content       → .g-page-head · grids
nav.g-bottomnav (só ≤768px)
```

**Menu na ordem do board:**
1. Visão geral
2. Pessoas
3. Grupos
4. Eventos
5. Comunicações
6. Financeiro
7. Tarefas
8. Relatórios
9. Configurações

Módulos adicionais (Instituto, Cultos, Ministérios, Cursos) entram antes de Relatórios, respeitando os perfis. **Esconda** o que o perfil não pode ver; não desabilite.

**Faixas de largura:**
- **≥1101px:** 4 KPIs por linha e gráficos lado a lado.
- **769–1100px:** 2 KPIs por linha e gráficos empilhados.
- **≤768px:**
  - sidebar e topbar somem;
  - aparecem o cabeçalho mobile e o bottom nav;
  - fundo branco;
  - modal vira bottom sheet.

## 7. Padrões de página

| Tipo | Estrutura | Referência |
|---|---|---|
| **Painel desktop** | Page head (ícone + título + subtítulo / select de período) → 4 KPIs → gráfico de barras + rosca | `dashboard.html` |
| **Início mobile** | Saudação → 2×2 tiles → "Próximos eventos / Ver todos" → lista | `mobile.html` |
| **Lista** | Page head com primário "Novo …" → busca + filtros + abas de status → `.g-table-wrap`. No mobile cada linha vira `.g-list__item` | `components.html` |
| **Formulário** | Page head → `.g-card` por seção (H3) → `.g-grid--2` → rodapé com Cancelar (outline) + Salvar (secondary) | `components.html` |
| **Detalhe** | Card de cabeçalho (avatar lg, nome, badges, ações) → `.g-tabs` → cards | `components.html` |
| **Chamada** | Lista com `.g-check` (alvo 44px) + contador + primário fixo "Registrar presença" | — |
| **Financeiro** | KPIs (Entradas, Saídas, Saldo, A pagar) → tabela `.is-num`. Vermelho só para atraso ou erro | — |
| **Vazio / Carregando** | `.g-empty` com 1 primário / `.g-skeleton` no formato do conteúdo | `components.html` |
| **Site** | Nav → hero 2 colunas (texto + bento) → faixa branca com 3 benefícios | `site.html` |

## 8. Mapa de status (badges)

| Status | Badge |
|---|---|
| Ativo | success |
| Em visita | warning |
| Pendente, Aguardando aprovação | coral |
| Encerrado, Inativo | neutral |
| Estornado, Atrasado, Erro | danger |
| Papéis (Líder, Supervisor, Pastor) | lavender |

## 9. Tom de voz

- Use "você", frases curtas e verbos de ação.
- Botões: "Salvar", "Registrar presença", "Promover". Nunca "OK" ou "Submeter".
- Sucesso: "Pronto! Presença registrada."
- Erro: "Faltou o telefone. Pode completar para continuarmos?"
- Vazio: "Seu grupo ainda não tem encontros. Que tal criar o primeiro?"
- Prefira "pessoa" a "usuário" ou "registro". Não mostre códigos de erro.

## 10. Acessibilidade

- Contraste AA. As regras 5 e 6 já garantem isso.
- Foco visível com anel coral.
- Alvo de toque ≥44px.
- Label sempre visível.
- Botão só com ícone precisa de `aria-label`.
- Ícone decorativo com `aria-hidden`.
- Respeitar `prefers-reduced-motion`.

## 11. Modo escuro

Em uso desde TEMA-1 (`design/tema.css` + `app/app_v39_tema.js`).

- O usuário liga e desliga no botão lua/sol do topo; a escolha fica guardada no aparelho. O padrão é o claro.
- Vale dentro do app (`data-theme="dark"` no `<html>`). A tela de entrada não muda.
- Fundo preto, cartões grafite. Sobre o coral e a lavanda o texto continua escuro.
- Bloco que usa `--g-ink` como fundo precisa de regra própria em `tema.css`, porque no escuro o ink é claro.

**Branco limpo e cor por área:** fundo neutro quase branco, cartões brancos; no Início, o ícone do quadro tem a cor da área (Pessoas = coral, Igreja = lavanda, Gestão = ink).

## 12. Divergências intencionais do board (não "corrigir")

| Board | Kit | Motivo |
|---|---|---|
| Deltas "↑ 12%" em coral claro | `--g-coral-deep` | O coral puro tem contraste 2,8:1 e reprova AA |
| Fotos reais no site e avatar | Placeholders `.ref-photo` | Inserir fotos reais da comunidade |
| Valores da rosca (38/24/20/16 ≈ 98%) | 38/24/20/18 = 100% | Consistência de dados |
| Logotipo desenhado pela IA | `.g-logo` (Manrope 800) | Aguardando o vetor final do designer |
| Busca global no topo | Sem busca no topo | O app não tem busca global; as buscas ficam em cada tela (Pessoas, GCs...) |
| Bottom nav com 4 itens fixos | 4 ou 5 itens, os primeiros do menu do perfil | Menus seguem as permissões: o que o perfil não acessa some (regra do projeto) |
| Inputs 15px | 16px no celular | Abaixo de 16px o iOS dá zoom ao focar o campo |
| Cor única Coral | `--pri` = cor da igreja, padrão `--g-coral-deep` | A cor de destaque é configurável por igreja (regra do projeto); sem cor própria, vale a marca |
| Tudo no padrão do app | Documentos impressos (receita, prontuário, etiqueta) em Arial preto e branco | Saem em papel/impressora térmica; marcados com `ds-exception` |
| Ícone da página no celular | Oculto até 768px | Repetia o ícone da bottom nav; libera ~30px no topo |
| Rótulo "Painel" | "Início" | Nome do menu já usado pelos usuários; mudar só com decisão do Diogo |
| Fotos do herói do site (`site.html`) | Sem fotos; dois cartões com recursos reais (Base única, Escalas) no lugar dos números de exemplo | Não há fotos próprias publicadas e os números do board (124 membros, 28 eventos) seriam inventados. No celular os cartões somem para não cobrir o texto |
| Links do topo do site (Produtos, Soluções, Preços…) | Módulos, Segurança, Como funciona | São as seções que o site tem; "Instalar" ficou só no botão ao lado (não repetido) |
| Cadastro do visitante "em 2 etapas" (telas separadas) | 2 passos numerados na mesma tela (lado a lado no computador, um embaixo do outro no celular e no modal) | Todos os campos e validações ficam como estão; nada fica escondido atrás de "Continuar" (o aviso de campo obrigatório sempre aponta para um campo visível) |

## 13. Adições da v1.3 (implantação no app)

Componentes novos em `tokens.css`, todos com tokens:
- `button.g-nav-item` e `.g-sidebar__nav`: o menu do app é gerado em JS com `<button>`.
- `.g-count`: contador numérico (pendências) no menu e no sino.
- `.g-apphead` (+ `__logo`, `__back`, `__user`): topbar no desktop; até 768px vira o `.g-mobile-head` fixo.
- `.g-menu`: menu da conta (avatar no topo).
- `.g-page-head__ctx` / `__img`: contexto da página (igreja/GC) com imagem.
- `.g-greet`, `button.g-tile`, `.g-tile__badge`, `.is-soon`, `.g-tiles--auto`: Início com os módulos.
- `.g-bottomnav button`: espelho do menu lateral (até 5 itens).
- `.g-fab`, `.g-auth*` (login e cadastro), `.g-alert*`, `.g-loading`.
- Etapa 1: `.g-eyebrow`, `.g-card__body`, `.g-card.is-live`, `.g-note`, `.g-actions`, `.g-toolbar`, `.g-tabs--page`, `.g-alert--action` (+ `__body`, `__title`), `.g-count--warning`, `button.g-list__item` (+ `.is-muted`, `.g-list__chev`), `.g-overlay--sheet` (modal vira folha de baixo até 768px).
- Etapa 2: `.g-chips`/`.g-chip` (filtros), `.g-listbar`, `.g-cards`, `.g-photo`, `.g-progress` (+ `is-good/is-mid/is-low`, `--lg`), `.g-meta-line`, `.g-stats`, `.g-attend` + `.g-seg` (P/F/J da chamada; P marcado usa `--g-success-ink` para contraste AA), `.g-split`, `.g-section-title`, `.g-btn--wrap`, `.g-hide-mobile` / `.g-show-mobile`.
- DS-4 (aproveitamento de espaço): `.g-cards--wide`, `.g-attend-list` (2 colunas a partir de 1200px), `.g-duo` (gráficos lado a lado a partir de 1100px), `.g-grid--kpis` (faixa de 4 números no celular), tiles do Início em 3 colunas no celular, `.g-photo--empty`.
- **Sem logo repetido:** o ícone padrão do 2Gather não aparece no cabeçalho da página nem como foto de GC (o logo já está na barra superior); no celular o ícone da página some (já está marcado na bottom nav) e, no Início, a saudação substitui o título.
- Etapa 3 (formulários): `.g-steps` + `.g-step` (`__t`, `__n`: um `.g-card` por seção ou passo, em grade automática), `.g-actions--form` (rodapé à direita; no celular o principal ocupa a linha toda), `.g-hint`, `.g-field-label` (rótulo de bloco sem campo, ex.: foto), `.g-checklist`, `.g-alert--info`, `.g-btn--danger-text`, `.g-card--ink` com `.g-eyebrow`. Rótulos sem `for` são ligados ao campo seguinte por `gRotular()` (app.js), em todas as telas e modais.
- Etapa 4 (Configurações e Cursos): `.g-masonry` (cartões independentes em 2 colunas a partir de 1200px, sem quebrar cartão), `.g-actions--sticky` (Salvar fixo no rodapé em formulário longo; acima da bottom nav no celular). Cabeçalho da página usa o ícone do módulo aberto. `visual-audit.js` ignora a paleta dentro de `[data-ds-exception]` (ex.: cores que a igreja escolhe).
- Etapa 5 (Financeiro, Instituto, Ministérios, Kids, Escala): classes antigas trocadas pelas do kit nos módulos (`g-btn`, `g-card`, `g-badge`, `g-empty`, `g-alert`, `g-section-title`); `pill()` do Financeiro gera `g-badge`; `.g-mods-auto` (atalhos do Instituto em grade que se ajusta; 2 colunas no celular); barra do Instituto com botões de 44px.
- Etapa 6 (site e acesso): `index.html` da raiz refeito na estrutura do `site.html` (nav, herói, faixa, módulos, segurança, passos, chamada final em Ink) só com tokens; mantém todos os links, textos e os ganchos do `landing.js` (`.js-contato`, `.js-sem-contato`, `#ano`). Cadastro público com rótulos ligados aos campos e aceite LGPD alinhado. `design/_qa/site.mjs` audita o site.
- Tokens: `--g-scrim`, `--g-hover`, `--g-line-strong`, `--g-on-ink`, `--g-on-coral`, `--g-neutral-soft`, `--g-warning-ink`, `--g-lavender-ink`, `--g-success-ink`, `--g-danger-ink`.
- Badges e alertas de sucesso/perigo usam `--g-success-ink` / `--g-danger-ink` no texto (contraste AA ≥ 4,5:1).

**Camada de transição `design/legacy.css`.** Dá o visual Ink + Coral às classes antigas geradas pelo JS (`.card`, `.btn`, `.pill`, `.tabs`, `.modal`...), só com tokens. Cada tela migrada para `.g-*` deixa de depender dela; o arquivo sai na Etapa 7 (varredura final), quando nenhuma tela usar mais as classes antigas.

**Exceções explícitas.** Uma linha que precisa de valor literal (cor que a igreja grava, documento impresso, `meta theme-color`, canvas) leva o comentário `ds-exception: <motivo>`. O `check-tokens.sh` ignora a linha e lista todas as exceções no fim, para revisão.

### Navegação (NAV-1)
`design/nav.css` + `app/app_v39_nav.js`: celular com barra flutuante (Início, Agenda, Pessoas, Menu) e lupa; computador com trilho de 88px e painel "Mais"; um desenho de ícone por destino. A barra flutuante usa vidro (desfoque + transparência) e substitui a `.g-bottomnav`. Animações desligam com `prefers-reduced-motion`.
