-- MURAL_REACAO_1 (05/12/2026): "Curti" e "Amei" em todas as mensagens do mural (recados e pedidos de oração).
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
