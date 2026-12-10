-- ATEND_PODE_1 reverter. O app volta a descobrir o acesso pelo atend_channel_status (como antes).
begin;
drop function if exists app.atend_pode_ver(uuid);
commit;
