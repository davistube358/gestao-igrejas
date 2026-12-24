# Módulo Gabinete

Tela única do pastor. Front em `app/app_v39_gabinete.js` (`window.G2_GAB`); banco nos scripts `sql/GAB_*`.

## Abas
| Aba | Quem vê | O que tem |
|---|---|---|
| Visão geral | `pastoral.cabinet.view` | Palavra do pastor, "Precisa de você", "Hoje" e indicadores (mês, trimestre, ano) |
| Agenda | quem atende (`pastoral.care`) ou marca (`pastoral.schedule`) | horários, disponibilidade, marcar, remarcar, atender, anotações, ficha, impressão |
| Calendário | quem vê o Gabinete | camadas Atendimentos, Igreja, Ministérios e Planejamento |

## Permissões e sigilo
- O módulo só aparece depois da virada da igreja (`pastoral_church_state`); o acesso é conferido no banco (`v39_gab_access`).
- Cada pastor vê só a própria agenda (horários e atendimentos).
- Excluir agenda inteira: só o Pastor Presidente (`senior_pastor`) ou o Master. O pastor continua editando, remarcando e cancelando os atendimentos da própria agenda. O nível `senior_pastor` não tem funções próprias: a conta mantém também o perfil Pastor. Vale a marca somada ao nível Pastor (regra do PRES_1); sozinha não vale. Pedido com motivo; a agenda para de aceitar marcações e o pastor não abre outra por cima. O pedido aparece para a Secretaria e o Master na Visão geral e na Agenda. Só se cancela o que ainda não começou. A Secretaria (ou o Master) confirma ou recusa. Ao confirmar, os atendimentos pendentes são cancelados e entram na lista **Reagendar**, com WhatsApp, Remarcar e Resolvido; quem ganha novo horário sai da lista. Nada é apagado.
- Um pastor não marca na agenda de outro. Quem marca e não atende (Secretaria) marca em qualquer agenda. O Master pode ter agenda própria.
- Nome da pessoa atendida: dono da agenda ou quem marca e não atende. Assunto, motivo e anotações: só o dono da agenda, nunca por permissão.
- Anotações são cifradas no banco; leitura e gravação ficam registradas. A impressão também.
- Nada é apagado: cancelar e inativar, com motivo. A anonimização LGPD apaga assunto e anotações e mantém data e situação.

## Calendário
- Só leitura para os atendimentos: o item aparece como "Atendimento", sem nome e sem assunto, e não entra no `.ics` nem no Google Agenda. O toque abre a ficha (ou o dia, para quem não vê o nome).
- Igreja e Ministérios usam a mesma fonte do calendário de Cultos (`G2_CAL_IGREJA`, em `app.js`): o toque abre a mesma tela, com as mesmas permissões. Criar e arrastar eventos continua em Cultos.
- Planejamento entra pela camada comum (`areaDoCalendario`, contexto `gabinete`).

## Banco
- Tabelas: `pastoral_church_state`, `pastoral_agendas`, `pastoral_availability`, `pastoral_appointments`, `pastoral_notes`, `pastoral_note_log`, `pastoral_history`, `pastoral_access_log`.
- Escrita só por RPC `app.v39_gab_*`.
- Lembretes: tarefa `v39-gab-lembretes`, a cada 10 minutos.

## Regras dos indicadores
- Visitantes: regra do Planejamento. Lar de Vida atrasado: regra do Início. GC sem chamada: 10 dias.
- Cadastros pendentes: só para quem pode aprovar. Comparação: mesmos dias do período anterior.

## Próximos passos (fora do módulo por enquanto)
Pedido de horário pela própria pessoa, integração com Google Agenda, rascunho ou publicação programada da Palavra e novos indicadores.
