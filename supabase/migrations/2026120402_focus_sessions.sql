-- ==============================================================================
-- Migration: Focus Sessions Persistence (M3 — Life OS Session Compatible)
-- Date: 2026-12-04
-- Description:
--   1. Creates public.focus_sessions for completed/abandoned Focus Mode timers.
--   2. Strictly user-private RLS (author-owned, matching life_sessions privacy).
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.focus_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  group_id UUID REFERENCES public.groups(id) ON DELETE SET NULL,
  label TEXT NOT NULL DEFAULT 'Focus',
  planned_minutes INTEGER NOT NULL CHECK (planned_minutes > 0),
  actual_seconds INTEGER NOT NULL CHECK (actual_seconds >= 0),
  status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'abandoned')),
  started_at TIMESTAMPTZ NOT NULL,
  completed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_focus_sessions_user_completed
  ON public.focus_sessions (user_id, completed_at DESC);

ALTER TABLE public.focus_sessions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage own focus_sessions" ON public.focus_sessions;
CREATE POLICY "Users can manage own focus_sessions"
  ON public.focus_sessions
  FOR ALL
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());
