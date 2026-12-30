-- LIC_ENVIO_1: envio por WhatsApp só com o módulo contratado (e o módulo do assunto). Igreja sem licença cadastrada segue como hoje.
-- Rode antes o LIC_ENVIO_1_teste_rollback.sql. Reverter: LIC_ENVIO_1_reverter.sql.
begin;
set local lock_timeout = '5s';
create function private.v39_lic_envio(p_church_id uuid, p_action text) returns boolean
language sql stable security definer set search_path = pg_catalog, private as $f$
  select private.v39_lic_escrita(p_church_id)   -- somente leitura, bloqueada e cancelada não enviam; carência envia
     and private.v39_lic_modulo(p_church_id, 'whatsapp')
     and case when p_action like 'kids\_%' then private.v39_lic_modulo(p_church_id, 'kids')
              when p_action like 'min\_%' then private.v39_lic_modulo(p_church_id, 'ministries')
              when p_action like 'treinamento\_%' then private.v39_lic_modulo(p_church_id, 'training')
              when p_action like 'gc\_%' then private.v39_lic_modulo(p_church_id, 'gcs')
              else true end
$f$;
revoke all on function private.v39_lic_envio(uuid, text) from public, anon, authenticated;
do $p$
declare r record; v_oid oid; v_def text;
begin
  for r in select * from (values
      ($x$app.edge_atend_enqueue_auto$x$, $x$if not found or not a.enabled then return 'desligada'; end if;$x$, $x$if not found or not a.enabled then return 'desligada'; end if; if not private.v39_lic_envio(p_church_id, p_action) then return 'sem_licenca'; end if; /* LIC_ENVIO_1 */$x$),
      ($x$app.edge_atend_claim_outbound$x$, $x$and msg.delivery_status = 'pending' and msg.send_after <= now()$x$, $x$and msg.delivery_status = 'pending' and msg.send_after <= now() and private.v39_lic_envio(msg.church_id, msg.metadata ->> 'automacao') /* LIC_ENVIO_1 */$x$),
      ($x$app.edge_atend_claim_group_outbound$x$, $x$and s.status = 'pending' and s.send_after <= now() and g.status = 'active'$x$, $x$and s.status = 'pending' and s.send_after <= now() and g.status = 'active' and private.v39_lic_envio(s.church_id, null) /* LIC_ENVIO_1 */$x$),
      ($x$app.v39_kids_message$x$, $x$if p ? 'para' then$x$, $x$if not private.v39_lic_envio(p_church_id, 'kids_mensagem') then k := null; end if; /* LIC_ENVIO_1: sem o módulo, segue o envio manual (sem_canal) */
    if p ? 'para' then$x$)) as t(f, de, para) loop
    select p.oid into strict v_oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = r.f;
    v_def := pg_get_functiondef(v_oid);
    if (length(v_def) - length(replace(v_def, r.de, ''))) / length(r.de) <> 1 then raise exception 'LIC_ENVIO_1: trecho nao encontrado em %', r.f; end if;
    execute replace(v_def, r.de, r.para);
  end loop;
end $p$;
commit;
