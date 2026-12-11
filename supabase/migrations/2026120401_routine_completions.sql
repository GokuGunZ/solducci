-- ==============================================================================
-- Migration: Routine Completions for Real Habit Tracking (M2)
-- Date: 2026-12-04
-- Description:
--   1. Creates public.routine_completions for daily check-in persistence
--      replacing mock streaks in HabitHubView.
--   2. Enforces strict context-isolated RLS (matching hardened routine_templates
--      ex-member safe predicate) with user_id = auth.uid() on writes.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.routine_completions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  routine_template_id UUID NOT NULL REFERENCES public.routine_templates(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  completed_date DATE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_routine_completion_per_day UNIQUE (routine_template_id, user_id, completed_date)
);

CREATE INDEX IF NOT EXISTS idx_routine_completions_template_date
  ON public.routine_completions (routine_template_id, completed_date DESC);

CREATE INDEX IF NOT EXISTS idx_routine_completions_user_date
  ON public.routine_completions (user_id, completed_date DESC);

ALTER TABLE public.routine_completions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can select routine_completions" ON public.routine_completions;
CREATE POLICY "Users can select routine_completions"
  ON public.routine_completions
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_completions.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  );

DROP POLICY IF EXISTS "Users can insert routine_completions" ON public.routine_completions;
CREATE POLICY "Users can insert routine_completions"
  ON public.routine_completions
  FOR INSERT
  WITH CHECK (
    routine_completions.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_completions.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  );

DROP POLICY IF EXISTS "Users can delete routine_completions" ON public.routine_completions;
CREATE POLICY "Users can delete routine_completions"
  ON public.routine_completions
  FOR DELETE
  USING (
    routine_completions.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_completions.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  );
