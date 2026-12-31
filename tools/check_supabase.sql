-- Supabase SQL Editor, disposable project ONLY, after server/supabase.sql.
-- Run the entire block before starting TABANG. No function or test row is kept.
do $check$
declare
  client_role text;
  sample constant jsonb := '{"probe":"synthetic","rows":[1,2]}'::jsonb;
begin
  if not (select relrowsecurity from pg_class where oid = 'public.tabang_study'::regclass) then
    raise exception 'Row-level security must be enabled on tabang_study';
  end if;
  foreach client_role in array array['anon', 'authenticated'] loop
    if has_table_privilege(client_role, 'public.tabang_study', 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
       or has_any_column_privilege(client_role, 'public.tabang_study', 'SELECT, INSERT, UPDATE') then
      raise exception 'Unexpected direct study access for %', client_role;
    end if;
  end loop;

  -- Use the same role and optimistic revision check as server/main.dart.
  -- This inner exception block is a subtransaction. Success *also* rolls back,
  -- even in an editor that automatically commits each statement.
  begin
    set local role service_role;
    if current_user <> 'service_role' then
      raise exception 'Could not assume the server role';
    end if;
    update public.tabang_study set revision = 1, payload = sample
      where id = 1 and revision = 0 and payload = '{}'::jsonb;
    if not found then
      raise exception 'Expected the untouched setup row. Use a fresh disposable project; do not reset a study.';
    end if;
    if not exists (select 1 from public.tabang_study where id = 1 and revision = 1 and payload = sample) then
      raise exception 'Synthetic read-back failed';
    end if;
    update public.tabang_study set revision = 1, payload = '{"probe":"stale"}'::jsonb
      where id = 1 and revision = 0;
    if found then
      raise exception 'A stale update unexpectedly matched';
    end if;
    raise exception using errcode = 'TB001', message = 'Rollback synthetic check';
  exception when sqlstate 'TB001' then
    null;
  end;

  if not exists (select 1 from public.tabang_study where id = 1 and revision = 0 and payload = '{}'::jsonb) then
    raise exception 'Could not confirm the empty setup row after rollback';
  end if;
end
$check$;
