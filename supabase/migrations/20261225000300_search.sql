-- 3. Search by meaning and by keywords. Row-level security of the caller applies.

create or replace function public.match_chunks(
  query_embedding  extensions.vector(384),
  match_count      int     default 10,
  filter_client_id uuid    default null,
  filter_tags      text[]  default null,
  date_from        date    default null,
  date_to          date    default null,
  min_similarity   float   default 0
)
returns table (
  chunk_id      uuid,
  note_id       uuid,
  chunk_index   int,
  content       text,
  similarity    float,
  note_title    text,
  note_date     date,
  client_id     uuid,
  source_id     uuid,
  source_type   text,
  source_origin text,
  source_url    text
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform set_config('hnsw.iterative_scan', 'relaxed_order', true);

  return query
  select r.r_chunk_id, r.r_note_id, r.r_chunk_index, r.r_content, r.r_similarity,
         r.r_title, r.r_note_date, r.r_client_id, r.r_source_id, r.r_type, r.r_origin, r.r_url
  from (
    select
      c.id            as r_chunk_id,
      n.id            as r_note_id,
      c.chunk_index   as r_chunk_index,
      c.content       as r_content,
      (1 - (c.embedding operator(extensions.<=>) query_embedding))::float as r_similarity,
      n.title         as r_title,
      n.note_date     as r_note_date,
      n.client_id     as r_client_id,
      s.id            as r_source_id,
      s.type          as r_type,
      s.origin        as r_origin,
      s.url           as r_url
    from public.chunks c
    join public.notes n        on n.id = c.note_id
    left join public.sources s on s.id = n.source_id
    where c.embedding is not null
      and (filter_client_id is null or n.client_id = filter_client_id)
      and (date_from is null or n.note_date >= date_from)
      and (date_to   is null or n.note_date <= date_to)
      and (filter_tags is null or cardinality(filter_tags) = 0 or exists (
            select 1 from public.note_tags nt
            join public.tags t on t.id = nt.tag_id
            where nt.note_id = n.id and t.name = any (filter_tags)))
    order by c.embedding operator(extensions.<=>) query_embedding
    limit least(greatest(match_count, 1), 100)
  ) r
  where r.r_similarity >= min_similarity
  order by r.r_similarity desc;   -- re-sort: relaxed_order may return slightly out of order
end;
$$;
comment on function public.match_chunks is
  'Semantic search over chunks (gte-small, 384d, cosine). Returns citation fields for each hit.';
revoke all on function public.match_chunks(extensions.vector, int, uuid, text[], date, date, float) from public, anon;
grant execute on function public.match_chunks(extensions.vector, int, uuid, text[], date, date, float) to authenticated, service_role;

-- Combines both kinds of search. Plain questions match ANY word and are ranked by how many match, so
-- "What did we agree about pricing?" still finds notes that miss some of those words. Quotes, "or" and -word
-- keep their web-search meaning.
create or replace function public.hybrid_search(
  query_text       text,
  query_embedding  extensions.vector(384) default null,
  match_count      int     default 10,
  filter_client_id uuid    default null,
  filter_tags      text[]  default null,
  date_from        date    default null,
  date_to          date    default null,
  full_text_weight float   default 1.0,
  semantic_weight  float   default 1.0,
  rrf_k            int     default 50
)
returns table (
  chunk_id      uuid,
  note_id       uuid,
  chunk_index   int,
  content       text,
  score         float,
  similarity    float,
  keyword_rank  int,
  semantic_rank int,
  note_title    text,
  note_date     date,
  client_id     uuid,
  source_id     uuid,
  source_type   text,
  source_origin text,
  source_url    text
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_q    text    := coalesce(query_text, '');
  v_tsq  tsquery := websearch_to_tsquery('english'::regconfig, v_q);
  v_pool int     := least(greatest(match_count, 1), 50) * 3;
begin
  -- Plain natural-language query -> OR the terms (any-match), ranked by how many match.
  if v_q !~ '["]' and v_q !~ '(^|\s)-\S' and v_q !~* '\mor\M' and numnode(v_tsq) > 1 then
    v_tsq := replace(v_tsq::text, ' & ', ' | ')::tsquery;
  end if;

  perform set_config('hnsw.iterative_scan', 'relaxed_order', true);

  return query
  with
  scoped as (
    select n.id as sc_note_id
    from public.notes n
    where (filter_client_id is null or n.client_id = filter_client_id)
      and (date_from is null or n.note_date >= date_from)
      and (date_to   is null or n.note_date <= date_to)
      and (filter_tags is null or cardinality(filter_tags) = 0 or exists (
            select 1 from public.note_tags nt
            join public.tags t on t.id = nt.tag_id
            where nt.note_id = n.id and t.name = any (filter_tags)))
  ),
  full_text as (
    select c.id as ft_id,
           (row_number() over (order by ts_rank_cd(c.fts, v_tsq, 32) desc))::int as ft_rank
    from public.chunks c
    where c.note_id in (select sc_note_id from scoped)
      and c.fts @@ v_tsq
    order by 2
    limit v_pool
  ),
  semantic as (
    select c.id as se_id,
           (row_number() over (order by c.embedding operator(extensions.<=>) query_embedding))::int as se_rank,
           (1 - (c.embedding operator(extensions.<=>) query_embedding))::float as se_similarity
    from public.chunks c
    where query_embedding is not null
      and c.embedding is not null
      and c.note_id in (select sc_note_id from scoped)
    order by c.embedding operator(extensions.<=>) query_embedding
    limit v_pool
  )
  select
    c.id,
    n.id,
    c.chunk_index,
    c.content,
    ( coalesce(full_text_weight / (rrf_k + ft.ft_rank), 0.0)
    + coalesce(semantic_weight  / (rrf_k + se.se_rank), 0.0) )::float,
    se.se_similarity,
    ft.ft_rank,
    se.se_rank,
    n.title,
    n.note_date,
    n.client_id,
    s.id,
    s.type,
    s.origin,
    s.url
  from full_text ft
  full outer join semantic se on se.se_id = ft.ft_id
  join public.chunks c       on c.id = coalesce(ft.ft_id, se.se_id)
  join public.notes n        on n.id = c.note_id
  left join public.sources s on s.id = n.source_id
  order by 5 desc
  limit least(greatest(match_count, 1), 50);
end;
$$;
comment on function public.hybrid_search is
  'Hybrid (RRF) search: full-text + vector. Pass query_embedding NULL for keyword-only. Returns citation fields.';
revoke all on function public.hybrid_search(text, extensions.vector, int, uuid, text[], date, date, float, float, int) from public, anon;
grant execute on function public.hybrid_search(text, extensions.vector, int, uuid, text[], date, date, float, float, int) to authenticated, service_role;
