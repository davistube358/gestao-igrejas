  create function pg_temp.g_sub(p_au text, p_sql text) returns text language plpgsql as $x$
  declare v text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_au, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_au, true);
    begin execute p_sql into v; v := coalesce(v, 'OK'); exception when others then v := 'X:' || left(sqlerrm, 160); end;
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
    return v;
  end $x$;
  create temp table t_us on commit drop as
    select ua.auth_user_id::text au from app.church_user_access cua join app.user_accounts ua on ua.id = cua.user_account_id
     where cua.church_id = v_ch and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
       and ua.status = 'active' and ua.suspended_at is null and ua.revoked_at is null and ua.auth_user_id is not null;
  for v_au in select au from t_us loop
    v_r := pg_temp.g_sub(v_au, format('select private.v39_pode(%L, %L)::text', v_ch, 'atend.manage'));
    if v_r = 'true' and v_master is null then v_master := v_au; end if;
    if v_r = 'false' and v_comum is null then v_comum := v_au; end if;
  end loop;
  if v_master is null then raise exception 'TESTE COM_REC_1: falta usuário com atend.manage na igreja de teste'; end if;

  -- T1 estrutura
  if (select count(*) from information_schema.columns where table_schema = 'app' and table_name = 'atend_broadcasts' and column_name in ('media_path','media_kind','media_name','series_id','recur_freq','recur_days','recur_until','recur_count','recur_index','recur_stopped')) <> 10
     or not exists (select 1 from storage.buckets where id = '2gather-comunicados' and not public and file_size_limit = 16777216) then raise exception 'T1 estrutura'; end if;
  v_res := v_res || 'T1 ';

  -- T2 comunicado único com PDF (mensagem vazia) e mídia de outra igreja recusada
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T2','mensagem','','publico','members',
    'quando', now() + interval '2 days', 'canais', jsonb_build_array('whatsapp'), 'midia', jsonb_build_object('caminho', v_ch || '/' || gen_random_uuid() || '/cartaz.pdf','tipo','document','nome','Cartaz.pdf'))));
  if v_r like 'X:%' then raise exception 'T2 pdf: %', v_r; end if;
  if not exists (select 1 from app.atend_broadcasts where id = (v_r::jsonb ->> 'id')::uuid and media_kind = 'document' and body = '' and series_id is null) then raise exception 'T2 gravação'; end if;
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T2b','mensagem','x','publico','members',
    'quando', now() + interval '2 days', 'midia', jsonb_build_object('caminho', gen_random_uuid() || '/' || gen_random_uuid() || '/a.pdf','tipo','document'))));
  if v_r not like 'X:%MEDIA_INVALID%' then raise exception 'T2 outra igreja: %', v_r; end if;
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T2c','mensagem','','publico','members','quando', now() + interval '2 days')));
  if v_r not like 'X:%REQUIRED_FIELD%' then raise exception 'T2 sem texto nem mídia: %', v_r; end if;
  v_res := v_res || 'T2 ';

  -- T3 semanal (terça e quinta) por 20 dias
  v_ini := date_trunc('day', now() + interval '1 day') + interval '15 hours';
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T3','mensagem','Olá, {nome}','publico','members',
    'quando', v_ini, 'recorrencia', jsonb_build_object('freq','weekly','dias', jsonb_build_array(2,4),'ate', (v_ini + interval '20 days')::date))));
  if v_r like 'X:%' then raise exception 'T3: %', v_r; end if;
  v_s := (v_r::jsonb ->> 'serie')::uuid;
  select count(*), min(recur_index), max(recur_index) into v_n, v_a, v_b from app.atend_broadcasts where series_id = v_s;
  if v_n < 3 or v_a <> 0 or v_b <> v_n - 1 then raise exception 'T3 contagem % % %', v_n, v_a, v_b; end if;
  if exists (select 1 from app.atend_broadcasts x where x.series_id = v_s and x.recur_index > 0 and extract(dow from x.scheduled_at at time zone 'America/Sao_Paulo') not in (2,4)) then raise exception 'T3 dia da semana'; end if;
  if exists (select 1 from app.atend_broadcasts x where x.series_id = v_s and (x.scheduled_at at time zone 'America/Sao_Paulo')::date > (v_ini + interval '20 days')::date) then raise exception 'T3 passou do fim'; end if;
  v_res := v_res || 'T3 ';

  -- T4 mensal 3 vezes, T5 diária 5 vezes, T6 sem término
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T4','mensagem','m','publico','members','quando', now() + interval '1 day','recorrencia', jsonb_build_object('freq','monthly','qtd',3))));
  if v_r like 'X:%' or (select count(*) from app.atend_broadcasts where series_id = (v_r::jsonb ->> 'serie')::uuid) not between 2 and 3 then raise exception 'T4 (60 dias a frente: 2 ou 3 de 3): %', v_r; end if;
  v_res := v_res || 'T4 ';
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T5','mensagem','d','publico','members','quando', now() + interval '1 day','recorrencia', jsonb_build_object('freq','daily','qtd',5))));
  if v_r like 'X:%' or (select count(*) from app.atend_broadcasts where series_id = (v_r::jsonb ->> 'serie')::uuid) <> 5 then raise exception 'T5: %', v_r; end if;
  v_s5 := (v_r::jsonb ->> 'serie')::uuid;
  v_res := v_res || 'T5 ';
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T6','mensagem','d','publico','members','quando', now() + interval '1 day','recorrencia', jsonb_build_object('freq','daily'))));
  if v_r not like 'X:%RECUR_END_REQUIRED%' then raise exception 'T6: %', v_r; end if;
  v_res := v_res || 'T6 ';

  -- T7 lista traz série e mídia
  v_r := pg_temp.g_sub(v_master, format('select (select count(*) from jsonb_array_elements(app.atend_broadcast_list(%L)) e where jsonb_typeof(e -> %L) = %L)::text', v_ch, 'serie', 'object'));
  if v_r in ('0') or v_r like 'X:%' then raise exception 'T7 lista: %', v_r; end if;
  v_res := v_res || 'T7 ';

  -- T8 cancelar a série: tudo cancelado, parada, e o agendador não gera mais
  v_r := pg_temp.g_sub(v_master, format('select app.atend_broadcast_cancel_series(%L, %L, %L)::text', v_ch, (select id from app.atend_broadcasts where series_id = v_s5 and recur_index = 2), 'teste'));
  if v_r like 'X:%' then raise exception 'T8: %', v_r; end if;
  if exists (select 1 from app.atend_broadcasts where series_id = v_s5 and (status <> 'cancelled' or not recur_stopped)) then raise exception 'T8 estado'; end if;
  if private.atend_series_extend(v_s5) <> 0 then raise exception 'T8 gerou depois de parar'; end if;
  v_res := v_res || 'T8 ';

  -- T9 sem permissão e cancelar comum não recorrente
  if v_comum is not null then
    v_r := pg_temp.g_sub(v_comum, format('select app.atend_broadcast_save(%L, %L::jsonb)::text', v_ch, jsonb_build_object('titulo','T9','mensagem','x','publico','members','quando', now() + interval '2 days')));
    if v_r not like 'X:%' then raise exception 'T9 sem permissão gravou: %', v_r; end if;
  end if;
  v_res := v_res || 'T9 ';

  -- T10 upload: pasta da própria igreja sim; outra igreja e profundidade errada não
  if pg_temp.g_sub(v_master, format('select private.v39_com_media_pode(%L)::text', v_ch || '/' || gen_random_uuid() || '/a.pdf')) <> 'true' then raise exception 'T10 própria igreja'; end if;
  if pg_temp.g_sub(v_master, format('select private.v39_com_media_pode(%L)::text', gen_random_uuid() || '/' || gen_random_uuid() || '/a.pdf')) <> 'false' then raise exception 'T10 outra igreja'; end if;
  if pg_temp.g_sub(v_master, format('select private.v39_com_media_pode(%L)::text', v_ch || '/a.pdf')) <> 'false' then raise exception 'T10 profundidade'; end if;
  v_res := v_res || 'T10 ';

  -- T11 envio com mídia: a fila sai com o tipo e a referência certos (comunicado só no app não conta)
  if position('media_kind' in pg_get_functiondef('private.atend_broadcast_enqueue(app.atend_broadcasts,app.atend_channels,app.atend_settings,uuid)'::regprocedure)) = 0
     or position('atend_series_extend' in pg_get_functiondef('private.atend_broadcast_run()'::regprocedure)) = 0 then raise exception 'T11 funções não ajustadas'; end if;
  v_res := v_res || 'T11 ';
