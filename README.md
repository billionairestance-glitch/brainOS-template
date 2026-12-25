# Second Brain (Supabase)

Knowledge base for a consulting business: call transcripts, meeting notes, frameworks and offers in
one place, tagged by source/topic/date, searchable by meaning, with AI answers that always cite the
source note. Day-to-day usage is in **[SOP.md](SOP.md)**.

- Embeddings: `gte-small` (384 dims, built into Edge Functions) · LLM: Gemini `gemini-3.8-flash` on the free tier (override with `GEMINI_MODEL`)

## HUD (`hud/`): the site root

A Next.js (App Router, static export) + TypeScript + Tailwind + `motion` front end, published to
GitHub Pages at the site root. It is the only app: one sign-in (`/login/`), every page redirects there when signed out.

| Page | What it shows (all live from Supabase, owner-only via RLS) |
|---|---|
| `/` Command Deck | The knowledge map fills the window in two views, Galaxy and Planetary: one dot per call, person, client, offer, framework and open task, linked from real rows, plus an Agents star with one dot per department of the AI team (not per agent). Drag to spin (the planet stays in place), click a group to zoom, click a note for its details. Right: System health (tab memory and frame rate, database CPU and memory via `system-metrics`, latest events). Below: Ask, next call, tasks, timeline. Phones get a list instead of the map. Raw pipeline events stay on `/logs/` (opened from the owner row in the menu); `/core/` redirects here |
| `/logs/` (not in the menu) | Last 300 `ingest_log` rows, filter by level |
| `/setup/` | What is connected and what is missing. In the menu until everything required is done, then under System log |
| `/login/` | Email + password sign-in. In a new copy: creates the owner's account |

- Data layer: `hud/src/lib/brain/` (`snapshot.ts` loads everything in one parallel round; `hooks.ts`, `graph.ts` derive views; `BrainProvider.tsx` holds the Realtime channel on `ingest_log` INSERTs and `tasks` changes).
- Only the publishable key is in the code (`hud/brain.config.ts`); never add a secret or service-role key.
- Machine-secret functions (`auto-tag`, `embed-worker`, `nightly-update`) are never called from the browser.
- Every animation has a `prefers-reduced-motion` fallback; canvases use one rAF loop, pause when the tab is hidden, DPR ≤ 2.
- Local: `cd hud && npm ci && npm run dev` (http://localhost:3000). Static test:
  `npm run build:pages` then serve `hud/out` (e.g. `python -m http.server 5173 --directory hud/out`).
- Checks: `npm run typecheck`, `npm run lint`. Types: `hud/src/lib/database.types.ts` (copy of `supabase/types/`).

## App pages

| Route | What it does |
|---|---|
| `/calls/` | Calls list (client / tag / date filters), Upcoming (scheduled calls), Needs attention, Digests ("Run weekly review") |
| `/tasks/` | Tasks & projects: Board and List, project filter, show done, new task / project, action items owned by others |
| `/clients/` | Client list; `/clients/?id=…` detail with projects, timeline and pre-call brief |
| `/library/` | Frameworks and offers, add / edit (saved through `ingest`) |
| `/agents/` | Live map of the AI team by department, New arrivals, records with permissions, approvals, and the 4-step "Connect Grok bots" guide. `?id=<agent>` opens a record, `?approvals=1` the waiting list. Phones get a list |
| `/ask/` | Cited answers via `ask`; without credits shows sources and "Search instead" |
| Header | Global search (meaning + keywords via `search`) on every page |

Only the signed-in owner can use the functions with a session (`is_brain_owner`), and public
sign-ups close by themselves once there is an owner (trigger `close_signups` on `auth.users`).

## Deploying changes

- Database: never edit the 10 numbered files once you have used them; add a new one under `supabase/migrations/` (applied via the Supabase MCP or `supabase db push`).
- Edge Functions (all at once, from the repo):
  `npx supabase functions deploy --project-ref <your-project-ref> --use-api` (after `npx supabase login`).
- Web app: run **Deploy web app to GitHub Pages** in the Actions tab; it builds `hud/` (typecheck, lint, static export) and publishes `hud/out`.

## Tables (`public`, all with RLS, `owner_id`, timestamps)

| Table | Purpose |
|---|---|
| `clients` | name, company, status (lead/active/past), industry, notes |
| `sources` | raw ingested item: type, origin, external_id, url, client, occurred_at, raw_content (redacted), content_hash |
| `notes` | clean unit: title, summary, body, note_date, client; `fts` (full-text); `embedded_at` / `tagged_at` / `content_updated_at` drive re-processing |
| `chunks` | ~400-token chunks, `embedding vector(384)` (HNSW cosine), `fts` |
| `calls` | per call/meeting: attendees, action_items (`id, text, owner, due, done`), decisions |
| `frameworks`, `offers` | library; each linked to a hidden searchable note (`note_id`); `ai_summary` = AI summary of the description (ingest on save, nightly backfill) |
| `tags`, `note_tags` | kinds `source` / `date` (code), `topic` (AI), `custom` (you); `added_by` = system/ai/manual |
| `framework_offers`, `client_frameworks` | links (usage counts) |
| `ingest_log` | audit: ingested, duplicate_skipped, secret_redacted(_db), errors, job runs. Never secret values |
| `digests` | daily (nightly job) and weekly (weekly-review) summaries; count only your open items, others separately |
| `tasks` | my to-dos (board / calendar / list): manual ones + one per action item that is mine (synced by a trigger on `calls`); status todo/in_progress/done, due_date, client, project |
| `projects` | per-client projects (active/paused/done, dates); tasks can belong to one |
| `scheduled_calls` | upcoming calls you enter; auto-marked done + linked when a recording for the same client arrives within ±3 h |
| `attention_dismissals` | "Needs attention → ✓ Done": hides a reason until the note's content changes |
| `agent_departments`, `agents`, `agent_permissions` | the AI team: at most 8 departments, each with one head in Leadership; a removed agent keeps its log (`retired_at`) |
| `agent_keys` | connector keys: only the SHA-256 and the last 4 characters. Limits and usage are in `private.agent_key_usage` (locked, no policies on purpose) |
| `agent_runs`, `agent_actions` | what bots logged. Only the owner can set `approval` (`decide_agent_action`) |
| `owner_aliases` | names that mean "me" as an action-item owner (`me`); add rows for other spellings |

**Views** (security invoker): `v_recent_notes`, `v_client_timeline`, `v_open_action_items` (with
`owner_scope` = `mine` | `others` and `is_mine`; *mine* = owner in `owner_aliases`, an `internal` attendee of
that call, or no owner), `v_frameworks_library`, `v_untagged_or_stale`.

**RPCs:** `hybrid_search`, `match_chunks`, `client_brief_data`, `weekly_review_data`,
`notes_needing_work`, `set_action_item_done`, `set_task_status` (also ticks the source action item), `dismiss_attention`, `is_owner_attendee` (service role; ingest skips Fathom meetings you weren't in, logged `skipped_not_attendee`), `try_date`, `action_owner_scope`, `upsert_daily_digest`
(service role), `internal_secret_digest` (service role).

## Edge Functions

Auth is set per function in `supabase/config.toml`:

- **Frontend functions** (`search`, `ask`, `pre-call-brief`, `weekly-review`): `verify_jwt = true`, so the
  gateway rejects requests without a valid user JWT before the code runs; the code then also requires the
  configured owner (`is_brain_owner`). The web app sends the session token via `supabase.functions.invoke`.
- **Machine functions** (`ingest`, `auto-tag`, `nightly-update`, `embed-worker`): `verify_jwt = false` (their
  callers have no user JWT). They require `x-ingest-secret` (`INGEST_SHARED_SECRET`) or `x-internal-secret`
  (Vault `internal_cron_secret`); both are compared in constant time (the internal one as SHA-256 digests, so
  the Vault value never leaves the database). `ingest?adapter=fathom` also accepts a valid Fathom signature;
  `ingest` (generic adapter) also accepts the owner's session for the web app's Capture form.

| Function | Auth | Purpose |
|---|---|---|
| `ingest` | secrets, Fathom signature, owner session | Webhook: secret scan → dedup → source/note → summary (Fathom's or a first-sentences fallback) → tags → chunks → embeddings → background auto-tag. `?adapter=generic\|fathom\|notion`, `?defer_tagging=true` |
| `auto-tag` | secrets | Gemini: summary, topic tags, client match, attendees, action items, decisions. Stops at the first account-level error (`503`, `reason`) |
| `nightly-update` | secrets | Re-chunk new/edited notes, start embedding backlog, tag untagged/edited notes, fallback summaries, daily digest; self-continues on backlog. `{"task":"weekly_review"}` runs the Monday review |
| `embed-worker` | secrets | Embeds pending chunks with gte-small in ~0.9 s batches (Edge per-request CPU limit), re-invoking itself until none are left |
| `search` | JWT + owner | Meaning + keyword search (gte-small + `hybrid_search`), grouped by note with excerpts; no LLM needed |
| `ask` | JWT + owner | Hybrid search → Gemini → `{answer, found, citations[]}`; no valid citation ⇒ "Not found in your notes."; AI unavailable ⇒ `503` + matching `sources` |
| `pre-call-brief` | JWT + owner | Client calls, open items, decisions, linked + semantically matched frameworks/offers, optional cited brief |
| `agents-mcp` | agent key (`Authorization: Bearer`) | Remote MCP server for Grok Bots: 16 tools, 120 requests a minute per key. No tool deletes, publishes, runs SQL, changes permissions or approves. All bots on one key are told apart only by the name they give, so permissions are a guide for honest bots and the limits above are the real protection |
| `setup-status` | JWT + owner | Tells the Setup page which secrets are in place (yes / no / rejected, never a value) |
| `weekly-review` | JWT + owner | 7-day review → `digests` (weekly), with AI summary + priorities (the web app's button) |

### Example requests (placeholders only)

```bash
export SB_URL="https://<your-project-ref>.supabase.co/functions/v1"
export INGEST_SHARED_SECRET="<from your password manager>"
export PUBLISHABLE_KEY="<sb_publishable_... from hud/brain.config.ts>"
export USER_JWT="<your session access token>"   # for search / ask / pre-call-brief / weekly-review

# Capture a call
curl -X POST "$SB_URL/ingest" -H "Content-Type: application/json" -H "x-ingest-secret: $INGEST_SHARED_SECRET" \
  -d '{"type":"call","origin":"manual","external_id":"acme-2026-12-02","title":"Acme: pricing call","content":"<transcript>","client":"Acme","occurred_at":"2026-12-02T10:00:00+01:00","url":"https://<recording-link>"}'

# Ask (with optional filters): needs your session
curl -X POST "$SB_URL/ask" -H "Content-Type: application/json" -H "apikey: $PUBLISHABLE_KEY" -H "Authorization: Bearer $USER_JWT" \
  -d '{"question":"What did we agree with Acme about pricing?","date_from":"2026-11-01"}'

# Pre-call brief
curl -X POST "$SB_URL/pre-call-brief" -H "Content-Type: application/json" -H "apikey: $PUBLISHABLE_KEY" -H "Authorization: Bearer $USER_JWT" \
  -d '{"client":"Acme","top_k":5}'

# Weekly review / nightly update on demand (machine path, secret)
curl -X POST "$SB_URL/nightly-update" -H "Content-Type: application/json" -H "x-ingest-secret: $INGEST_SHARED_SECRET" -d '{"task":"weekly_review"}'
curl -X POST "$SB_URL/nightly-update" -H "Content-Type: application/json" -H "x-ingest-secret: $INGEST_SHARED_SECRET" -d '{}'

# Re-tag one note
curl -X POST "$SB_URL/auto-tag" -H "Content-Type: application/json" -H "x-ingest-secret: $INGEST_SHARED_SECRET" -d '{"note_id":"<uuid>"}'

# As a signed-in user via REST (RLS applies)
curl "https://<your-project-ref>.supabase.co/rest/v1/v_open_action_items?select=*" \
  -H "apikey: <PUBLISHABLE_KEY>" -H "Authorization: Bearer <USER_JWT>"
curl -X POST "https://<your-project-ref>.supabase.co/rest/v1/rpc/hybrid_search" \
  -H "apikey: <PUBLISHABLE_KEY>" -H "Authorization: Bearer <USER_JWT>" -H "Content-Type: application/json" \
  -d '{"query_text":"pricing retainer","match_count":5}'
```

## Schedules (pg_cron → pg_net → Edge Function, authenticated with the Vault secret)

| Job | Cron (UTC) | Effective time | Calls |
|---|---|---|---|
| `brain-nightly-update` | `0 * * * *` | 03:00 in your time zone (the function lets only that hour through) | `private.run_nightly_update()` |
| `brain-weekly-review` | `0 * * * *` | Monday 08:00 in your time zone | `private.run_weekly_review()` → `nightly-update` `{"task":"weekly_review"}` |
| `brain-embed-backlog` | `*/5 * * * *` | every 5 min, only acts if chunks await embeddings | `public.request_embedding_run()` |

Manual: `select private.run_nightly_update(true);` / `select private.run_weekly_review(true);`

## Secrets: where they live (values never in this repo)

| Name | Where | Who sets it |
|---|---|---|
| `INGEST_SHARED_SECRET` | Edge Functions → Secrets | you (32+ random chars) |
| `GEMINI_API_KEY` (free, from aistudio.google.com) | Edge Functions → Secrets | you |
| `FATHOM_WEBHOOK_SECRET` | Edge Functions → Secrets | you (the `whsec_…` value Fathom shows for the webhook) |
| `GEMINI_MODEL`, `NIGHTLY_TIME_BUDGET_MS` | Edge Functions → Secrets (optional) | you |
| `internal_cron_secret` | Vault | generated by migration (never displayed) |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` | built into Edge runtime | Supabase |

Names are listed in `supabase/functions/.env.example`; `.env*` files are git-ignored.

## Running your own copy

1. Create a Supabase project, then build its database: `npx supabase login`, `npx supabase link --project-ref <your-project-ref>`, `npx supabase db push`.
2. Fill in `hud/brain.config.ts`: app name, your name, time zone, logo, project URL and publishable key.
3. Start the app (`cd hud && npm ci && npm run dev`), open http://localhost:3000 and create your account. **Do this before you publish the site:** the first person to sign in becomes the owner, and sign-ups close after that.
4. Follow the **Setup** page. It covers the server functions, the Gemini key and, if you want them, Fathom and Grok bots, and ticks each step when it works.
5. Publish `hud/` (see "Deploying changes").


## Repo layout

```
SOP.md                       how to use it day to day
supabase/migrations/         the database in 10 numbered files, applied in order; starts empty
supabase/functions/          ingest, auto-tag, nightly-update, embed-worker, search, ask, pre-call-brief, weekly-review, system-metrics, setup-status, agents-mcp
supabase/functions/_shared/  scanner, chunker, embeddings, tags, auto-tag, Gemini client (ai.ts), search, adapters,
                             fallback summary, weekly review
supabase/functions/_tests/   local unit tests (node <file>): scanner_chunker, fathom, summary, mcp
supabase/tests/              database rules and the bot tools against an in-memory Postgres (npm ci && npm test)
supabase/types/              generated TypeScript types
hud/                         HUD front end (Next.js static export): src/app pages, src/components/{hud,deck,cosmos}, src/lib/brain
```

