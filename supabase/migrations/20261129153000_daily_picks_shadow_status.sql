-- ============================================================================
-- Emergency Shadow Stopgap — Step (a): Allow 'shadow' & 'shadow_settled' status
-- Project: tahigoqhuyxedhmeqhnp (Noellyne)
--
-- Safety guarantees:
--   1. Strictly widens daily_picks_status_check inside a single transaction.
--   2. NEVER touches any existing rows or public RLS policy.
--   3. Public RLS ("daily_picks public read") stays strictly:
--      status IN ('published', 'settled') -> shadow & shadow_settled are 100%
--      hidden from anon/authenticated users, APK, AI Chat, and Audit PDF.
-- ============================================================================

begin;

alter table public.daily_picks
  drop constraint if exists daily_picks_status_check;

alter table public.daily_picks
  add constraint daily_picks_status_check
  check (status in ('draft', 'published', 'settled', 'void', 'shadow', 'shadow_settled'));

commit;

-- Post-migration verification: confirm new constraint + intact row counts
select
  conname,
  pg_get_constraintdef(oid) as constraint_def
from pg_constraint
where conrelid = 'public.daily_picks'::regclass
  and conname = 'daily_picks_status_check';

select
  status,
  count(*) as row_count
from public.daily_picks
group by rollup (status)
order by status nulls last;
