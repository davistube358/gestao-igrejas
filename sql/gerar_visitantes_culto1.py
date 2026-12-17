"""Gera sql/VISITANTES_CULTO_1_teste_rollback.sql a partir do aplicar, do reverter e do modelo."""
import pathlib
d = pathlib.Path(__file__).parent
t = (d / 'VISITANTES_CULTO_1_casos.sql.tpl').read_text(encoding='utf-8')
a = (d / 'VISITANTES_CULTO_1_aplicar.sql').read_text(encoding='utf-8')
rv = (d / 'VISITANTES_CULTO_1_reverter.sql').read_text(encoding='utf-8')
(d / 'VISITANTES_CULTO_1_teste_rollback.sql').write_text(t.replace('__APLICAR__', a).replace('__REVERTER__', rv), encoding='utf-8')
