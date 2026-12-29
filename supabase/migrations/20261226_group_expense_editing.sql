-- ==============================================================================
-- Migration: Every member can edit the expenses of the group
-- Date: 2026-12-29 (numbered to run before 20261227_account_management)
-- Description:
--   1. All members of a group can update its expenses. Deleting one stays with
--      who wrote it, and personal expenses stay with their owner.
--   2. Only who wrote an expense can move it to another group or make it
--      personal, and nobody can hand it to someone else.
--
-- No table data is changed. Safe to run twice.
-- ==============================================================================

-- A trigger rather than a policy: a policy cannot compare the row with what it was.
CREATE OR REPLACE FUNCTION public.check_expense_owner_unchanged()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  -- Only what users write directly: cleanups and account deletion run as the
  -- owner of the table.
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;
  IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'the owner of an expense cannot change' USING ERRCODE = '42501';
  END IF;
  IF NEW.group_id IS DISTINCT FROM OLD.group_id
     AND OLD.user_id::text IS DISTINCT FROM auth.uid()::text THEN
    RAISE EXCEPTION 'only the owner can move an expense' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.check_expense_owner_unchanged() FROM PUBLIC, anon;

DROP TRIGGER IF EXISTS check_expense_owner_unchanged ON public.expenses;
CREATE TRIGGER check_expense_owner_unchanged
  BEFORE UPDATE ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION public.check_expense_owner_unchanged();

DROP POLICY IF EXISTS "Owners and payers can update expenses" ON public.expenses;
DROP POLICY IF EXISTS "Owners and group members can update expenses" ON public.expenses;

CREATE POLICY "Owners and group members can update expenses"
  ON public.expenses FOR UPDATE TO authenticated
  USING (user_id::text = auth.uid()::text OR public.is_group_member(group_id))
  WITH CHECK (
    (group_id IS NULL AND user_id::text = auth.uid()::text)
    OR public.is_group_member(group_id)
  );
