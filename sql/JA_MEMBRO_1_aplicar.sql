-- JA_MEMBRO_1 · APLICAR
-- A checagem "ja cadastrado" de quem so ve os proprios cadastros passa a devolver soGC (a pessoa vai somente no GC).
-- So acrescenta um campo: mesma permissao, mesmos casos e mesmos demais campos. Rode antes o _teste_rollback.
do $t$
declare v_def text;
begin
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure) <> '628a0bfc4c33802ea8db983ed21edacd' then
    raise exception 'JA_MEMBRO_1: a funcao mudou desde a analise (ou ja foi aplicado); refazer o teste';
  end if;
  v_def := replace(pg_get_functiondef('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure), E'\r', '');
  if (length(v_def) - length(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$, ''))) <> length($a$select p.id, p.full_name, p.preferred_name, f.fone
$a$) or (length(v_def) - length(replace(v_def, $a$'mesmoFone', c.fone is not null,$a$, ''))) <> length($a$'mesmoFone', c.fone is not null,$a$) then
    raise exception 'JA_MEMBRO_1: trecho esperado nao encontrado exatamente uma vez';
  end if;
  execute replace(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$), $a$'mesmoFone', c.fone is not null,$a$, $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$);
end $t$;
