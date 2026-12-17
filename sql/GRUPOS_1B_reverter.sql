-- GRUPOS_1B_reverter: tira o nível Membro da escolha dos grupos (conferido no T3 do teste).
-- Grupo já salvo com o nível Membro continua gravado, mas não pode ser salvo de novo com ele.
begin;
create or replace function private.msg_niveis(p_church_id uuid) returns jsonb
 language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', x.code, 'nome', x.nome) order by x.ord desc, x.nome), '[]'::jsonb)
    from (select ap.code, ap.name nome, case when ap.code = 'master' then 99 else ap.level_order end ord
            from app.access_profiles ap where ap.code = 'master' or ap.code in (select distinct lm.level_code from app.level_modules lm)
          union all select '_sem', 'Sem nível', -1) x
$f$;
commit;
