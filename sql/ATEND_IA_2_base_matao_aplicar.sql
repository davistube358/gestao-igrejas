-- ATEND_IA_2 · base inicial da Viver Church Matão: entra como SUGESTÃO (origem 'inicial'), não como informação ativa.
-- A IA só usa depois que alguém com Gestor do Atendimento aceitar cada item em Informações para a IA › Sugestões.
-- Itens com "(preencher ...)" não podem ser aceitos sem completar a resposta (o banco recusa: ANSWER_INCOMPLETE).
-- Fontes: churches.legal_address, church_settings worship.fixed_services, churches.president_name, ministries ativos (13/12/2026).
insert into app.atend_knowledge_suggestions (church_id, source, topic, question, answer, note)
select '51ee3c29-8b22-4492-a2ee-b3d7969f5426'::uuid, 'inicial', x.tema, x.pergunta, x.resposta, x.nota
  from (values
  ('Cultos', 'Quais são os horários dos cultos?',
   'Nossos cultos são aos domingos, às 10h e às 19h, e às quartas-feiras, às 20h. Será uma alegria receber você!',
   'Do cadastro de cultos fixos (Configurações).'),
  ('Endereço', 'Onde fica a igreja? Qual o endereço?',
   'A Viver Church Matão fica na Rua Rui Barbosa, 1511, Vila Santa Cruz, Matão/SP (CEP 15990-330).',
   'Do endereço cadastrado da igreja.'),
  ('Visitante', 'Nunca fui à igreja. Posso ir mesmo sem conhecer ninguém?',
   'Pode sim, você é muito bem-vindo! É só chegar alguns minutos antes do culto. (preencher: quem recebe o visitante na porta, se há café ou momento de boas-vindas)',
   '[CONFIRMAR] como é a recepção de quem vem pela primeira vez.'),
  ('Visitante', 'Precisa ir com roupa social?',
   '(preencher: por exemplo, "Não, venha do jeito que você se sentir bem.")',
   '[CONFIRMAR] orientação sobre roupa.'),
  ('Visitante', 'Quanto tempo dura o culto?',
   '(preencher: duração média de cada culto)',
   '[CONFIRMAR] duração.'),
  ('Kids', 'Tem lugar para as crianças durante o culto?',
   'Sim! O Kids funciona durante os cultos, na sala Kids, com uma equipe cuidando das crianças. (preencher: idades atendidas e em quais cultos funciona)',
   '[CONFIRMAR] idades e cultos. Pela agenda, o Kids aparece nos cultos de domingo à noite e de quarta.'),
  ('GC', 'O que é GC? Como faço para participar de um?',
   'O GC é um grupo que se reúne durante a semana nas casas, para conversar sobre a Palavra, orar e fazer amizades. Me diga o seu bairro que a equipe indica o GC mais perto de você.',
   'A IA passa para a equipe quem quiser entrar num GC.'),
  ('Ministérios', 'Quero servir na igreja. Como faço?',
   'Que bom! Hoje temos as equipes de Música, Mídia, Kids, Coffee e Voluntários. Me conta onde você gostaria de servir que alguém da equipe fala com você.',
   'Lista dos ministérios ativos no 2Gather.'),
  ('Coffee', 'Tem café na igreja?',
   'Temos o Coffee, que funciona nos dias de culto. (preencher: se abre antes e/ou depois do culto)',
   '[CONFIRMAR] horário do Coffee.'),
  ('Pastor', 'Quem é o pastor da igreja?',
   'O pastor da Viver Church Matão é o Pr. Rafael Ferreira.',
   '[CONFIRMAR] como ele prefere ser chamado (Pr. Rafael?). Do responsável cadastrado da igreja.'),
  ('Pastor', 'Quero conversar com o pastor. Como faço?',
   'Claro! Vou passar seu pedido para a equipe pastoral, que fala com você por aqui para combinar o melhor horário.',
   'A IA chama a equipe nesse caso.'),
  ('Oração', 'Vocês podem orar por mim?',
   'Com certeza. Me conta o seu pedido que eu registro para a equipe pastoral orar por você.',
   'A IA registra o pedido como privado e passa para a equipe.'),
  ('Batismo', 'Como faço para me batizar?',
   '(preencher: se há curso ou encontro de preparação, quando é o próximo batismo e com quem falar)',
   '[CONFIRMAR] processo de batismo.'),
  ('Membro', 'Como faço para ser membro da igreja?',
   '(preencher: passos para se tornar membro)',
   '[CONFIRMAR] processo de membresia.'),
  ('Contribuição', 'Como posso contribuir com dízimo ou oferta? Tem PIX?',
   '(preencher: chave PIX oficial da igreja em nome da Comunidade Evangélica Viver Church e outras formas de contribuir)',
   '[CONFIRMAR] chave PIX oficial. Nunca usar chave que não seja da igreja.'),
  ('Online', 'Os cultos são transmitidos pela internet?',
   '(preencher: onde assistir — Instagram, YouTube — ou dizer que não há transmissão)',
   '[CONFIRMAR] transmissão e redes sociais.'),
  ('Estacionamento', 'Tem estacionamento?',
   '(preencher: se há estacionamento ou onde parar perto da igreja)',
   '[CONFIRMAR] estacionamento.'),
  ('Casamento', 'A igreja realiza casamentos? Como funciona?',
   '(preencher: se realiza, pré-requisitos e com quem falar)',
   '[CONFIRMAR] casamentos.'),
  ('Kids', 'Como faço a apresentação do meu filho?',
   '(preencher: como funciona a apresentação de crianças e com quem falar)',
   '[CONFIRMAR] apresentação de crianças.')
  ) as x(tema, pergunta, resposta, nota)
 where not exists (select 1 from app.atend_knowledge_suggestions g
                    where g.church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426' and g.source = 'inicial' and g.question = x.pergunta);

select count(*) as sugestoes_iniciais from app.atend_knowledge_suggestions
 where church_id = '51ee3c29-8b22-4492-a2ee-b3d7969f5426' and source = 'inicial';
