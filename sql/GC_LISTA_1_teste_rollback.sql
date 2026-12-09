-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
-- GC_LISTA_1 · TESTE COM ROLLBACK (nada é gravado: termina com raise exception)
-- T1 a troca entrou uma vez; T2 gcId continua igual para todos; T3 líder de GC ativo ganha gcLiderId;
-- T4/T5 gcLiderId só aponta GC ativo que a pessoa lidera; T6 reaplicar não duplica;
-- T7 o reverter tira a chave e o texto volta ao original.
-- ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
begin;
create temp table _gl_antes on commit drop as
  select cp.church_id, cp.person_id, app.v39_person_legacy_base(cp.church_id, cp.person_id) j
    from app.church_people cp;
create temp table _gl_def on commit drop as select pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure) d;
-- GCLISTA1-BODY-START
do $p$
declare d text; v_old text := 'order by m.updated_at desc limit 1), ''''),'; n int;
begin
  d := pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure);
  if position('gcLiderId' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_LISTA_1: trecho do gcId não encontrado em v39_person_legacy_base (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_old || E'\n    ''gcLiderId'', coalesce((select ml.growth_group_id::text from app.growth_group_memberships ml   /* GC_LISTA_1 */\n'
    || E'                       join app.growth_groups gl on gl.id = ml.growth_group_id and gl.church_id = p_church_id and gl.status = ''active''\n'
    || E'                      where ml.person_id = p.id and ml.role_type = ''leader'' and ml.ended_at is null and ml.status = ''active''\n'
    || E'                      order by ml.started_at desc nulls last, ml.updated_at desc limit 1), ''''),');
  execute d;
end $p$;
-- GCLISTA1-BODY-START
do $p$
declare d text; v_old text := 'order by m.updated_at desc limit 1), ''''),'; n int;
begin
  d := pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure);
  if position('gcLiderId' in d) > 0 then return; end if;   -- já aplicado
  n := (length(d) - length(replace(d, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'GC_LISTA_1: trecho do gcId não encontrado em v39_person_legacy_base (achou %). Nada foi alterado.', n; end if;
  d := replace(d, v_old, v_old || E'\n    ''gcLiderId'', coalesce((select ml.growth_group_id::text from app.growth_group_memberships ml   /* GC_LISTA_1 */\n'
    || E'                       join app.growth_groups gl on gl.id = ml.growth_group_id and gl.church_id = p_church_id and gl.status = ''active''\n'
    || E'                      where ml.person_id = p.id and ml.role_type = ''leader'' and ml.ended_at is null and ml.status = ''active''\n'
    || E'                      order by ml.started_at desc nulls last, ml.updated_at desc limit 1), ''''),');
  execute d;
end $p$;
do $t$
declare n int; r text := ''; d text; d0 text; i int; j int;
  v_ini text := E'\n    ''gcLiderId'', coalesce('; v_fim text := 'limit 1), ''''),';
begin
  d := pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure);
  n := (length(d) - length(replace(d, 'gcLiderId', ''))) / length('gcLiderId');
  if n <> 1 then raise exception 'T1/T6 FALHOU: gcLiderId aparece % vez(es)', n; end if; r := r || 'T1 ok; T6 ok; ';
  select count(*) into n from _gl_antes a where coalesce(a.j->>'gcId','') <> coalesce(app.v39_person_legacy_base(a.church_id, a.person_id)->>'gcId','');
  if n <> 0 then raise exception 'T2 FALHOU: % pessoa(s) com gcId diferente', n; end if; r := r || 'T2 ok; ';
  select count(*) into n from app.church_people cp
   where exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                  where m.person_id = cp.person_id and g.church_id = cp.church_id and g.status = 'active'
                    and m.role_type = 'leader' and m.ended_at is null and m.status = 'active')
     and coalesce(app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcLiderId','') = '';
  if n <> 0 then raise exception 'T3 FALHOU: % líder(es) sem gcLiderId', n; end if;
  select count(*) into n from app.church_people cp where coalesce(app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcLiderId','') <> '';
  r := r || 'T3 ok (' || n || ' com gcLiderId); ';
  select count(*) into n from app.church_people cp
   where coalesce(app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcLiderId','') <> ''
     and not exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                      where m.person_id = cp.person_id and g.church_id = cp.church_id and g.status = 'active'
                        and m.role_type = 'leader' and m.ended_at is null and m.status = 'active'
                        and m.growth_group_id::text = app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcLiderId');
  if n <> 0 then raise exception 'T4/T5 FALHOU: % pessoa(s) com gcLiderId que não é GC ativo liderado', n; end if; r := r || 'T4 ok; T5 ok; ';
  select count(*) into n from app.church_people cp join app.churches c on c.id = cp.church_id and c.name = 'Viver Church Matao'
   where cp.status = 'active' and coalesce(app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcId','') = ''
     and coalesce(app.v39_person_legacy_base(cp.church_id, cp.person_id)->>'gcLiderId','') <> '';
  r := r || 'Viver: ' || n || ' líder(es) saem do Sem GC; ';
  -- T7: reverter (mesmo trecho do GC_LISTA_1_reverter.sql)
  i := position(v_ini in d); j := position(v_fim in substr(d, i));
  execute substr(d, 1, i - 1) || substr(d, i + j - 1 + length(v_fim));
  select x.d into d0 from _gl_def x;
  if pg_get_functiondef('app.v39_person_legacy_base(uuid,uuid)'::regprocedure) <> d0 then raise exception 'T7 FALHOU: reverter não voltou ao texto original'; end if;
  r := r || 'T7 ok;';
  raise exception 'TESTE GC_LISTA_1 CONCLUIDO (nada foi gravado): %', r;
end $t$;
