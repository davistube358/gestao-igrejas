-- CAT_FUNC_1: TESTE COM ROLLBACK (nada é gravado). Rodar o arquivo inteiro de uma vez.
create temp table t_antes(acc uuid, ch uuid, code text, pode boolean) on commit drop;
create temp table t_alvo on commit drop as
  select distinct ua.id acc, ua.auth_user_id uid, c.church_id ch, ua.username
    from app.user_accounts ua join app.church_user_access c on c.user_account_id = ua.id and c.status = 'active'
   where ua.status = 'active' and (c.church_id = 'dec0de00-0000-4000-8000-000000000001'
      or private.v39_pastor_presidente(ua.id, c.church_id));
do $p$
declare r record;
begin
  for r in select * from t_alvo loop
    perform set_config('request.jwt.claim.sub', r.uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', r.uid, 'role', 'authenticated')::text, true);
    insert into t_antes select r.acc, r.ch, p.code, app.has_permission(p.code, r.ch, null, null) from app.permissions p where p.is_active;
  end loop;
end $p$;

-- Etapa 1: cadastro descritivo de funções (NÃO participa de nenhuma decisão de acesso)
create table if not exists app.function_catalog (
  code text primary key,
  area text not null,
  title text not null,
  detail text not null,
  how_released text[] not null check (how_released <@ array['todos','nivel','vinculo','adicional','master']),
  where_text text not null,
  where_target text check (where_target in ('usuarios')),
  sort_order int not null,
  is_active boolean not null default true,
  updated_at timestamptz not null default now());

create table if not exists app.permission_no_effect (
  permission_id uuid primary key references app.permissions(id),
  note text not null,
  checked_at timestamptz not null default now(),
  is_active boolean not null default true);

create table if not exists app.permission_text_history (
  id uuid primary key default gen_random_uuid(),
  permission_id uuid not null references app.permissions(id),
  old_name text not null,
  old_description text,
  changed_at timestamptz not null default now(),
  origin text not null);
create index if not exists permission_text_history_perm_ix on app.permission_text_history (permission_id);

alter table app.function_catalog enable row level security;
alter table app.permission_no_effect enable row level security;
alter table app.permission_text_history enable row level security;
revoke all on app.function_catalog, app.permission_no_effect, app.permission_text_history from anon, authenticated;

insert into app.function_catalog (code, area, title, detail, how_released, where_text, where_target, sort_order) values
  ('F01', 'Comunicação', 'Ver o mural, publicar recado e pedir oração', 'Todos os usuários ativos da igreja.', array['todos'], 'Já vale para todos', null, 10),
  ('F02', 'Comunicação', 'Apagar mensagem do mural', 'O autor, o Pastor e o Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 20),
  ('F03', 'Lar de Vida', 'Participar das visitas', 'Discípulo, voluntário do Lar de Vida ou quem for liberado na ficha. O bloqueio na ficha vale acima de tudo.', array['nivel'], 'Nível da pessoa, em Usuários', 'usuarios', 30),
  ('F04', 'Lar de Vida', 'Cuidar do Lar de Vida do GC', 'Líder e co-líder, só no próprio GC. Para eles executarem a visita, o Master libera na ficha.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 40),
  ('F05', 'Página pública e pedidos do site', 'Editar a página pública', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 50),
  ('F06', 'Página pública e pedidos do site', 'Palavra do pastor', 'Pastor e Master.', array['nivel'], 'Nível da pessoa, em Usuários', 'usuarios', 60),
  ('F07', 'Página pública e pedidos do site', 'Pedidos: quero ser membro', 'Secretaria, Pastor e Master.', array['adicional','nivel'], 'Ficha da pessoa, em Usuários', 'usuarios', 70),
  ('F08', 'Página pública e pedidos do site', 'Pedidos de oração', 'Pastor e Master.', array['nivel'], 'Nível da pessoa, em Usuários', 'usuarios', 80),
  ('F09', 'Página pública e pedidos do site', 'Pedidos: quero servir', 'Líder ou auxiliar do ministério, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 90),
  ('F10', 'Página pública e pedidos do site', 'Pedidos: quero conhecer um GC', 'Líder do GC, supervisor e pastor do setor, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 100),
  ('F11', 'GC, ministérios e agenda', 'Fila de encaminhamento de visitantes', 'Supervisor do setor, Pastor e Master.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 110),
  ('F12', 'GC, ministérios e agenda', 'Vaquinha: abrir, registrar pagamento, estornar e pedir verba', 'Líder ou auxiliar do ministério e quem gerencia Ministérios.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 120),
  ('F13', 'GC, ministérios e agenda', 'Bloquear a agenda', 'Líder de GC ou de ministério bloqueia a própria. Cultos e a igreja toda: quem cria cultos.', array['vinculo','nivel'], 'No cadastro do GC, do ministério ou do setor', null, 130),
  ('F14', 'Ministérios: músicas e escala', 'Ver o repertório e sugerir músicas', 'Quem é da equipe do ministério e quem gerencia Ministérios.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 140),
  ('F15', 'Ministérios: músicas e escala', 'Cadastrar músicas, avaliar sugestões e orientar o culto', 'Líder ou auxiliar do ministério e quem gerencia Ministérios.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 150),
  ('F16', 'Gabinete, planejamento e Instituto', 'Mudar a própria agenda pastoral', 'Só o dono da agenda. Quem recebe “atender” se escolhe na aba Módulos; quem atende vê a agenda dos outros sem alterar.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 160),
  ('F17', 'Gabinete, planejamento e Instituto', 'Registrar o atendimento como realizado ou falta', 'Só o pastor dono da agenda. Quem marca pode agendar e confirmar.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 170),
  ('F18', 'Gabinete, planejamento e Instituto', 'Ler e imprimir as anotações do atendimento', 'Só quem atendeu.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 180),
  ('F19', 'Gabinete, planejamento e Instituto', 'Planejamento: compromissos e ações do GC', 'O líder cria compromissos só nas suas áreas. Ações e reuniões do GC: a liderança do GC.', array['vinculo'], 'No cadastro do GC, do ministério ou do setor', null, 190),
  ('F20', 'Gabinete, planejamento e Instituto', 'Prontuário e nomes de pacientes do Instituto', 'Só o Profissional de saúde. O Master não vê.', array['adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 200),
  ('F21', 'Estoque e usuários', 'Aprovar contagem de inventário', 'Tesouraria, Pastor e Master.', array['adicional','nivel'], 'Ficha da pessoa, em Usuários', 'usuarios', 210),
  ('F22', 'Estoque e usuários', 'Convidar pessoa para o app', 'Quem pode aprovar cadastros.', array['nivel'], 'Nível da pessoa, em Usuários', 'usuarios', 220),
  ('F23', 'Estoque e usuários', 'Desbloquear conta travada por senha errada', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 230),
  ('F24', 'Estoque e usuários', 'Dar o nível Pastor', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 240),
  ('F25', 'Estoque e usuários', 'Dar Tesouraria, Secretaria, Profissional de saúde ou Gestor do Atendimento', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 250),
  ('F26', 'Administração', 'Quem está usando o app', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 260),
  ('F27', 'Administração', 'Salvar as Configurações da igreja', 'Só o Master. O Pastor vê, sem alterar.', array['master'], 'Não se libera: só o Master faz', null, 270),
  ('F28', 'Administração', 'Privacidade (LGPD) e auditoria', 'Só o Master.', array['master'], 'Não se libera: só o Master faz', null, 280),
  ('F29', 'Financeiro e decisões reservadas', 'Ver o financeiro', 'Do Pastor, só quem tem o acesso financeiro e exclusões na ficha. Tesouraria e Secretaria seguem as próprias permissões.', array['adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 290),
  ('F30', 'Financeiro e decisões reservadas', 'Ver dízimos e ofertas de culto e de GC', 'Do Pastor, só quem tem o acesso financeiro e exclusões. Quem já lançava ou via por outra permissão continua igual.', array['adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 300),
  ('F31', 'Financeiro e decisões reservadas', 'Cadastrar contas e cadastros financeiros', 'Do Pastor, só quem tem o acesso financeiro e exclusões. O Master e a Tesouraria seguem como estavam.', array['adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 310),
  ('F32', 'Financeiro e decisões reservadas', 'Reabrir culto, evento ou encontro encerrado', 'O Master e o Pastor com acesso financeiro e exclusões.', array['master','adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 320),
  ('F33', 'Financeiro e decisões reservadas', 'Cancelar ou retomar a assinatura do 2Gather', 'O Master e o Pastor com acesso financeiro e exclusões.', array['master','adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 330),
  ('F34', 'Financeiro e decisões reservadas', 'Excluir agenda do Gabinete', 'O Master e o Pastor com acesso financeiro e exclusões, com confirmação e opção de reagendar.', array['master','adicional'], 'Ficha da pessoa, em Usuários', 'usuarios', 340),
  ('F35', 'Financeiro e decisões reservadas', 'Dar ao Pastor o acesso financeiro e exclusões', 'Só o Master, na ficha da pessoa que já é Pastor.', array['master'], 'Ficha da pessoa, em Usuários', 'usuarios', 350)
on conflict (code) do update set area = excluded.area, title = excluded.title, detail = excluded.detail, how_released = excluded.how_released,
  where_text = excluded.where_text, where_target = excluded.where_target, sort_order = excluded.sort_order, updated_at = now();

create or replace function app.v39_function_catalog_get(p_church_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $f$
begin
  if app.current_user_account_id() is null or not private.has_active_profile_in_church(p_church_id, array['master','pastor']) then
    perform app.raise_domain_error('PERMISSION_DENIED', 'Somente master ou pastor');
  end if;
  return jsonb_build_object(
    'itens', coalesce((select jsonb_agg(jsonb_build_object('code', c.code, 'area', c.area, 'titulo', c.title, 'detalhe', c.detail,
                         'como', to_jsonb(c.how_released), 'onde', c.where_text, 'alvo', c.where_target) order by c.sort_order)
                       from app.function_catalog c where c.is_active), '[]'::jsonb),
    'semEfeito', coalesce((select jsonb_agg(p.code order by p.code) from app.permission_no_effect n
                           join app.permissions p on p.id = n.permission_id where n.is_active), '[]'::jsonb));
end $f$;
revoke all on function app.v39_function_catalog_get(uuid) from public, anon;
grant execute on function app.v39_function_catalog_get(uuid) to authenticated;

-- Etapa 1B: só o Master marca/desmarca "acesso financeiro e exclusões" de quem é Pastor
create or replace function app.v39_pastor_marca_get(p_church_id uuid, p_user_account_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $f$
declare v_cua uuid;
begin
  perform private.v39_perfis_need_master(p_church_id);
  select c.id into v_cua from app.church_user_access c
   where c.church_id = p_church_id and c.user_account_id = p_user_account_id and c.status = 'active'
     and (c.ended_at is null or c.ended_at > now()) limit 1;
  return jsonb_build_object(
    'ehPastor', exists (select 1 from app.user_profile_assignments u join app.access_profiles a on a.id = u.profile_id
                         where u.church_user_access_id = v_cua and a.code = 'pastor' and u.valid_from <= now() and (u.valid_until is null or u.valid_until > now())),
    'marcado', exists (select 1 from app.user_profile_assignments u join app.access_profiles a on a.id = u.profile_id
                        where u.church_user_access_id = v_cua and a.code = 'senior_pastor' and u.valid_from <= now() and (u.valid_until is null or u.valid_until > now())));
end $f$;

create or replace function app.v39_pastor_marca_set(p_church_id uuid, p_user_account_id uuid, p_ligar boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_me uuid; v_cua uuid; v_prof uuid; v_estado jsonb;
begin
  v_me := private.v39_perfis_need_master(p_church_id);
  if p_ligar is null or length(trim(coalesce(p_reason, ''))) < 3 then
    perform app.raise_domain_error('VALIDATION_ERROR', 'Informe o motivo');
  end if;
  select c.id into v_cua from app.church_user_access c
   where c.church_id = p_church_id and c.user_account_id = p_user_account_id and c.status = 'active'
     and (c.ended_at is null or c.ended_at > now()) limit 1 for update;
  if v_cua is null then perform app.raise_domain_error('NOT_FOUND', 'Pessoa sem acesso ativo nesta igreja'); end if;
  select id into v_prof from app.access_profiles where code = 'senior_pastor' and church_id is null and is_active;
  v_estado := app.v39_pastor_marca_get(p_church_id, p_user_account_id);
  if p_ligar and not (v_estado->>'ehPastor')::boolean then
    perform app.raise_domain_error('VALIDATION_ERROR', 'Só quem é Pastor pode receber este acesso');
  end if;
  if (v_estado->>'marcado')::boolean = p_ligar then return v_estado; end if;
  if p_ligar then
    insert into app.user_profile_assignments (church_user_access_id, profile_id, is_primary, valid_from, assigned_by_user_account_id, assignment_reason)
    values (v_cua, v_prof, false, now(), v_me, trim(p_reason));
  else
    update app.user_profile_assignments set valid_until = greatest(valid_from, now())
     where church_user_access_id = v_cua and profile_id = v_prof and (valid_until is null or valid_until > now());
  end if;
  insert into app.access_history (action, church_id, church_user_access_id, user_account_id, performed_by_user_account_id, reason, metadata)
  values (case when p_ligar then 'profile_assigned' else 'profile_removed' end, p_church_id, v_cua, p_user_account_id, v_me, trim(p_reason),
          jsonb_build_object('profile', 'senior_pastor', 'secundario', true, 'origem', 'CAT_FUNC_1'));
  return app.v39_pastor_marca_get(p_church_id, p_user_account_id);
end $f$;
revoke all on function app.v39_pastor_marca_get(uuid, uuid), app.v39_pastor_marca_set(uuid, uuid, boolean, text) from public, anon;
grant execute on function app.v39_pastor_marca_get(uuid, uuid), app.v39_pastor_marca_set(uuid, uuid, boolean, text) to authenticated;

-- Etapa 2: funções conferidas sem uso (nada é desligado nem apagado) e textos com acento
insert into app.permission_no_effect (permission_id, note)
select p.id, 'Código não citado em funções, políticas, app nem Edge (24/12/2026)' from app.permissions p
 where p.code in ('access.approve', 'access.manage', 'events.create', 'events.financial.report', 'events.participants.manage', 'events.update', 'events.view', 'financial.audit', 'financial.commitments.audit', 'financial.commitments.export', 'financial.expenses.audit', 'financial.expenses.export', 'financial.export', 'financial.integrity.audit', 'financial.sources.create', 'institute.results.manage', 'people.merge', 'pharmacy.deliveries.cancel', 'pharmacy.export', 'solidarity_inventory.counts.manage', 'solidarity_inventory.export', 'solidarity_inventory.lots.manage', 'solidarity_inventory.movements.create', 'solidarity_inventory.movements.reverse', 'solidarity_market.export')
on conflict (permission_id) do nothing;

do $x$
declare r record; w record; v_n text; v_d text;
begin
  for r in select id, name, description from app.permissions where is_active loop
    v_n := r.name; v_d := r.description;
    for w in select * from (values
    ('alteracoes','alterações'),
    ('anotacoes','anotações'),
    ('apos','após'),
    ('aprovacao','aprovação'),
    ('atualizacoes','atualizações'),
    ('auditavel','auditável'),
    ('autenticacao','autenticação'),
    ('automatico','automático'),
    ('beneficiarios','beneficiários'),
    ('cartoes','cartões'),
    ('comunicacao','comunicação'),
    ('comunicacoes','comunicações'),
    ('conciliacao','conciliação'),
    ('conciliacoes','conciliações'),
    ('concluida','concluída'),
    ('conclusao','conclusão'),
    ('configuracoes','configurações'),
    ('configuraveis','configuráveis'),
    ('confirmacoes','confirmações'),
    ('correcao','correção'),
    ('designacao','designação'),
    ('exclusao','exclusão'),
    ('farmacia','farmácia'),
    ('fisica','física'),
    ('funcoes','funções'),
    ('governanca','governança'),
    ('habilitacoes','habilitações'),
    ('historico','histórico'),
    ('historicos','históricos'),
    ('horario','horário'),
    ('horarios','horários'),
    ('inscricoes','inscrições'),
    ('inventarios','inventários'),
    ('liberacao','liberação'),
    ('liquidacoes','liquidações'),
    ('logica','lógica'),
    ('matriculas','matrículas'),
    ('migracao','migração'),
    ('ministerio','ministério'),
    ('ministerios','ministérios'),
    ('modulo','módulo'),
    ('modulos','módulos'),
    ('nao','não'),
    ('notificacoes','notificações'),
    ('ocorrencias','ocorrências'),
    ('operacoes','operações'),
    ('oracao','oração'),
    ('participacoes','participações'),
    ('pendencias','pendências'),
    ('periodo','período'),
    ('periodos','períodos'),
    ('permissao','permissão'),
    ('presenca','presença'),
    ('presencas','presenças'),
    ('propria','própria'),
    ('publicacoes','publicações'),
    ('reconciliacao','reconciliação'),
    ('recorrencias','recorrências'),
    ('redefinicao','redefinição'),
    ('referencia','referência'),
    ('referencias','referências'),
    ('relatorio','relatório'),
    ('relatorios','relatórios'),
    ('repositorios','repositórios'),
    ('responsaveis','responsáveis'),
    ('responsavel','responsável'),
    ('retencao','retenção'),
    ('reuniao','reunião'),
    ('saida','saída'),
    ('saidas','saídas'),
    ('sensiveis','sensíveis'),
    ('solicitacao','solicitação'),
    ('solicitacoes','solicitações'),
    ('solidaria','solidária'),
    ('solidario','solidário'),
    ('solidarios','solidários'),
    ('transferencias','transferências'),
    ('unica','única'),
    ('usuario','usuário'),
    ('usuarios','usuários'),
    ('versoes','versões'),
    ('vinculo','vínculo'),
    ('vinculos','vínculos'),
    ('voluntarios','voluntários')) t(sem, com) loop
      v_n := regexp_replace(v_n, '\m' || w.sem || '\M', w.com, 'g');
      v_n := regexp_replace(v_n, '\m' || upper(left(w.sem,1)) || substr(w.sem,2) || '\M', upper(left(w.com,1)) || substr(w.com,2), 'g');
      v_d := regexp_replace(v_d, '\m' || w.sem || '\M', w.com, 'g');
      v_d := regexp_replace(v_d, '\m' || upper(left(w.sem,1)) || substr(w.sem,2) || '\M', upper(left(w.com,1)) || substr(w.com,2), 'g');
    end loop;
    if v_d <> '' and v_d !~ '[.!?:)]\s*$' then v_d := v_d || '.'; end if;
    if v_n is distinct from r.name or v_d is distinct from r.description then
      insert into app.permission_text_history (permission_id, old_name, old_description, origin) values (r.id, r.name, r.description, 'CAT_FUNC_1');
      update app.permissions set name = v_n, description = v_d where id = r.id;
    end if;
  end loop;
end $x$;

do $t$
declare
  c_demo constant uuid := 'dec0de00-0000-4000-8000-000000000001';
  r record; m record; pa record; d record; v jsonb; ok int := 0; falhas text := ''; n int;
begin
  select * into m from t_alvo where username = 'treino.master' and ch = c_demo;
  select * into pa from t_alvo where username = 'demo.ricardo' and ch = c_demo;
  select * into d from t_alvo where username = 'demo.lucas' and ch = c_demo;
  if m.acc is null or pa.acc is null or d.acc is null then raise exception 'TESTE CAT_FUNC_1: usuarios da Demo nao encontrados'; end if;

  -- 1) ninguém ganhou nem perdeu acesso
  n := 0;
  for r in select * from t_alvo loop
    perform set_config('request.jwt.claim.sub', r.uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', r.uid, 'role', 'authenticated')::text, true);
    n := n + (select count(*) from t_antes a where a.acc = r.acc and a.ch = r.ch and a.pode is distinct from app.has_permission(a.code, r.ch, null, null));
  end loop;
  if n = 0 then ok := ok + 1; else falhas := falhas || ' [1 acessos mudaram: ' || n || ']'; end if;

  -- 2) catálogo lido pelo Master; negado ao discípulo
  perform set_config('request.jwt.claim.sub', m.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', m.uid, 'role', 'authenticated')::text, true);
  v := app.v39_function_catalog_get(c_demo);
  if jsonb_array_length(v->'itens') = 35 and jsonb_array_length(v->'semEfeito') = 25 then ok := ok + 1;
  else falhas := falhas || ' [2 itens=' || jsonb_array_length(v->'itens') || ' semEfeito=' || jsonb_array_length(v->'semEfeito') || ']'; end if;
  perform set_config('request.jwt.claim.sub', d.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', d.uid, 'role', 'authenticated')::text, true);
  begin perform app.v39_function_catalog_get(c_demo); falhas := falhas || ' [3 discipulo leu]';
  exception when others then ok := ok + 1; end;

  -- 4) pastor não se marca sozinho
  perform set_config('request.jwt.claim.sub', pa.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', pa.uid, 'role', 'authenticated')::text, true);
  begin perform app.v39_pastor_marca_set(c_demo, pa.acc, true, 'teste'); falhas := falhas || ' [4 pastor marcou]';
  exception when others then ok := ok + 1; end;

  -- 5..7) Master: quem não é Pastor é recusado; sem motivo é recusado; marca o Pastor
  perform set_config('request.jwt.claim.sub', m.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', m.uid, 'role', 'authenticated')::text, true);
  begin perform app.v39_pastor_marca_set(c_demo, d.acc, true, 'teste'); falhas := falhas || ' [5 nao-pastor marcado]';
  exception when others then ok := ok + 1; end;
  begin perform app.v39_pastor_marca_set(c_demo, pa.acc, true, ' '); falhas := falhas || ' [6 sem motivo]';
  exception when others then ok := ok + 1; end;
  v := app.v39_pastor_marca_set(c_demo, pa.acc, true, 'teste CAT_FUNC_1');
  if (v->>'marcado')::boolean and private.v39_pastor_presidente(pa.acc, c_demo) then ok := ok + 1; else falhas := falhas || ' [7 nao marcou]'; end if;
  perform set_config('request.jwt.claim.sub', pa.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', pa.uid, 'role', 'authenticated')::text, true);
  if app.has_permission('financial.reports.view', c_demo, null, null) then ok := ok + 1; else falhas := falhas || ' [8 marcado sem financeiro]'; end if;

  -- 9) desmarca e volta exatamente ao que era
  perform set_config('request.jwt.claim.sub', m.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', m.uid, 'role', 'authenticated')::text, true);
  v := app.v39_pastor_marca_set(c_demo, pa.acc, false, 'teste CAT_FUNC_1');
  perform set_config('request.jwt.claim.sub', pa.uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', pa.uid, 'role', 'authenticated')::text, true);
  select count(*) into n from t_antes a where a.acc = pa.acc and a.ch = c_demo and a.pode is distinct from app.has_permission(a.code, c_demo, null, null);
  if not (v->>'marcado')::boolean and n = 0 then ok := ok + 1; else falhas := falhas || ' [9 nao voltou: ' || n || ']'; end if;

  -- 10) só authenticated executa; tabelas fechadas
  if not has_function_privilege('anon', 'app.v39_pastor_marca_set(uuid,uuid,boolean,text)', 'execute')
     and not has_function_privilege('anon', 'app.v39_function_catalog_get(uuid)', 'execute')
     and not has_table_privilege('authenticated', 'app.function_catalog', 'select') then ok := ok + 1; else falhas := falhas || ' [10 grants]'; end if;

  raise exception 'TESTE CAT_FUNC_1 CONCLUIDO (nada foi gravado): % ok, falhas:%, textos corrigidos: %, amostra: %', ok,
    case when falhas = '' then ' nenhuma' else falhas end,
    (select count(*) from app.permission_text_history where origin = 'CAT_FUNC_1'),
    (select string_agg(x, ' | ') from (select h.old_name || ' -> ' || p.name x from app.permission_text_history h join app.permissions p on p.id = h.permission_id where h.old_name <> p.name order by p.name limit 6) s);
end $t$;
