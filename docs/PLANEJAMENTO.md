# Planejamento Estratégico — contratos (PLAN_1)

**Módulo próprio** (`app.sp_*`, só RPC). A Agenda **não muda**: os compromissos ficam em `app.sp_events`
e entram nos calendários como mais uma camada (`app.v39_sp_calendar`). Um evento = uma linha, sem cópias;
alterar ou cancelar reflete em todos os calendários. Nenhuma tabela, política ou função existente é alterada.

**Hierarquia (PLAN_5):** plano → objetivo; cada ciclo tem estratégias, e cada estratégia atende um objetivo, com metas,
ações da liderança e um pedido aos grupos. Cada GC tem o **combinado** (`sp_group_agreements`), ações próprias
(`sp_actions.group_id`) e o registro por encontro (`sp_group_checkins`). Ciclo em rascunho só aparece para quem gerencia.
Telas novas leem `app.v39_sp_ciclo` e gravam por `app.v39_sp_ciclo_save`; `v39_sp_plan` segue alimentando as demais abas.
Estratégia sem área vale para todos os GCs (ações do grupo); o formulário completo do líder continua exigindo área que cubra.
SQL: `sql/PLAN_5_*` (gerados por `PLAN_5_gerar.py`). Aplicar junto com o front PLAN-5.
**Áreas** (`app.sp_areas`): igreja, setor, ministério ou GC, ligadas a estratégia, ação ou evento.

**Quem faz o quê** (validado no banco):
- `planning.manage` (Pastor e Master por padrão; Master liga para outros níveis): define tudo, publica e encerra.
- `planning.view`: consulta o plano inteiro publicado.
- Líder (ministério, GC, supervisor/pastor de setor), pelo vínculo: cria ações e compromissos nas suas áreas,
  dentro de estratégia que cubra a área. Não altera objetivo, meta nem estratégia.
- Responsável e participantes da ação: enviam devolutiva. Aprova quem gerencia ou o líder do setor do GC.

**Visibilidade do compromisso** (combinável): toda a igreja; integrantes das áreas; só a liderança das áreas;
pessoas escolhidas. Nada marcado = restrito (quem gerencia e quem criou). Participação (obrigatória, opcional,
informativa) não muda a visibilidade. Rascunho só aparece para quem gerencia.

**Indicadores** (fonte → fórmula):
| Fonte | Fórmula |
|---|---|
| `active_members` | pessoas com vínculo active/integrated/member válido no fim do período |
| `net_growth` | entradas (started_at no período) − saídas (inativo/transferido com ended_at no período); cadastro excluído não conta |
| `unique_visitors` | igreja: mesma regra de visitantes de culto de Relatórios; recorte GC/setor: visitantes dos encontros |
| `culto_attendance` | soma de `attendance_total` dos cultos/eventos do período |
| `gc_attendance` | presenças (present) nos encontros de GC do período |
| `gc_participation` | pessoas distintas com vínculo ativo em GC no fim do período |
| `leaders_formed` | pessoas que se tornaram líder de GC pela primeira vez no período |
| `manual` | último valor lançado por período (histórico preservado) |

Encerrar ciclo/plano grava um retrato (`closing_snapshot`); meta alterada depois de publicada exige motivo
e fica em `app.sp_history`.

**Revisões mensais (PLAN_4):** uma por mês (`app.sp_checkins`), só com o plano publicado; guarda o retrato dos números
no dia do registro. Ação corretiva é uma ação normal do objetivo, ligada à revisão (`sp_actions.checkin_id`).
**Meta por ministério:** fontes `manual`, `ministry_volunteers`, `culto_attendance` e `unique_visitors` (eventos do ministério).
**Histórico:** `app.v39_sp_history_list` mostra a quem define o plano as 200 alterações mais recentes.

**Reaproveitado:** regra de líder de ministério (`v39_min_role`), de GC (`has_active_gc_membership`) e de supervisor
(`v39_supervises_gc`); grupos do Mensagens; locais cadastrados e a consulta de reservas da Agenda (só avisa na prévia);
opções de lembrete da Agenda.

**Avisos:** sempre prioridade normal (sino e notificação no celular; nunca WhatsApp ou e-mail).

**Fora desta entrega:** reservar o local, convite/RSVP e WhatsApp nos compromissos do planejamento.
