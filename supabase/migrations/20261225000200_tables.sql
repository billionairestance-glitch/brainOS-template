-- 2. Tables, indexes and row-level security.
-- Signed-in owner: only their own rows. Edge Functions and jobs (service_role): everything. Signed out: nothing.

-- ---------- clients ----------

create table public.clients (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name       text not null,
  company    text,
  status     text not null default 'lead' check (status in ('lead','active','past')),
  industry   text,
  notes      text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.clients is 'Consulting clients and leads.';

-- ---------- captured material: sources -> notes -> chunks (gte-small embeddings, 384 dimensions) ----------

create table public.sources (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  type         text not null check (type in ('call','meeting_note','framework','offer','doc','other')),
  origin       text not null default 'manual',          -- fathom, notion, manual, webhook, ...
  external_id  text,
  url          text,
  client_id    uuid references public.clients(id) on delete set null,
  occurred_at  timestamptz,
  raw_content  text,                                     -- already secret-redacted by the ingest function
  content_hash text not null,                            -- sha256 of normalised content, for dedup
  ingested_at  timestamptz not null default now(),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint sources_owner_hash_key unique (owner_id, content_hash),
  constraint sources_owner_origin_external_key unique (owner_id, origin, external_id)
);
comment on table public.sources is 'Raw ingested items. Dedup on content_hash and (origin, external_id).';

create table public.notes (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users(id) on delete cascade,
  source_id          uuid references public.sources(id) on delete cascade,
  client_id          uuid references public.clients(id) on delete set null,
  title              text not null,
  summary            text,
  summary_by         text check (summary_by in ('ai', 'source', 'you', 'excerpt')),  -- source = Fathom; excerpt = only the first lines
  body               text not null,
  note_date          date not null default current_date,
  content_updated_at timestamptz not null default now(),  -- bumped when title/body change
  embedded_at        timestamptz,                         -- last time chunks were (re)built + embedded
  tagged_at          timestamptz,                         -- last time auto-tag ran
  fts                tsvector generated always as (
                       setweight(to_tsvector('english'::regconfig, coalesce(title, '')),   'A') ||
                       setweight(to_tsvector('english'::regconfig, coalesce(summary, '')), 'B') ||
                       setweight(to_tsvector('english'::regconfig, coalesce(body, '')),    'C')
                     ) stored,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
comment on table public.notes is 'Clean, human-readable unit. needs re-embed when content_updated_at > embedded_at.';

create table public.chunks (
  id              uuid primary key default gen_random_uuid(),
  owner_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  note_id         uuid not null references public.notes(id) on delete cascade,
  chunk_index     int  not null,
  content         text not null,
  token_count     int,
  embedding       extensions.vector(384),
  embedding_model text default 'gte-small',
  embedded_at     timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  fts             tsvector generated always as (to_tsvector('english'::regconfig, content)) stored,
  constraint chunks_note_index_key unique (note_id, chunk_index)
);
comment on table public.chunks is 'Retrieval chunks (~500-800 tokens, small overlap). embedding null = pending.';

-- ---------- library ----------

create table public.offers (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name         text not null,
  description  text,
  price_range  text,
  deliverables jsonb not null default '[]'::jsonb,
  ideal_client text,
  note_id     uuid unique references public.notes(id) on delete set null,  -- its searchable note (search, briefs)
  ai_summary  text,  -- AI summary of the description; null until generated
  ai_summary_at timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
comment on table public.offers is 'Productised offers. Linked to a searchable note once it is ingested.';
comment on column public.offers.ai_summary is 'AI summary of description + ideal_client; null until generated.';

create table public.frameworks (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null,
  description text,
  body        text,
  use_when    text,
  note_id     uuid unique references public.notes(id) on delete set null,  -- its searchable note (search, briefs)
  ai_summary  text,  -- AI summary of the description; null until generated
  ai_summary_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table public.frameworks is 'Frameworks / playbooks. Related offers live in framework_offers.';
comment on column public.frameworks.ai_summary is 'AI summary of description + use_when; null until generated.';

create table public.framework_offers (
  framework_id uuid not null references public.frameworks(id) on delete cascade,
  offer_id     uuid not null references public.offers(id) on delete cascade,
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (framework_id, offer_id)
);

create table public.client_frameworks (
  client_id    uuid not null references public.clients(id) on delete cascade,
  framework_id uuid not null references public.frameworks(id) on delete cascade,
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  applied_at   date not null default current_date,
  notes        text,
  created_at   timestamptz not null default now(),
  primary key (client_id, framework_id)
);
comment on table public.client_frameworks is 'Which frameworks were used with which client (drives usage counts).';

-- ---------- calls, tags, log, digests ----------

create table public.calls (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id    uuid references public.clients(id) on delete set null,
  source_id    uuid unique references public.sources(id) on delete cascade,
  note_id      uuid references public.notes(id) on delete set null,
  call_date    date,
  attendees    jsonb not null default '[]'::jsonb,   -- [{name, email, role}]
  action_items jsonb not null default '[]'::jsonb,   -- [{id, text, owner, due, done}]
  decisions    jsonb not null default '[]'::jsonb,   -- [{text, context}]
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint calls_attendees_is_array    check (jsonb_typeof(attendees) = 'array'),
  constraint calls_action_items_is_array check (jsonb_typeof(action_items) = 'array'),
  constraint calls_decisions_is_array    check (jsonb_typeof(decisions) = 'array')
);
comment on table public.calls is 'Meeting-specific metadata. action_items[].done=false drives v_open_action_items.';

create table public.tags (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name       text not null,
  kind       text not null check (kind in ('topic','source','date','custom')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint tags_owner_name_kind_key unique (owner_id, name, kind)
);
comment on table public.tags is 'source/date tags are deterministic; topic tags come from auto-tag (AI); custom = manual.';

create table public.note_tags (
  note_id    uuid not null references public.notes(id) on delete cascade,
  tag_id     uuid not null references public.tags(id) on delete cascade,
  owner_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  added_by   text not null default 'manual' check (added_by in ('system','ai','manual')),
  created_at timestamptz not null default now(),
  primary key (note_id, tag_id)
);

create table public.ingest_log (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  level       text not null default 'info' check (level in ('info','warn','error')),
  event       text not null,                 -- e.g. secret_redacted, duplicate_skipped, ingested, embed_failed
  source_id   uuid references public.sources(id) on delete set null,
  origin      text,
  external_id text,
  details     jsonb not null default '{}'::jsonb,  -- NEVER the secret itself: only pattern names + counts
  created_at  timestamptz not null default now()
);
comment on table public.ingest_log is 'Audit trail for ingestion and jobs. Must never contain secret values.';

create table public.digests (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind         text not null check (kind in ('daily','weekly')),
  period_start date not null,
  period_end   date not null,
  summary      text,
  content      jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint digests_owner_kind_period_key unique (owner_id, kind, period_start)  -- idempotent upserts
);

-- ---------- projects, tasks, planned calls ----------
-- tasks = your to-dos: manual ones, plus one per action item from a call that is yours.

create table public.projects (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null check (btrim(name) <> ''),
  client_id   uuid references public.clients(id) on delete set null,
  status      text not null default 'active' check (status in ('active', 'paused', 'done')),
  start_date  date,
  end_date    date,
  description text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table public.projects is 'Client projects; tasks can be assigned to one.';

create table public.tasks (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  title          text not null check (btrim(title) <> ''),
  description    text,
  status         text not null default 'todo' check (status in ('todo', 'in_progress', 'done')),
  due_date       date,
  client_id      uuid references public.clients(id) on delete set null,
  project_id     uuid references public.projects(id) on delete set null,
  position       double precision not null default extract(epoch from now()),
  source         text not null default 'manual' check (source in ('manual', 'call')),
  call_id        uuid references public.calls(id) on delete set null,
  action_item_id text,
  completed_at   timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (call_id, action_item_id)
);
comment on table public.tasks is 'My tasks (board / calendar). source=call rows mirror my action items in calls.';

-- Calls you plan. A recording for the same client within 3 hours marks the plan done and links to it.
create table public.scheduled_calls (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  title        text not null check (btrim(title) <> ''),
  client_id    uuid references public.clients(id) on delete set null,
  starts_at    timestamptz not null,
  duration_min integer not null default 30 check (duration_min between 5 and 600),
  meeting_url  text check (meeting_url is null or meeting_url ~* '^https?://'),
  agenda       text,
  status       text not null default 'scheduled' check (status in ('scheduled', 'done', 'cancelled')),
  call_id      uuid references public.calls(id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
comment on table public.scheduled_calls is 'Upcoming calls. Auto-linked (status=done) when the recording arrives.';

-- Hides one "needs attention" reason for one note, until the note's text changes again.
create table public.attention_dismissals (
  id           uuid primary key default gen_random_uuid(),
  owner_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  note_id      uuid not null references public.notes(id) on delete cascade,
  reason       text not null,
  dismissed_at timestamptz not null default now(),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (note_id, reason)
);

-- Names that mean "you" as the owner of an action item, for example your name as it appears in call transcripts.
create table public.owner_aliases (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references auth.users(id) on delete cascade,
  alias      text not null check (btrim(alias) <> ''),
  created_at timestamptz not null default now()
);
comment on table public.owner_aliases is 'Names that mean "me" as an action-item owner (mine vs others in v_open_action_items and digests).';
create unique index owner_aliases_owner_alias_key on public.owner_aliases (owner_id, lower(alias));

-- ---------- indexes ----------

create index chunks_embedding_hnsw_idx on public.chunks
  using hnsw (embedding extensions.vector_cosine_ops);
create index chunks_pending_embedding_idx on public.chunks (note_id) where embedding is null;
create index chunks_fts_idx on public.chunks using gin (fts);
create index notes_fts_idx on public.notes using gin (fts);
create index notes_source_id_idx          on public.notes (source_id);
create index notes_client_id_idx          on public.notes (client_id);
create index notes_note_date_idx          on public.notes (note_date desc);
create index notes_untagged_idx           on public.notes (created_at) where tagged_at is null;
create index sources_client_id_idx        on public.sources (client_id);
create index sources_type_idx             on public.sources (type);
create index sources_occurred_at_idx      on public.sources (occurred_at desc);
create index calls_client_id_idx          on public.calls (client_id);
create index calls_note_id_idx            on public.calls (note_id);
create index calls_call_date_idx          on public.calls (call_date desc);
create index tags_kind_idx                on public.tags (kind);
create index note_tags_tag_id_idx         on public.note_tags (tag_id);
create index client_frameworks_fw_id_idx  on public.client_frameworks (framework_id);
create index framework_offers_offer_idx   on public.framework_offers (offer_id);
create index ingest_log_source_id_idx     on public.ingest_log (source_id);
create index ingest_log_created_at_idx    on public.ingest_log (created_at desc);
create index projects_owner_id_idx on public.projects (owner_id);
create index projects_client_id_idx on public.projects (client_id);
create index tasks_owner_id_idx on public.tasks (owner_id);
create index tasks_client_id_idx on public.tasks (client_id);
create index tasks_project_id_idx on public.tasks (project_id);
create index tasks_status_position_idx on public.tasks (status, position);
create index tasks_due_date_idx on public.tasks (due_date) where due_date is not null;
create index scheduled_calls_owner_id_idx on public.scheduled_calls (owner_id);
create index scheduled_calls_client_id_idx on public.scheduled_calls (client_id);
create index scheduled_calls_call_id_idx on public.scheduled_calls (call_id);
create index scheduled_calls_starts_at_idx on public.scheduled_calls (starts_at) where status = 'scheduled';
create index attention_dismissals_owner_id_idx on public.attention_dismissals (owner_id);

-- ---------- owner, updated_at and row-level security on every table ----------
do $$
declare
  t text;
begin
  foreach t in array array[
    'clients','offers','frameworks','framework_offers','client_frameworks',
    'sources','notes','chunks','calls','tags','note_tags','ingest_log','digests',
    'projects','tasks','scheduled_calls','attention_dismissals'
  ] loop
    execute format('create index if not exists %I on public.%I (owner_id)', t || '_owner_id_idx', t);
  end loop;

  foreach t in array array[
    'clients','offers','frameworks','framework_offers','client_frameworks',
    'sources','notes','chunks','calls','tags','note_tags','ingest_log','digests',
    'projects','tasks','scheduled_calls','attention_dismissals', 'owner_aliases'
  ] loop
    execute format('create trigger set_owner_id before insert on public.%I for each row execute function private.set_owner_id()', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    -- Supabase no longer gives the app access to new tables by itself
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('create policy %I on public.%I for all to authenticated using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id)', t || '_owner_all', t);
    execute format('create policy %I on public.%I for all to service_role using (true) with check (true)', t || '_service_role_all', t);
  end loop;

  foreach t in array array[
    'clients','offers','frameworks','sources','notes','chunks','calls','tags','digests',
    'projects','tasks','scheduled_calls','attention_dismissals'
  ] loop
    execute format('create trigger set_updated_at before update on public.%I for each row execute function private.set_updated_at()', t);
  end loop;
end;
$$;

-- "me" always means the owner. Added as soon as the owner is known; add your other names on the owner_aliases table.
create or replace function private.add_owner_alias()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.owner_user_id is not null then
    insert into public.owner_aliases (owner_id, alias) values (new.owner_user_id, 'me') on conflict do nothing;
  end if;
  return null;
end;
$$;
revoke all on function private.add_owner_alias() from public, anon, authenticated;
create trigger add_owner_alias after insert or update of owner_user_id on private.app_settings
  for each row execute function private.add_owner_alias();

-- A changed title or text is indexed again by the nightly job.
create or replace function private.track_note_content_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.title is distinct from old.title or new.body is distinct from old.body then
    new.content_updated_at := now();
  end if;
  return new;
end;
$$;

create trigger notes_track_content
  before update on public.notes
  for each row execute function private.track_note_content_change();

create trigger zz_redact_secrets before insert or update of title, summary, body on public.notes
  for each row execute function private.redact_row_secrets();
create trigger zz_redact_secrets before insert or update of raw_content on public.sources
  for each row execute function private.redact_row_secrets();
create trigger zz_redact_secrets before insert or update of content on public.chunks
  for each row execute function private.redact_row_secrets();

-- Live updates in the app (row-level security still applies).
alter publication supabase_realtime add table public.ingest_log, public.tasks;
