-- ==============================================================================
-- Migration: Feedback on the app
-- Date: 2026-12-31
-- Description:
--   Anyone signed in can send ideas and problems. Only the accounts listed in
--   app_feedback_readers can read them: not even the sender, once sent. The list
--   is out of reach of every client and is changed only from here or from the
--   SQL editor.
--
-- Only adds tables and functions. No existing data is changed. Safe to run twice.
--
-- To go back:
--   DROP TABLE IF EXISTS public.app_feedback, public.app_feedback_readers;
--   DROP FUNCTION IF EXISTS public.can_read_app_feedback(), public.sign_app_feedback();
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.app_feedback_readers (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);
ALTER TABLE public.app_feedback_readers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_feedback_readers FROM PUBLIC, anon, authenticated;

-- The account is kept by id: an address could change hands.
INSERT INTO public.app_feedback_readers (user_id)
  SELECT id FROM auth.users WHERE lower(email) = 'test@te.st'
  ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.can_read_app_feedback()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.app_feedback_readers r WHERE r.user_id = auth.uid());
$$;
REVOKE ALL ON FUNCTION public.can_read_app_feedback() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_app_feedback() TO authenticated;

CREATE TABLE IF NOT EXISTS public.app_feedback (
  -- Chosen on the device: sent twice, it is stored once
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  sender TEXT,
  kind TEXT NOT NULL CHECK (kind IN ('problem', 'idea', 'other')),
  message TEXT NOT NULL CHECK (length(btrim(message)) > 0 AND length(message) <= 4000),
  context JSONB NOT NULL DEFAULT '{}'
    CHECK (jsonb_typeof(context) = 'object' AND length(context::text) <= 16000),
  resolved BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_app_feedback_newest ON public.app_feedback (resolved, created_at DESC);

-- Who sent it is written by the server, as they were called then.
CREATE OR REPLACE FUNCTION public.sign_app_feedback()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  SELECT concat_ws(' · ', nullif(btrim(p.nickname), ''), p.email) INTO NEW.sender
    FROM public.profiles p WHERE p.id = NEW.user_id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.sign_app_feedback() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS sign_app_feedback ON public.app_feedback;
CREATE TRIGGER sign_app_feedback BEFORE INSERT ON public.app_feedback
  FOR EACH ROW EXECUTE FUNCTION public.sign_app_feedback();

ALTER TABLE public.app_feedback ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_feedback FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT (id, kind, message, context), UPDATE (resolved)
  ON public.app_feedback TO authenticated;

DROP POLICY IF EXISTS "Users can send feedback" ON public.app_feedback;
CREATE POLICY "Users can send feedback" ON public.app_feedback
  FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
DROP POLICY IF EXISTS "Readers can see feedback" ON public.app_feedback;
CREATE POLICY "Readers can see feedback" ON public.app_feedback
  FOR SELECT TO authenticated USING (public.can_read_app_feedback());
DROP POLICY IF EXISTS "Readers can mark feedback" ON public.app_feedback;
CREATE POLICY "Readers can mark feedback" ON public.app_feedback
  FOR UPDATE TO authenticated
  USING (public.can_read_app_feedback()) WITH CHECK (public.can_read_app_feedback());

-- The interface in front of the database learns of the new tables at once.
NOTIFY pgrst, 'reload schema';
