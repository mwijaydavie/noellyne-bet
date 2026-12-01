-- Additive migration: track selection/curation version separately from formula model_version,
-- plus ev_ratio (model_prob * odds) on model_candidates for unbiased threshold analysis.
-- Historical rows remain NULL (zero alterations to existing daily_picks or model_candidates).
-- New rows after activation stamp selection_version = 'sel-v2-perday'.

ALTER TABLE public.daily_picks
  ADD COLUMN IF NOT EXISTS selection_version text;

ALTER TABLE public.model_candidates
  ADD COLUMN IF NOT EXISTS selection_version text,
  ADD COLUMN IF NOT EXISTS ev_ratio numeric(8,4);

CREATE INDEX IF NOT EXISTS idx_daily_picks_selection_version
  ON public.daily_picks (selection_version)
  WHERE selection_version IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_model_candidates_selection_version
  ON public.model_candidates (selection_version)
  WHERE selection_version IS NOT NULL;
