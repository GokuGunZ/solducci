-- ==============================================================================
-- Migration: Expenses captured only once
-- Date: 2026-12-30
-- Description:
--   Expenses are numbered by the server, so when an answer is lost the app cannot
--   tell whether one has arrived. capture_id is chosen on the device before
--   sending: the same one twice is refused.
--
-- Only adds an optional column: existing expenses and installed versions of the
-- app are not affected. No table data is changed. Safe to run twice.
--
-- To go back:
--   DROP INDEX IF EXISTS public.uq_expenses_capture_id;
--   ALTER TABLE public.expenses DROP COLUMN IF EXISTS capture_id;
-- ==============================================================================

ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS capture_id UUID;

CREATE UNIQUE INDEX IF NOT EXISTS uq_expenses_capture_id
  ON public.expenses (capture_id) WHERE capture_id IS NOT NULL;

-- The interface in front of the database learns of the new column at once.
NOTIFY pgrst, 'reload schema';
