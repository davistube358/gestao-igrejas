-- COM_REC_1_aplicar: recorrência e mídia nos comunicados. Rode SÓ depois do teste passar e com aprovação do Diogo.
-- Depois de aplicar, publique a Edge atend (aceita a pasta 2gather-comunicados) e o front COM-REC-1.
begin;
do $a$ begin
  if to_regclass('app.atend_broadcasts') is null then raise exception 'COM_REC_1: falta a ATEND_WA_2'; end if;
  if exists (select 1 from information_schema.columns where table_schema='app' and table_name='atend_broadcasts' and column_name='series_id') then raise exception 'COM_REC_1 já está aplicado'; end if;
end $a$;
-- ═══ COM_REC_1: comunicado com recorrência e mídia (imagem, vídeo, PDF) (18/12/2026) ═══
-- Corpo único: o teste (rollback) e o aplicar usam o mesmo texto. Gerado por sql/gerar_com_rec1.sh.
-- Recorrência: cada repetição é um comunicado próprio (mesma série), criado com até 60 dias de antecedência; o agendador
--   (private.atend_tick -> atend_broadcast_run) mantém a série "esticada". Cancelar a série para de gerar e cancela as futuras.
-- Mídia: bucket novo privado 2gather-comunicados (<igreja>/<uuid>/<arquivo>); a Edge assina o link na hora de enviar.
--   Mídia vai só no WhatsApp (o aviso no app continua só texto).

-- 1) colunas e travas
alter table app.atend_broadcasts
  add column media_path text check (media_path is null or media_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$'),
  add column media_kind text check (media_kind in ('image','video','document')),
  add column media_name text check (media_name is null or char_length(media_name) <= 120),
  add column series_id uuid,
  add column recur_freq text check (recur_freq in ('daily','weekly','monthly')),
  add column recur_days smallint[],
  add column recur_until date,
  add column recur_count integer check (recur_count between 2 and 200),
  add column recur_index integer not null default 0 check (recur_index between 0 and 199),
  add column recur_stopped boolean not null default false,
  add constraint atend_broadcasts_media_chk check ((media_path is null) = (media_kind is null)),
  add constraint atend_broadcasts_recur_chk check ((series_id is null) = (recur_freq is null) and (recur_freq is null or recur_until is not null or recur_count is not null));
alter table app.atend_broadcasts drop constraint atend_broadcasts_body_chk,
  add constraint atend_broadcasts_body_chk
  check (char_length(body) <= 1000 and (length(btrim(body)) > 0 or image_path is not null or media_path is not null));
create unique index atend_broadcasts_series_idx on app.atend_broadcasts (series_id, recur_index) where series_id is not null;

-- 2) bucket e permissão de upload (quem tem atend.manage na igreja da pasta)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('2gather-comunicados', '2gather-comunicados', false, 16777216, array['image/jpeg','image/png','image/webp','video/mp4','application/pdf'])
on conflict (id) do nothing;

create or replace function private.v39_com_media_pode(p_name text) returns boolean
language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private', 'storage' as $f$
declare p text[] := storage.foldername(p_name); v_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if app.current_user_account_id() is null or p is null or coalesce(array_length(p, 1), 0) <> 2 or p[1] !~* v_re or p[2] !~* v_re then return false; end if;
  return app.can_access_storage_church(p[1]::uuid) and private.v39_pode(p[1]::uuid, 'atend.manage');
end $f$;
revoke all on function private.v39_com_media_pode(text) from public, anon;
grant execute on function private.v39_com_media_pode(text) to authenticated;

create policy v39_com_media_insert on storage.objects for insert to authenticated
  with check (bucket_id = '2gather-comunicados' and private.v39_com_media_pode(name));
create policy v39_com_media_select on storage.objects for select to authenticated
  using (bucket_id = '2gather-comunicados' and private.v39_com_media_pode(name));

-- 3) gera as próximas repetições da série (até 60 dias à frente, no máximo 200 por série)
create or replace function private.atend_series_extend(p_series uuid default null) returns integer
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare l app.atend_broadcasts; f app.atend_broadcasts; v_tz text; v_loc timestamp; v_next timestamp; v_n integer := 0; v_k integer;
  v_hor timestamptz := now() + interval '60 days';
begin
  for l in select distinct on (b.series_id) b.* from app.atend_broadcasts b
            where b.series_id is not null and not b.recur_stopped and (p_series is null or b.series_id = p_series)
            order by b.series_id, b.recur_index desc loop
    select * into f from app.atend_broadcasts where series_id = l.series_id and recur_index = 0;
    select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = l.church_id;
    loop
      exit when l.recur_index >= 199 or (l.recur_count is not null and l.recur_index + 1 >= l.recur_count);
      v_loc := l.scheduled_at at time zone v_tz;
      if l.recur_freq = 'daily' then v_next := v_loc + interval '1 day';
      elsif l.recur_freq = 'weekly' then
        v_next := v_loc;
        for v_k in 1 .. 7 loop
          v_next := v_next + interval '1 day';
          exit when extract(dow from v_next)::integer = any (l.recur_days::integer[]);
        end loop;
      else v_next := (f.scheduled_at at time zone v_tz) + make_interval(months => l.recur_index + 1);
      end if;
      exit when l.recur_until is not null and v_next::date > l.recur_until;
      exit when (v_next at time zone v_tz) > v_hor;
      insert into app.atend_broadcasts (church_id, title, body, audience, audience_ref, audience_people, scheduled_at, channels,
          media_path, media_kind, media_name, series_id, recur_freq, recur_days, recur_until, recur_count, recur_index,
          created_by_user_account_id, updated_by_user_account_id)
      values (l.church_id, l.title, l.body, l.audience, l.audience_ref, l.audience_people, v_next at time zone v_tz, l.channels,
          l.media_path, l.media_kind, l.media_name, l.series_id, l.recur_freq, l.recur_days, l.recur_until, l.recur_count, l.recur_index + 1,
          l.created_by_user_account_id, l.updated_by_user_account_id) returning * into l;
      v_n := v_n + 1;
    end loop;
  end loop;
  return v_n;
exception when others then raise warning 'COM_REC_1: serie (%)', sqlerrm; return v_n;
end $f$;
revoke all on function private.atend_series_extend(uuid) from public, anon, authenticated;

-- 4) salvar (novo e edição): mensagem pode ficar vazia quando há mídia; recorrência só ao criar; mídia: objeto = troca, null = tira, ausente = mantém
create or replace function app.atend_broadcast_save(p_church_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); v_id uuid := nullif(p ->> 'id', '')::uuid; b app.atend_broadcasts;
  v_aud text := p ->> 'publico'; v_ref uuid := nullif(p ->> 'publicoRef', '')::uuid; v_when timestamptz := nullif(p ->> 'quando', '')::timestamptz;
  v_people uuid[] := private.atend_people_arr(p -> 'pessoas'); v_msg text := btrim(coalesce(p ->> 'mensagem', ''));
  v_canais text[] := private.msg_canais(p); v_tz text; v_new uuid := gen_random_uuid();
  v_mid jsonb := case when p ? 'midia' then p -> 'midia' end; v_mp text; v_mk text; v_mn text; v_tem_mid boolean := false;
  v_rec jsonb := case when v_id is null and jsonb_typeof(p -> 'recorrencia') = 'object' then p -> 'recorrencia' end;
  v_freq text; v_dias smallint[]; v_ate date; v_qtd integer; v_dia_local date;
begin
  if length(btrim(coalesce(p ->> 'titulo', ''))) = 0 then perform app.raise_domain_error('REQUIRED_FIELD', 'Titulo obrigatorio'); end if;
  if char_length(v_msg) > 1000 or char_length(btrim(p ->> 'titulo')) > 120 then perform app.raise_domain_error('TEXT_INVALID', 'Texto longo demais'); end if;
  if jsonb_typeof(v_mid) = 'object' then
    v_mp := nullif(btrim(v_mid ->> 'caminho'), ''); v_mk := v_mid ->> 'tipo'; v_mn := nullif(left(btrim(coalesce(v_mid ->> 'nome', '')), 120), '');
    if v_mp is null or v_mk not in ('image','video','document') or v_mp !~ ('^' || p_church_id || '/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,80}$') then
      perform app.raise_domain_error('MEDIA_INVALID', 'Midia invalida'); end if;
    v_tem_mid := true;
  elsif v_id is not null and not (p ? 'midia') then
    select (media_path is not null) into v_tem_mid from app.atend_broadcasts where id = v_id and church_id = p_church_id;
  end if;
  if v_msg = '' and not coalesce(v_tem_mid, false) then perform app.raise_domain_error('REQUIRED_FIELD', 'Escreva a mensagem ou anexe uma midia'); end if;
  if v_msg = '' and 'app' = any (v_canais) then perform app.raise_domain_error('REQUIRED_FIELD', 'O aviso no app precisa de texto'); end if;
  if v_aud not in ('gc','ministry','group') then v_ref := null; end if;
  /* extras */ perform private.atend_broadcast_check_audience(p_church_id, v_aud, v_ref, v_people);
  if v_when is null or v_when < now() - interval '2 minutes' then perform app.raise_domain_error('WHEN_INVALID', 'Data e hora no futuro'); end if;
  select coalesce(nullif(timezone, ''), 'America/Sao_Paulo') into v_tz from app.churches where id = p_church_id;
  if v_rec is not null then
    v_freq := v_rec ->> 'freq'; v_dia_local := (v_when at time zone v_tz)::date;
    if v_freq is null or v_freq not in ('daily','weekly','monthly') then perform app.raise_domain_error('RECUR_INVALID', 'Frequencia invalida'); end if;
    v_ate := nullif(v_rec ->> 'ate', '')::date; v_qtd := nullif(v_rec ->> 'qtd', '')::integer;
    if v_ate is null and v_qtd is null then perform app.raise_domain_error('RECUR_END_REQUIRED', 'Informe ate quando repete'); end if;
    if v_qtd is not null and v_qtd not between 2 and 200 then perform app.raise_domain_error('RECUR_INVALID', 'Quantidade de 2 a 200'); end if;
    if v_ate is not null and (v_ate < v_dia_local or v_ate > v_dia_local + 730) then perform app.raise_domain_error('RECUR_INVALID', 'Data final invalida'); end if;
    if v_freq = 'weekly' then
      select coalesce(array_agg(distinct x::smallint order by x::smallint), '{}') into v_dias from jsonb_array_elements_text(coalesce(v_rec -> 'dias', '[]'::jsonb)) x where x ~ '^[0-6]$';
      if cardinality(v_dias) = 0 then v_dias := array[extract(dow from v_when at time zone v_tz)::smallint]; end if;
    end if;
  end if;
  if v_id is null then
    insert into app.atend_broadcasts (id, church_id, title, body, audience, audience_ref, audience_people, scheduled_at, channels, media_path, media_kind, media_name,
        series_id, recur_freq, recur_days, recur_until, recur_count, created_by_user_account_id, updated_by_user_account_id)
    values (v_new, p_church_id, btrim(p ->> 'titulo'), v_msg, v_aud, v_ref, v_people, v_when, v_canais, v_mp, v_mk, v_mn,
        case when v_rec is not null then v_new end, v_freq, v_dias, v_ate, v_qtd, v_me, v_me) returning * into b;
    if v_rec is not null then perform private.atend_series_extend(b.series_id); end if;
  else
    select * into b from app.atend_broadcasts where id = v_id and church_id = p_church_id for update;
    if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
    if b.status <> 'scheduled' then perform app.raise_domain_error('BROADCAST_LOCKED', 'Comunicado ja comecou ou foi cancelado'); end if;
    if b.source_type is not null then perform app.raise_domain_error('BROADCAST_FROM_EVENT', 'Este comunicado vem de um culto/evento: edite pela tela do evento'); end if;
    update app.atend_broadcasts set title = btrim(p ->> 'titulo'), body = v_msg, audience = v_aud, audience_ref = v_ref, audience_people = v_people, scheduled_at = v_when,
           channels = case when p ? 'canais' then v_canais else channels end,
           media_path = case when p ? 'midia' then v_mp else media_path end, media_kind = case when p ? 'midia' then v_mk else media_kind end,
           media_name = case when p ? 'midia' then v_mn else media_name end,
           updated_at = now(), updated_by_user_account_id = v_me where id = b.id returning * into b;
  end if;
  perform private.atend_log(p_church_id, 'broadcast', b.id, case when v_id is null then 'created' else 'updated' end, null,
    jsonb_build_object('publico', b.audience, 'quando', b.scheduled_at, 'pessoas', cardinality(b.audience_people), 'midia', b.media_kind, 'serie', b.recur_freq));
  return jsonb_build_object('id', b.id, 'serie', b.series_id, 'repeticoes', case when b.series_id is not null then (select count(*) from app.atend_broadcasts x where x.series_id = b.series_id) end);
end $f$;

-- 5) cancelar a série inteira (as repetições futuras; o que já saiu fica registrado)
create or replace function app.atend_broadcast_cancel_series(p_church_id uuid, p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private' as $f$
declare v_me uuid := private.atend_need(p_church_id, 'atend.manage'); b app.atend_broadcasts; r uuid; v_n integer := 0;
begin
  if length(btrim(coalesce(p_reason, ''))) < 3 then perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo'); end if;
  select * into b from app.atend_broadcasts where id = p_id and church_id = p_church_id;
  if not found then perform app.raise_domain_error('NOT_FOUND', 'Comunicado nao encontrado'); end if;
  if b.series_id is null then perform app.raise_domain_error('NOT_SERIES', 'Este comunicado nao e recorrente'); end if;
  update app.atend_broadcasts set recur_stopped = true where series_id = b.series_id and church_id = p_church_id;
  for r in select x.id from app.atend_broadcasts x where x.series_id = b.series_id and x.church_id = p_church_id
            and (x.status in ('scheduled','paused') or (x.id = p_id and x.status = 'sending')) order by x.scheduled_at loop
    perform app.atend_broadcast_cancel(p_church_id, r, p_reason); v_n := v_n + 1;
  end loop;
  perform private.atend_log(p_church_id, 'broadcast', b.series_id, 'series_cancelled', btrim(p_reason), jsonb_build_object('canceladas', v_n));
  return jsonb_build_object('ok', true, 'canceladas', v_n);
end $f$;
revoke all on function app.atend_broadcast_cancel_series(uuid, uuid, text) from public, anon;
grant execute on function app.atend_broadcast_cancel_series(uuid, uuid, text) to authenticated;

-- 6) trechos das funções existentes: lista, envio da mensagem (mídia) e agendador (estica as séries)
create or replace function pg_temp.troca(p_fn regprocedure, p_pares text[]) returns void language plpgsql as $tr$
  declare d text := pg_get_functiondef(p_fn); i integer; n integer;
  begin
    for i in 1 .. array_length(p_pares, 1) / 2 loop
      n := (length(d) - length(replace(d, p_pares[i*2-1], ''))) / length(p_pares[i*2-1]);
      if n <> 1 then raise exception 'COM_REC_1: % trecho % aparece % vez(es), esperado 1', p_fn, i, n; end if;
      d := replace(d, p_pares[i*2-1], p_pares[i*2]);
    end loop;
    execute d;
  end $tr$;
select pg_temp.troca('app.atend_broadcast_list(uuid)'::regprocedure, array[
  '''imagem'', b.image_path is not null,',
  '''imagem'', b.image_path is not null, ''midia'', case when b.media_path is not null then jsonb_build_object(''tipo'', b.media_kind, ''nome'', b.media_name) end, ''serie'', case when b.series_id is not null then jsonb_build_object(''id'', b.series_id, ''freq'', b.recur_freq, ''dias'', to_jsonb(b.recur_days), ''ate'', b.recur_until, ''qtd'', b.recur_count, ''indice'', b.recur_index, ''parada'', b.recur_stopped) end,',
  'limit 100) x',
  'limit 300) x']);
select pg_temp.troca('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure, array[
  'case when p_b.image_path is null then ''text'' else ''image'' end',
  'case when p_b.media_kind is not null then p_b.media_kind when p_b.image_path is null then ''text'' else ''image'' end',
  'case when p_b.image_path is not null then ''sto:2gather-media/'' || p_b.image_path end',
  'case when p_b.media_path is not null then ''sto:2gather-comunicados/'' || p_b.media_path when p_b.image_path is not null then ''sto:2gather-media/'' || p_b.image_path end']);
select pg_temp.troca('private.atend_broadcast_run()'::regprocedure, array[
  'for b in select * from app.atend_broadcasts where status in (''scheduled'',''sending'') and scheduled_at <= now() order by scheduled_at for update skip locked loop',
  'perform private.atend_series_extend();
    for b in select * from app.atend_broadcasts where status in (''scheduled'',''sending'') and scheduled_at <= now() order by scheduled_at for update skip locked loop']);

commit;

-- conferência (tudo deve vir true)
select (select count(*) from information_schema.columns where table_schema='app' and table_name='atend_broadcasts' and column_name in ('media_path','media_kind','media_name','series_id','recur_freq','recur_days','recur_until','recur_count','recur_index','recur_stopped')) = 10 as colunas,
       exists (select 1 from storage.buckets where id='2gather-comunicados' and not public) as bucket,
       position('atend_series_extend' in pg_get_functiondef('private.atend_broadcast_run()'::regprocedure)) > 0 as agendador,
       has_function_privilege('authenticated','app.atend_broadcast_cancel_series(uuid,uuid,text)','execute') and not has_function_privilege('anon','app.atend_broadcast_cancel_series(uuid,uuid,text)','execute') as permissoes;
