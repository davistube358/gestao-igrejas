import re
a = open('MIN_ESC_1_aplicar.sql', encoding='utf-8').read()
body = a.split('-- MINESC1-BODY-BEGIN', 1)[1].split('-- MINESC1-BODY-END', 1)[0]
head = """-- =====================================================================
-- MIN_ESC_1 · TESTE COM ROLLBACK (nada é gravado)
-- Esperado: "TESTE MIN_ESC_1 CONCLUIDO (nada foi gravado): T1 ok; ... T10 ok"
--   T1 membro marca dia; outro membro não vê   T2 só o líder vê a equipe   T3 de fora e dia passado recusados
--   T4 líder escala (função) / fora da equipe / Kids / membro comum   T5 conflito com a escala avisa o líder; voluntário não vê o alerta
--   T6 confirmar / recusar com motivo / só o próprio   T7 resumo   T8 retirar avisa e preserva   T9 sair da equipe   T10 desmarcar preserva
-- Gerado por montar_min_esc1_teste.py (corpo de MIN_ESC_1_aplicar.sql + cauda MIN_ESC_1_teste_cauda.tpl)
-- =====================================================================
do $t$
declare
  v_ch uuid; v_au_l uuid := gen_random_uuid(); v_au_a uuid := gen_random_uuid(); v_au_b uuid := gen_random_uuid(); v_au_c uuid := gen_random_uuid();
  v_p_l uuid; v_p_a uuid; v_p_b uuid; v_p_c uuid; v_ua uuid; v_min uuid; v_kids uuid; v_fn uuid; v_ev uuid; v_dia date;
  v_staff_a uuid; v_staff_b uuid; v_txt text; r jsonb; v_res text := '';
begin
"""
tail = open('MIN_ESC_1_teste_cauda.tpl', encoding='utf-8').read()
open('MIN_ESC_1_teste_rollback.sql', 'w', encoding='utf-8').write(head + body + tail)
print(len(head + body + tail))
