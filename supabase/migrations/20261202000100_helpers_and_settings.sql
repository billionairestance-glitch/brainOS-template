-- Phase 1.1: private helper schema, single-owner settings, shared trigger functions

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Single-row settings table: who owns rows written by Edge Functions / cron (service role has no auth.uid()).
create table private.app_settings (
  id            boolean primary key default true check (id),
  owner_user_id uuid references auth.users(id) on delete set null,
  updated_at    timestamptz not null default now()
);
insert into private.app_settings (id) values (true) on conflict do nothing;

-- Name and time zone, copied from hud/brain.config.ts by the app when the owner signs in. Nothing secret in here.
create table public.brain_settings (
  id         boolean primary key default true check (id),
  app_name   text not null default 'BrainOS' check (char_length(btrim(app_name)) between 1 and 40),
  time_zone  text not null default 'UTC',
  updated_at timestamptz not null default now()
);
comment on table public.brain_settings is 'App name and time zone for the scheduled jobs and the bots. Edit hud/brain.config.ts instead: the app copies it here.';
insert into public.brain_settings (id) values (true) on conflict do nothing;
alter table public.brain_settings enable row level security;
revoke all on table public.brain_settings from public, anon, authenticated;
grant select on table public.brain_settings to authenticated, service_role;
create policy brain_settings_read on public.brain_settings for select to authenticated, service_role using (true);

create or replace function public.brain_timezone()
returns text language sql stable security invoker set search_path = ''
as $$ select coalesce((select b.time_zone from public.brain_settings b where b.id), 'UTC') $$;
create or replace function public.brain_app_name()
returns text language sql stable security invoker set search_path = ''
as $$ select coalesce((select b.app_name from public.brain_settings b where b.id), 'BrainOS') $$;
revoke all on function public.brain_timezone() from public, anon;
revoke all on function public.brain_app_name() from public, anon;
grant execute on function public.brain_timezone() to authenticated, service_role;
grant execute on function public.brain_app_name() to authenticated, service_role;

-- Owner only. A wrong time zone is refused, because every scheduled job depends on it.
create or replace function public.save_brain_settings(p_app_name text, p_time_zone text)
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
     set app_name = btrim(p_app_name), time_zone = p_time_zone, updated_at = now()
   where id;
end;
$$;
revoke all on function public.save_brain_settings(text, text) from public, anon, service_role;
grant execute on function public.save_brain_settings(text, text) to authenticated;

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
