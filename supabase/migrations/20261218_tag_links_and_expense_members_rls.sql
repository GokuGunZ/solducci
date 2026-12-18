-- ==============================================================================
-- Migration: Tag links and expense membership rules
-- Date: 2026-12-18
-- Description:
--   1. Tags linked to shared tasks and resources must belong to the caller,
--      or already be visible to them.
--   2. Split users must be members of the expense group. A personal expense
--      can only be split to its owner.
--   3. The payer of a group expense must be a member of its group. Rows
--      written before this rule stay editable while their payer is unchanged.
--   4. Payers keep edit rights on an expense only while they are members of
--      its group.
--
-- No table data is changed and no existing row is checked again.
-- ==============================================================================

-- ==============================================================================
-- STEP 1: Helper
-- Answers only about groups the caller belongs to, so it reveals no membership
-- the caller cannot already read.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.is_expense_group_member(p_expense_id BIGINT, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.expenses e
    JOIN public.group_members m ON m.group_id = e.group_id
    WHERE e.id = p_expense_id
      AND m.user_id = p_user_id
      AND public.is_group_member(e.group_id)
  );
$$;

REVOKE EXECUTE ON FUNCTION public.is_expense_group_member(BIGINT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_expense_group_member(BIGINT, UUID) TO authenticated;

-- ==============================================================================
-- STEP 2: Tag links
-- The app keeps links it does not change, so a tag of another member already
-- on the item is never written again.
-- ==============================================================================

-- Policies add up, so one left over from a manual change would undo this step.
DO $$
DECLARE
  t TEXT;
  p RECORD;
BEGIN
  FOREACH t IN ARRAY ARRAY['task_tags', 'resource_item_tags'] LOOP
    FOR p IN
      SELECT policyname FROM pg_policies
      WHERE schemaname = 'public' AND tablename = t
    LOOP
      RAISE NOTICE 'Replacing policy "%" on %', p.policyname, t;
      EXECUTE format('DROP POLICY %I ON public.%I', p.policyname, t);
    END LOOP;
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

CREATE POLICY "Users can view task_tags of visible tasks"
  ON public.task_tags FOR SELECT TO authenticated
  USING (public.can_access_task(task_id));

CREATE POLICY "Users can link own or visible tags to tasks"
  ON public.task_tags FOR INSERT TO authenticated
  WITH CHECK (
    public.can_access_task(task_id)
    AND (public.owns_tag(tag_id) OR public.can_view_tag(tag_id))
  );

CREATE POLICY "Users can update task_tags with own or visible tags"
  ON public.task_tags FOR UPDATE TO authenticated
  USING (public.can_access_task(task_id))
  WITH CHECK (
    public.can_access_task(task_id)
    AND (public.owns_tag(tag_id) OR public.can_view_tag(tag_id))
  );

CREATE POLICY "Users can remove tags from visible tasks"
  ON public.task_tags FOR DELETE TO authenticated
  USING (public.can_access_task(task_id));

CREATE POLICY "Users can view resource_item_tags of visible resources"
  ON public.resource_item_tags FOR SELECT TO authenticated
  USING (public.can_access_resource_item(resource_item_id));

CREATE POLICY "Users can link own or visible tags to resources"
  ON public.resource_item_tags FOR INSERT TO authenticated
  WITH CHECK (
    public.can_access_resource_item(resource_item_id)
    AND (public.owns_tag(tag_id) OR public.can_view_tag(tag_id))
  );

CREATE POLICY "Users can update resource_item_tags with own or visible tags"
  ON public.resource_item_tags FOR UPDATE TO authenticated
  USING (public.can_access_resource_item(resource_item_id))
  WITH CHECK (
    public.can_access_resource_item(resource_item_id)
    AND (public.owns_tag(tag_id) OR public.can_view_tag(tag_id))
  );

CREATE POLICY "Users can remove tags from visible resources"
  ON public.resource_item_tags FOR DELETE TO authenticated
  USING (public.can_access_resource_item(resource_item_id));

-- ==============================================================================
-- STEP 3: Splits
-- ==============================================================================

DROP POLICY IF EXISTS "Users can add splits to shared expenses" ON public.expense_splits;

CREATE POLICY "Users can add splits to shared expenses"
  ON public.expense_splits FOR INSERT TO authenticated
  WITH CHECK (
    public.can_edit_expense_splits(expense_id)
    AND (user_id = auth.uid() OR public.is_expense_group_member(expense_id, user_id))
  );

-- ==============================================================================
-- STEP 4: Payers
-- A trigger rather than a policy: it can tell a new payer from one already
-- stored, so older expenses paid by former members can still be edited.
-- It runs with the caller's rights: outside the group it finds no members,
-- so the answer never depends on who belongs to a group the caller cannot see.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.check_expense_payer_membership()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.group_id IS NOT NULL
     AND NEW.paid_by IS NOT NULL
     AND (
       TG_OP = 'INSERT'
       OR NEW.paid_by IS DISTINCT FROM OLD.paid_by
       OR NEW.group_id IS DISTINCT FROM OLD.group_id
     )
     AND NOT EXISTS (
       SELECT 1 FROM public.group_members m
       WHERE m.group_id = NEW.group_id AND m.user_id = NEW.paid_by
     )
  THEN
    RAISE EXCEPTION 'paid_by must be a member of the expense group'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.check_expense_payer_membership() FROM PUBLIC, anon;

DROP TRIGGER IF EXISTS check_expense_payer_membership ON public.expenses;
CREATE TRIGGER check_expense_payer_membership
  BEFORE INSERT OR UPDATE OF paid_by, group_id ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION public.check_expense_payer_membership();

DROP POLICY IF EXISTS "Owners and payers can update expenses" ON public.expenses;

CREATE POLICY "Owners and payers can update expenses"
  ON public.expenses FOR UPDATE TO authenticated
  USING (
    user_id::text = auth.uid()::text
    OR (paid_by = auth.uid() AND public.is_group_member(group_id))
  )
  WITH CHECK (
    (group_id IS NULL AND user_id::text = auth.uid()::text)
    OR (
      public.is_group_member(group_id)
      AND (user_id::text = auth.uid()::text OR paid_by = auth.uid())
      -- The owner must belong to the group, so no one else's expense is placed in it.
      AND (
        user_id IS NULL
        OR user_id::text = auth.uid()::text
        OR EXISTS (
          SELECT 1 FROM public.group_members m
          WHERE m.group_id = expenses.group_id AND m.user_id::text = expenses.user_id::text
        )
      )
    )
  );
