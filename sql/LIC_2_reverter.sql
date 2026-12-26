-- LIC_2: trava por licença (permissões + gravação). Não cobre a Edge (chave de serviço).
-- REVERSÃO: devolve as funções e tira os gatilhos.
begin;
set local lock_timeout = '5s';
do $p$
declare r record; v_oid oid; v_def text;
begin
  for r in select * from (values ('app.has_permission','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */ v_access_id := app.current_church_user_access_id(p_church_id);','v_access_id := app.current_church_user_access_id(p_church_id);'),('private.v39_pode_conta','if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */
      -- 1) master','-- 1) master'),('private.v39_min_pode','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if; if not private.v39_lic_codigo(p_church_id, p_permission_code) then return false; end if; /* LIC_2 */','if not coalesce(app.v39_has_church_access(p_church_id), false) then return false; end if;'),('private.v39_fin_has','select /* LIC_2 */ private.v39_lic_codigo(p_church_id, p_code) and case when exists','select case when exists'),('app.v39_my_module_access','''doPerfil'', m.do_perfil and private.v39_lic_mod_ok(p_church_id, m.module_code), ''excecao'', case when private.v39_lic_mod_ok(p_church_id, m.module_code) then m.excecao end, ''doMinisterio'', m.do_min and private.v39_lic_mod_ok(p_church_id, m.module_code) /* LIC_2 */','''doPerfil'', m.do_perfil, ''excecao'', m.excecao, ''doMinisterio'', m.do_min')) v(f, de, para) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = r.f;
    v_def := pg_get_functiondef(v_oid);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'LIC_2: trecho nao encontrado em %', r.f; end if;
    execute replace(v_def, r.de, r.para);
  end loop;
  for r in select c.relname t from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'app' and g.tgname = 'zz_v39_lic' loop
    execute format('drop trigger zz_v39_lic on app.%I', r.t);
  end loop;
end $p$;
drop function private.v39_lic_trava(), private.v39_lic_codigo(uuid, text), private.v39_lic_mod_ok(uuid, text);
commit;
