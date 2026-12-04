# PROMPT FINAL — Claude Code · Migração visual 2Gather (Design Kit v1.2 · Ink + Coral)

Antes de colar:
1. Extraia o `2Gather_Design_Kit_v1_2.zip` e copie a pasta `2gather-design-kit/` para a raiz do projeto com o nome `design/`.
   (Se a v1.1 já estiver no projeto, substitua a pasta `design/` inteira.)
2. Cole o conteúdo de `design/CLAUDE_md_secao_design.md` no `CLAUDE.md` do projeto.
3. Faça commit do estado atual (ponto de rollback).
4. Cole o bloco abaixo no Claude Code.

---

```
# MISSÃO
Aplicar a identidade visual 2Gather (Design Kit v1.2 · Ink + Coral) em TODO o app e site,
com fidelidade máxima ao brand board, SEM alterar nenhuma regra de negócio.
O resultado de cada tela deve passar no checklist design/VALIDACAO_VISUAL.md.

# LEITURA OBRIGATÓRIA (antes de qualquer alteração, nesta ordem)
1. design/README.md e design/CHANGELOG.md
2. design/DESIGN.md              → especificação (regras, medidas, padrões, §12 divergências intencionais)
3. design/VALIDACAO_VISUAL.md    → critérios de aceite (camadas A, B, C, D, E)
4. design/tokens.css             → fonte única de verdade visual
5. design/reference/dashboard.html, mobile.html, site.html, components.html → copie markup e estrutura
6. design/reference/board-dashboard.png, board-mobile.png, board-site.png, board-brand.png → alvo visual
Precedência em conflito: DESIGN.md → reference/*.html → board-*.png.
Ao terminar a leitura, me devolva um resumo de 10 linhas do que entendeu e siga direto.

# REGRAS INEGOCIÁVEIS
- Use SOMENTE classes .g-* e variáveis --g-* do tokens.css. Nada de HEX/rgb, fontes, raios ou
  sombras literais; nada de style inline com cor; nada de gradientes, glassmorphism ou emojis como ícone.
- Fontes: Manrope (títulos, KPIs, logotipo) e Inter (todo o resto), via Google Fonts no <head>
  de TODA página, antes do tokens.css. A 1ª fonte de qualquer declaração deve ser
  var(--g-font-*), Manrope ou Inter (fallbacks depois são permitidos).
- Logo SEMPRE pelo componente .g-logo (SVG do símbolo inline + "2Gather" em Manrope), copiado de
  reference/dashboard.html. Não use <img src="logo-*.svg">. Toda tela tem .g-mobile-head no mobile.
- Botão primário coral com texto Ink; no máximo 1 primário por área. Texto coral pequeno = --g-coral-deep.
- Ícones no estilo Lucide (stroke 1.6, currentColor), copiando os SVGs de reference/.
- NÃO altere: chamar(...), RPCs, SQL, RLS, políticas Supabase, nomes de campos, validações, fluxos
  de permissão/perfis (master, pastor, supervisor, líder, discípulo e acessos especializados),
  nem lógica de negócio. A mudança é exclusivamente de markup, CSS e textos de interface.
- Menus respeitam as permissões existentes: ESCONDER o que o perfil não acessa (não desabilitar).
- NÃO "corrija" as divergências intencionais do DESIGN.md §12.
- Componente que não existir: crie em design/tokens.css no mesmo padrão, documente no DESIGN.md
  e adicione exemplo em design/reference/components.html. Nunca crie estilo local na tela.

# PASSO 0 — PREPARAÇÃO E CALIBRAÇÃO (obrigatório)
1. Mapeie o projeto: liste arquivos HTML/JS/CSS de interface (ex.: app.js e módulos app_v39_*.js),
   onde o markup é gerado e onde há CSS atual. Entregue o mapa tela → arquivo(s).
2. Instale a validação (se necessário): npm i -D playwright && npx playwright install chromium
3. Calibre o ambiente rodando a auditoria nas próprias referências:
   node design/scripts/screenshot-compare.mjs "file://$PWD/design/reference/dashboard.html" design/reference/dashboard.html calibracao-dashboard
   node design/scripts/screenshot-compare.mjs "file://$PWD/design/reference/mobile.html" design/reference/mobile.html calibracao-mobile
   bash design/scripts/check-tokens.sh design/reference
4. Confirme no resultado que "Fonte carregada" está PASS para Manrope 800 e Inter 400.
   Se estiver FAIL, o ambiente não está baixando as fontes do Google: resolva (rede/proxy)
   antes de avaliar qualquer tela — sem as fontes, toda comparação visual fica inválida.
5. Compare design/_qa/calibracao-*/ref-*.png com reference/board-*.png e liste as diferenças.
   Se as referências tiverem FAIL ou diferença visual relevante em relação ao board, corrija
   PRIMEIRO o kit (tokens.css / reference/*.html / scripts), registre em design/CHANGELOG.md
   e rode de novo até a calibração ficar limpa.
6. Crie a branch: git checkout -b design/ink-coral

# CICLO POR TELA (repetir até aprovar)
implementar
  → bash design/scripts/check-tokens.sh <pasta/arquivos da tela>
  → node design/scripts/screenshot-compare.mjs <url-da-tela> design/reference/<ref>.html <nome-da-tela>
     (ref: dashboard.html para painéis desktop; mobile.html para início mobile;
      components.html para listas, formulários, detalhes, estados; site.html para o site)
  → comparar design/_qa/<nome>/app-*.png com ref-*.png e board-*.png pela seção C do checklist
  → corrigir → repetir
Critério para avançar: A1, B0, B1, B2, C1, C3, C5 e C7 = ✅ (VALIDACAO_VISUAL.md §D) e nenhuma
regra de negócio alterada. Teste sempre em 1440, 1024 e 390 px.
Ao aprovar a tela: commit "design(<etapa>): <tela> — visual Ink+Coral" e entregue o Relatório (§E).

# ORDEM DE EXECUÇÃO
Etapa 0 — Base global: Google Fonts, tokens.css, favicon/ícones (assets/), shell completo
          (.g-app, .g-sidebar, .g-topbar, .g-mobile-head, .g-bottomnav) reaproveitando a navegação
          e as permissões atuais. Início/Painel = dashboard.html (desktop) e mobile.html (celular).
Etapa 1 — Cultos e Usuários
Etapa 2 — Lar de Vida do gestor e GCs (inclui chamada/presença)
Etapa 3 — Cadastro do visitante em 2 etapas e demais formulários
Etapa 4 — Cursos e Configurações
Etapa 5 — Financeiro, Instituto (Mercado Solidário, Farmácia Solidária, Agenda/Atendimentos,
          Prontuário, Documentos) e Ministérios
Etapa 6 — Site (site.html) e login/cadastro público
Etapa 7 — Varredura final: check-tokens no projeto inteiro = APROVADO; audit FAIL = 0 em todas
          as telas nas 3 larguras; remover CSS legado não usado; relatório consolidado.

# FORMA DE TRABALHO
- Execute as etapas em sequência, sem pedir confirmação entre elas.
- Só pare e me pergunte se houver decisão de negócio dependente de mim (ex.: um texto que muda
  significado de uma regra, um fluxo que não cabe no padrão de página, conflito de permissão).
- Quando houver uma opção técnica claramente superior, siga com ela e registre no relatório.
- Nunca declare uma tela pronta sem os resultados reais dos scripts. Se algo não puder ser
  testado, diga explicitamente o que não foi testado e por quê.

# ENTREGA AO FINAL DE CADA ETAPA
1. Lista de arquivos alterados.
2. Relatório §E do VALIDACAO_VISUAL.md para cada tela (com números reais do audit).
3. Divergências restantes → motivo → plano.
4. Confirmação explícita: "Regra de negócio alterada? NÃO".
5. Caminho dos prints: design/_qa/<tela>/.

# ENTREGA FINAL
- Resumo por etapa (telas, status, pendências).
- check-tokens do projeto inteiro (saída completa).
- Tabela de audit: tela × 1440/1024/390 (PASS/FAIL/WARN).
- Lista de pendências fora do escopo do código: vetor final do logo e fotos reais do site.
```
