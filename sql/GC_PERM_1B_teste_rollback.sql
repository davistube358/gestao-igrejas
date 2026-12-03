-- =====================================================================
-- GC_PERM_1B · TESTE COM ROLLBACK (termina em ERRO de propósito; nada fica gravado)
--   Pregador do encontro (resumo) gravado por quem edita o encontro no horário; dízimo e oferta só com "Dízimos e ofertas".
--   P1 participante grava pregador sem mexer nos valores; P2 fora do horário e sem GC recusados; P3 líder e master gravam valores; P4 grants; P5 reverter volta idêntico.
-- =====================================================================
begin;
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  v_gc uuid := '514462b2-e021-4a3a-a33e-ccc0907e1681';
  v_davi text := '724283c0-dce4-486a-a65b-bc088ed3f076'; v_lider text := '298c61a0-b8ba-4f82-a80c-13bbd7b05f93';
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735'; v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_m uuid; v_mp uuid; v_r text; v_res text := ''; v_s record;
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 80); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, localtime(0), 'Teste GC_PERM_1B', 'planned') returning id into v_m;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, theme, status)
  values (v_ch, v_gc, current_date, (localtime(0) - interval '5 hours 30 minutes')::time, 'Teste GC_PERM_1B fora do horario', 'planned') returning id into v_mp;
  insert into app.growth_group_meeting_summaries (meeting_id, church_id, tithe_amount, host_name) values (v_m, v_ch, 10, 'Antes');

  v_r := pg_temp.g_como(v_davi, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_m, '{"dizimo":"99","anfitriao":"Davi"}'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU P0 (antes, davi deveria ser recusado): %', v_r; end if;

  declare v_def text;
  begin
    if to_regclass('private.gc_perm1b_backup') is not null then
      raise exception 'GC_PERM_1B ABORTADO: ja aplicado (private.gc_perm1b_backup existe)';
    end if;
    if to_regclass('private.gc_perm1_backup') is null then
      raise exception 'GC_PERM_1B ABORTADO: aplique o GC_PERM_1 antes';
    end if;
    create table private.gc_perm1b_backup (fn text primary key, def text not null, saved_at timestamptz not null default now());
    revoke all on private.gc_perm1b_backup from public, anon, authenticated;
    insert into private.gc_perm1b_backup (fn, def) values ('app.v39_save_gc_meeting_summary', pg_get_functiondef('app.v39_save_gc_meeting_summary(uuid, jsonb)'::regprocedure));
  
    /* Pregador (host_name) fica no resumo do encontro: quem edita o encontro no horário grava o pregador;
       dízimo e oferta continuam só com "Dízimos e ofertas" (sem a permissão, os valores gravados ficam como estão). */
    create or replace function app.v39_save_gc_meeting_summary(p_meeting_id uuid, p_payload jsonb)
    returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
    declare v_m app.growth_group_meetings%rowtype; v_row app.growth_group_meeting_summaries%rowtype; v_fin boolean;
    begin
      select * into v_m from app.growth_group_meetings where id = p_meeting_id;
      if not found then perform app.raise_domain_error('GC_MEETING_NOT_FOUND','Encontro nao encontrado'); end if;
      v_fin := private.has_active_profile_in_church(v_m.church_id, array['master','pastor'])
               or private.v39_gc_pode(v_m.growth_group_id, 'gcs.financial.report');
      if not (v_fin or private.v39_gc_pode_encontro(v_m.growth_group_id, p_meeting_id, '{}'::jsonb)) then   /* GC_PERM_1B */
        perform app.raise_domain_error('PERMISSION_DENIED','Sem permissao');
      end if;
      insert into app.growth_group_meeting_summaries as s (meeting_id, church_id, tithe_amount, offering_amount, host_name,
             updated_at, updated_by_user_account_id)
      values (p_meeting_id, v_m.church_id,
              case when v_fin then nullif(replace(p_payload->>'dizimo',',','.'),'')::numeric end,
              case when v_fin then nullif(replace(p_payload->>'oferta',',','.'),'')::numeric end,
              nullif(p_payload->>'anfitriao',''), now(), app.current_user_account_id())
      on conflict (meeting_id) do update set
              tithe_amount = case when v_fin then excluded.tithe_amount else s.tithe_amount end,
              offering_amount = case when v_fin then excluded.offering_amount else s.offering_amount end,
              host_name = excluded.host_name, updated_at = now(), updated_by_user_account_id = excluded.updated_by_user_account_id
      returning * into v_row;
      if not v_fin then v_row.tithe_amount := null; v_row.offering_amount := null; end if;   -- quem não vê valores não recebe valores
      return to_jsonb(v_row);
    exception when invalid_text_representation then
      perform app.raise_domain_error('GC_VALUES_INVALID','Valores invalidos'); return null;
    end $f$;
    revoke all on function app.v39_save_gc_meeting_summary(uuid, jsonb) from public, anon;
    grant execute on function app.v39_save_gc_meeting_summary(uuid, jsonb) to authenticated;
  end;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_m, '{"dizimo":"99","oferta":"7","anfitriao":"Davi"}'));
  if v_r like 'X:%' or (v_r::jsonb->>'tithe_amount') is not null then raise exception 'FALHOU P1 (davi grava pregador e nao recebe valores): %', v_r; end if;
  select * into v_s from app.growth_group_meeting_summaries where meeting_id = v_m;
  if v_s.tithe_amount <> 10 or v_s.offering_amount is not null or v_s.host_name <> 'Davi' then
    raise exception 'FALHOU P1 (valores mexidos ou pregador nao gravado): % % %', v_s.tithe_amount, v_s.offering_amount, v_s.host_name;
  end if;
  v_res := v_res || 'P1 participante grava pregador, valores intactos; ';

  v_r := pg_temp.g_como(v_davi, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_mp, '{"anfitriao":"Davi"}'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU P2 (fora do horario): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_m, '{"anfitriao":"X"}'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU P2 (voluntario sem GC): %', v_r; end if;
  v_res := v_res || 'P2 fora do horario e sem GC recusados; ';

  v_r := pg_temp.g_como(v_lider, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_mp, '{"dizimo":"50","oferta":"5","anfitriao":"Lider"}'));
  if v_r like 'X:%' or (v_r::jsonb->>'tithe_amount')::numeric <> 50 then raise exception 'FALHOU P3 (lider): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_m, '{"dizimo":"12","anfitriao":"Davi"}'));
  if v_r like 'X:%' or (v_r::jsonb->>'tithe_amount')::numeric <> 12 then raise exception 'FALHOU P3 (master): %', v_r; end if;
  v_res := v_res || 'P3 lider e master gravam valores; ';

  if has_function_privilege('anon', 'app.v39_save_gc_meeting_summary(uuid, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'app.v39_save_gc_meeting_summary(uuid, jsonb)', 'execute') then
    raise exception 'FALHOU P4 (grants)';
  end if;
  v_res := v_res || 'P4 grants; ';

  declare v_def text;
  begin
    select def into v_def from private.gc_perm1b_backup where fn = 'app.v39_save_gc_meeting_summary';
    if v_def is null then raise exception 'GC_PERM_1B REVERTER ABORTADO: GC_PERM_1B nao esta aplicado'; end if;
    execute v_def;
    alter table private.gc_perm1b_backup rename to gc_perm1b_backup_revertido;
  end;
  v_r := pg_temp.g_como(v_davi, format('select app.v39_save_gc_meeting_summary(%L::uuid, %L::jsonb)::text', v_m, '{"anfitriao":"Davi"}'));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU P5 (reverter): %', v_r; end if;
  if pg_get_functiondef('app.v39_save_gc_meeting_summary(uuid, jsonb)'::regprocedure) <> (select def from private.gc_perm1b_backup_revertido) then
    raise exception 'FALHOU P5 (funcao nao voltou identica)';
  end if;
  v_res := v_res || 'P5 reverter volta identico';

  raise exception 'TESTE GC_PERM_1B CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
rollback;
