-- ==============================================================================
-- Migration: Harden Time Management RLS & Poll Option Labels (M0)
-- Date: 2026-12-04
-- Description:
--   1. Closes open USING (true) RLS policies on time_scenario_participants,
--      time_polls, time_poll_options, and time_poll_votes.
--   2. Splits time_scenario_participants RLS strictly by operation so only
--      participants can modify their own RSVP and invites are restricted to
--      verified group members with 'pending' status (REV-01).
--   3. Tightens routine_templates, routine_alarms, and routine_schedules RLS
--      so ex-group members lose access to group routines they originally created
--      (REV-02).
--   4. Adds optional label TEXT to time_poll_options so outing polls support
--      both time slots and place/activity labels (REV-06).
-- ==============================================================================

-- ==============================================================================
-- STEP 1: Additive column for Outing poll option labels
-- ==============================================================================

ALTER TABLE public.time_poll_options
  ADD COLUMN IF NOT EXISTS label TEXT;

COMMENT ON COLUMN public.time_poll_options.label IS
  'Optional human-readable label for place/activity (e.g. "Sushi", "Pub in centro") alongside proposed_start_time';

-- ==============================================================================
-- STEP 2: Operation-split RLS on time_scenario_participants (REV-01)
-- ==============================================================================

DROP POLICY IF EXISTS "Users can view all time_scenario_participants" ON public.time_scenario_participants;
DROP POLICY IF EXISTS "Users can insert time_scenario_participants" ON public.time_scenario_participants;
DROP POLICY IF EXISTS "Users can update time_scenario_participants" ON public.time_scenario_participants;
DROP POLICY IF EXISTS "Users can delete time_scenario_participants" ON public.time_scenario_participants;
DROP POLICY IF EXISTS "Users can select time_scenario_participants" ON public.time_scenario_participants;

CREATE POLICY "Users can select time_scenario_participants"
  ON public.time_scenario_participants
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1
      FROM public.time_scenarios ts
      JOIN public.documents d ON d.id = ts.document_id
      WHERE ts.id = time_scenario_participants.time_scenario_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

CREATE POLICY "Users can insert time_scenario_participants"
  ON public.time_scenario_participants
  FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.time_scenarios ts
      JOIN public.documents d ON d.id = ts.document_id
      WHERE ts.id = time_scenario_participants.time_scenario_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
        AND (
          time_scenario_participants.user_id = auth.uid()
          OR (
            d.group_id IS NOT NULL
            AND time_scenario_participants.rsvp_status = 'pending'
            AND EXISTS (
              SELECT 1
              FROM public.group_members gm
              WHERE gm.group_id = d.group_id
                AND gm.user_id = time_scenario_participants.user_id
            )
          )
        )
    )
  );

CREATE POLICY "Users can update time_scenario_participants"
  ON public.time_scenario_participants
  FOR UPDATE
  USING (
    time_scenario_participants.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.time_scenarios ts
      JOIN public.documents d ON d.id = ts.document_id
      WHERE ts.id = time_scenario_participants.time_scenario_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  )
  WITH CHECK (
    time_scenario_participants.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.time_scenarios ts
      JOIN public.documents d ON d.id = ts.document_id
      WHERE ts.id = time_scenario_participants.time_scenario_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

CREATE POLICY "Users can delete time_scenario_participants"
  ON public.time_scenario_participants
  FOR DELETE
  USING (
    EXISTS (
      SELECT 1
      FROM public.time_scenarios ts
      JOIN public.documents d ON d.id = ts.document_id
      WHERE ts.id = time_scenario_participants.time_scenario_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
        AND (
          time_scenario_participants.user_id = auth.uid()
          OR d.user_id = auth.uid()
        )
    )
  );

-- ==============================================================================
-- STEP 3: Context-isolated RLS on time_polls, time_poll_options, time_poll_votes
-- ==============================================================================

DROP POLICY IF EXISTS "Users can view all time_polls" ON public.time_polls;
DROP POLICY IF EXISTS "Users can insert time_polls" ON public.time_polls;
DROP POLICY IF EXISTS "Users can update time_polls" ON public.time_polls;
DROP POLICY IF EXISTS "Users can delete time_polls" ON public.time_polls;
DROP POLICY IF EXISTS "Users can access time_polls" ON public.time_polls;

CREATE POLICY "Users can access time_polls"
  ON public.time_polls
  FOR ALL
  USING (
    EXISTS (
      SELECT 1
      FROM public.documents d
      WHERE d.id = time_polls.document_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.documents d
      WHERE d.id = time_polls.document_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

DROP POLICY IF EXISTS "Users can view all time_poll_options" ON public.time_poll_options;
DROP POLICY IF EXISTS "Users can insert time_poll_options" ON public.time_poll_options;
DROP POLICY IF EXISTS "Users can update time_poll_options" ON public.time_poll_options;
DROP POLICY IF EXISTS "Users can delete time_poll_options" ON public.time_poll_options;
DROP POLICY IF EXISTS "Users can access time_poll_options" ON public.time_poll_options;

CREATE POLICY "Users can access time_poll_options"
  ON public.time_poll_options
  FOR ALL
  USING (
    EXISTS (
      SELECT 1
      FROM public.time_polls tp
      JOIN public.documents d ON d.id = tp.document_id
      WHERE tp.id = time_poll_options.poll_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.time_polls tp
      JOIN public.documents d ON d.id = tp.document_id
      WHERE tp.id = time_poll_options.poll_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

DROP POLICY IF EXISTS "Users can view all time_poll_votes" ON public.time_poll_votes;
DROP POLICY IF EXISTS "Users can insert time_poll_votes" ON public.time_poll_votes;
DROP POLICY IF EXISTS "Users can delete time_poll_votes" ON public.time_poll_votes;
DROP POLICY IF EXISTS "Users can select time_poll_votes" ON public.time_poll_votes;

CREATE POLICY "Users can select time_poll_votes"
  ON public.time_poll_votes
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1
      FROM public.time_poll_options tpo
      JOIN public.time_polls tp ON tp.id = tpo.poll_id
      JOIN public.documents d ON d.id = tp.document_id
      WHERE tpo.id = time_poll_votes.option_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

CREATE POLICY "Users can insert time_poll_votes"
  ON public.time_poll_votes
  FOR INSERT
  WITH CHECK (
    time_poll_votes.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.time_poll_options tpo
      JOIN public.time_polls tp ON tp.id = tpo.poll_id
      JOIN public.documents d ON d.id = tp.document_id
      WHERE tpo.id = time_poll_votes.option_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

CREATE POLICY "Users can delete time_poll_votes"
  ON public.time_poll_votes
  FOR DELETE
  USING (
    time_poll_votes.user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.time_poll_options tpo
      JOIN public.time_polls tp ON tp.id = tpo.poll_id
      JOIN public.documents d ON d.id = tp.document_id
      WHERE tpo.id = time_poll_votes.option_id
        AND (
          d.user_id = auth.uid()
          OR (d.group_id IS NOT NULL AND public.is_group_member(d.group_id))
        )
    )
  );

-- ==============================================================================
-- STEP 4: Fix ex-member access leak on routine_templates / alarms / schedules (REV-02)
-- ==============================================================================

DROP POLICY IF EXISTS "Users can access routine_templates" ON public.routine_templates;
CREATE POLICY "Users can access routine_templates"
  ON public.routine_templates
  FOR ALL
  USING (
    (group_id IS NULL AND user_id = auth.uid())
    OR (group_id IS NOT NULL AND public.is_group_member(group_id))
  )
  WITH CHECK (
    (group_id IS NULL AND user_id = auth.uid())
    OR (group_id IS NOT NULL AND public.is_group_member(group_id))
  );

DROP POLICY IF EXISTS "Users can access routine_alarms" ON public.routine_alarms;
CREATE POLICY "Users can access routine_alarms"
  ON public.routine_alarms
  FOR ALL
  USING (
    EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_alarms.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_alarms.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  );

DROP POLICY IF EXISTS "Users can access routine_schedules" ON public.routine_schedules;
CREATE POLICY "Users can access routine_schedules"
  ON public.routine_schedules
  FOR ALL
  USING (
    EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_schedules.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.routine_templates rt
      WHERE rt.id = routine_schedules.routine_template_id
        AND (
          (rt.group_id IS NULL AND rt.user_id = auth.uid())
          OR (rt.group_id IS NOT NULL AND public.is_group_member(rt.group_id))
        )
    )
  );
