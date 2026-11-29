-- ============================================================================
-- Deploy #2 — Sehemu (a): Additive audit columns + transactional verified backfill
-- Project: tahigoqhuyxedhmeqhnp (Noellyne)
--
-- Safety guarantees:
--   1. Strictly additive columns only — NEVER touches odds, confidence, score,
--      result, units, or profit_units.
--   2. Runs inside a single transaction and asserts ROW_COUNT = 27 for
--      is_legacy = true; rolls back automatically if count differs.
--   3. Preserves honest odds provenance:
--        - 27 legacy rows           -> 'espn:DraftKings (assumed)'
--        - other historical rows    -> 'espn:unlogged (pre-2026-11-29)'
--          (no bookmaker provider field was stored on historical rows)
-- ============================================================================

begin;

-- 1. Additive schema columns
alter table public.daily_picks
  add column if not exists is_legacy boolean not null default false,
  add column if not exists odds_source text,
  add column if not exists closing_odds numeric,
  add column if not exists closing_odds_source text,
  add column if not exists clv_pct numeric;

create index if not exists daily_picks_is_legacy_idx
  on public.daily_picks (is_legacy);

create index if not exists daily_picks_event_id_idx
  on public.daily_picks (event_id);

comment on column public.daily_picks.is_legacy is
  'True for legacy Google Sheet backfill rows (Nov 16-21, confidence=70 placeholder, empty score).';
comment on column public.daily_picks.odds_source is
  'Explicit bookmaker/feed source of opening odds (e.g. espn:DraftKings, the-odds-api:pinnacle).';
comment on column public.daily_picks.closing_odds is
  'Closing decimal odds captured shortly before kickoff for CLV verification.';
comment on column public.daily_picks.closing_odds_source is
  'Explicit source of closing_odds (sharp line e.g. the-odds-api:pinnacle).';
comment on column public.daily_picks.clv_pct is
  'Closing Line Value percentage comparing opening odds vs closing_odds.';

-- 2. Verified transactional backfill (asserts exactly 27 legacy rows or ROLLBACK)
do $$
declare
  v_legacy_count int;
  v_other_count  int;
begin
  update public.daily_picks
     set is_legacy   = true,
         odds_source = coalesce(odds_source, 'espn:DraftKings (assumed)')
   where status = 'settled'
     and confidence = 70
     and coalesce(trim(score), '') = ''
     and kickoff_time < '2026-11-21T12:00:00Z';

  get diagnostics v_legacy_count = row_count;
  if v_legacy_count <> 27 then
    raise exception 'ABORTED: expected exactly 27 legacy rows, updated % — rolling back!', v_legacy_count;
  end if;

  -- Non-legacy historical rows had no stored provider field prior to 2026-11-29
  update public.daily_picks
     set odds_source = 'espn:unlogged (pre-2026-11-29)'
   where is_legacy = false
     and odds_source is null;

  get diagnostics v_other_count = row_count;
  raise notice 'OK: tagged % legacy rows and % non-legacy historical rows.', v_legacy_count, v_other_count;
end $$;

commit;

-- 3. Post-migration verification summary
select
  count(*) as total_rows,
  count(*) filter (where is_legacy) as legacy_rows,
  count(*) filter (where not is_legacy) as clean_rows,
  count(*) filter (where odds_source is null) as null_odds_source,
  odds_source,
  count(*) as rows_per_source
from public.daily_picks
group by rollup (odds_source)
order by odds_source nulls last;
