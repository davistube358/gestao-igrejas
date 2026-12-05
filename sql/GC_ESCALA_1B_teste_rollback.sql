-- GC_ESCALA_1B TESTE (rollback): aplica o acerto, testa com usuários simulados e desfaz tudo no fim
-- com a mensagem 'TESTE GC_ESCALA_1B CONCLUIDO (nada foi gravado)'. Rodar o arquivo inteiro de uma vez.
-- GC_ESCALA_1B: acerto do GC_ESCALA_1 depois da revisão de regressão.
-- 1. A escala do GC no app usa o ID DA CONTA do usuário (equipe do GC = quem tem acesso ao app; "Sua escala" compara com a
--    conta logada). O GC_ESCALA_1 esperava ID de pessoa e recusaria toda escala real. Agora a função recebe a conta, confere
--    que ela tem acesso ATIVO à igreja do encontro e grava a pessoa da conta; a leitura devolve a conta.
-- 2. O pregador JÁ era gravado (app.growth_group_meeting_summaries.host_name, pela v39_save_gc_meeting_summary, GC-PERM-1B).
--    A coluna preacher_name do GC_ESCALA_1 duplicaria a informação: sai (criada hoje, conferida vazia antes de remover)
--    e a função perde o parâmetro do pregador. Nenhum dado é apagado.
do $chk$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'growth_group_meetings' and column_name = 'preacher_name') then
    if exists (select 1 from app.growth_group_meetings where preacher_name is not null) then
      raise exception 'GC_ESCALA_1B: preacher_name tem dados; não remover sem revisar';
    end if;
  end if;
end $chk$;

drop function if exists app.v39_gc_escala_salvar(uuid, jsonb, text);
alter table app.growth_group_meetings drop column if exists preacher_name;

create or replace function app.v39_gc_escala_salvar(p_meeting_id uuid, p_escala jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'app', 'private'
as $f$
declare
  v_actor uuid := app.current_user_account_id();
  v_m app.growth_group_meetings%rowtype;
  v_escala jsonb := coalesce(p_escala, '{}'::jsonb);
  k text; v_tipo text; v_conta uuid; v_pid uuid; n_func int := 0;
  v_pessoas jsonb := '{}'::jsonb;   -- função -> pessoa (resolvida pela conta)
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

  -- valida tudo antes de gravar: função conhecida; conta ativa com acesso ativo à igreja do encontro
  for k in select jsonb_object_keys(v_escala) loop
    if private.v39_gc_funcao_tipo(k) is null then perform app.raise_domain_error('GC_ESCALA_INVALID', 'Funcao da escala invalida: ' || k); end if;
    if nullif(v_escala->>k, '') is not null then
      begin v_conta := (v_escala->>k)::uuid;
      exception when invalid_text_representation then perform app.raise_domain_error('GC_ESCALA_INVALID', 'Pessoa invalida na escala'); end;
      select ua.person_id into v_pid
        from app.user_accounts ua
        join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_m.church_id and cua.status = 'active'
       where ua.id = v_conta and ua.status = 'active' and ua.person_id is not null
       limit 1;
      if v_pid is null then perform app.raise_domain_error('GC_ESCALA_PERSON_INVALID', 'Pessoa da escala sem acesso ativo a igreja'); end if;
      v_pessoas := v_pessoas || jsonb_build_object(k, v_pid);
    end if;
  end loop;

  -- cada função tem no máximo uma pessoa ativa; quem sai é cancelado com motivo (nada é apagado)
  for k in select unnest(array['louvor', 'dizimos', 'dinamica', 'recados', 'pregador', 'oracao']) loop
    v_tipo := private.v39_gc_funcao_tipo(k);
    v_pid := nullif(v_pessoas->>k, '')::uuid;
    update app.growth_group_meeting_assignments
       set status = 'cancelled', cancellation_reason = 'Escala alterada no app', completed_at = null,
           updated_at = now(), updated_by_user_account_id = v_actor
     where meeting_id = v_m.id and assignment_type = v_tipo and status in ('assigned', 'confirmed')
       and (v_pid is null or person_id <> v_pid);
    if v_pid is not null then
      insert into app.growth_group_meeting_assignments (meeting_id, assignment_type, person_id, status, created_by_user_account_id, updated_by_user_account_id)
      values (v_m.id, v_tipo, v_pid, 'assigned', v_actor, v_actor)
      on conflict (meeting_id, assignment_type, person_id) do update
        set status = 'assigned', cancellation_reason = null, completed_at = null, updated_at = now(), updated_by_user_account_id = v_actor
        where app.growth_group_meeting_assignments.status = 'cancelled';
      n_func := n_func + 1;
    end if;
  end loop;

  return jsonb_build_object('meetingId', v_m.id, 'funcoes', n_func);
end $f$;

-- leitura: devolve a CONTA de cada pessoa escalada (a mesma chave que o app usa)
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
    select jsonb_agg(jsonb_build_object('meetingId', m.id,
             'escala', coalesce((select jsonb_object_agg(f.k, c.conta)
                                   from unnest(array['louvor', 'dizimos', 'dinamica', 'recados', 'pregador', 'oracao']) f(k)
                                   join lateral (select a.person_id from app.growth_group_meeting_assignments a
                                                  where a.meeting_id = m.id and a.assignment_type = private.v39_gc_funcao_tipo(f.k)
                                                    and a.status in ('assigned', 'confirmed', 'completed')
                                                  order by a.updated_at desc limit 1) a on true
                                   join lateral (select ua.id as conta from app.user_accounts ua
                                                   join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = v_church
                                                  where ua.person_id = a.person_id
                                                  order by (cua.status = 'active') desc, (ua.status = 'active') desc limit 1) c on true), '{}'::jsonb))
             order by m.meeting_date)
      from app.growth_group_meetings m
     where m.growth_group_id = p_growth_group_id and m.status <> 'cancelled'), '[]'::jsonb);
end $f$;

revoke all on function app.v39_gc_escala_salvar(uuid, jsonb) from public, anon;
revoke all on function app.v39_gc_escalas(uuid) from public, anon;
grant execute on function app.v39_gc_escala_salvar(uuid, jsonb) to authenticated;
grant execute on function app.v39_gc_escalas(uuid) to authenticated;
comment on function app.v39_gc_escala_salvar(uuid, jsonb) is 'GC_ESCALA_1B: grava a escala de um encontro do GC (chave = conta do usuario com acesso ativo a igreja); quem sai e cancelado com motivo.';
comment on function app.v39_gc_escalas(uuid) is 'GC_ESCALA_1B: escala dos encontros de um GC (chave = conta do usuario).';

do $t$
declare
  v_gc  constant uuid := 'd54fc841-f01a-4fe5-a712-a62e55b8c3df';   -- GC Jovens Centro (Igreja Demonstração 2Gather, fictícia)
  c_cam constant uuid := '996922c5-73d5-41ed-a76e-70792ec03898';   -- conta demo.camila (fictícia)
  c_raf constant uuid := '3606ef39-14e5-47a6-8059-f6c73dbda230';   -- conta demo.rafael (fictícia)
  c_luc constant uuid := '053010ff-a9ad-4969-8867-730601ed155d';   -- conta demo.lucas (fictícia, líder)
  p_cam constant uuid := '9f1b3073-96a4-4f11-9fae-ed185237f189';   -- pessoa Camila
  v_mt uuid; v_fora uuid; r jsonb; e jsonb; v_msg text := ''; n int;
begin
  if exists (select 1 from information_schema.columns where table_schema = 'app' and table_name = 'growth_group_meetings' and column_name = 'preacher_name') then
    raise exception 'FALHOU: preacher_name ainda existe'; end if;
  if exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'app' and p.proname = 'v39_gc_escala_salvar' and p.pronargs = 3) then
    raise exception 'FALHOU: versão de 3 parâmetros ainda existe'; end if;
  insert into app.growth_group_meetings (church_id, growth_group_id, meeting_date, starts_at, status, theme)
  select church_id, id, current_date + 60, '20:00', 'planned', 'TESTE GC_ESCALA_1B' from app.growth_groups where id = v_gc
  returning id into v_mt;
  -- conta ativa SEM acesso à igreja demo
  select ua.id into v_fora from app.user_accounts ua where ua.status = 'active' and ua.person_id is not null
     and not exists (select 1 from app.church_user_access c where c.user_account_id = ua.id and c.church_id = 'dec0de00-0000-4000-8000-000000000001') limit 1;

  -- 1. líder (demo.lucas) grava com IDs de CONTA, como o app faz; a leitura devolve as contas
  perform set_config('request.jwt.claims', json_build_object('sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'edc3ab82-90c4-448e-a980-ea379c35a976', true);
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_cam, 'pregador', c_luc, 'oracao', c_raf, 'dizimos', ''));
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> c_cam::text or e->'escala'->>'pregador' <> c_luc::text or e->'escala'->>'oracao' <> c_raf::text
     or e->'escala' ? 'dizimos' then raise exception 'FALHOU gravar/ler com conta: %', e; end if;
  v_msg := v_msg || 'conta grava e volta; ';

  -- 2. troca e retirada: quem saiu fica cancelado com motivo
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_raf, 'pregador', c_luc));
  execute 'reset role';
  select count(*) into n from app.growth_group_meeting_assignments where meeting_id = v_mt and status = 'cancelled' and cancellation_reason is not null;
  if n <> 2 then raise exception 'FALHOU historico: esperava 2 canceladas, achou %', n; end if;
  if not exists (select 1 from app.growth_group_meeting_assignments where meeting_id = v_mt and person_id = p_cam and status = 'cancelled') then
    raise exception 'FALHOU: grava a PESSOA da conta'; end if;
  execute 'set local role authenticated';
  r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_cam, 'pregador', c_luc));
  select x into e from jsonb_array_elements(app.v39_gc_escalas(v_gc)) x where x->>'meetingId' = v_mt::text;
  if e->'escala'->>'louvor' <> c_cam::text or e->'escala' ? 'oracao' then raise exception 'FALHOU reativar: %', e; end if;
  v_msg := v_msg || 'troca cancela e reativa; ';

  -- 3. recusas: função inválida, ID de pessoa (não é conta), conta sem acesso à igreja
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('faxina', c_cam)); raise exception 'FALHOU funcao invalida aceita';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', p_cam)); raise exception 'FALHOU id de pessoa aceito';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  if v_fora is not null then
    begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', v_fora)); raise exception 'FALHOU conta sem acesso aceita';
    exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  end if;
  v_msg := v_msg || 'recusas ok; ';

  -- 4. líder de outro GC e usuário de outra igreja: bloqueados
  perform set_config('request.jwt.claims', json_build_object('sub', '7874f74a-4f32-4068-bce0-885c2020ee20', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '7874f74a-4f32-4068-bce0-885c2020ee20', true);
  begin r := app.v39_gc_escala_salvar(v_mt, jsonb_build_object('louvor', c_raf)); raise exception 'FALHOU lider de outro GC gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', '298c61a0-b8ba-4f82-a80c-13bbd7b05f93', true);
  begin r := app.v39_gc_escalas(v_gc); raise exception 'FALHOU outra igreja leu';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  begin r := app.v39_gc_escala_salvar(v_mt, '{}'::jsonb); raise exception 'FALHOU outra igreja gravou';
  exception when others then if sqlerrm like 'FALHOU%' then raise; end if; end;
  v_msg := v_msg || 'outro GC e outra igreja bloqueados; ';

  begin perform 1 from app.growth_group_meeting_assignments limit 1; v_msg := v_msg || 'AVISO tabela aberta';
  exception when insufficient_privilege then v_msg := v_msg || 'tabela segue fechada'; end;

  execute 'reset role';
  raise exception 'TESTE GC_ESCALA_1B CONCLUIDO (nada foi gravado): %', v_msg;
end $t$;

