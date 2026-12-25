-- 5. Saved views, the pre-call brief and the digests. Row-level security of the caller applies to the views.

create or replace view public.v_recent_notes
with (security_invoker = true) as
select
  n.id            as note_id,
  n.note_date,
  n.title,
  n.summary,
  s.type          as source_type,
  s.origin        as source_origin,
  s.url           as source_url,
  n.client_id,
  c.name          as client_name,
  coalesce(array_agg(t.name order by t.name) filter (where t.kind = 'topic'),  '{}') as topic_tags,
  coalesce(array_agg(t.name order by t.name) filter (where t.kind = 'source'), '{}') as source_tags,
  coalesce(array_agg(t.name order by t.name) filter (where t.kind = 'date'),   '{}') as date_tags,
  coalesce(array_agg(t.name order by t.name) filter (where t.kind = 'custom'), '{}') as custom_tags,
  (n.embedded_at is not null and n.embedded_at >= n.content_updated_at
     and not exists (select 1 from public.chunks ch where ch.note_id = n.id and ch.embedding is null)) as is_embedded,
  (n.tagged_at   is not null and n.tagged_at   >= n.content_updated_at) as is_auto_tagged,
  n.created_at
from public.notes n
left join public.sources s   on s.id = n.source_id
left join public.clients c   on c.id = n.client_id
left join public.note_tags nt on nt.note_id = n.id
left join public.tags t      on t.id = nt.tag_id
where n.note_date >= current_date - 30
group by n.id, s.id, c.id
order by n.note_date desc, n.created_at desc;

-- Everything per client, newest first: notes of every type + frameworks applied.
create or replace view public.v_client_timeline
with (security_invoker = true) as
select * from (
  select
    c.id                    as client_id,
    c.name                  as client_name,
    c.status                as client_status,
    n.note_date             as event_date,
    'note'::text            as event_type,
    coalesce(s.type, 'other') as source_type,
    n.title,
    n.summary,
    n.id                    as note_id,
    s.url                   as source_url,
    k.id                    as call_id,
    null::uuid              as framework_id,
    n.created_at
  from public.clients c
  join public.notes n        on n.client_id = c.id
  left join public.sources s on s.id = n.source_id
  left join public.calls k   on k.note_id = n.id
  union all
  select
    c.id, c.name, c.status,
    cf.applied_at,
    'framework_applied',
    'framework',
    f.name,
    coalesce(cf.notes, f.use_when),
    f.note_id,
    null,
    null,
    f.id,
    cf.created_at
  from public.client_frameworks cf
  join public.clients c    on c.id = cf.client_id
  join public.frameworks f on f.id = cf.framework_id
) e
order by client_name, event_date desc, created_at desc;

create or replace view public.v_open_action_items
with (security_invoker = true) as
select a.value ->> 'id'   as action_item_id,
       a.value ->> 'text' as text,
       a.value ->> 'owner' as owner,
       public.try_date(a.value ->> 'due') as due_date,
       a.value ->> 'due' as due_raw,
       coalesce(public.try_date(a.value ->> 'due') < current_date, false) as overdue,
       current_date - coalesce(k.call_date, n.note_date) as days_open,
       k.client_id,
       c.name as client_name,
       k.id as call_id,
       coalesce(k.call_date, n.note_date) as call_date,
       n.id as note_id,
       n.title as note_title,
       s.url as source_url,
       public.action_owner_scope(a.value ->> 'owner', k.attendees) as owner_scope,
       public.action_owner_scope(a.value ->> 'owner', k.attendees) = 'mine' as is_mine
  from public.calls k
 cross join lateral jsonb_array_elements(k.action_items) a(value)
  left join public.notes n on n.id = k.note_id
  left join public.sources s on s.id = k.source_id
  left join public.clients c on c.id = k.client_id
 where coalesce((a.value ->> 'done')::boolean, false) = false
 order by coalesce(public.try_date(a.value ->> 'due') < current_date, false) desc,
          public.try_date(a.value ->> 'due'),
          coalesce(k.call_date, n.note_date) desc;

-- Frameworks with their linked offers and how often they've been used with clients.
create or replace view public.v_frameworks_library
with (security_invoker = true) as
select
  f.id               as framework_id,
  f.name,
  f.description,
  f.use_when,
  f.note_id,
  s.url              as source_url,
  coalesce((select jsonb_agg(jsonb_build_object('offer_id', o.id, 'name', o.name, 'price_range', o.price_range) order by o.name)
            from public.framework_offers fo join public.offers o on o.id = fo.offer_id
            where fo.framework_id = f.id), '[]'::jsonb)                       as linked_offers,
  (select count(*) from public.client_frameworks cf where cf.framework_id = f.id)        as usage_count,
  (select max(cf.applied_at) from public.client_frameworks cf where cf.framework_id = f.id) as last_used,
  coalesce((select array_agg(c.name order by c.name)
            from public.client_frameworks cf join public.clients c on c.id = cf.client_id
            where cf.framework_id = f.id), '{}')                             as used_with_clients,
  coalesce((select array_agg(t.name order by t.name)
            from public.note_tags nt join public.tags t on t.id = nt.tag_id
            where nt.note_id = f.note_id and t.kind = 'topic'), '{}')         as topic_tags,
  f.updated_at
from public.frameworks f
left join public.notes n   on n.id = f.note_id
left join public.sources s on s.id = n.source_id
order by usage_count desc, f.name;

create or replace view public.v_untagged_or_stale
with (security_invoker = true) as
select note_id, title, note_date, source_type, source_url, client_id, reasons, updated_at
from (
  select x.note_id, x.title, x.note_date, x.source_type, x.source_url, x.client_id, x.updated_at,
         array(select r from unnest(x.all_reasons) r
                where not exists (select 1 from public.attention_dismissals d
                                   where d.note_id = x.note_id and d.reason = r
                                     and d.dismissed_at >= x.content_updated_at)) as reasons
  from (
    select n.id as note_id, n.title, n.note_date, coalesce(s.type, 'other') as source_type, s.url as source_url,
           n.client_id, n.updated_at, n.content_updated_at,
           array_remove(array[
             case when not exists (select 1 from public.note_tags nt join public.tags t on t.id = nt.tag_id
                                    where nt.note_id = n.id and t.kind = 'topic') then 'no_topic_tags' end,
             case when n.embedded_at is null then 'not_embedded'
                  when n.content_updated_at > n.embedded_at then 'embedding_stale' end,
             case when exists (select 1 from public.chunks ch where ch.note_id = n.id and ch.embedding is null)
                  then 'chunks_missing_embedding' end,
             case when n.tagged_at is null then 'not_auto_tagged'
                  when n.content_updated_at > n.tagged_at then 'tags_stale' end,
             case when n.summary is null then 'no_summary' end,
             case when n.client_id is null and s.type in ('call', 'meeting_note') then 'call_without_client' end,
             case when length(n.body) < 200 then 'very_short' end
           ], null) as all_reasons
    from public.notes n
    left join public.sources s on s.id = n.source_id
    where coalesce(s.type, 'other') not in ('framework', 'offer')
  ) x
) y
where cardinality(reasons) > 0
order by note_date desc;

-- One call from the UI: dismiss (or re-dismiss) every current reason of a note, or one reason.
create or replace function public.dismiss_attention(p_note_id uuid, p_reason text default null)
returns integer
language sql
security invoker
set search_path = ''
as $$
  with r as (
    select unnest(v.reasons) as reason from public.v_untagged_or_stale v where v.note_id = p_note_id
  ), ins as (
    insert into public.attention_dismissals (note_id, reason, dismissed_at)
    select p_note_id, r.reason, now() from r where p_reason is null or r.reason = p_reason
    on conflict (note_id, reason) do update set dismissed_at = now()
    returning 1
  )
  select count(*)::int from ins;
$$;
revoke all on function public.dismiss_attention(uuid, text) from public, anon;
grant execute on function public.dismiss_attention(uuid, text) to authenticated, service_role;

-- Views: owner (via RLS) + service role; never anon.
revoke all on public.v_recent_notes, public.v_client_timeline, public.v_open_action_items,
              public.v_frameworks_library, public.v_untagged_or_stale from public, anon, authenticated, service_role;
grant select on public.v_recent_notes, public.v_client_timeline, public.v_open_action_items,
                public.v_frameworks_library, public.v_untagged_or_stale to authenticated, service_role;

-- Everything the pre-call brief needs for one client.
create or replace function public.client_brief_data(p_client_id uuid, p_calls int default 5)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'client', (select to_jsonb(c) - 'owner_id' from public.clients c where c.id = p_client_id),

    'recent_calls', coalesce((
      select jsonb_agg(x.j order by x.d desc) from (
        select coalesce(k.call_date, n.note_date) as d,
               jsonb_build_object(
                 'call_id', k.id, 'note_id', n.id, 'title', n.title,
                 'date', coalesce(k.call_date, n.note_date), 'summary', n.summary,
                 'source_type', s.type, 'url', s.url,
                 'attendees', k.attendees, 'decisions', k.decisions) as j
        from public.calls k
        left join public.notes n   on n.id = k.note_id
        left join public.sources s on s.id = k.source_id
        where k.client_id = p_client_id
        order by coalesce(k.call_date, n.note_date) desc nulls last
        limit greatest(p_calls, 1)
      ) x), '[]'::jsonb),

    'open_action_items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a->>'id', 'text', a->>'text', 'owner', a->>'owner', 'due', a->>'due',
               'overdue', coalesce(public.try_date(a->>'due') < current_date, false),
               'note_id', n.id, 'title', n.title, 'date', coalesce(k.call_date, n.note_date), 'url', s.url)
             order by coalesce(k.call_date, n.note_date) desc)
      from public.calls k
      cross join lateral jsonb_array_elements(k.action_items) a
      left join public.notes n   on n.id = k.note_id
      left join public.sources s on s.id = k.source_id
      where k.client_id = p_client_id
        and coalesce((a->>'done')::boolean, false) = false), '[]'::jsonb),

    'decisions', coalesce((
      select jsonb_agg(x.j order by x.d desc) from (
        select coalesce(k.call_date, n.note_date) as d,
               jsonb_build_object('text', dcs->>'text', 'context', dcs->>'context',
                                  'note_id', n.id, 'title', n.title,
                                  'date', coalesce(k.call_date, n.note_date), 'url', s.url) as j
        from public.calls k
        cross join lateral jsonb_array_elements(k.decisions) dcs
        left join public.notes n   on n.id = k.note_id
        left join public.sources s on s.id = k.source_id
        where k.client_id = p_client_id
        order by coalesce(k.call_date, n.note_date) desc nulls last
        limit 30
      ) x), '[]'::jsonb),

    'other_notes', coalesce((
      select jsonb_agg(x.j order by x.d desc) from (
        select n.note_date as d,
               jsonb_build_object('note_id', n.id, 'title', n.title, 'date', n.note_date,
                                  'summary', n.summary, 'source_type', s.type, 'url', s.url) as j
        from public.notes n
        left join public.sources s on s.id = n.source_id
        where n.client_id = p_client_id
          and not exists (select 1 from public.calls k where k.note_id = n.id)
        order by n.note_date desc
        limit 10
      ) x), '[]'::jsonb),

    'linked_frameworks', coalesce((
      select jsonb_agg(jsonb_build_object('framework_id', f.id, 'name', f.name, 'use_when', f.use_when,
                                          'applied_at', cf.applied_at, 'note_id', f.note_id)
             order by cf.applied_at desc)
      from public.client_frameworks cf
      join public.frameworks f on f.id = cf.framework_id
      where cf.client_id = p_client_id), '[]'::jsonb)
  );
$$;
revoke all on function public.client_brief_data(uuid, int) from public, anon;
grant execute on function public.client_brief_data(uuid, int) to authenticated, service_role;

-- Daily digest: count only my open items; others separately.
create or replace function public.upsert_daily_digest(p_day date, p_run jsonb default '{}'::jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_from timestamptz := (p_day::timestamp)     at time zone public.brain_timezone();
  v_to   timestamptz := ((p_day + 1)::timestamp) at time zone public.brain_timezone();
  v_content jsonb;
  v_summary text;
  v_id uuid;
  v_prev jsonb;
begin
  with new_notes as (
    select n.id, n.title, coalesce(s.type, 'other') as type, c.name as client
    from public.notes n
    left join public.sources s on s.id = n.source_id
    left join public.clients c on c.id = n.client_id
    where n.created_at >= v_from and n.created_at < v_to
  ),
  open_items as (
    select count(*) filter (where o.is_mine)                 as mine,
           count(*) filter (where o.is_mine and o.overdue)   as mine_overdue,
           count(*) filter (where not o.is_mine)             as others
    from public.v_open_action_items o
  ),
  logs as (
    select
      coalesce(sum((l.details->>'redactions')::int) filter (where l.event = 'secret_redacted'), 0) as redactions,
      count(*) filter (where l.level = 'error') as errors
    from public.ingest_log l
    where l.created_at >= v_from and l.created_at < v_to
  )
  select jsonb_build_object(
    'day', p_day,
    'new_notes_count', (select count(*) from new_notes),
    'new_notes', coalesce((select jsonb_agg(jsonb_build_object('note_id', id, 'title', title, 'type', type, 'client', client))
                           from (select * from new_notes limit 50) x), '[]'::jsonb),
    'by_type', coalesce((select jsonb_object_agg(type, cnt) from (select type, count(*) cnt from new_notes group by type) t), '{}'::jsonb),
    'clients_touched', coalesce((select jsonb_agg(distinct client) from new_notes where client is not null), '[]'::jsonb),
    'open_action_items', (select mine from open_items),
    'overdue_action_items', (select mine_overdue from open_items),
    'others_open_action_items', (select others from open_items),
    'secrets_redacted', (select redactions from logs),
    'errors', (select errors from logs),
    'backlog', jsonb_build_object(
      'needs_embedding', (select count(*) from public.notes_needing_work('embed', 500)),
      'needs_tagging',   (select count(*) from public.notes_needing_work('tag', 500)))
  ) into v_content;

  select d.content->'runs' into v_prev
  from public.digests d where d.kind = 'daily' and d.period_start = p_day;

  v_content := v_content || jsonb_build_object(
    'runs', coalesce(v_prev, '[]'::jsonb) || jsonb_build_array(p_run || jsonb_build_object('at', now())));

  v_summary := format('%s new note(s)%s; %s client(s) touched; %s open action item(s) of mine (%s overdue), %s owned by others; %s secret(s) redacted; %s error(s).',
    v_content->>'new_notes_count',
    case when (v_content->'by_type') <> '{}'::jsonb
         then ' (' || (select string_agg(key || ': ' || value, ', ') from jsonb_each_text(v_content->'by_type')) || ')'
         else '' end,
    jsonb_array_length(v_content->'clients_touched'),
    v_content->>'open_action_items',
    v_content->>'overdue_action_items',
    v_content->>'others_open_action_items',
    v_content->>'secrets_redacted',
    v_content->>'errors');

  insert into public.digests (kind, period_start, period_end, summary, content)
  values ('daily', p_day, p_day, v_summary, v_content)
  on conflict (owner_id, kind, period_start)
  do update set summary = excluded.summary, content = excluded.content
  returning id into v_id;

  return v_id;
end;
$$;
revoke all on function public.upsert_daily_digest(date, jsonb) from public, anon, authenticated;
grant execute on function public.upsert_daily_digest(date, jsonb) to service_role;

-- Everything the weekly review needs. Dates are in the owner's time zone, both included.
create or replace function public.weekly_review_data(p_start date, p_end date)
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_from timestamptz := (p_start::timestamp)     at time zone public.brain_timezone();
  v_to   timestamptz := ((p_end + 1)::timestamp) at time zone public.brain_timezone();
  v jsonb;
begin
  with new_notes as (
    select n.id, n.title, n.note_date, n.summary, n.client_id, coalesce(s.type, 'other') as type, s.url
    from public.notes n
    left join public.sources s on s.id = n.source_id
    where n.created_at >= v_from and n.created_at < v_to
  ),
  logs as (
    select coalesce(sum((l.details->>'redactions')::int) filter (where l.event = 'secret_redacted'), 0) as redactions,
           count(*) filter (where l.level = 'error') as errors
    from public.ingest_log l
    where l.created_at >= v_from and l.created_at < v_to
  )
  select jsonb_build_object(
    'period', jsonb_build_object('start', p_start, 'end', p_end),
    'new_notes_count', (select count(*) from new_notes),
    'by_type', coalesce((select jsonb_object_agg(type, cnt) from (select type, count(*) cnt from new_notes group by type) t), '{}'::jsonb),
    'new_notes', coalesce((select jsonb_agg(jsonb_build_object('note_id', id, 'title', title, 'date', note_date,
                                                               'type', type, 'summary', summary, 'url', url)
                                            order by note_date desc)
                           from (select * from new_notes order by note_date desc limit 100) x), '[]'::jsonb),
    'clients_touched', coalesce((
        select jsonb_agg(jsonb_build_object('client_id', c.id, 'name', c.name, 'status', c.status, 'new_notes', x.cnt)
                         order by x.cnt desc)
        from (select client_id, count(*) cnt from new_notes where client_id is not null group by client_id) x
        join public.clients c on c.id = x.client_id), '[]'::jsonb),
    'open_action_items_count', (select count(*) from public.v_open_action_items where is_mine),
    'overdue_action_items_count', (select count(*) from public.v_open_action_items where is_mine and overdue),
    'open_action_items', coalesce((select jsonb_agg(to_jsonb(o))
                                   from (select * from public.v_open_action_items where is_mine limit 100) o), '[]'::jsonb),
    'others_open_action_items_count', (select count(*) from public.v_open_action_items where not is_mine),
    'others_open_action_items', coalesce((select jsonb_agg(to_jsonb(o))
                                          from (select * from public.v_open_action_items where not is_mine limit 100) o), '[]'::jsonb),
    'needs_attention_count', (select count(*) from public.v_untagged_or_stale),
    'needs_attention', coalesce((select jsonb_agg(jsonb_build_object('note_id', note_id, 'title', title,
                                                                     'date', note_date, 'reasons', reasons))
                                 from (select * from public.v_untagged_or_stale limit 100) a), '[]'::jsonb),
    'secrets_redacted', (select redactions from logs),
    'errors', (select errors from logs)
  ) into v;
  return v;
end;
$$;
revoke all on function public.weekly_review_data(date, date) from public, anon;
grant execute on function public.weekly_review_data(date, date) to authenticated, service_role;
