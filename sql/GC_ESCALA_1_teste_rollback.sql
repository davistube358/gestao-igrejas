-- GC_ESCALA_1 TESTE (rollback): cria coluna e funções, testa com usuários simulados e desfaz tudo no fim
-- com a mensagem 'TESTE GC_ESCALA_1 CONCLUIDO (nada foi gravado)'. Rodar o arquivo inteiro de uma vez.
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

do $t$
declare
  v_gc  constant uuid := 'd54fc841-f01a-4fe5-a712-a62e55b8c3df';   -- GC Jovens Centro (Igreja Demonstração 2Gather, fictícia)
  p_cam constant uuid := '9f1b3073-96a4-4f11-9fae-ed185237f189';   -- Camila Rocha (fictícia)
  p_raf constant uuid := '2f215b34-2804-4913-918d-55d2f3b43a07';   -- Rafael Santos (fictício)
  p_luc constant uuid := '799a48c2-cfe1-434c-8899-c31148781495';   -- Lucas Martins (fictício, líder)
  v_mt uuid; v_outra uuid; r jsonb; e jsonb; v_err text; v_msg text := ''; n int;
begin
  -- encontro de teste (some no rollback)
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, theme)
  select church_id, id, current_date + 60, '20:00', 'planned', 'TESTE GC_ESCALA_1' from app.growth_groups where id = v_gc
  returning id into v_mt;
  select cp.person_id into v_outra from app.church_people cp
   where cp.church_id <> (select church_id from app.growth_groups where id = v_gc) limit 1;

  -- 1. líder fictício (demo.lucas) grava escala e pregador
  perform set_config('request.jwt.claims', json_build_object('sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', true);
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam, 'pregador', p_luc, 'oracao', p_raf, 'dizimos', ''), 'Lucas Martins');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->>'pregador' <> 'Lucas Martins' or e->'escala'->>'louvor' <> p_cam::text or e->'escala'->>'pregador' <> p_luc::text
     or e->'escala'->>'oracao' <> p_raf::text or e->'escala' ? 'dizimos' then raise exception 'FALHOU gravar/ler: %', e; end if;
  v_msg := v_msg || 'lider grava e le; ';

  -- 2. troca o louvor e tira a oração: quem saiu fica CANCELADO com motivo (nada apagado)
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_raf, 'pregador', p_luc), 'Pr. Convidado');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> p_raf::text or e->'escala' ? 'oracao' or e->>'pregador' <> 'Pr. Convidado' then raise exception 'FALHOU troca: %', e; end if;
  execute 'reset role';
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt and status = 'cancelled' and cancellation_reason is not null;
  if n <> 2 then raise exception 'FALHOU historico: esperava 2 canceladas, achou %', n; end if;
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt;
  if n <> 4 then raise exception 'FALHOU historico: esperava 4 linhas no total, achou %', n; end if;
  execute 'set local role authenticated';
  v_msg := v_msg || 'troca cancela com motivo; ';

  -- 3. Camila volta ao louvor: reativa a linha cancelada (sem duplicar)
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam, 'pregador', p_luc), 'Lucas Martins');
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> p_cam::text then raise exception 'FALHOU reativar: %', e; end if;
  v_msg := v_msg || 'reativa; ';

  -- 4. função inválida e pessoa de outra igreja: bloqueadas
  begin
    r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('faxina', p_cam), null);
    raise exception 'FALHOU funcao invalida aceita';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if v_outra is not null then
    begin
      r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', v_outra), null);
      raise exception 'FALHOU pessoa de outra igreja aceita';
    exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  end if;
  v_msg := v_msg || 'validacoes ok; ';

  -- 5. líder de OUTRO GC (demo.marcos): não grava a escala deste GC
  perform set_config('request.jwt.claims', json_build_object('sub', '7874f74a-4f32-4068-bce0-885c2020ee20', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '7874f74a-4f32-4068-bce0-885c2020ee20', true);
  begin
    r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_raf), null);
    raise exception 'FALHOU lider de outro GC gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outro GC bloqueado; ';

  -- 6. usuário de outra igreja: não lê nem grava
  perform set_config('request.jwt.claims', json_build_object('sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', true);
  begin
    r := app.v39_gc_escalas(v_gc);
    raise exception 'FALHOU outra igreja leu';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin
    r := app.v39_gc_escala_salvar(v_mt, '{}'::jsonb, null);
    raise exception 'FALHOU outra igreja gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outra igreja bloqueada; ';

  -- 7. a tabela continua fechada para acesso direto
  begin
    perform 1 from app.growth_group_meeting_assignments limit 1;
    v_msg := v_msg || 'AVISO: leitura direta liberada por RLS/grant existente; ';
  exception when insufficient_privilege then v_msg := v_msg || 'tabela segue fechada';
  end;

  execute 'reset role';
  raise exception 'TESTE GC_ESCALA_1 CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;

