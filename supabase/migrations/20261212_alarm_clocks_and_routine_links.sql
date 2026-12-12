-- ==============================================================================
-- Alarms decoupled from routines, routine triggers and Routine <-> Task link
-- ==============================================================================
-- Additive only: older app builds keep working against the same database.
--   1. alarm_clocks: alarms that live on their own (optionally tied to a routine).
--   2. routine_alarms.trigger_role: what a routine alarm marks (start/end/ping).
--   3. routine_templates.duration_minutes: needed to place the "end" trigger.
--   4. routine_templates.task_id: the task mirroring the routine; its sub-tasks
--      are the practical steps of the routine.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.alarm_clocks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  routine_template_id UUID REFERENCES public.routine_templates(id) ON DELETE SET NULL,
  label TEXT NOT NULL DEFAULT '',
  alarm_time TIME NOT NULL,
  -- ISO weekdays (1 = Monday .. 7 = Sunday). Empty = rings once, on ring_on.
  days_of_week SMALLINT[] NOT NULL DEFAULT '{}'
    CHECK (days_of_week <@ ARRAY[1,2,3,4,5,6,7]::SMALLINT[]),
  ring_on DATE,
  alarm_type TEXT NOT NULL DEFAULT 'native_aggressive'
    CHECK (alarm_type IN ('push', 'native_aggressive')),
  is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT alarm_clocks_once_needs_date
    CHECK (cardinality(days_of_week) > 0 OR ring_on IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_alarm_clocks_user ON public.alarm_clocks(user_id);

ALTER TABLE public.alarm_clocks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage their own alarm_clocks" ON public.alarm_clocks;
CREATE POLICY "Users manage their own alarm_clocks"
  ON public.alarm_clocks
  FOR ALL
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

ALTER TABLE public.routine_alarms
  ADD COLUMN IF NOT EXISTS trigger_role TEXT NOT NULL DEFAULT 'ping'
    CHECK (trigger_role IN ('start', 'end', 'ping'));

COMMENT ON COLUMN public.routine_alarms.trigger_role IS
  'start/ping: offset_minutes is relative to the routine start; end: relative to start + duration_minutes';

ALTER TABLE public.routine_templates
  ADD COLUMN IF NOT EXISTS duration_minutes INTEGER
    CHECK (duration_minutes IS NULL OR duration_minutes > 0);

ALTER TABLE public.routine_templates
  ADD COLUMN IF NOT EXISTS task_id UUID REFERENCES public.tasks(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_routine_templates_task
  ON public.routine_templates(task_id) WHERE task_id IS NOT NULL;
