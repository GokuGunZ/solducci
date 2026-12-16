-- ==============================================================================
-- Migration: Expense, list, tag and avatar rules
-- Date: 2026-12-16
-- Description:
--   1. Expenses can be placed only in the caller's groups or personal space,
--      and splits are written only by people who share the expense.
--   2. List, pantry and resource items follow the access of their document.
--   3. Tags belong to their owner; people sharing a tagged item can read them.
--   4. Recurrences, completions, resource tags and reads follow their parent.
--   5. Avatar files can be listed, replaced or deleted only by their uploader.
--      Pictures stay visible through their public URL.
--
-- No table data is changed.
-- ==============================================================================

-- ==============================================================================
-- STEP 1: Helpers
-- SECURITY DEFINER avoids nested RLS. Each one answers only about the caller.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.can_access_document(p_document_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.documents d
    WHERE d.id = p_document_id
      AND (d.user_id = auth.uid() OR public.is_group_member(d.group_id))
  );
$$;

CREATE OR REPLACE FUNCTION public.can_access_task(p_task_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.tasks t
    WHERE t.id = p_task_id AND public.can_access_document(t.document_id)
  );
$$;

CREATE OR REPLACE FUNCTION public.can_access_resource_item(p_resource_item_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.resource_items r
    WHERE r.id = p_resource_item_id AND public.can_access_document(r.document_id)
  );
$$;

CREATE OR REPLACE FUNCTION public.owns_tag(p_tag_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.tags t
    WHERE t.id = p_tag_id AND t.user_id = auth.uid()
  );
$$;

-- Whether a user can reach a document: used to check the owner of a tag.
CREATE OR REPLACE FUNCTION public.user_can_access_document(p_user_id UUID, p_document_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.documents d
    WHERE d.id = p_document_id
      AND (
        d.user_id = p_user_id
        OR EXISTS (
          SELECT 1 FROM public.group_members m
          WHERE m.group_id = d.group_id AND m.user_id = p_user_id
        )
      )
  );
$$;

-- A tag put on a shared task or resource is readable by whoever sees that item,
-- provided its owner can see the item too: linking a tag reveals nothing.
CREATE OR REPLACE FUNCTION public.can_view_tag(p_tag_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT public.owns_tag(p_tag_id)
    OR EXISTS (
      SELECT 1
      FROM public.task_tags tt
      JOIN public.tasks t ON t.id = tt.task_id
      JOIN public.tags g ON g.id = tt.tag_id
      WHERE tt.tag_id = p_tag_id
        AND public.can_access_document(t.document_id)
        AND public.user_can_access_document(g.user_id, t.document_id)
    )
    OR EXISTS (
      SELECT 1
      FROM public.resource_item_tags rt
      JOIN public.resource_items r ON r.id = rt.resource_item_id
      JOIN public.tags g ON g.id = rt.tag_id
      WHERE rt.tag_id = p_tag_id
        AND public.can_access_document(r.document_id)
        AND public.user_can_access_document(g.user_id, r.document_id)
    );
$$;

-- Group expenses belong to the members, personal ones to their owner.
CREATE OR REPLACE FUNCTION public.can_edit_expense_splits(p_expense_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.expenses e
    WHERE e.id = p_expense_id
      AND (
        public.is_group_member(e.group_id)
        OR (e.group_id IS NULL AND e.user_id::text = auth.uid()::text)
      )
  );
$$;

REVOKE EXECUTE ON FUNCTION
  public.can_access_document(UUID),
  public.can_access_task(UUID),
  public.can_access_resource_item(UUID),
  public.owns_tag(UUID),
  public.can_view_tag(UUID),
  public.can_edit_expense_splits(BIGINT)
FROM PUBLIC, anon;

-- Answers about any user, so only the rules may call it.
REVOKE EXECUTE ON FUNCTION public.user_can_access_document(UUID, UUID)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
  public.can_access_document(UUID),
  public.can_access_task(UUID),
  public.can_access_resource_item(UUID),
  public.owns_tag(UUID),
  public.can_view_tag(UUID),
  public.can_edit_expense_splits(BIGINT)
TO authenticated;

-- ==============================================================================
-- STEP 2: Remove every existing policy on these tables
-- Policies add up, so one left over from a manual change would undo this file.
-- ==============================================================================

DO $$
DECLARE
  t TEXT;
  p RECORD;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'expenses', 'expense_splits',
    'asterisk_items', 'shopping_list_items', 'resource_items',
    'pantry_items', 'pantry_quantities',
    'tags', 'recurrences', 'task_completions',
    'resource_item_tags', 'resource_item_reads'
  ] LOOP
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

-- ==============================================================================
-- STEP 3: Expenses and splits
-- ==============================================================================

CREATE POLICY "Users can view own or group expenses"
  ON public.expenses FOR SELECT TO authenticated
  USING (user_id::text = auth.uid()::text OR public.is_group_member(group_id));

-- A group expense may have no owner (shared plans), but then the caller paid it.
CREATE POLICY "Users can create own or group expenses"
  ON public.expenses FOR INSERT TO authenticated
  WITH CHECK (
    (group_id IS NULL AND user_id::text = auth.uid()::text)
    OR (
      public.is_group_member(group_id)
      AND (
        user_id::text = auth.uid()::text
        OR (user_id IS NULL AND paid_by = auth.uid())
      )
    )
  );

CREATE POLICY "Owners and payers can update expenses"
  ON public.expenses FOR UPDATE TO authenticated
  USING (user_id::text = auth.uid()::text OR paid_by = auth.uid())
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

CREATE POLICY "Owners can delete expenses"
  ON public.expenses FOR DELETE TO authenticated
  USING (user_id::text = auth.uid()::text);

CREATE POLICY "Users can view splits of visible expenses"
  ON public.expense_splits FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.expenses e
      WHERE e.id = expense_splits.expense_id
        AND (e.user_id::text = auth.uid()::text OR public.is_group_member(e.group_id))
    )
  );

-- The app rewrites all the splits of an expense when a member edits it.
-- A split can name only the caller or someone sharing a group with them.
CREATE POLICY "Users can add splits to shared expenses"
  ON public.expense_splits FOR INSERT TO authenticated
  WITH CHECK (
    public.can_edit_expense_splits(expense_id)
    AND (user_id = auth.uid() OR public.shares_group_with(user_id))
  );

CREATE POLICY "Users can update their splits"
  ON public.expense_splits FOR UPDATE TO authenticated
  USING (user_id = auth.uid() AND public.can_edit_expense_splits(expense_id))
  WITH CHECK (user_id = auth.uid() AND public.can_edit_expense_splits(expense_id));

CREATE POLICY "Users can delete splits of shared expenses"
  ON public.expense_splits FOR DELETE TO authenticated
  USING (public.can_edit_expense_splits(expense_id));

-- ==============================================================================
-- STEP 4: Items that live inside a document
-- ==============================================================================

CREATE POLICY "Users can access asterisk_items"
  ON public.asterisk_items FOR ALL TO authenticated
  USING (public.can_access_document(document_id))
  WITH CHECK (public.can_access_document(document_id));

CREATE POLICY "Users can access shopping_list_items"
  ON public.shopping_list_items FOR ALL TO authenticated
  USING (public.can_access_document(document_id))
  WITH CHECK (public.can_access_document(document_id));

CREATE POLICY "Users can access resource_items"
  ON public.resource_items FOR ALL TO authenticated
  USING (public.can_access_document(document_id))
  WITH CHECK (public.can_access_document(document_id));

CREATE POLICY "Users can access pantry_items"
  ON public.pantry_items FOR ALL TO authenticated
  USING (public.can_access_document(document_id))
  WITH CHECK (public.can_access_document(document_id));

-- pantry_items has its own rules, so this reaches only visible items.
CREATE POLICY "Users can access pantry_quantities"
  ON public.pantry_quantities FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.pantry_items pi
    WHERE pi.id = pantry_quantities.pantry_item_id
      AND public.can_access_document(pi.document_id)
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.pantry_items pi
    WHERE pi.id = pantry_quantities.pantry_item_id
      AND public.can_access_document(pi.document_id)
  ));

-- ==============================================================================
-- STEP 5: Tags, recurrences, completions and reads
-- ==============================================================================

-- user_id first: a new tag is read back before it can be looked up by id.
CREATE POLICY "Users can view own tags and tags on shared items"
  ON public.tags FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.can_view_tag(id));

CREATE POLICY "Users can create their own tags"
  ON public.tags FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "Users can update their own tags"
  ON public.tags FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "Users can delete their own tags"
  ON public.tags FOR DELETE TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY "Users can view recurrences of visible tasks and tags"
  ON public.recurrences FOR SELECT TO authenticated
  USING (public.can_access_task(task_id) OR public.can_view_tag(tag_id));

CREATE POLICY "Users can create recurrences"
  ON public.recurrences FOR INSERT TO authenticated
  WITH CHECK (public.can_access_task(task_id) OR public.owns_tag(tag_id));

CREATE POLICY "Users can update recurrences"
  ON public.recurrences FOR UPDATE TO authenticated
  USING (public.can_access_task(task_id) OR public.owns_tag(tag_id))
  WITH CHECK (public.can_access_task(task_id) OR public.owns_tag(tag_id));

CREATE POLICY "Users can delete recurrences"
  ON public.recurrences FOR DELETE TO authenticated
  USING (public.can_access_task(task_id) OR public.owns_tag(tag_id));

CREATE POLICY "Users can access task_completions"
  ON public.task_completions FOR ALL TO authenticated
  USING (public.can_access_task(task_id))
  WITH CHECK (public.can_access_task(task_id));

-- The tag is not checked: saving a shared resource removes and re-adds its tags,
-- and by then a tag owned by someone else is no longer visible.
CREATE POLICY "Users can access resource_item_tags"
  ON public.resource_item_tags FOR ALL TO authenticated
  USING (public.can_access_resource_item(resource_item_id))
  WITH CHECK (public.can_access_resource_item(resource_item_id));

CREATE POLICY "Users can manage their own resource_item_reads"
  ON public.resource_item_reads FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid() AND public.can_access_resource_item(resource_item_id));

-- ==============================================================================
-- STEP 6: Avatar files
-- The bucket is public, so pictures open by URL without any SELECT policy.
-- The app never replaces or deletes a file: every upload gets a new name.
-- ==============================================================================

-- Every policy on this bucket except uploads, including ones added by hand.
DO $$
DECLARE
  p RECORD;
BEGIN
  FOR p IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname <> 'Authenticated users can upload avatars'
      AND (coalesce(qual, '') || coalesce(with_check, '')) LIKE '%avatars%'
  LOOP
    RAISE NOTICE 'Replacing policy "%" on storage.objects', p.policyname;
    EXECUTE format('DROP POLICY %I ON storage.objects', p.policyname);
  END LOOP;
END $$;

CREATE POLICY "Users can list their own avatars"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'avatars' AND owner_id = auth.uid()::text);

CREATE POLICY "Users can replace their own avatars"
  ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'avatars' AND owner_id = auth.uid()::text)
  WITH CHECK (bucket_id = 'avatars' AND owner_id = auth.uid()::text);

CREATE POLICY "Users can delete their own avatars"
  ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'avatars' AND owner_id = auth.uid()::text);
