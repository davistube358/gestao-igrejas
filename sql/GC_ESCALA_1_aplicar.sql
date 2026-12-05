-- GC_ESCALA_1 APLICAR: rodar só com aprovação do Diogo.
-- GC_ESCALA_1: o pregador e a escala do encontro do GC passam a ser GRAVADOS e LIDOS no banco.
-- Antes: o app mandava só tema e recados; a escala (louvor, dízimos, dinâmica, recados, pregador, oração final) ficava
-- só no aparelho e sumia na próxima sincronização ("Escala ainda não definida"). A tabela app.growth_group_meeting_assignments
-- já existia (vazia, sem função que gravasse nela).
-- - Nova coluna app.growth_group_meetings.preacher_name: o texto livre do campo "Pregador" (pode ser convidado de fora).
-- - app.v39_gc_escala_salvar: grava a escala de UM encontro. Mesma permissão de editar o encontro (master/pastor da igreja
--   ou private.v39_gc_pode_encontro, regra do GC_PERM_1). Quem sai da escala é CANCELADO com motivo (nada é apagado);
--   quem volta é reativado. Só pessoas da mesma igreja.
-- - app.v39_gc_escalas: lê a escala e o pregador dos encontros de um GC (mesmo critério de ver o GC).
alter table app.growth_group_meetings add column if not exists preacher_name text;
comment on column app.growth_group_meetings.preacher_name is 'GC_ESCALA_1: nome do pregador digitado no app (texto livre; pode ser convidado).';

create or replace function private.v39_gc_funcao_tipo(p_funcao text)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $f$
  select case p_funcao when 'louvor' then 'worship' when 'dizimos' then 'tithes_offerings' when 'dinamica' then 'activity'
                       when 'recados' then 'announcements' when 'pregador' then 'preacher' when 'oracao' then 'final_prayer' end
$f$;

create or replace function app.v39_gc_escala_salvar(p_meeting_id uuid, p_escala jsonb, p_pregador text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_m app.growth_group_meetings%rowtype;
  v_escala jsonb := coalesce(p_escala, '{}'::jsonb);
  k text; v_tipo text; v_pid uuid; n_novos int := 0; n_cancel int := 0;
begin
  if v_actor is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao'); end if;
  select * into v_m from app.growth_group_meetings where id = p_meeting_id;
  if not found or not app.v39_has_church_access(v_m.church_id)
     or not (private.can_view_growth_group(v_m.growth_group_id) or private.v39_gc_pode(v_m.growth_group_id, 'gcs.view')) then
    perform app.raise_domain_error('GC_MEETING_NOT_FOUND', 'Encontro nao encontrado');
  end if;
  if not (private.has_active_profile_in_church(v_m.church_id, array['master', 'pastor'])
          or private.v39_gc_pode_encontro(v_m.growth_group_id, v_m.id, '{}'::jsonb)) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  if v_m.status = 'cancelled' then perform app.raise_domain_error('GC_MEETING_CLOSED', 'Encontro cancelado'); end if;
  if jsonb_typeof(v_escala) <> 'object' then perform app.raise_domain_error('GC_ESCALA_INVALID', 'Escala invalida'); end if;

  -- valida tudo antes de gravar
  for k in select jsonb_object_keys(v_escala) loop
    if private.v39_gc_funcao_tipo(k) is null then perform app.raise_domain_error('GC_ESCALA_INVALID', 'Funcao da escala invalida: ' || k); end if;
    if nullif(v_escala->>k, '') is not null then
      begin v_pid := (v_escala->>k)::uuid;
      exception when invalid_text_representation then perform app.raise_domain_error('GC_ESCALA_INVALID', 'Pessoa invalida na escala'); end;
      if not exists (select 1 from app.church_people cp where cp.church_id = v_m.church_id and cp.person_id = v_pid) then
        perform app.raise_domain_error('GC_ESCALA_PERSON_INVALID', 'Pessoa da escala nao pertence a igreja');
      end if;
    end if;
  end loop;

  -- cada função tem no máximo uma pessoa ativa; quem sai é cancelado com motivo
  for k in select unnest(array['louvor', 'dizimos', 'dinamica', 'recados', 'pregador', 'oracao']) loop
    v_tipo := private.v39_gc_funcao_tipo(k);
    v_pid := nullif(v_escala->>k, '')::uuid;
    update app.growth_group_meeting_assignments
       set status = 'cancelled', cancellation_reason = 'Escala alterada no app', completed_at = null,
           updated_at = now(), updated_by_user_account_id = v_actor
     where meeting_id = v_m.id and assignment_type = v_tipo and status in ('assigned', 'confirmed')
       and (v_pid is null or person_id <> v_pid);
    get diagnostics n_cancel = row_count;
    if v_pid is not null then
      insert into app.growth_group_meeting_assignments (meeting_id, assignment_type, person_id, status, created_by_user_account_id, updated_by_user_account_id)
      values (v_m.id, v_tipo, v_pid, 'assigned', v_actor, v_actor)
      on conflict (meeting_id, assignment_type, person_id) do update
        set status = 'assigned', cancellation_reason = null, completed_at = null, updated_at = now(), updated_by_user_account_id = v_actor
        where app.growth_group_meeting_assignments.status = 'cancelled';
      n_novos := n_novos + 1;
    end if;
  end loop;

  update app.growth_group_meetings
     set preacher_name = nullif(btrim(coalesce(p_pregador, '')), ''), updated_at = now(), updated_by_user_account_id = v_actor
   where id = v_m.id;

  return jsonb_build_object('meetingId', v_m.id, 'funcoes', n_novos);
end $f$;

create or replace function app.v39_gc_escalas(p_growth_group_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare v_church uuid;
begin
  select church_id into v_church from app.growth_groups where id = p_growth_group_id;
  if v_church is null or not app.v39_has_church_access(v_church)
     or not (private.can_view_growth_group(p_growth_group_id) or private.v39_gc_pode(p_growth_group_id, 'gcs.view')) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('meetingId', m.id, 'pregador', coalesce(m.preacher_name, ''),
             'escala', coalesce((select jsonb_object_agg(f.k, a.person_id)
                                   from unnest(array['louvor', 'dizimos', 'dinamica', 'recados', 'pregador', 'oracao']) f(k)
                                   join app.growth_group_meeting_assignments a
                                     on a.meeting_id = m.id and a.assignment_type = private.v39_gc_funcao_tipo(f.k)
                                    and a.status in ('assigned', 'confirmed', 'completed')), '{}'::jsonb)) order by m.meeting_date)
      from app.growth_group_meetings m
     where m.growth_group_id = p_growth_group_id and m.status <> 'cancelled'), '[]'::jsonb);
end $f$;

revoke all on function private.v39_gc_funcao_tipo(text) from public, anon, authenticated;
revoke all on function app.v39_gc_escala_salvar(uuid, jsonb, text) from public, anon;
revoke all on function app.v39_gc_escalas(uuid) from public, anon;
grant execute on function app.v39_gc_escala_salvar(uuid, jsonb, text) to authenticated;
grant execute on function app.v39_gc_escalas(uuid) to authenticated;
comment on function app.v39_gc_escala_salvar(uuid, jsonb, text) is 'GC_ESCALA_1: grava pregador (texto) e escala de um encontro do GC; quem sai e cancelado com motivo.';
comment on function app.v39_gc_escalas(uuid) is 'GC_ESCALA_1: escala e pregador dos encontros de um GC.';
