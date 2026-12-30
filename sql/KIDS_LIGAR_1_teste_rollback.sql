-- TESTE KIDS_LIGAR_1: cria, confere e DESFAZ tudo (termina com raise exception).
create function private.v39_kids_ligar(p_church_id uuid) returns uuid
language plpgsql security definer set search_path = pg_catalog, private, app as $f$
declare v_me uuid := app.current_user_account_id(); m app.ministries;
begin
  -- sem usuário (script manual, rotina) não cria: o ministério precisa registrar quem criou
  if v_me is null or p_church_id is null then return null; end if;
  if not private.v39_lic_modulo(p_church_id, 'kids') or not private.v39_lic_escrita(p_church_id) then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended('2gather.kids_ligar:' || p_church_id::text, 0));
  if exists (select 1 from app.ministries x where x.church_id = p_church_id
              and (x.kind = 'kids' or (x.status <> 'closed' and lower(btrim(x.name)) = 'kids'))) then return null; end if;

  insert into app.ministries (church_id, name, status, starts_on, created_by_user_account_id, updated_by_user_account_id,
                              kind, follows_church_services, max_age_years)
  values (p_church_id, 'Kids', 'active', current_date, v_me, v_me, 'kids', true, 12)
  returning * into m;
  perform private.v39_min_hist(p_church_id, 'ministry', m.id, 'created', null, m.status, 'Módulo Kids ligado',
                               jsonb_build_object('kind', 'kids', 'origem', 'KIDS_LIGAR_1'));
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age, sort_order,
                              created_by_user_account_id, updated_by_user_account_id)
  values (p_church_id, m.id, 'Berçário', 'anos', 0, 2, 10, v_me, v_me),
         (p_church_id, m.id, 'Maternal', 'anos', 3, 5, 20, v_me, v_me),
         (p_church_id, m.id, 'Infantil', 'anos', 6, 12, 30, v_me, v_me);
  perform private.v39_min_backfill(m.id);
  return m.id;
end $f$;

create function private.v39_kids_ligar_trg() returns trigger
language plpgsql security definer set search_path = pg_catalog, private as $f$
begin
  perform private.v39_kids_ligar(new.church_id);
  return null;
end $f$;

revoke all on function private.v39_kids_ligar(uuid), private.v39_kids_ligar_trg() from public, anon, authenticated;

create trigger v39_kids_ligar after insert or update on private.plat_license_modules
for each row when (new.enabled and new.module_code in ('kids', 'ministries'))
execute function private.v39_kids_ligar_trg();

do $t$
declare
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid(); u3 uuid := gen_random_uuid();
  c1 uuid; c2 uuid; c3 uuid; j jsonb; v_ch uuid; v_ch2 uuid; v_b uuid; v_viver uuid; v_min uuid; ok text := '';
  v_cpf text; v_usados text[] := '{}'; v_cpfs text[] := '{}'; a int; b int; c int; d int;
begin
  for z in 1..2 loop
    loop
      select string_agg((floor(random() * 10))::int::text, '') into v_cpf from generate_series(1, 9);
      for i in 1..2 loop
        select v_cpf || (case when (sum(substr(v_cpf, g, 1)::int * (length(v_cpf) + 2 - g)) * 10) % 11 = 10 then 0 else (sum(substr(v_cpf, g, 1)::int * (length(v_cpf) + 2 - g)) * 10) % 11 end)::text
          into v_cpf from generate_series(1, length(v_cpf)) g;
      end loop;
      exit when app.is_valid_cpf(v_cpf) and not exists (select 1 from app.people where cpf = v_cpf) and not v_cpf = any (v_cpfs);
    end loop;
    v_cpfs := v_cpfs || v_cpf;
  end loop;
  insert into auth.users (id, email, email_confirmed_at, created_at) values
    (u1, 'kl.a@teste.invalid', now(), now()), (u2, 'kl.b@teste.invalid', now(), now());
  insert into private.plat_purchases (buyer_email, plan_code, modules, status, amount_cents, provider, provider_ref)
    values ('kl.a@teste.invalid', 'essencial', array['kids','whatsapp'], 'paid', 100, 'teste', 'kl1') returning id into c1;
  insert into private.plat_purchases (buyer_email, plan_code, status, amount_cents, provider, provider_ref)
    values ('kl.b@teste.invalid', 'essencial', 'paid', 100, 'teste', 'kl2') returning id into c2;

  -- 1) igreja só Kids
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  j := app.v39_igreja_criar(jsonb_build_object('compraId', c1, 'igreja', 'Igreja Só Kids Teste', 'cidade', 'Matão', 'uf', 'SP',
        'nome', 'Comprador Kids', 'cpf', v_cpfs[1], 'usuario', 'kl.comprador'));
  v_ch := (j->>'igrejaId')::uuid;
  select id into v_min from app.ministries where church_id = v_ch and kind = 'kids' and status = 'active';
  select count(*) into a from app.ministries where church_id = v_ch;
  select count(*) into b from app.kids_rooms where church_id = v_ch;
  if v_min is null or a <> 1 or b <> 3 then raise exception 'FALHA so kids: min % salas %', a, b; end if;
  j := app.v39_kids_rooms(v_ch, v_min);
  if j::text not like '%Maternal%' then raise exception 'FALHA salas na tela %', j; end if;
  if app.v39_min_list(v_ch)::text not like '%"kids"%' then raise exception 'FALHA lista de ministerios'; end if;
  ok := ok || 'só Kids: 1 ministério e 3 salas, visíveis ao Master; ';

  -- 2) religar não duplica
  update private.plat_license_modules set enabled = false where church_id = v_ch and module_code = 'kids';
  update private.plat_license_modules set enabled = true where church_id = v_ch and module_code = 'kids';
  select count(*) into a from app.ministries where church_id = v_ch;
  select count(*) into b from app.kids_rooms where church_id = v_ch;
  if a <> 1 or b <> 3 then raise exception 'FALHA duplicou %/%', a, b; end if;
  ok := ok || 'desligar e religar não duplica; ';

  -- 3) igreja sem Kids não ganha nada
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);
  j := app.v39_igreja_criar(jsonb_build_object('compraId', c2, 'igreja', 'Igreja Sem Kids Teste', 'cidade', 'Matão', 'uf', 'SP',
        'nome', 'Comprador Base', 'cpf', v_cpfs[2], 'usuario', 'kl.base'));
  v_ch2 := (j->>'igrejaId')::uuid;
  if exists (select 1 from app.ministries where church_id = v_ch2) then raise exception 'FALHA criou sem o modulo'; end if;
  ok := ok || 'sem o módulo: nada criado; ';

  -- 4) assinatura só leitura: não cria e não dá erro
  update private.plat_licenses set status = 'read_only' where church_id = v_ch2;
  insert into private.plat_license_modules (church_id, module_code, source)
    values (v_ch2, 'ministries', 'addon'), (v_ch2, 'kids', 'addon');
  if exists (select 1 from app.ministries where church_id = v_ch2) then raise exception 'FALHA criou em somente leitura'; end if;
  ok := ok || 'somente leitura: nada criado; ';

  -- 5) ministério geral já chamado Kids: não cria outro
  update private.plat_licenses set status = 'active' where church_id = v_ch2;
  insert into app.ministries (church_id, name, status, created_by_user_account_id, kind)
    values (v_ch2, 'Kids', 'active', app.current_user_account_id(), 'general');
  update private.plat_license_modules set enabled = true where church_id = v_ch2 and module_code = 'kids';
  select count(*) into a from app.ministries where church_id = v_ch2;
  if a <> 1 then raise exception 'FALHA duplicou nome Kids'; end if;
  ok := ok || 'já existe "Kids": não cria outro; ';

  -- 6) Viver: regravar os módulos não muda nada
  select id into v_viver from app.churches where name like 'Viver Church%';
  select count(*) into a from app.ministries where church_id = v_viver;
  select count(*) into b from app.kids_rooms where church_id = v_viver;
  update private.plat_license_modules set enabled = true where church_id = v_viver;
  select count(*) into c from app.ministries where church_id = v_viver;
  select count(*) into d from app.kids_rooms where church_id = v_viver;
  if a <> c or b <> d then raise exception 'FALHA mexeu na Viver % % % %', a, b, c, d; end if;
  ok := ok || 'Viver sem mudança (' || c || ' ministérios, ' || d || ' salas); ';

  -- 7) ninguém de fora chama direto
  if has_function_privilege('authenticated', 'private.v39_kids_ligar(uuid)', 'execute') then raise exception 'FALHA grant'; end if;
  ok := ok || 'função fechada';
  raise exception 'TESTE KIDS_LIGAR_1 CONCLUIDO (nada foi gravado): %', ok;
end $t$;
