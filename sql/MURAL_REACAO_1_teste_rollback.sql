-- MURAL_REACAO_1_teste_rollback: roda o MURAL_REACAO_1_aplicar e o reverter dentro de uma transação e desfaz tudo (raise exception).
-- Cria um recado e um pedido de oração de teste (somem no rollback).
-- Resultado esperado:  ERROR: P0001: TESTE MURAL_REACAO_1 CONCLUIDO (nada foi gravado): M0 ... M8
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';          -- Viver Church Matao
  v_demo uuid := 'dec0de00-0000-4000-8000-000000000001';        -- outra igreja
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735';
  v_w text; v_p text; v_r text; v_res text := '';
begin
  create function pg_temp.g_como(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    execute 'set local role authenticated';
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 90); end;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  grant execute on function pg_temp.g_como(text, text) to authenticated;
  -- campo de uma mensagem do mural, visto por um usuário
  create function pg_temp.campo(p_au text, p_ch uuid, p_id text, p_k text) returns text language plpgsql as $x$
  begin
    return pg_temp.g_como(p_au, format('select x->>%L from jsonb_array_elements(app.v39_mural_list(%L::uuid)) x where x->>''id'' = %L', p_k, p_ch, p_id));
  end $x$;

  v_w := pg_temp.g_como(v_master, format('select x->>''id'' from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''recado'', ''TESTE MR1 recado'')) x where x->>''texto'' = ''TESTE MR1 recado''', v_ch));
  v_p := pg_temp.g_como(v_master, format('select x->>''id'' from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''oracao'', ''TESTE MR1 oracao'')) x where x->>''texto'' = ''TESTE MR1 oracao''', v_ch));
  if v_w not like 'w:%' or v_p not like 'p:%' then raise exception 'FALHOU preparo: % / %', v_w, v_p; end if;

  -- M0: antes — sem campos de reação
  if pg_temp.campo(v_master, v_ch, v_w, 'curtidas') <> 'OK' then raise exception 'FALHOU M0: já havia curtidas'; end if;
  v_res := v_res || 'M0 antes ok; ';

  execute $q$-- MURAL_REACAO_1 (05/12/2026): "Curti" e "Amei" em todas as mensagens do mural (recados e pedidos de oração).
-- O "Vou orar / Orei" dos pedidos de oração continua igual (app.prayer_request_intercessions, v39_mural_pray).
-- O que muda:
--   1. app.wall_reactions: uma reação ativa por pessoa e mensagem ('curti' ou 'amei'). Nada é apagado: tirar ou trocar
--      a reação marca a anterior como 'removed' (removed_at) e, na troca, grava uma nova linha.
--   2. app.v39_mural_react(p_church_id, p_id, p_reacao): liga/desliga/troca a reação e devolve o mural (como as outras RPCs).
--   3. private.v39_mural_list__d5raw: o mesmo JSON de antes + curtidas, amei e minhaReacao em cada mensagem.
-- Quem pode reagir: quem vê o mural (conta ativa com acesso ativo à igreja: private.v39_mural_me).
do $a$
begin
  if to_regprocedure('app.v39_mural_react(uuid,text,text)') is not null then raise exception 'MURAL_REACAO_1 já foi aplicado (app.v39_mural_react existe)'; end if;
end $a$;

create table if not exists app.wall_reactions (   -- o reverter mantém a tabela; reaplicar reaproveita
  id uuid primary key default gen_random_uuid(),
  church_id uuid not null references app.churches(id) on update restrict on delete restrict,
  post_kind text not null check (post_kind in ('recado', 'oracao')),
  post_id uuid not null,
  user_account_id uuid not null references app.user_accounts(id) on update restrict on delete restrict,
  reaction text not null check (reaction in ('curti', 'amei')),
  status text not null default 'active' check (status in ('active', 'removed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  removed_at timestamptz,
  check ((status = 'active' and removed_at is null) or (status = 'removed' and removed_at is not null))
);
comment on table app.wall_reactions is 'MURAL_REACAO_1: Curti/Amei nas mensagens do mural (wall_posts = recado, prayer_requests = oracao). Escrita só por app.v39_mural_react.';
create unique index if not exists wall_reactions_ativa_uidx on app.wall_reactions (post_kind, post_id, user_account_id) where status = 'active';
create index if not exists wall_reactions_post_idx on app.wall_reactions (church_id, post_kind, post_id) where status = 'active';
alter table app.wall_reactions enable row level security;   -- sem policy: acesso só pelas funções security definer
revoke all on app.wall_reactions from public, anon, authenticated;

create or replace function private.v39_mural_reacoes(p_kind text, p_post uuid, p_account uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
  select jsonb_build_object(
    'curtidas', count(*) filter (where r.reaction = 'curti'),
    'amei', count(*) filter (where r.reaction = 'amei'),
    'minhaReacao', coalesce(max(r.reaction) filter (where r.user_account_id = p_account), ''))
  from app.wall_reactions r
  where r.post_kind = p_kind and r.post_id = p_post and r.status = 'active'
$f$;
revoke all on function private.v39_mural_reacoes(text, uuid, uuid) from public, anon, authenticated;

-- lista do mural: mesmo corpo de antes + || private.v39_mural_reacoes(...)
create or replace function private.v39_mural_list__d5raw(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare me record;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    return coalesce((select jsonb_agg(x order by x->>'criadoEm' desc) from (
      select jsonb_build_object('id', 'w:' || w.id, 'tipo', 'recado', 'texto', w.body,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', coalesce(w.published_at, w.created_at),
               'meu', w.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or w.created_by_user_account_id = me.account_id, 'oracoes', 0, 'oreiEu', false)
             || private.v39_mural_reacoes('recado', w.id, me.account_id) x
        from app.wall_posts w left join app.people p on p.id = w.author_person_id
       where w.church_id = p_church_id and w.status = 'published' and w.hidden_at is null and w.cancelled_at is null
         and coalesce(w.published_at, w.created_at) >= now() - interval '15 days'
      union all
      select jsonb_build_object('id', 'p:' || r.id, 'tipo', 'oracao', 'texto', r.request_text,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', r.created_at,
               'meu', r.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or r.created_by_user_account_id = me.account_id,
               'oracoes', (select count(*) from app.prayer_request_intercessions i where i.prayer_request_id = r.id),
               'oreiEu', exists (select 1 from app.prayer_request_intercessions i where i.prayer_request_id = r.id and i.user_account_id = me.account_id))
             || private.v39_mural_reacoes('oracao', r.id, me.account_id) x
        from app.prayer_requests r left join app.people p on p.id = r.requester_person_id
       where r.church_id = p_church_id and r.status = 'open' and r.visibility = 'church' and r.closed_at is null
         and r.created_at >= now() - interval '15 days'
    ) t), '[]'::jsonb);
  end $function$;

create or replace function app.v39_mural_react(p_church_id uuid, p_id text, p_reacao text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare me record; v_id uuid; v_kind text; v_reac text := lower(btrim(coalesce(p_reacao, ''))); v_atual record; v_tinha boolean;
begin
  select * into me from private.v39_mural_me(p_church_id);
  if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
  if v_reac not in ('curti', 'amei') then perform app.raise_domain_error('MURAL_REACTION_INVALID', 'Reacao invalida'); end if;
  begin v_id := substr(p_id, 3)::uuid; exception when others then perform app.raise_domain_error('MURAL_NOT_FOUND', 'Mensagem nao encontrada'); end;
  if left(p_id, 2) = 'p:' then
    v_kind := 'oracao';
    if not exists (select 1 from app.prayer_requests where id = v_id and church_id = p_church_id and status = 'open' and closed_at is null) then
      perform app.raise_domain_error('MURAL_NOT_FOUND', 'Mensagem nao encontrada'); end if;
  elsif left(p_id, 2) = 'w:' then
    v_kind := 'recado';
    if not exists (select 1 from app.wall_posts where id = v_id and church_id = p_church_id and status = 'published' and hidden_at is null and cancelled_at is null) then
      perform app.raise_domain_error('MURAL_NOT_FOUND', 'Mensagem nao encontrada'); end if;
  else
    perform app.raise_domain_error('MURAL_NOT_FOUND', 'Mensagem nao encontrada');
  end if;

  select * into v_atual from app.wall_reactions
   where post_kind = v_kind and post_id = v_id and user_account_id = me.account_id and status = 'active' for update;
  v_tinha := found;
  if v_tinha then
    update app.wall_reactions set status = 'removed', removed_at = now(), updated_at = now() where id = v_atual.id;
  end if;
  if not v_tinha or v_atual.reaction <> v_reac then   -- mesma reação: só tira; outra ou nenhuma: grava a nova
    insert into app.wall_reactions (church_id, post_kind, post_id, user_account_id, reaction)
    values (p_church_id, v_kind, v_id, me.account_id, v_reac);
  end if;
  return app.v39_mural_list(p_church_id);
end $f$;
revoke all on function app.v39_mural_react(uuid, text, text) from public, anon;
grant execute on function app.v39_mural_react(uuid, text, text) to authenticated;
$q$;

  -- M1: campos novos zerados; o resto igual
  if pg_temp.campo(v_master, v_ch, v_w, 'curtidas') <> '0' or pg_temp.campo(v_master, v_ch, v_w, 'amei') <> '0'
     or pg_temp.campo(v_master, v_ch, v_w, 'minhaReacao') <> '' then raise exception 'FALHOU M1'; end if;
  if pg_temp.campo(v_master, v_ch, v_w, 'podeApagar') <> 'true' or pg_temp.campo(v_master, v_ch, v_p, 'oracoes') <> '0' then raise exception 'FALHOU M1: campos antigos'; end if;
  v_res := v_res || 'M1 campos ok; ';

  -- M2: voluntário curte o recado; o master vê a contagem mas não como dele
  v_r := pg_temp.g_como(v_vol, format('select x->>''curtidas'' from jsonb_array_elements(app.v39_mural_react(%L::uuid, %L, ''curti'')) x where x->>''id'' = %L', v_ch, v_w, v_w));
  if v_r <> '1' then raise exception 'FALHOU M2: %', v_r; end if;
  if pg_temp.campo(v_vol, v_ch, v_w, 'minhaReacao') <> 'curti' or pg_temp.campo(v_master, v_ch, v_w, 'minhaReacao') <> '' then raise exception 'FALHOU M2: minhaReacao'; end if;
  v_res := v_res || 'M2 curti ok; ';

  -- M3: troca para amei (a curtida fica como removed)
  v_r := pg_temp.g_como(v_vol, format('select (x->>''curtidas'') || ''/'' || (x->>''amei'') || ''/'' || (x->>''minhaReacao'') from jsonb_array_elements(app.v39_mural_react(%L::uuid, %L, ''amei'')) x where x->>''id'' = %L', v_ch, v_w, v_w));
  if v_r <> '0/1/amei' then raise exception 'FALHOU M3: %', v_r; end if;
  v_res := v_res || 'M3 troca ok; ';

  -- M4: amei de novo tira; nada é apagado
  v_r := pg_temp.g_como(v_vol, format('select (x->>''amei'') || ''/'' || (x->>''minhaReacao'') from jsonb_array_elements(app.v39_mural_react(%L::uuid, %L, ''amei'')) x where x->>''id'' = %L', v_ch, v_w, v_w));
  if v_r <> '0/' then raise exception 'FALHOU M4: %', v_r; end if;
  if (select count(*) from app.wall_reactions where post_id = substr(v_w, 3)::uuid) <> 2
     or exists (select 1 from app.wall_reactions where post_id = substr(v_w, 3)::uuid and status = 'active') then raise exception 'FALHOU M4: histórico'; end if;
  v_res := v_res || 'M4 desfazer sem apagar ok; ';

  -- M5: pedido de oração aceita reação e o "Vou orar" continua
  v_r := pg_temp.g_como(v_vol, format('select x->>''amei'' from jsonb_array_elements(app.v39_mural_react(%L::uuid, %L, ''amei'')) x where x->>''id'' = %L', v_ch, v_p, v_p));
  if v_r <> '1' then raise exception 'FALHOU M5 (reação na oração): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select (x->>''oracoes'') || ''/'' || (x->>''amei'') from jsonb_array_elements(app.v39_mural_pray(%L::uuid, %L)) x where x->>''id'' = %L', v_ch, v_p, v_p));
  if v_r <> '1/1' then raise exception 'FALHOU M5 (orar): %', v_r; end if;
  v_res := v_res || 'M5 oração ok; ';

  -- M6: negativos
  v_r := pg_temp.g_como(v_vol, format('select app.v39_mural_react(%L::uuid, %L, ''odiei'')::text', v_ch, v_w));
  if v_r not like 'X:%MURAL_REACTION_INVALID%' then raise exception 'FALHOU M6 (reação inválida): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('select app.v39_mural_react(%L::uuid, ''w:lixo'', ''curti'')::text', v_ch));
  if v_r not like 'X:%MURAL_NOT_FOUND%' then raise exception 'FALHOU M6 (id): %', v_r; end if;
  v_r := pg_temp.g_como(v_master, format('select app.v39_mural_react(%L::uuid, %L, ''curti'')::text', v_demo, v_w));
  if v_r not like 'X:%' then raise exception 'FALHOU M6 (mensagem de outra igreja): %', v_r; end if;
  v_r := pg_temp.g_como('00000000-0000-4000-8000-0000000000aa', format('select app.v39_mural_react(%L::uuid, %L, ''curti'')::text', v_ch, v_w));
  if v_r not like 'X:%PERMISSION_DENIED%' then raise exception 'FALHOU M6 (sem conta): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('insert into app.wall_reactions (church_id, post_kind, post_id, user_account_id, reaction) values (%L, ''recado'', %L, ''550a3d11-3095-4483-bda4-24f60b0f8c71'', ''curti'') returning id::text', v_ch, substr(v_w, 3)));
  if v_r not like 'X:%' then raise exception 'FALHOU M6 (insert direto): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, 'select count(*)::text from app.wall_reactions');
  if v_r not like 'X:%' then raise exception 'FALHOU M6 (select direto): %', v_r; end if;
  v_res := v_res || 'M6 negativos ok; ';

  -- M7: mensagem apagada não recebe reação
  v_r := pg_temp.g_como(v_master, format('select app.v39_mural_delete(%L::uuid, %L, ''teste'')::text', v_ch, v_w));
  v_r := pg_temp.g_como(v_vol, format('select app.v39_mural_react(%L::uuid, %L, ''curti'')::text', v_ch, v_w));
  if v_r not like 'X:%MURAL_NOT_FOUND%' then raise exception 'FALHOU M7: %', v_r; end if;
  v_res := v_res || 'M7 apagada ok; ';

  -- M8: reverter
  execute $r$-- MURAL_REACAO_1_reverter: volta a lista do mural ao corpo anterior e retira a RPC de reação.
-- A tabela app.wall_reactions fica (nada é apagado); sem a RPC ninguém grava nela.
create or replace function private.v39_mural_list__d5raw(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare me record;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    return coalesce((select jsonb_agg(x order by x->>'criadoEm' desc) from (
      select jsonb_build_object('id', 'w:' || w.id, 'tipo', 'recado', 'texto', w.body,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', coalesce(w.published_at, w.created_at),
               'meu', w.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or w.created_by_user_account_id = me.account_id, 'oracoes', 0, 'oreiEu', false) x
        from app.wall_posts w left join app.people p on p.id = w.author_person_id
       where w.church_id = p_church_id and w.status = 'published' and w.hidden_at is null and w.cancelled_at is null
         and coalesce(w.published_at, w.created_at) >= now() - interval '15 days'
      union all
      select jsonb_build_object('id', 'p:' || r.id, 'tipo', 'oracao', 'texto', r.request_text,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', r.created_at,
               'meu', r.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or r.created_by_user_account_id = me.account_id,
               'oracoes', (select count(*) from app.prayer_request_intercessions i where i.prayer_request_id = r.id),
               'oreiEu', exists (select 1 from app.prayer_request_intercessions i where i.prayer_request_id = r.id and i.user_account_id = me.account_id)) x
        from app.prayer_requests r left join app.people p on p.id = r.requester_person_id
       where r.church_id = p_church_id and r.status = 'open' and r.visibility = 'church' and r.closed_at is null
         and r.created_at >= now() - interval '15 days'
    ) t), '[]'::jsonb);
  end $function$;

drop function if exists app.v39_mural_react(uuid, text, text);
drop function if exists private.v39_mural_reacoes(text, uuid, uuid);
$r$;
  if pg_temp.campo(v_master, v_ch, v_p, 'amei') <> 'OK' then raise exception 'FALHOU M8: lista ainda com reações'; end if;
  if to_regprocedure('app.v39_mural_react(uuid,text,text)') is not null then raise exception 'FALHOU M8: função ficou'; end if;
  v_res := v_res || 'M8 reverter ok';

  raise exception 'TESTE MURAL_REACAO_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
