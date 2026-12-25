-- 6. Scheduled jobs: pg_cron -> pg_net -> Edge Functions, signed with the generated password.
-- The address comes from brain_settings, which the app fills in when the owner signs in. Until then they stop with a
-- clear error, so a copy can never call somebody else's project.

-- Edge Functions compare a digest, so the password itself never leaves the database.
create or replace function public.internal_secret_digest()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(ds.decrypted_secret, 'sha256'), 'hex')
    from vault.decrypted_secrets ds
   where ds.name = 'internal_cron_secret';
$$;
revoke all on function public.internal_secret_digest() from public, anon, authenticated;
grant execute on function public.internal_secret_digest() to service_role;

-- 3) Work queue: notes that need (re)embedding or (re)tagging. Edits bump content_updated_at.
create or replace function public.notes_needing_work(work text, max_rows int default 50)
returns table (note_id uuid)
language sql
stable
security invoker
set search_path = ''
as $$
  select n.id
  from public.notes n
  where case work
          when 'embed' then n.embedded_at is null or n.content_updated_at > n.embedded_at
          when 'tag'   then n.tagged_at   is null or n.content_updated_at > n.tagged_at
          else false
        end
  order by n.created_at
  limit greatest(1, least(max_rows, 500));
$$;
revoke all on function public.notes_needing_work(text, int) from public, anon;
grant execute on function public.notes_needing_work(text, int) to authenticated, service_role;

-- 5) Calling Edge Functions from SQL (pg_net), authenticated with the Vault secret.
create or replace function private.invoke_edge_function(fn text, body jsonb default '{}'::jsonb, timeout_ms int default 300000)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_base text;
  v_secret text;
  v_req bigint;
begin
  select b.project_url into v_base from public.brain_settings b where b.id;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'internal_cron_secret';
  if coalesce(v_base, '') = '' then
    raise exception 'The project address is missing: fill in hud/brain.config.ts and sign in to the app once';
  end if;
  if v_secret is null then
    raise exception 'The Vault secret internal_cron_secret is missing';
  end if;
  select net.http_post(
    url := v_base || '/functions/v1/' || fn,
    body := body,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-internal-secret', v_secret),
    timeout_milliseconds := timeout_ms
  ) into v_req;
  return v_req;
end;
$$;
revoke all on function private.invoke_edge_function(text, jsonb, int) from public, anon, authenticated;

-- 6) Nightly job at 03:00 in the owner's time zone. pg_cron runs in UTC, so it fires every hour and the guard
--    lets the right one through. 03:00, because in many places 02:00 is skipped or repeated when clocks change.
create or replace function private.run_nightly_update(force boolean default false)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not force and extract(hour from (now() at time zone public.brain_timezone())) <> 3 then
    return null;
  end if;
  return private.invoke_edge_function('nightly-update', jsonb_build_object('pass', 1, 'trigger', case when force then 'manual' else 'cron' end));
end;
$$;
revoke all on function private.run_nightly_update(boolean) from public, anon, authenticated;

select cron.schedule('brain-nightly-update', '0 * * * *', $$select private.run_nightly_update();$$);

-- Mondays at 08:00 in the owner's time zone. Goes through nightly-update, because weekly-review only accepts the owner's session.
create or replace function private.run_weekly_review(force boolean default false)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not force and (extract(isodow from (now() at time zone public.brain_timezone())) <> 1
                    or extract(hour from (now() at time zone public.brain_timezone())) <> 8) then
    return null;
  end if;
  return private.invoke_edge_function('nightly-update',
    jsonb_build_object('task', 'weekly_review', 'trigger', case when force then 'manual' else 'cron' end));
end;
$$;
revoke all on function private.run_weekly_review(boolean) from public, anon, authenticated;

select cron.schedule('brain-weekly-review', '0 * * * *', $$select private.run_weekly_review();$$);

-- Every 5 minutes: indexes whatever is still waiting. Does nothing when there is no backlog.
create or replace function public.request_embedding_run()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.chunks where embedding is null) then
    return false;
  end if;
  perform private.invoke_edge_function('embed-worker', '{"hop":0}'::jsonb, 60000);
  return true;
end;
$$;
revoke all on function public.request_embedding_run() from public, anon, authenticated;
grant execute on function public.request_embedding_run() to service_role;

-- Safety net: every 5 minutes, only does anything when chunks are waiting for embeddings.
select cron.schedule('brain-embed-backlog', '*/5 * * * *', $$select public.request_embedding_run();$$);
