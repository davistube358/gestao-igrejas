# Relatório consolidado · Migração para o Design Kit Ink + Coral

Branch `design/ink-coral` · versões DS-1 a DS-9 · data: 04/12/2026
Referências: `design/PROMPT_FINAL.md` (Prompt final v1.1) e `2Gather_Brand_Guide_InkCoral_v1.pdf`.

**Regra de negócio alterada? NÃO.** A mudança é só de marcação, CSS e textos de interface. Nenhuma RPC, SQL, política, permissão, validação ou nome de campo mudou. Nenhuma migration foi executada e nenhum deploy foi feito.

## Commits por etapa

| Etapa | Commit | Versão | Escopo |
|---|---|---|---|
| 0 | `4abb1e0` | DS-1 | Base global: tokens, fontes Manrope/Inter, shell (barra lateral, topo, bottom nav), login, Início, ícones e manifest |
| 1 | `75f36fd` | DS-2 | Cultos e Usuários (janelas de acesso como modal do kit) |
| 2 | `b0ddfc6` | DS-3 | GCs, chamada/presença e Lar de Vida |
| extra | `02313e4` | DS-4 | Aproveitamento de espaço (grades no computador, celular compacto) e sem logo repetido |
| 3 | `70a1a4f` | DS-5 | Cadastro do visitante em 2 passos, formulário de GC, janelas e rótulos ligados aos campos |
| 4 | `8adb26a` | DS-6 | Configurações (2 colunas, Salvar fixo), Conta, Treinamentos/Reuniões, ícone do módulo no cabeçalho |
| 5 | `4f3e341` | DS-7 | Financeiro, Instituto (atendimentos, agenda, pacientes, cursos, Mercado, Farmácia), Ministérios, Kids e Escala |
| 6 | `20906a6` | DS-8 | Site da raiz (`site.html`) e login/cadastro público |
| 7 | (este commit) | DS-9 | Varredura final: classes antigas restantes convertidas, CSS legado sem uso removido, e-mail da Edge `auth` no padrão (sem deploy) |

## Validação final (números reais)

**check-tokens (projeto inteiro): APROVADO.** As exceções marcadas com `ds-exception` são listadas pelo próprio script. São elas:
- cores que a igreja escolhe;
- documentos impressos;
- `meta theme-color`;
- canvas;
- etiqueta térmica;
- HTML do e-mail.

**visual-audit: FAIL 0 em 1440, 1024 e 390px** (arquivo `design/_qa/auditoria-final.txt`):

- **App:** login, Início, GCs, Pessoas, Painel do GC, Chamada, Lar de Vida do GC, Alertas do GC, Mais do GC, Cultos, Lar de Vida (gestor, casas, meus), Cadastro de visitante, Novo GC, Membros, Configurações, Conta, Treinamentos, Avisos, Relatórios, Financeiro, Instituto (atendimentos, Mercado, Farmácia, agenda, pacientes, cursos) e Ministérios.
- **Janelas:** pessoa (ver e nova), editar GC, novo culto/evento, visitante, e Usuários v39 (hub, pendentes, lista, ficha: 12 de 12).
- **Acesso público:** cadastro público (Solicitar acesso) e site da raiz.

**Não regressão:** em cada etapa conferi os `data-a`, `data-v`, `data-m`, `data-i`, `data-h`, `data-p`, `data-u` e os `id` contra o commit anterior. São os mesmos. Os únicos `id` novos são de rótulo: `g-disc-rot` e `cf-cor-rot`.

**Prints:** `design/_qa/etapa3` a `etapa6` e uma pasta por tela em `design/_qa/<tela>/`.

## O que não foi testado

- Login real e dados reais do Supabase. A QA usou sessão simulada, com o Supabase bloqueado no navegador de teste.
- CSP de produção e cache do service worker no aparelho. A troca de versão está feita: `?v=…DS-9` e `VERSAO 2gather-v39-ds9-perfisfimc`. O Console deve mostrar a build `DS-9`.
- E-mail real: o modelo novo só vale depois de um deploy da Edge Function `auth`, que fica com o Diogo.

## Divergências intencionais (detalhe em `design/DESIGN.md` §12)

| Divergência | Motivo |
|---|---|
| Cadastro do visitante: 2 passos na mesma tela | Nada fica escondido atrás de "Continuar"; o aviso de campo obrigatório sempre aponta para um campo visível |
| Site sem fotos nem números de exemplo no herói | Não há fotos próprias; os números do board seriam inventados |
| Cor de destaque = cor da igreja | Regra do projeto (cores configuráveis) |
| Documentos impressos em preto e branco | Saem em papel e em impressora térmica |
| Rótulo "Início" (e não "Painel") | Nome já usado pelos usuários |

## O que ainda fica no `legacy.css` (e por quê)

Saíram 30 regras que nenhum arquivo usa mais (40,1 KB → 37,2 KB). O arquivo continua porque ainda há:

- **`.pill` montado em tempo de execução** (34 lugares, classe vinda de variável). Converter exige trocar a lógica que escolhe a cor, o que é melhor fazer tela a tela, com teste.
- **`.card` nas janelas próprias do Instituto e da Entrada por compra**: elas têm CSS próprio (`#g2i-mod .card`, `#g2c-mod .card`).
- **Classes estruturais antigas** (`.row`, `.kpi`, `.st`, `.tabs`, `.mods`/`.mod`, `.g2` etc.) usadas em telas antigas e em módulos `app_v39_*`. Todas já estão no visual Ink + Coral via tokens.

**Plano:** converter essas classes por módulo, nos próximos PRs que mexerem em cada tela. O `legacy.css` sai quando a varredura (`prune.py`, que fica no scratchpad) não encontrar mais uso.

## Pendências para o Diogo

1. **Branch × `main`: resolvido.** A `main` foi trazida para este branch em três merges locais.
   - **1º merge (`8f75bd3`):** 10 commits (LV_VISITA_1, PERFIS_FIM_A, INST_PERM_1).
     - `app.js`: dica do profissional do INST-PERM-1 mantida, com badge do kit.
     - `index.html`: versões combinadas, com `app_v39_lv_visita.js`.
     - Módulo novo `app_v39_lv_visita.js` convertido para o kit.
   - **2º merge:** PR #88 (PERFIS_FIM_B).
     - **Usuários:** a tela "Níveis e perfis" e o "+ Novo perfil" saíram, como na `main`; o item "Perfis" saiu do menu de Usuários. A liberação mostra o pedido do cadastro só como informação, e "Líder de GC" vem só do vínculo com o GC.
     - **Ministérios:** o quadro "Perfis padrão" saiu.
     - Tudo isso segue a lógica da `main`, com as classes do kit.
     - Versões: `USUARIOS-28.DS-9`, `ACESSO-10.DS-9`, `MIN-15.DS-9`; `VERSAO 2gather-v39-ds9-perfisfimb`.
   - **3º merge:** PRs #89 a #95 (LV-VISITA-2, LV-VISITA-2B, MEMBROS-FOTO-1, MEMBROS-SESSAO-2, PERFIS_FIM_C, LV-DECISAO-1).
     - `app_v39_lv_visita.js`: fiquei com a versão da `main` e converti de novo para o kit (combinar visita, histórico da casa unificado, painel do Lar de Vida).
     - Janelas novas de foto ("Enquadre o rosto" e foto inteira): botões do kit, e o CSS delas foi para o `legacy.css` com tokens.
     - Ministérios: o botão "Perfis" da equipe segue a regra nova da `main`.
     - Versões: `app.js LV-DECISAO-1.DS-9`, `lv_visita LV-DECISAO-1.DS-9`, `MIN-16.DS-9`, `correcao-10.DS-9`, `legacy.css DS-10`; `VERSAO 2gather-v39-ds9-perfisfimc`; build `DS-9.LV-DECISAO-1`.
   - **Auditoria depois dos três merges:** FAIL 0 em tudo, incluindo o histórico da casa do Lar de Vida e as duas janelas de foto; check-tokens APROVADO.
   - **Não regressão:** ações e ids iguais aos da `main`.
   - **Não testado:** a janela "Registrar visita" do Lar de Vida, com dados reais.
2. **Deploy da Edge `auth`** com o e-mail novo (depois do merge).
3. **Push e PR:** dependem da sua autorização.
