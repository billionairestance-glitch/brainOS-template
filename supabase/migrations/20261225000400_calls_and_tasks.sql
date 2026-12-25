-- 4. Action items, tasks and planned calls.

-- mine   = the owner of the item is in owner_aliases, or is an attendee marked 'internal', or nobody is named
-- others = everyone else
create or replace function public.action_owner_scope(p_owner text, p_attendees jsonb default '[]'::jsonb)
returns text
language sql
stable
security invoker
set search_path = ''
as $$
  select case
    when nullif(btrim(p_owner), '') is null then 'mine'
    when exists (select 1 from public.owner_aliases o where lower(btrim(o.alias)) = lower(btrim(p_owner)))
      then 'mine'
    when exists (select 1 from jsonb_array_elements(coalesce(p_attendees, '[]'::jsonb)) a
                  where lower(a->>'role') = 'internal' and lower(btrim(a->>'name')) = lower(btrim(p_owner)))
      then 'mine'
    else 'others'
  end;
$$;
revoke all on function public.action_owner_scope(text, jsonb) from public, anon;
grant execute on function public.action_owner_scope(text, jsonb) to authenticated, service_role;

-- Calls -> tasks, your items only. A task's status and position are never overwritten: it only moves to done, or
-- back to todo, when the item on the call disagrees with it.
create or replace function private.sync_call_tasks(k public.calls)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  a jsonb;
  v_done boolean;
  v_title text;
begin
  select n.title into v_title from public.notes n where n.id = k.note_id;
  for a in select value from jsonb_array_elements(coalesce(k.action_items, '[]'::jsonb)) loop
    continue when nullif(a->>'id', '') is null or nullif(btrim(a->>'text'), '') is null;
    continue when public.action_owner_scope(a->>'owner', k.attendees) <> 'mine';
    v_done := coalesce((a->>'done')::boolean, false);
    insert into public.tasks as t (owner_id, title, description, status, due_date, client_id, source, call_id,
                                   action_item_id, completed_at)
    values (k.owner_id, a->>'text', 'From: ' || coalesce(v_title, 'a call'),
            case when v_done then 'done' else 'todo' end, public.try_date(a->>'due'), k.client_id, 'call',
            k.id, a->>'id', case when v_done then now() end)
    on conflict (call_id, action_item_id) do update
      set status       = case when v_done and t.status <> 'done' then 'done'
                              when not v_done and t.status = 'done' then 'todo'
                              else t.status end,
          completed_at = case when v_done then coalesce(t.completed_at, now()) else null end,
          due_date     = coalesce(t.due_date, excluded.due_date),
          client_id    = coalesce(t.client_id, excluded.client_id)
      where (v_done and t.status <> 'done') or (not v_done and t.status = 'done')
         or (t.due_date is null and excluded.due_date is not null)
         or (t.client_id is null and excluded.client_id is not null);
  end loop;
end;
$$;
revoke all on function private.sync_call_tasks(public.calls) from public, anon, authenticated;

create or replace function private.sync_tasks_from_call()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.sync_call_tasks(new);
  return new;
end;
$$;
revoke all on function private.sync_tasks_from_call() from public, anon, authenticated;

create trigger sync_tasks after insert or update of action_items, attendees, client_id on public.calls
  for each row execute function private.sync_tasks_from_call();

-- A new name for the owner ("This is me", or the name in brain.config.ts): the items saved under it become tasks too.
create or replace function private.sync_tasks_for_alias()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  k public.calls;
begin
  for k in
    select c.* from public.calls c
     where c.owner_id = new.owner_id
       and exists (select 1 from jsonb_array_elements(c.action_items) i where lower(btrim(i ->> 'owner')) = lower(btrim(new.alias)))
  loop
    perform private.sync_call_tasks(k);
  end loop;
  return null;
end;
$$;
revoke all on function private.sync_tasks_for_alias() from public, anon, authenticated;
create trigger sync_tasks after insert or update of alias on public.owner_aliases
  for each row execute function private.sync_tasks_for_alias();

-- Close (or reopen) an action item without hand-editing JSON.
create or replace function public.set_action_item_done(p_call_id uuid, p_item_id text, p_done boolean default true)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  with upd as (
    update public.calls k
       set action_items = (
         select jsonb_agg(case when a->>'id' = p_item_id
                               then a || jsonb_build_object('done', p_done, 'done_at', case when p_done then to_jsonb(now()) else 'null'::jsonb end)
                               else a end
                          order by ord)
         from jsonb_array_elements(k.action_items) with ordinality as e(a, ord))
     where k.id = p_call_id
       and exists (select 1 from jsonb_array_elements(k.action_items) a where a->>'id' = p_item_id)
    returning 1)
  select exists (select 1 from upd);
$$;
revoke all on function public.set_action_item_done(uuid, text, boolean) from public, anon;
grant execute on function public.set_action_item_done(uuid, text, boolean) to authenticated, service_role;

-- Board / list / calendar status changes. Also marks the source action item done (or reopens it).
create or replace function public.set_task_status(p_task_id uuid, p_status text, p_position double precision default null)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_prev text;
  v_call uuid;
  v_item text;
begin
  if p_status not in ('todo', 'in_progress', 'done') then
    raise exception 'status must be todo, in_progress or done';
  end if;
  select status, call_id, action_item_id into v_prev, v_call, v_item from public.tasks where id = p_task_id;
  if not found then return false; end if;

  update public.tasks
     set status = p_status,
         position = coalesce(p_position, position),
         completed_at = case when p_status = 'done' then coalesce(completed_at, now()) else null end
   where id = p_task_id;

  if v_call is not null and v_item is not null and ((p_status = 'done') <> (v_prev = 'done')) then
    perform public.set_action_item_done(v_call, v_item, p_status = 'done');
  end if;
  return true;
end;
$$;
revoke all on function public.set_task_status(uuid, text, double precision) from public, anon;
grant execute on function public.set_task_status(uuid, text, double precision) to authenticated, service_role;

create or replace function private.link_scheduled_call()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_at timestamptz;
begin
  if new.client_id is null then return new; end if;
  select s.occurred_at into v_at from public.sources s where s.id = new.source_id;
  if v_at is null then return new; end if;
  update public.scheduled_calls sc
     set status = 'done', call_id = new.id
   where sc.id = (
     select x.id from public.scheduled_calls x
      where x.owner_id = new.owner_id and x.client_id = new.client_id
        and x.status = 'scheduled' and x.call_id is null
        and x.starts_at between v_at - interval '3 hours' and v_at + interval '3 hours'
      order by abs(extract(epoch from x.starts_at - v_at))
      limit 1);
  return new;
end;
$$;
revoke all on function private.link_scheduled_call() from public, anon, authenticated;

create trigger link_scheduled_call after insert or update of client_id on public.calls
  for each row execute function private.link_scheduled_call();

-- true when any attendee is me: role 'internal' (Fathom: same company as the recorder), the owner's
-- auth email, or a name in owner_aliases. No attendees listed -> true (can't tell, so keep the note).
create or replace function public.is_owner_attendee(p_attendees jsonb)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_array_length(coalesce(p_attendees, '[]'::jsonb)) = 0
      or exists (
        select 1
          from jsonb_array_elements(p_attendees) a
         where lower(coalesce(a->>'role', '')) = 'internal'
            or lower(btrim(a->>'email')) = (
                 select lower(u.email) from auth.users u
                  where u.id = (select s.owner_user_id from private.app_settings s where s.id))
            or exists (select 1 from public.owner_aliases o where lower(btrim(o.alias)) = lower(btrim(a->>'name'))));
$$;
revoke all on function public.is_owner_attendee(jsonb) from public, anon, authenticated;
grant execute on function public.is_owner_attendee(jsonb) to service_role;

-- Deletes a note completely: its source, call, search data and tag links, and the framework or offer behind it.
-- Tasks made from the call go too when asked, otherwise they stay. All or nothing; row-level security applies.
create or replace function public.delete_note(p_note_id uuid, p_with_tasks boolean default false)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_source uuid;
begin
  select n.source_id into v_source from public.notes n where n.id = p_note_id;
  if not found then return false; end if;
  if p_with_tasks then
    delete from public.tasks t using public.calls k
     where t.call_id = k.id and (k.note_id = p_note_id or k.source_id = v_source);
  end if;
  delete from public.calls where note_id = p_note_id;
  delete from public.frameworks where note_id = p_note_id;
  delete from public.offers where note_id = p_note_id;
  delete from public.notes where id = p_note_id;
  delete from public.sources where id = v_source;
  return true;
end;
$$;
revoke all on function public.delete_note(uuid, boolean) from public, anon;
grant execute on function public.delete_note(uuid, boolean) to authenticated, service_role;

-- Deletes a task. One that came from a call is taken off the call's action items too, or it would come back.
create or replace function public.delete_task(p_task_id uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_call uuid;
  v_item text;
begin
  select t.call_id, t.action_item_id into v_call, v_item from public.tasks t where t.id = p_task_id;
  if not found then return false; end if;
  if v_call is not null and v_item is not null then
    update public.calls k
       set action_items = coalesce((select jsonb_agg(a order by ord) from jsonb_array_elements(k.action_items) with ordinality e(a, ord)
                                     where a ->> 'id' is distinct from v_item), '[]'::jsonb)
     where k.id = v_call;
  end if;
  delete from public.tasks where id = p_task_id;
  return true;
end;
$$;
revoke all on function public.delete_task(uuid) from public, anon;
grant execute on function public.delete_task(uuid) to authenticated, service_role;
