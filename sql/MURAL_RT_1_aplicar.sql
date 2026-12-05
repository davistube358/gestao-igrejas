-- MURAL_RT_1 (05/12/2026): mural e avisos atualizam na hora (Supabase Realtime, "postgres changes").
-- Como funciona: app.rt_sinais guarda UMA linha por canal, sem nenhum dado pessoal (só o canal e a hora da última mudança).
--   Quando muda algo no mural (recado, pedido de oração, curtida, "vou orar") ou chega um aviso para a pessoa,
--   o gatilho atualiza a hora da linha do canal. O Realtime avisa os apps abertos que escutam aquele canal, e cada um
--   recarrega pelas RPCs de sempre (v39_mural_list / v39_my_notifications), que continuam aplicando as regras de acesso.
--   A busca a cada 2 minutos continua como reserva.
-- Canais:
--   g2-igreja:<church_id>      -> mural; só lê quem tem conta ativa com acesso ativo à igreja
--   g2-conta:<user_account_id> -> avisos do sino; só a própria conta lê
-- O navegador só LÊ app.rt_sinais (policy de select); não grava. O gatilho nunca trava a gravação do mural/aviso.
-- Por que não "broadcast": realtime.messages é particionada e as partições só existem quando o serviço Realtime as cria;
--   este caminho não depende disso.
do $a$
begin
  if to_regprocedure('private.v39_rt_pode(text)') is not null then raise exception 'MURAL_RT_1 já foi aplicado (private.v39_rt_pode existe)'; end if;
end $a$;

create table if not exists app.rt_sinais (
  topico text primary key check (topico ~* '^g2-(igreja|conta):[0-9a-f-]{36}$'),
  atualizado_em timestamptz not null default now()
);
comment on table app.rt_sinais is 'MURAL_RT_1: sinal de "algo mudou" por canal (sem dado pessoal). Escrita só pelos gatilhos; leitura pelo Realtime com RLS.';
alter table app.rt_sinais enable row level security;
alter table app.rt_sinais replica identity default;
revoke all on app.rt_sinais from public, anon, authenticated;
grant select on app.rt_sinais to authenticated;

-- quem pode ler um canal
create or replace function private.v39_rt_pode(p_topico text)
returns boolean language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'auth' as $f$
declare v_id uuid;
begin
  if p_topico ~* '^g2-igreja:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_id := split_part(p_topico, ':', 2)::uuid;
    return (select account_id from private.v39_mural_me(v_id)) is not null;   -- conta ativa + acesso ativo à igreja
  elsif p_topico ~* '^g2-conta:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_id := split_part(p_topico, ':', 2)::uuid;
    return exists (select 1 from app.user_accounts ua where ua.id = v_id and ua.auth_user_id = auth.uid()
                     and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null);
  end if;
  return false;
end $f$;
revoke all on function private.v39_rt_pode(text) from public, anon;
grant execute on function private.v39_rt_pode(text) to authenticated;   -- a policy roda como o usuário

drop policy if exists rt_sinais_ler on app.rt_sinais;
create policy rt_sinais_ler on app.rt_sinais for select to authenticated using (private.v39_rt_pode(topico));

-- marca o canal (nunca derruba a transação que gravou)
create or replace function private.v39_rt_sinal(p_topico text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  insert into app.rt_sinais (topico, atualizado_em) values (p_topico, clock_timestamp())
  on conflict (topico) do update set atualizado_em = excluded.atualizado_em;
exception when others then
  raise warning '[MURAL_RT_1] sinal em % não enviado: %', p_topico, sqlerrm;
end $f$;
revoke all on function private.v39_rt_sinal(text) from public, anon, authenticated;

create or replace function private.v39_rt_mural_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_ch uuid;
begin
  if tg_table_name = 'prayer_request_intercessions' then
    select church_id into v_ch from app.prayer_requests where id = coalesce(new.prayer_request_id, old.prayer_request_id);
  else
    v_ch := coalesce(new.church_id, old.church_id);
  end if;
  if v_ch is not null then perform private.v39_rt_sinal('g2-igreja:' || v_ch); end if;
  return null;
end $f$;
revoke all on function private.v39_rt_mural_trg() from public, anon, authenticated;

create or replace function private.v39_rt_avisos_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
begin
  if coalesce(new.user_account_id, old.user_account_id) is not null then
    perform private.v39_rt_sinal('g2-conta:' || coalesce(new.user_account_id, old.user_account_id));
  end if;
  return null;
end $f$;
revoke all on function private.v39_rt_avisos_trg() from public, anon, authenticated;

drop trigger if exists g2_rt_mural on app.wall_posts;
drop trigger if exists g2_rt_mural on app.prayer_requests;
drop trigger if exists g2_rt_mural on app.wall_reactions;
drop trigger if exists g2_rt_mural on app.prayer_request_intercessions;
drop trigger if exists g2_rt_avisos on app.notifications;
create trigger g2_rt_mural after insert or update on app.wall_posts for each row execute function private.v39_rt_mural_trg();
create trigger g2_rt_mural after insert or update on app.prayer_requests for each row execute function private.v39_rt_mural_trg();
create trigger g2_rt_mural after insert or update on app.wall_reactions for each row execute function private.v39_rt_mural_trg();
create trigger g2_rt_mural after insert or delete on app.prayer_request_intercessions for each row execute function private.v39_rt_mural_trg();
create trigger g2_rt_avisos after insert or update on app.notifications for each row execute function private.v39_rt_avisos_trg();

-- o Realtime passa a acompanhar só esta tabela
do $p$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'app' and tablename = 'rt_sinais') then
    alter publication supabase_realtime add table app.rt_sinais;
  end if;
end $p$;
