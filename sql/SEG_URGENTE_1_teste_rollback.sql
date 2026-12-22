-- Teste SEG_URGENTE_1: tudo desfeito pelo raise no final.
do $t$
declare r record; v_vol uuid; v_out text := ''; j jsonb; n int; v_perdem int; v_ch uuid;
begin
  execute $ap$
create or replace function private.v39_pessoas_ver_base(p_church_id uuid) returns boolean
 language sql stable security definer set search_path = pg_catalog, app as $f$
  -- SEG_URGENTE_1: a base inteira de pessoas exige um perfil com people.view que nao seja so o de Voluntario
  select exists (
    select 1 from app.church_user_access cua
      join app.user_profile_assignments upa on upa.church_user_access_id = cua.id
      join app.access_profiles ap on ap.id = upa.profile_id
      join app.profile_permissions pp on pp.profile_id = ap.id
      join app.permissions pe on pe.id = pp.permission_id
     where cua.user_account_id = app.current_user_account_id() and cua.church_id = p_church_id and cua.status = 'active'
       and ap.is_active and ap.code <> 'volunteer' and pe.code = 'people.view'
       and (upa.valid_from is null or upa.valid_from <= now()) and (upa.valid_until is null or upa.valid_until > now()))
$f$;
revoke all on function private.v39_pessoas_ver_base(uuid) from public;

  $ap$;
  execute $ap$
do $p$
declare r record; v text;
begin
  for r in select p.oid, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'app' and p.proname in ('list_people', 'search_people') loop
    v := pg_get_functiondef(r.oid);
    if (length(v) - length(replace(v, 'app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)', ''))) <> length('app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)') then
      raise exception 'SEG_URGENTE_1: trecho nao encontrado (ou repetido) em %', r.proname;
    end if;
    execute replace(v, 'app.has_permission(''people.view'', p_church_id, ''church'', p_church_id)', '(app.has_permission(''people.view'', p_church_id, ''church'', p_church_id) and private.v39_pessoas_ver_base(p_church_id))');
  end loop;
end
$p$;

  $ap$;
  revoke execute on function app.v39_queue_outbound_messages(uuid, text, text, text, jsonb, text, uuid) from public, anon, authenticated;
  revoke execute on function app.v39_mark_outbound_batch(uuid, uuid, text, text, text) from public, anon, authenticated;

  -- usuario discipulo+voluntario da maior igreja
  select ua.auth_user_id au, c.church_id ch, c.id cua into r
    from app.user_accounts ua
    join app.church_user_access c on c.user_account_id = ua.id and c.status = 'active'
    join app.user_profile_assignments u on u.church_user_access_id = c.id and (u.valid_until is null or u.valid_until > now())
    join app.access_profiles p on p.id = u.profile_id
   where ua.status = 'active'
   group by 1, 2, 3 having bool_and(p.code in ('volunteer', 'disciple')) and bool_or(p.code = 'disciple')
   order by (select count(*) from app.church_people cp where cp.church_id = c.church_id) desc limit 1;
  if r.au is null then raise exception 'sem usuario de teste'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', r.au, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', r.au::text, true);

  -- T1: discipulo continua vendo
  j := app.list_people(p_church_id => r.ch, p_limit => 200);
  select count(*) into n from app.search_people(r.ch, 'a', 100);
  if jsonb_array_length(j->'items') = 0 or n = 0 then raise exception 'T1 FALHOU'; end if; v_out := v_out || 'T1 ';

  -- T2: usuario logado nao enfileira nem marca e-mail
  set local role authenticated;
  begin
    perform app.v39_queue_outbound_messages(r.ch, 'email', 'x', 'x', '[{"address":"t@example.invalid"}]'::jsonb, 'teste', null);
    raise exception 'T2 FALHOU';
  exception when insufficient_privilege then v_out := v_out || 'T2 '; end;
  begin
    perform app.v39_mark_outbound_batch(r.ch, gen_random_uuid(), 'sent', null, null);
    raise exception 'T3 FALHOU';
  exception when insufficient_privilege then v_out := v_out || 'T3 '; end;
  reset role;

  -- T4: o mesmo usuario, so como Voluntario, nao ve a base
  select id into v_vol from app.access_profiles where code = 'volunteer' limit 1;
  update app.user_profile_assignments set valid_until = greatest(now() - interval '1 second', valid_from)
   where church_user_access_id = r.cua and profile_id <> v_vol;
  begin j := app.list_people(p_church_id => r.ch); raise exception 'T4 FALHOU';
  exception when others then if sqlerrm <> 'PERMISSION_DENIED' then raise; end if; v_out := v_out || 'T4 '; end;
  begin perform 1 from app.search_people(r.ch, 'a', 10); raise exception 'T5 FALHOU';
  exception when others then if sqlerrm <> 'PERMISSION_DENIED' then raise; end if; v_out := v_out || 'T5 '; end;
  -- T6: a checagem de duplicado do cadastro continua funcionando para ele
  set local role authenticated;
  perform app.v39_checar_pessoa_cadastro(p_church_id => r.ch, p_nome => 'Teste Sem Ninguem', p_fone => '11999990000', p_nasc => null);
  reset role; v_out := v_out || 'T6 ';

  select count(*) into v_perdem from (
    select c.id from app.church_user_access c
      join app.user_profile_assignments u on u.church_user_access_id = c.id and (u.valid_until is null or u.valid_until > now())
      join app.access_profiles p on p.id = u.profile_id
     where c.status = 'active' and c.id <> r.cua
     group by c.id
    having bool_or(p.code = 'volunteer') and not bool_or(p.code <> 'volunteer' and exists (
      select 1 from app.profile_permissions pp join app.permissions pe on pe.id = pp.permission_id where pp.profile_id = p.id and pe.code = 'people.view'))) x;

  raise exception 'TESTE SEG_URGENTE_1 CONCLUIDO (nada foi gravado): % | acessos so-voluntario que perdem a base hoje: % | e-mails na fila por origem: %', v_out, v_perdem,
    (select coalesce(string_agg(coalesce(source_type, '-') || '=' || q, ', '), '-') from (select source_type, count(*) q from app.outbound_messages group by 1) z);
end
$t$;
