-- JA_MEMBRO_1 · REVERTER (tira o campo soGC da checagem)
do $t$
declare v_def text;
begin
  v_def := replace(pg_get_functiondef('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure), E'\r', '');
  if (length(v_def) - length(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$, ''))) <> length($a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$) or (length(v_def) - length(replace(v_def, $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$, ''))) <> length($a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$) then
    raise exception 'JA_MEMBRO_1: trecho esperado nao encontrado exatamente uma vez';
  end if;
  execute replace(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$), $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$, $a$'mesmoFone', c.fone is not null,$a$);
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure) <> '628a0bfc4c33802ea8db983ed21edacd' then raise exception 'JA_MEMBRO_1: reversao nao voltou ao corpo original'; end if;
end $t$;
