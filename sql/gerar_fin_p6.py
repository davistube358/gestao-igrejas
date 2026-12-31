# Gera FIN_P6_aplicar / _reverter / _teste_rollback a partir dos .tpl. Rode: python3 sql/gerar_fin_p6.py
import io, os
os.chdir(os.path.dirname(os.path.abspath(__file__)))
def ler(n): return io.open(n, encoding='utf-8').read()
def gravar(n, t): io.open(n, 'w', encoding='utf-8', newline='\n').write(t)
CAB = '-- Gerado por sql/gerar_fin_p6.py. Não editar à mão.\n'
FNS = ["app.v39_fin_income_correction_decide(uuid,uuid,text,text)", "app.v39_fin_recurrence_generate(uuid,uuid)",
       "app.v39_fin_expense_pay(uuid,uuid,jsonb)", "private.v39_fin_check_date(uuid,date)"]
LISTA = ', '.join("'%s'" % f for f in FNS)
backup = ("create table if not exists app.v39_fin_p6_backup (fn text primary key, def text not null, created_at timestamptz not null default now());\n"
          "alter table app.v39_fin_p6_backup enable row level security;\n"
          "revoke all on app.v39_fin_p6_backup from public, anon, authenticated;\n"
          "insert into app.v39_fin_p6_backup (fn, def)\nselect x, pg_get_functiondef(x::regprocedure) from unnest(array[%s]) x\non conflict (fn) do nothing;\n" % LISTA)
restaurar = "for r in select def from app.v39_fin_p6_backup loop execute r.def; end loop;\n"
corpo = ler('FIN_P6_corpo.sql.tpl')
gravar('FIN_P6_aplicar.sql', CAB + 'begin;\n' + backup + 'do $wrap$\nbegin\n' + corpo + 'end $wrap$;\ncommit;\n')
gravar('FIN_P6_reverter.sql', CAB + '-- Volta as 4 funções ao corpo guardado antes do FIN_P6. Vínculos de convênio já migrados permanecem.\nbegin;\ndo $wrap$\ndeclare r record;\nbegin\n' + restaurar + 'end $wrap$;\ncommit;\n')
casos = ler('FIN_P6_casos.sql.tpl')
casos = casos.replace('--@APLICAR\n', "execute $b$\n" + backup.replace(';\n', ';\n$b$;\nexecute $b$\n', 3) + "$b$;\n" + corpo, 1)
casos = casos.replace('--@REVERTER\n', restaurar, 1)
gravar('FIN_P6_teste_rollback.sql', CAB + '-- Um único comando que termina sempre em erro: nada é gravado.\ndo $wrap$\n' + casos + '$wrap$;\n')
print('ok')
