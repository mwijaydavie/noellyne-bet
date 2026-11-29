-- ============================================================================
-- Part A (Pre-Sehemu b): Additive `public.model_candidates` table
-- Project: tahigoqhuyxedhmeqhnp (Noellyne)
--
-- Purpose:
--   Stores EVERY evaluated candidate across ALL markets (Football 1X2, DC,
--   Totals O/U; NBA Moneyline, Spread, Totals) so model vs vig-free market
--   audits have zero selection bias and can be segmented by `model_version`
--   and `market_type`.
--
-- Safety guarantees:
--   1. Strictly additive new table — zero modifications to `public.daily_picks`.
--   2. RLS enabled with NO anon/authenticated public read policy (`service_role`
--      / n8n credential only).
-- ============================================================================

create table if not exists public.model_candidates (
  id uuid primary key default gen_random_uuid(),
  evaluated_at timestamptz not null default now(),
  run_bucket text not null,
  execution_id text,
  model_version text not null,
  event_id text not null,
  sport text not null check (sport in ('football', 'basketball')),
  league text not null,
  match text not null,
  kickoff_time timestamptz,
  market text not null,
  market_type text not null,
  odds numeric not null,
  odds_source text not null,
  fair_prob_pct numeric not null,
  model_prob_pct numeric not null,
  pulse_delta_pct numeric not null,
  edge_pct numeric not null,
  selected boolean not null default false,
  reject_reason text,
  created_at timestamptz not null default now()
);

create unique index if not exists model_candidates_dedupe_idx
  on public.model_candidates (model_version, event_id, market, run_bucket);

create index if not exists model_candidates_eval_idx
  on public.model_candidates (evaluated_at desc, market_type);

create index if not exists model_candidates_version_market_idx
  on public.model_candidates (model_version, market_type);

alter table public.model_candidates enable row level security;

grant all on public.model_candidates to service_role;

comment on table public.model_candidates is
  'Unbiased audit log of every market candidate evaluated by Hermes Quant Model (all markets, selected and rejected).';
