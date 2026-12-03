-- =====================================================================
-- GC_PERM_1B · APLICAR (rode o teste antes; aborta se já aplicado)
--   Troca app.v39_save_gc_meeting_summary (original guardado em private.gc_perm1b_backup).
-- =====================================================================
begin;
do $a$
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
end
$a$;
commit;
