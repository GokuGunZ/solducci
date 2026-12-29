-- ==============================================================================
-- Migration: Every entity belongs to its owner or to a group
-- Date: 2026-12-29
-- Description:
--   1. Tags can belong to a group: all its members see, edit and delete them.
--      A tag without a group stays with who made it.
--   2. Rows of a group can only be written by its members.
--   3. Removes rules of 2024 left on documents and tasks: the later ones
--      already cover them.
--
-- Additive: app builds that do not know tags.group_id keep working. The links
-- between tags and items of different contexts are dealt with by
-- 20261231_tag_links_in_context.sql, once the app is updated.
-- No row is changed. Safe to run twice.
-- ==============================================================================

-- ==============================================================================
-- STEP 1: Tags
-- ==============================================================================

ALTER TABLE public.tags ADD COLUMN IF NOT EXISTS group_id UUID REFERENCES public.groups(id) ON DELETE CASCADE;
COMMENT ON COLUMN public.tags.group_id IS
  'Group the tag belongs to. NULL: personal tag of user_id. With a group, user_id is only who made it';

-- The same name can be used once in each context.
ALTER TABLE public.tags DROP CONSTRAINT IF EXISTS unique_user_tag_name;
CREATE UNIQUE INDEX IF NOT EXISTS unique_personal_tag_name ON public.tags (user_id, name) WHERE group_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS unique_group_tag_name ON public.tags (group_id, name) WHERE group_id IS NOT NULL;

-- Whether the tag is the caller's: their own, or of one of their groups.
CREATE OR REPLACE FUNCTION public.owns_tag(p_tag_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.tags t
    WHERE t.id = p_tag_id
      AND CASE WHEN t.group_id IS NULL THEN t.user_id = auth.uid()
               ELSE public.is_group_member(t.group_id) END
  );
$$;

DROP POLICY IF EXISTS "Users can view own tags and tags on shared items" ON public.tags;
DROP POLICY IF EXISTS "Users can create their own tags" ON public.tags;
DROP POLICY IF EXISTS "Users can update their own tags" ON public.tags;
DROP POLICY IF EXISTS "Users can delete their own tags" ON public.tags;
DROP POLICY IF EXISTS "Users can view tags of their contexts" ON public.tags;
DROP POLICY IF EXISTS "Users can create tags in their contexts" ON public.tags;
DROP POLICY IF EXISTS "Users can update tags of their contexts" ON public.tags;
DROP POLICY IF EXISTS "Users can delete tags of their contexts" ON public.tags;

-- The columns are read here as well: a function does not see the row being added.
CREATE POLICY "Users can view tags of their contexts"
  ON public.tags FOR SELECT TO authenticated
  USING (
    (group_id IS NULL AND user_id = auth.uid())
    OR public.is_group_member(group_id)
    OR public.can_view_tag(id)
  );

CREATE POLICY "Users can create tags in their contexts"
  ON public.tags FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND (group_id IS NULL OR public.is_group_member(group_id)));

CREATE POLICY "Users can update tags of their contexts"
  ON public.tags FOR UPDATE TO authenticated
  USING ((group_id IS NULL AND user_id = auth.uid()) OR public.is_group_member(group_id))
  WITH CHECK ((group_id IS NULL AND user_id = auth.uid()) OR public.is_group_member(group_id));

CREATE POLICY "Users can delete tags of their contexts"
  ON public.tags FOR DELETE TO authenticated
  USING ((group_id IS NULL AND user_id = auth.uid()) OR public.is_group_member(group_id));

-- A policy cannot compare a row with what it was, nor with its parent.
CREATE OR REPLACE FUNCTION public.check_tag_context()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  -- Only what users write directly, not cleanups run by the owner of the table.
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' AND (NEW.group_id IS DISTINCT FROM OLD.group_id
                           OR NEW.user_id IS DISTINCT FROM OLD.user_id) THEN
    RAISE EXCEPTION 'a tag cannot change context' USING ERRCODE = '42501';
  END IF;
  IF NEW.parent_tag_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.parent_tag_id IS DISTINCT FROM OLD.parent_tag_id)
     AND NOT EXISTS (
       SELECT 1 FROM public.tags p
       WHERE p.id = NEW.parent_tag_id
         AND p.group_id IS NOT DISTINCT FROM NEW.group_id
         AND (p.group_id IS NOT NULL OR p.user_id = NEW.user_id)
     ) THEN
    RAISE EXCEPTION 'the parent tag is in another context' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.check_tag_context() FROM PUBLIC, anon;

DROP TRIGGER IF EXISTS check_tag_context ON public.tags;
CREATE TRIGGER check_tag_context
  BEFORE INSERT OR UPDATE ON public.tags
  FOR EACH ROW EXECUTE FUNCTION public.check_tag_context();

-- ==============================================================================
-- STEP 2: Rows of a group are written by its members
-- Who can read them does not change.
-- ==============================================================================

DROP POLICY IF EXISTS "Users can manage own or group wallets" ON public.wallets;
DROP POLICY IF EXISTS "Users can manage own or group incomes" ON public.incomes;
DROP POLICY IF EXISTS "Users can manage their own recurring transactions" ON public.recurring_transactions;
DROP POLICY IF EXISTS "Access canvas_nodes based on user or group" ON public.canvas_nodes;

DO $$
DECLARE
  t TEXT;
  writers CONSTANT TEXT := '((group_id IS NULL AND user_id = auth.uid()) OR public.is_group_member(group_id))';
BEGIN
  FOREACH t IN ARRAY ARRAY['wallets', 'incomes', 'recurring_transactions', 'canvas_nodes'] LOOP
    EXECUTE format('DROP POLICY IF EXISTS "Users can view own or group rows" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "Users can insert in their contexts" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "Users can update in their contexts" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "Users can delete in their contexts" ON public.%I', t);
    EXECUTE format('CREATE POLICY "Users can view own or group rows" ON public.%I FOR SELECT
      USING (user_id = auth.uid() OR public.is_group_member(group_id))', t);
    EXECUTE format('CREATE POLICY "Users can insert in their contexts" ON public.%I FOR INSERT
      WITH CHECK %s', t, writers);
    EXECUTE format('CREATE POLICY "Users can update in their contexts" ON public.%I FOR UPDATE
      USING %s WITH CHECK %s', t, writers, writers);
    EXECUTE format('CREATE POLICY "Users can delete in their contexts" ON public.%I FOR DELETE
      USING %s', t, writers);
  END LOOP;
END $$;

DROP POLICY IF EXISTS "Users can manage own focus_sessions" ON public.focus_sessions;
CREATE POLICY "Users can manage own focus_sessions"
  ON public.focus_sessions FOR ALL
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid() AND (group_id IS NULL OR public.is_group_member(group_id)));

DROP POLICY IF EXISTS "Users can insert own or group portfolios" ON public.investment_portfolios;
CREATE POLICY "Users can insert own or group portfolios"
  ON public.investment_portfolios FOR INSERT
  WITH CHECK (user_id::text = auth.uid()::text AND (group_id IS NULL OR public.is_group_member(group_id)));

DROP POLICY IF EXISTS "Users can update own or group portfolios" ON public.investment_portfolios;
CREATE POLICY "Users can update own or group portfolios"
  ON public.investment_portfolios FOR UPDATE
  USING ((group_id IS NULL AND user_id::text = auth.uid()::text) OR public.is_group_member(group_id))
  WITH CHECK ((group_id IS NULL AND user_id::text = auth.uid()::text) OR public.is_group_member(group_id));

DROP POLICY IF EXISTS "Users can delete own portfolios" ON public.investment_portfolios;
CREATE POLICY "Users can delete own portfolios"
  ON public.investment_portfolios FOR DELETE
  USING (user_id::text = auth.uid()::text AND (group_id IS NULL OR public.is_group_member(group_id)));

-- ==============================================================================
-- STEP 3: Rules of 2024 replaced by "Users can access documents" and
-- "Users can access tasks"
-- ==============================================================================

DROP POLICY IF EXISTS "Users can view their own documents" ON public.documents;
DROP POLICY IF EXISTS "Users can insert their own documents" ON public.documents;
DROP POLICY IF EXISTS "Users can update their own documents" ON public.documents;
DROP POLICY IF EXISTS "Users can delete their own documents" ON public.documents;
DROP POLICY IF EXISTS "Users can view tasks from their documents" ON public.tasks;
DROP POLICY IF EXISTS "Users can insert tasks to their documents" ON public.tasks;
DROP POLICY IF EXISTS "Users can update tasks from their documents" ON public.tasks;
DROP POLICY IF EXISTS "Users can delete tasks from their documents" ON public.tasks;
