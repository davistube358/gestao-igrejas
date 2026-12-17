-- GRUPOS_1B_aplicar: nível Membro na escolha dos grupos de envio por nível. Rode só depois do GRUPOS_1B_teste_rollback passar.
begin;
create or replace function private.msg_niveis(p_church_id uuid) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', x.code, 'nome', x.nome) order by x.ord desc, x.nome), '[]'::jsonb)
    from (select ap.code, ap.name nome, case when ap.code = 'master' then 99 else ap.level_order end ord
            from app.access_profiles ap where ap.code = 'master' or ap.code in (select distinct lm.level_code from app.level_modules lm)
          union all select 'member', 'Membro', 0
          union all select '_sem', 'Sem nível', -1) x
$f$;
commit;

select exists (select 1 from jsonb_array_elements(private.msg_niveis('51ee3c29-8b22-4492-a2ee-b3d7969f5426')) x where x ->> 'codigo' = 'member') as membro_ok;
