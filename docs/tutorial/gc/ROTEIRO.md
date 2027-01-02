# Roteiro do tutorial do GC (vídeos separados por público)

Tutorial explicativo, didático e prático. Telas capturadas na prévia local (`previa.py`, `capturar.mjs`); o texto de cada passo está em `roteiro.mjs`.
Narração e vídeo ainda não foram gerados.

## Como cada capítulo é ensinado

1. **Quando usar:** a situação real ("chegou um visitante no GC").
2. **Passo a passo:** um toque por vez, com o botão destacado na tela.
3. **Como saber que deu certo:** o que aparece no fim.
4. **Se não der:** o aviso mais comum e o que fazer.

Cada vídeo é curto, começa dizendo para quem é e termina com um resumo do que a pessoa já sabe fazer.

## Vídeos do LÍDER

### L1. Preparar o GC (feito uma vez)
| Cap. | Quando usar | Passos principais |
|---|---|---|
| 1. Conheça sua tela | primeiro acesso | Início do GC, barra de baixo (Início, Agenda, Pessoas, Menu), sino dos Avisos |
| 2. Como o GC nasce | antes de começar | pastor ou supervisor cria (dados, endereço, mapa, setor) e define o líder; mostrado rápido |
| 3. Conferir os dados | endereço, dia ou horário mudou | Configurações → Editar dados do GC |
| 4. Sua equipe | discípulo vai ajudar | Solicitar acesso; Acesso da equipe; tabela "quem pode o quê" |
| 5. Cadastrar quem participa | montar a lista | Pessoas → +; o que fazer se a pessoa já existe |
| 6. Encontro e escala | antes de cada encontro | Agenda → + Novo encontro; funções da escala; como o aviso sai |

### L2. O dia do encontro (toda semana)
| Cap. | Quando usar | Passos principais |
|---|---|---|
| 7. Abrir o encontro | chegou o dia | Início → Abrir encontro |
| 8. Chamada | durante o encontro | P, F, J; Salvar chamada; sem internet; datas passadas |
| 9. Visitantes | chegou alguém novo | adicionar quem já está na base ou cadastrar; boas-vindas |
| 10. Encerrar | acabou | valores, Encerrar, trava em 48h, reabrir (supervisor do setor, pastor, Pastor Presidente ou Master) |
| 11. Evento do GC | evangelismo, confraternização | + Novo evento; visitantes; sem chamada |

### L3. Depois do encontro (cuidar das pessoas)
| Cap. | Quando usar | Passos principais |
|---|---|---|
| 12. Quem faltou | 2 faltas seguidas | Quem precisa de contato; Enviar; Justificou ou Voltou |
| 13. Ponte para o Lar de Vida | 21 dias sem voltar, ou visitante aceita visita | o que acontece e onde olhar; segue no tutorial do Lar de Vida |
| 14. Dados em dia | mudou algo | conferir a ficha e a situação (quem não cadastrou a pessoa só consulta), aniversários |
| 15. Acompanhar o GC | uma vez por mês | indicadores, histórico, exportar pessoas |

## Vídeos do DISCÍPULO ou VOLUNTÁRIO do GC

### D1. Usar o app no GC
| Cap. | Quando usar | Passos principais |
|---|---|---|
| 1. Entrar | primeiro acesso | Solicitar acesso, escolher o GC, aprovação |
| 2. Sua tela | ao abrir o app | Início do discípulo, Sua escala, Minhas casas |
| 3. Sua escala | vai servir | ver função e data; imprevisto avisa o líder (não há confirmar no app) |
| 4. Consultar | dia a dia | Agenda, Pessoas, ficha, Avisos, Mural, Configurações |

### D2. No dia do encontro
| Cap. | Quando usar | Passos principais |
|---|---|---|
| 5. Chamada | o líder pediu ajuda | de 1h antes a 2h depois; P, F, J; salvar |
| 6. Visitantes | chegou alguém novo | cadastrar no GC; visitante do culto é pelo botão Cultos |
| 7. Encontro e escala | ajustar o tema ou a escala | só no horário do encontro |
| 8. Quem faltou | ajudar a cuidar | contatar e registrar |
| 9. Sua casa no Lar de Vida | recebeu uma visita para fazer | onde aparece; segue no tutorial do Lar de Vida |

## Além dos vídeos

- **Vídeo completo:** os cinco em sequência.
- **PDF:** uma versão do líder e uma do discípulo.
- **Ajuda** (`app/ajuda/gc/`): escolhe o público e pesquisa pela dúvida.
- **Problemas comuns:** a lista abaixo, separada por público.

## Problemas comuns

**Líder**

| O que aparece | O que fazer |
|---|---|
| "… já está no GC …" | um GC por pessoa: pedir ao supervisor para retirar do outro |
| "Já existe um encontro deste GC nesta data." | abrir o que existe |
| Encontro encerrado há mais de 48h (travado) | pedir ao supervisor do setor ou ao pastor para reabrir, com motivo |
| Sumiu o botão de WhatsApp | envio automático ligado: a mensagem sai sozinha |
| Não acho o discípulo em Editar GC | conferir acesso ativo, outro GC e tipo do GC |

**Discípulo ou voluntário**

| O que aparece | O que fazer |
|---|---|
| "Só o líder abre encontro novo." | pedir ao líder |
| "Você pode editar este encontro só no horário dele" | fazer no horário ou pedir ao líder |
| "Visitante novo do GC só no horário do encontro…" | cadastrar pela chamada ou por um evento do GC |
| Não vejo o GC | falta acesso ou liberação: falar com o líder |

## Lar de Vida (tutorial seguinte)

Mesma divisão: **líder** (liberar, distribuir, decidir) e **quem visita** (combinar, visitar, registrar).
O tutorial do GC vai até a pessoa passar para o Lar de Vida; o do Lar de Vida começa nesse ponto.

## Antes de capturar

1. Textos já publicados: chamada até 2h depois (PR #398) e trava de 48h com reabertura pelo pastor e supervisor (PR #402, `gctrava48`).
2. Testar "pedir transferência" de pessoa duplicada e "Editar dados do GC" para quem não é o líder principal.
3. Conferir na tela o que o discípulo vê em Pessoas, Configurações e encerramento.
4. A prévia simula os envios da Viver: lembrete de escala e boas-vindas automáticos, aniversário agendado, falta manual.

## Fio da história

Os tópicos são ligados por uma semana no GC Esperança (líder Rafael, discípulo Daniel). O texto de cada ligação está no campo `ponte` de `roteiro.mjs` e abre o tópico no PDF, no vídeo e na Ajuda.
