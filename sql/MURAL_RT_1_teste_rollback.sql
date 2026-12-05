-- MURAL_RT_1_teste_rollback: roda o MURAL_RT_1_aplicar e o reverter dentro de uma transação e desfaz tudo (raise exception).
-- Resultado esperado:  ERROR: P0001: TESTE MURAL_RT_1 CONCLUIDO (nada foi gravado): R1 ... R7
do $t$
declare
  v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';          -- Viver Church Matao
  v_outra uuid := '04b00000-0000-4000-8000-000000000001';       -- QA Cross Tenant Igreja B
  v_master text := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  v_vol text := 'd168142d-a4e5-4056-b42d-edf1dd8ae735';
  v_acc_master uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  v_acc_vol uuid := '550a3d11-3095-4483-bda4-24f60b0f8c71';
  v_top text; v_t0 timestamptz; v_r text; v_w text; v_res text := ''; v_tipo text;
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
  -- regra de leitura com o usuário simulado (a policy chama a função já resolvida; pelo nome o usuário não enxerga o schema private)
  create function pg_temp.pode(p_au text, p_top text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    v := private.v39_rt_pode(p_top)::text;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create function pg_temp.hora(p_top text) returns timestamptz language plpgsql as $x$ begin return (select atualizado_em from app.rt_sinais where topico = p_top); end $x$;
  v_top := 'g2-igreja:' || v_ch;

  execute $q$-- MURAL_RT_1 (05/12/2026): mural e avisos atualizam na hora (Supabase Realtime, "postgres changes").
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
$q$;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'rt_sinais') then raise exception 'FALHOU R0: fora da publicação'; end if;

  -- R1: recado novo marca o canal da igreja (sem texto)
  v_w := pg_temp.g_como(v_master, format('select x->>''id'' from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''recado'', ''TESTE RT1'')) x where x->>''texto'' = ''TESTE RT1''', v_ch));
  v_t0 := pg_temp.hora(v_top);
  if v_t0 is null then raise exception 'FALHOU R1: sem sinal (%)', v_w; end if;
  v_res := v_res || 'R1 recado ok; ';

  -- R2: curtida e "vou orar" também marcam
  perform pg_sleep(0.01);
  perform pg_temp.g_como(v_vol, format('select app.v39_mural_react(%L::uuid, %L, ''curti'')::text', v_ch, v_w));
  if pg_temp.hora(v_top) <= v_t0 then raise exception 'FALHOU R2 (curti)'; end if;
  v_r := pg_temp.g_como(v_master, format('select x->>''id'' from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''oracao'', ''TESTE RT1 oracao'')) x where x->>''texto'' = ''TESTE RT1 oracao''', v_ch));
  v_t0 := pg_temp.hora(v_top); perform pg_sleep(0.01);
  perform pg_temp.g_como(v_vol, format('select app.v39_mural_pray(%L::uuid, %L)::text', v_ch, v_r));
  if pg_temp.hora(v_top) <= v_t0 then raise exception 'FALHOU R2 (orar)'; end if;
  v_res := v_res || 'R2 curtir/orar ok; ';

  -- R3: aviso para uma conta marca só o canal da conta
  select coalesce((select notification_type from app.notifications limit 1), 'system') into v_tipo;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body) values (v_ch, v_acc_vol, v_tipo, 'Teste RT1', 'Teste RT1');
  if pg_temp.hora('g2-conta:' || v_acc_vol) is null then raise exception 'FALHOU R3'; end if;
  insert into app.notifications (church_id, user_account_id, notification_type, title, body) values (v_ch, v_acc_master, v_tipo, 'Teste RT1', 'Teste RT1');
  v_res := v_res || 'R3 aviso ok; ';

  -- R4: quem pode ler cada canal
  if pg_temp.pode(v_master, v_top) <> 'true' then raise exception 'FALHOU R4 (master igreja)'; end if;
  if pg_temp.pode(v_vol, v_top) <> 'true' then raise exception 'FALHOU R4 (vol igreja)'; end if;
  if pg_temp.pode(v_vol, 'g2-igreja:' || v_outra) <> 'false' then raise exception 'FALHOU R4 (outra igreja)'; end if;
  if pg_temp.pode(v_vol, 'g2-conta:' || v_acc_vol) <> 'true' then raise exception 'FALHOU R4 (própria conta)'; end if;
  if pg_temp.pode(v_vol, 'g2-conta:' || v_acc_master) <> 'false' then raise exception 'FALHOU R4 (conta alheia)'; end if;
  if pg_temp.pode(v_vol, 'qualquer') <> 'false' then raise exception 'FALHOU R4 (lixo)'; end if;
  if pg_temp.pode('00000000-0000-4000-8000-0000000000aa', v_top) <> 'false' then raise exception 'FALHOU R4 (sem conta)'; end if;
  v_res := v_res || 'R4 quem lê ok; ';

  -- R5: RLS (o Realtime filtra assim): vol vê a igreja e a própria conta, não a do master; não grava
  v_r := pg_temp.g_como(v_vol, 'select string_agg(topico, '','' order by topico) from app.rt_sinais');
  if v_r <> 'g2-conta:' || v_acc_vol || ',' || v_top then raise exception 'FALHOU R5 (leitura): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('insert into app.rt_sinais (topico) values (%L) returning 1', 'g2-igreja:' || v_outra));
  if v_r not like 'X:%' then raise exception 'FALHOU R5 (insert): %', v_r; end if;
  v_r := pg_temp.g_como(v_vol, format('update app.rt_sinais set atualizado_em = now() where topico = %L returning 1', v_top));
  if v_r not like 'X:%' and v_r <> 'OK' then raise exception 'FALHOU R5 (update): %', v_r; end if;
  v_r := pg_temp.g_como('00000000-0000-4000-8000-0000000000aa', 'select count(*)::text from app.rt_sinais');
  if v_r <> '0' then raise exception 'FALHOU R5 (sem conta viu): %', v_r; end if;
  v_res := v_res || 'R5 RLS ok; ';

  -- R6: com os gatilhos ligados, gravar no mural continua funcionando (o sinal tem exception próprio e nunca derruba a gravação)
  v_r := pg_temp.g_como(v_master, format('select count(*)::text from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''recado'', ''TESTE RT1 b''))', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU R6: %', v_r; end if;
  v_res := v_res || 'R6 gravação ok; ';

  -- R7: reverter
  execute $r$-- MURAL_RT_1_reverter: tira os gatilhos, a tabela do Realtime e as funções. O app volta a atualizar só a cada 2 minutos.
-- app.rt_sinais só guarda "canal + hora" (sem dado pessoal, sem histórico), por isso pode sair.
drop trigger if exists g2_rt_mural on app.wall_posts;
drop trigger if exists g2_rt_mural on app.prayer_requests;
drop trigger if exists g2_rt_mural on app.wall_reactions;
drop trigger if exists g2_rt_mural on app.prayer_request_intercessions;
drop trigger if exists g2_rt_avisos on app.notifications;
do $p$
begin
  if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'app' and tablename = 'rt_sinais') then
    alter publication supabase_realtime drop table app.rt_sinais;
  end if;
end $p$;
drop table if exists app.rt_sinais;
drop function if exists private.v39_rt_mural_trg();
drop function if exists private.v39_rt_avisos_trg();
drop function if exists private.v39_rt_sinal(text);
drop function if exists private.v39_rt_pode(text);
$r$;
  if to_regclass('app.rt_sinais') is not null or exists (select 1 from pg_trigger where tgname in ('g2_rt_mural', 'g2_rt_avisos')) then raise exception 'FALHOU R7'; end if;
  v_r := pg_temp.g_como(v_master, format('select count(*)::text from jsonb_array_elements(app.v39_mural_post(%L::uuid, ''recado'', ''TESTE RT1 c''))', v_ch));
  if v_r like 'X:%' then raise exception 'FALHOU R7 (mural após reverter): %', v_r; end if;
  v_res := v_res || 'R7 reverter ok';

  raise exception 'TESTE MURAL_RT_1 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
