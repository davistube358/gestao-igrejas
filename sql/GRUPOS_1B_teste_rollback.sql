-- GRUPOS_1B_teste_rollback: nível Membro (NIVEL_MEMBRO_1, só de quem não tem usuário) entra na escolha dos grupos de envio por nível.
-- T1 Membro na lista (depois de Voluntário, antes de Sem nível); T2 grupo pelo nível Membro conta quem tem o nível; T3 o reverter volta a função.
-- Resultado esperado: ERROR: P0001: TESTE GRUPOS_1B CONCLUIDO (nada foi gravado): T1 T2 T3  (Membro: N)
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_antes text; v_depois text; v_n integer; v_res text := ''; v_j jsonb;
begin
  if to_regprocedure('private.msg_niveis(uuid)') is null then raise exception 'TESTE GRUPOS_1B: falta o GRUPOS_1'; end if;
  v_antes := md5(replace(pg_get_functiondef('private.msg_niveis(uuid)'::regprocedure), chr(13), ''));
  execute $corpo$
create or replace function private.msg_niveis(p_church_id uuid) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', x.code, 'nome', x.nome) order by x.ord desc, x.nome), '[]'::jsonb)
    from (select ap.code, ap.name nome, case when ap.code = 'master' then 99 else ap.level_order end ord
            from app.access_profiles ap where ap.code = 'master' or ap.code in (select distinct lm.level_code from app.level_modules lm)
          union all select 'member', 'Membro', 0
          union all select '_sem', 'Sem nível', -1) x
$f$;
  $corpo$;
  v_j := private.msg_niveis(v_ch);
  if (select string_agg(x ->> 'codigo', ',') from jsonb_array_elements(v_j) x) not like '%volunteer_level,member,_sem' then raise exception 'T1 ordem: %', v_j; end if;
  v_res := v_res || 'T1 ';
  select count(*) into v_n from app.church_people cp join app.people p on p.id = cp.person_id
   where cp.church_id = v_ch and cp.ended_at is null and p.status = 'active' and p.anonymized_at is null and cp.status not in ('closed','transferred','inactive','visiting')
     and coalesce(private.v39_nivel_usuario(v_ch, cp.person_id), cp.level_code, '_sem') = 'member';
  if v_n = 0 then raise exception 'T2: ninguém com nível Membro'; end if;
  if (select count(*) from private.msg_group_spec_people(v_ch, 'niveis', array['member'], false, null)) <> v_n then raise exception 'T2 contagem'; end if;
  if (select o_kind from private.msg_group_spec(v_ch, '{"tipo":"niveis","niveis":["member"]}'::jsonb)) <> 'niveis' then raise exception 'T2 aceita'; end if;
  v_res := v_res || 'T2 ';
  execute $rev$
create or replace function private.msg_niveis(p_church_id uuid) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', x.code, 'nome', x.nome) order by x.ord desc, x.nome), '[]'::jsonb)
    from (select ap.code, ap.name nome, case when ap.code = 'master' then 99 else ap.level_order end ord
            from app.access_profiles ap where ap.code = 'master' or ap.code in (select distinct lm.level_code from app.level_modules lm)
          union all select '_sem', 'Sem nível', -1) x
$f$;
  $rev$;
  v_depois := md5(replace(pg_get_functiondef('private.msg_niveis(uuid)'::regprocedure), chr(13), ''));
  if v_depois <> v_antes then raise exception 'T3: função diferente depois do reverter'; end if;
  v_res := v_res || 'T3 ';
  raise exception 'TESTE GRUPOS_1B CONCLUIDO (nada foi gravado): % (Membro: %)', v_res, v_n;
end $t$;
