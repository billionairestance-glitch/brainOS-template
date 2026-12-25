-- 1. Foundation: extensions, the owner, the app's name and time zone, shared helpers, secret protection.
-- One person owns a copy. Their user id is in private.app_settings, and every row carries it as owner_id.

create extension if not exists vector with schema extensions;
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Single-row settings table: who owns rows written by Edge Functions / cron (service role has no auth.uid()).
create table private.app_settings (
  id            boolean primary key default true check (id),
  owner_user_id uuid references auth.users(id) on delete set null,
  updated_at    timestamptz not null default now()
);
insert into private.app_settings (id) values (true) on conflict do nothing;
create index app_settings_owner_user_id_idx on private.app_settings (owner_user_id);
alter table private.app_settings enable row level security;
create policy app_settings_service_role_all on private.app_settings
  for all to service_role using (true) with check (true);

-- App name, owner name, time zone and project address, copied from hud/brain.config.ts by the app when the owner signs in. Nothing secret in here.
create table public.brain_settings (
  id         boolean primary key default true check (id),
  app_name   text not null default 'BrainOS' check (char_length(btrim(app_name)) between 1 and 40),
  owner_name text not null default '' check (char_length(owner_name) <= 80),
  time_zone  text not null default 'UTC',
  project_url text not null default '' check (project_url ~ '^(https://[a-z0-9.-]+|http://(127\.0\.0\.1|localhost|kong|host\.docker\.internal)(:[0-9]+)?)?$'),
  updated_at timestamptz not null default now()
);
comment on table public.brain_settings is 'App name, owner name, time zone and project address for the scheduled jobs and the bots. Edit hud/brain.config.ts instead: the app copies it here.';
insert into public.brain_settings (id) values (true) on conflict do nothing;
alter table public.brain_settings enable row level security;
revoke all on table public.brain_settings from public, anon, authenticated, service_role;
grant select on table public.brain_settings to authenticated, service_role;
create policy brain_settings_read on public.brain_settings for select to authenticated, service_role using (true);

create or replace function public.brain_timezone()
returns text language sql stable security invoker set search_path = ''
as $$ select coalesce((select b.time_zone from public.brain_settings b where b.id), 'UTC') $$;
revoke all on function public.brain_timezone() from public, anon;
grant execute on function public.brain_timezone() to authenticated, service_role;

create or replace function public.brain_app_name()
returns text language sql stable security invoker set search_path = ''
as $$ select coalesce((select b.app_name from public.brain_settings b where b.id), 'BrainOS') $$;
revoke all on function public.brain_app_name() from public, anon;
grant execute on function public.brain_app_name() to authenticated, service_role;

-- Owner only. A wrong time zone is refused, because every scheduled job depends on it.
create or replace function public.save_brain_settings(p_app_name text, p_time_zone text, p_project_url text, p_owner_name text default '')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from private.app_settings s where s.id and s.owner_user_id = auth.uid()) then
    raise exception 'Only the owner can change the settings' using errcode = '42501';
  end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names z where z.name = p_time_zone) then
    raise exception 'Unknown time zone: %', p_time_zone using errcode = '22023';
  end if;
  update public.brain_settings
     set app_name = btrim(p_app_name), time_zone = p_time_zone, project_url = p_project_url,
         owner_name = btrim(p_owner_name), updated_at = now()
   where id;
  -- Action items under this name are yours. A name you used before stays on the list.
  if btrim(p_owner_name) <> '' then
    insert into public.owner_aliases (owner_id, alias) values (auth.uid(), btrim(p_owner_name)) on conflict do nothing;
  end if;
end;
$$;
revoke all on function public.save_brain_settings(text, text, text, text) from public, anon, service_role;
grant execute on function public.save_brain_settings(text, text, text, text) to authenticated;

-- Becoming the owner: the first person who signs in claims the database, and from then on nobody can sign up.
-- It happens at sign-in, not at sign-up, so a mistyped email address can never lock the real owner out.
create or replace function public.brain_has_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from private.app_settings s where s.id and s.owner_user_id is not null);
$$;
revoke all on function public.brain_has_owner() from public;
grant execute on function public.brain_has_owner() to anon, authenticated, service_role;

-- 'claimed' = you just became the owner, 'owner' = you already were, 'taken' = somebody else is
create or replace function public.claim_brain()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select s.owner_user_id into v_owner from private.app_settings s where s.id for update; -- two people at once: one waits
  if v_owner = auth.uid() then return 'owner'; end if;
  if v_owner is not null then return 'taken'; end if;
  update private.app_settings set owner_user_id = auth.uid(), updated_at = now() where id;
  return 'claimed';
end;
$$;
revoke all on function public.claim_brain() from public, anon, service_role;
grant execute on function public.claim_brain() to authenticated;

create or replace function private.close_signups()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.brain_has_owner() then
    raise exception 'This app already has an owner. Sign-ups are closed.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function private.close_signups() from public, anon, authenticated;
create trigger close_signups before insert on auth.users
  for each row execute function private.close_signups();

-- Only the owner may use the Edge Functions with a session: they write with full rights on the owner's behalf
-- and spend the owner's AI quota.
create or replace function public.is_brain_owner(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.owner_user_id = uid from private.app_settings s where s.id), false);
$$;
revoke all on function public.is_brain_owner(uuid) from public, anon, authenticated;
grant execute on function public.is_brain_owner(uuid) to service_role;

-- updated_at maintenance
create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- owner_id resolution: the logged-in user, else the configured owner (for service-role writers).
create or replace function private.set_owner_id()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.owner_id is null then
    new.owner_id := coalesce(
      auth.uid(),
      (select s.owner_user_id from private.app_settings s where s.id)
    );
  end if;
  if new.owner_id is null then
    raise exception 'owner_id could not be resolved: sign in, or set private.app_settings.owner_user_id';
  end if;
  return new;
end;
$$;
revoke all on function private.set_owner_id() from public, anon, authenticated;

-- "2026-02-30" or "next week" as a due date becomes null instead of an error.
create or replace function public.try_date(p text)
returns date
language plpgsql
immutable
set search_path = ''
as $$
begin
  return case when p ~ '^\d{4}-\d{2}-\d{2}$' then p::date end;
exception when others then
  return null;
end;
$$;
revoke all on function public.try_date(text) from public, anon;
grant execute on function public.try_date(text) to authenticated, service_role;

-- No secrets in notes, enforced in the database too, for every way of writing (table editor, API, SQL, agents).
-- The ingest function already removes them; this is the safety net. Keep the patterns in step with
-- supabase/functions/_shared/secret-scanner.ts.
create or replace function private.redact_secrets(p text, out redacted text, out hits int)
language plpgsql
immutable
set search_path = ''
as $$
declare
  r record;
  n int;
begin
  redacted := p;
  hits := 0;
  if p is null or p = '' then
    return;
  end if;
  for r in
    select * from (values
      ('-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[^-]*-----END [A-Z0-9 ]*PRIVATE KEY-----', '[REDACTED_SECRET]', ''),
      ('\msk-ant-[A-Za-z0-9_-]{20,}',                                  '[REDACTED_SECRET]', ''),
      ('\msk-(proj-|svcacct-|admin-)?[A-Za-z0-9_-]{20,}',              '[REDACTED_SECRET]', ''),
      ('\m(sk|rk)_(live|test)_[A-Za-z0-9]{16,}',                       '[REDACTED_SECRET]', ''),
      ('\m(AKIA|ASIA|AGPA|AIDA|AROA)[0-9A-Z]{16}\M',                   '[REDACTED_SECRET]', ''),
      ('\mgh[pousr]_[A-Za-z0-9]{30,}',                                 '[REDACTED_SECRET]', ''),
      ('\mgithub_pat_[A-Za-z0-9_]{22,}',                               '[REDACTED_SECRET]', ''),
      ('\mglpat-[A-Za-z0-9_-]{20,}',                                   '[REDACTED_SECRET]', ''),
      ('\mxox[abposr]-[A-Za-z0-9-]{10,}',                              '[REDACTED_SECRET]', ''),
      ('https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+',           '[REDACTED_SECRET]', ''),
      ('\mAIza[0-9A-Za-z_-]{35}',                                      '[REDACTED_SECRET]', ''),
      ('\msb_secret_[A-Za-z0-9_-]{20,}',                               '[REDACTED_SECRET]', ''),
      ('\msbp_[a-f0-9]{40}',                                           '[REDACTED_SECRET]', ''),
      ('\mSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}',                 '[REDACTED_SECRET]', ''),
      ('\meyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}', '[REDACTED_SECRET]', ''),
      ('(\mBearer\s+)[A-Za-z0-9._~+/-]{20,}=*',                        '\1[REDACTED_SECRET]', ''),
      -- user:password@host -> keep user and host
      ('(\m[a-z][a-z0-9+.-]*://[^\s:@/]+:)[^\s@/\[][^\s@/]*@',          '\1[REDACTED_SECRET]@', 'i'),
      -- "password: x", "the password is x" (value must not already be redacted)
      ('(\m(password|passwd|passcode|pwd)\s*(is|=|:)\s*["'']?)[^\s"'',;\[][^\s"'',;]{5,}', '\1[REDACTED_SECRET]', 'i')
    ) v(pat, rep, flags)
  loop
    n := regexp_count(redacted, r.pat, 1, r.flags);
    if n > 0 then
      redacted := regexp_replace(redacted, r.pat, r.rep, 'g' || r.flags);
      hits := hits + n;
    end if;
  end loop;
end;
$$;
revoke all on function private.redact_secrets(text) from public, anon, authenticated;

-- ---------- secret redaction, same function as notes, sources and chunks ----------
create or replace function private.redact_row_secrets()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  res record;
  total int := 0;
begin
  if tg_table_name = 'notes' then
    select * into res from private.redact_secrets(new.title);   new.title   := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.summary); new.summary := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.body);    new.body    := res.redacted; total := total + res.hits;
  elsif tg_table_name = 'sources' then
    select * into res from private.redact_secrets(new.raw_content); new.raw_content := res.redacted; total := total + res.hits;
  elsif tg_table_name = 'chunks' then
    select * into res from private.redact_secrets(new.content); new.content := res.redacted; total := total + res.hits;
  elsif tg_table_name = 'agent_runs' then
    select * into res from private.redact_secrets(new.summary); new.summary := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.error);   new.error   := res.redacted; total := total + res.hits;
  elsif tg_table_name = 'agent_actions' then
    select * into res from private.redact_secrets(new.title);       new.title       := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.body);        new.body        := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.url);         new.url         := res.redacted; total := total + res.hits;
    select * into res from private.redact_secrets(new.review_note); new.review_note := res.redacted; total := total + res.hits;
  end if;

  if total > 0 then
    -- row may not exist yet (BEFORE INSERT), so reference it in details, not via FK
    insert into public.ingest_log (owner_id, level, event, details)
    values (new.owner_id, 'warn', 'secret_redacted_db',
            jsonb_build_object('table', tg_table_name, 'row_id', new.id, 'op', tg_op, 'redactions', total));
  end if;
  return new;
end;
$$;
revoke all on function private.redact_row_secrets() from public, anon, authenticated;

-- Password between the scheduled jobs and the Edge Functions. It is generated here and never shown.
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'internal_cron_secret') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'internal_cron_secret',
      'Shared secret for pg_cron/pg_net -> Edge Function calls (x-internal-secret header)');
  end if;
end;
$$;
