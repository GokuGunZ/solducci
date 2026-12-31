-- ==============================================================================
-- Account management: email change and account deletion
-- ==============================================================================
-- Additive only: older app builds keep working against the same database.
--   1. profiles.email follows the confirmed address of the account.
--   2. A deleted account leaves an anonymous profile, so that the groups it was
--      in keep their expenses and shares.
--   3. delete_my_account(): removes personal data and access.
-- Safe to run twice.
-- ==============================================================================

-- Stops here, rather than at the first deletion, if the owner of the function
-- could not do its job.
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['identities', 'sessions', 'mfa_factors', 'one_time_tokens'] LOOP
    IF NOT has_table_privilege(current_user, 'auth.' || t, 'DELETE') THEN
      RAISE EXCEPTION '% cannot delete from auth.%', current_user, t;
    END IF;
  END LOOP;
  IF NOT has_table_privilege(current_user, 'auth.users', 'UPDATE') THEN
    RAISE EXCEPTION '% cannot update auth.users', current_user;
  END IF;
END $$;

-- ==============================================================================
-- STEP 1: Email
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.sync_profile_email()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.profiles SET email = NEW.email, updated_at = now() WHERE id = NEW.id;
  RETURN NEW;
EXCEPTION WHEN unique_violation THEN
  -- The account counts, not its copy: never block the change of address.
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.sync_profile_email() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_email_changed ON auth.users;
CREATE TRIGGER on_auth_user_email_changed
  AFTER UPDATE OF email ON auth.users
  FOR EACH ROW
  WHEN (NEW.email IS NOT NULL AND OLD.email IS DISTINCT FROM NEW.email)
  EXECUTE FUNCTION public.sync_profile_email();

-- ==============================================================================
-- STEP 2: Anonymous profiles
-- ==============================================================================

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
COMMENT ON COLUMN public.profiles.deleted_at IS
  'Set when the account was deleted: the row holds no personal data and only names old shares';

-- They no longer share a group with anyone, but old expenses still name them.
DROP POLICY IF EXISTS "Users can view deleted profiles" ON public.profiles;
CREATE POLICY "Users can view deleted profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (deleted_at IS NOT NULL);

-- The token of another device lasts a little longer than the account: it must not
-- put a name back on the anonymous profile.
DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
CREATE POLICY "Users can update their own profile"
  ON public.profiles FOR UPDATE TO authenticated
  USING (id = auth.uid() AND deleted_at IS NULL)
  WITH CHECK (id = auth.uid() AND deleted_at IS NULL);

-- Only used to check the owner of a tag. The tags a deleted account leaves behind
-- are on shared items, and stay readable there.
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
        OR EXISTS (
          SELECT 1 FROM public.profiles p
          WHERE p.id = p_user_id AND p.deleted_at IS NOT NULL
        )
      )
  );
$$;

REVOKE EXECUTE ON FUNCTION public.user_can_access_document(UUID, UUID)
  FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- STEP 3: Deletion
-- ==============================================================================

-- What belongs to a group stays in it. Everything else of the caller goes.
-- Returns the image files the caller leaves behind, for the app to remove: a file
-- cannot be deleted from here. A second call only returns them again.
CREATE OR REPLACE FUNCTION public.delete_my_account()
RETURNS TEXT[]
LANGUAGE plpgsql SECURITY DEFINER
-- Not empty: the cleanup triggers on documents, tasks and expenses need it.
SET search_path = public, pg_temp
AS $$
DECLARE
  me UUID := auth.uid();
  ghost_email TEXT := 'deleted-' || auth.uid() || '@deleted.invalid';
  my_email TEXT;
  signed_in_at BIGINT;
  g RECORD;
  e RECORD;
  heir UUID;
  new_owner public.expenses.user_id%TYPE;
  files TEXT[];
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'not_signed_in';
  END IF;

  -- A forgotten or stolen session is not enough: the app asks the password first.
  SELECT max((m ->> 'timestamp')::BIGINT) INTO signed_in_at
  FROM jsonb_array_elements(coalesce(auth.jwt() -> 'amr', '[]'::JSONB)) m;
  IF signed_in_at IS NULL OR signed_in_at < extract(epoch FROM now()) - 600 THEN
    RAISE EXCEPTION 'recent_sign_in_required';
  END IF;

  -- One at a time, or two members leaving together could hand a group to each other.
  PERFORM pg_advisory_xact_lock(hashtext('public.delete_my_account'));

  SELECT email INTO my_email FROM auth.users WHERE id = me AND deleted_at IS NULL;
  IF FOUND THEN
    -- Groups created by the caller go to the member who has been there longest,
    -- admins first. With nobody left in it the group is deleted, unless someone who
    -- left it has expenses or incomes there: those are theirs to keep.
    FOR g IN
      SELECT id, created_by FROM public.groups
      WHERE created_by = me
        OR id IN (SELECT group_id FROM public.group_members WHERE user_id = me)
    LOOP
      PERFORM 1 FROM public.group_members WHERE group_id = g.id FOR UPDATE;
      SELECT user_id INTO heir
      FROM public.group_members
      WHERE group_id = g.id AND user_id <> me
      ORDER BY (role = 'admin') DESC, joined_at, id
      LIMIT 1;

      IF heir IS NOT NULL THEN
        IF g.created_by = me THEN
          UPDATE public.groups SET created_by = heir WHERE id = g.id;
        END IF;
        -- Admins come first: this changes something only where none is left.
        UPDATE public.group_members SET role = 'admin' WHERE group_id = g.id AND user_id = heir;
      ELSIF EXISTS (
        SELECT 1 FROM public.expenses
        WHERE group_id = g.id AND (user_id::TEXT <> me::TEXT OR paid_by <> me)
      ) OR EXISTS (
        SELECT 1 FROM public.incomes WHERE group_id = g.id AND user_id <> me
      ) THEN
        DELETE FROM public.documents WHERE group_id = g.id;
        DELETE FROM public.tags WHERE group_id = g.id;
        DELETE FROM public.canvas_nodes WHERE group_id = g.id;
        DELETE FROM public.incomes WHERE group_id = g.id AND user_id = me;
        DELETE FROM public.expenses
          WHERE group_id = g.id AND user_id::TEXT = me::TEXT AND coalesce(paid_by, me) = me;
      ELSE
        DELETE FROM public.groups WHERE id = g.id;
      END IF;
    END LOOP;
    DELETE FROM public.group_members WHERE user_id = me;
    DELETE FROM public.group_invites
      WHERE inviter_id = me OR invitee_id = me OR lower(invitee_email) = lower(my_email);

    -- Money. Shares and expenses of the groups stay: the others' balances use them.
    DELETE FROM public.expenses WHERE user_id::TEXT = me::TEXT AND group_id IS NULL;
    -- Only who wrote or paid an expense can edit it, and the writer must be a member:
    -- without this, nobody could correct what the caller wrote for others.
    FOR e IN
      SELECT id, paid_by FROM public.expenses WHERE user_id::TEXT = me::TEXT AND paid_by <> me
    LOOP
      new_owner := e.paid_by;
      UPDATE public.expenses SET user_id = new_owner WHERE id = e.id;
    END LOOP;
    DELETE FROM public.incomes WHERE user_id = me AND group_id IS NULL;
    DELETE FROM public.recurring_transactions WHERE user_id = me AND group_id IS NULL;
    UPDATE public.recurring_transactions SET is_active = FALSE WHERE user_id = me OR paid_by = me;
    DELETE FROM public.wallet_transfers WHERE user_id = me;
    DELETE FROM public.wallets WHERE user_id = me AND group_id IS NULL;
    DELETE FROM public.investment_portfolios WHERE user_id = me AND group_id IS NULL;

    -- Documents take their notes, tasks, lists and scenarios with them.
    DELETE FROM public.documents WHERE user_id = me AND group_id IS NULL;
    UPDATE public.tasks SET assigned_to = NULL WHERE assigned_to = me;
    DELETE FROM public.canvas_nodes WHERE user_id = me AND group_id IS NULL;
    -- Labels still used on something shared stay.
    DELETE FROM public.tags t
      WHERE t.user_id = me AND t.group_id IS NULL
        AND NOT EXISTS (SELECT 1 FROM public.task_tags x WHERE x.tag_id = t.id)
        AND NOT EXISTS (SELECT 1 FROM public.resource_item_tags x WHERE x.tag_id = t.id);

    -- Time and personal records.
    DELETE FROM public.routine_templates WHERE user_id = me AND group_id IS NULL;
    DELETE FROM public.routine_completions WHERE user_id = me;
    DELETE FROM public.alarm_clocks WHERE user_id = me;
    DELETE FROM public.focus_sessions WHERE user_id = me;
    DELETE FROM public.time_poll_votes WHERE user_id = me;
    DELETE FROM public.time_scenario_participants WHERE user_id = me;
    DELETE FROM public.resource_item_reads WHERE user_id = me;
    DELETE FROM public.life_sessions WHERE user_id = me;
    DELETE FROM public.user_entity_overlays WHERE user_id = me;
    DELETE FROM public.user_dashboards WHERE user_id = me;
    -- Feedback carries the name and address of who sent it.
    DELETE FROM public.app_feedback WHERE user_id = me;
    DELETE FROM public.app_feedback_readers WHERE user_id = me;

    -- Access. Same steps as the soft delete of Supabase Auth: the row stays because
    -- the shared data points to it, the address becomes free for a new account.
    DELETE FROM auth.sessions WHERE user_id = me;
    DELETE FROM auth.one_time_tokens WHERE user_id = me;
    DELETE FROM auth.mfa_factors WHERE user_id = me;
    DELETE FROM auth.identities WHERE user_id = me;
    UPDATE auth.users SET
      email = ghost_email,
      phone = NULL,
      encrypted_password = NULL,
      email_change = '',
      phone_change = '',
      confirmation_token = '',
      recovery_token = '',
      email_change_token_current = '',
      email_change_token_new = '',
      phone_change_token = '',
      raw_user_meta_data = '{}',
      raw_app_meta_data = '{}',
      deleted_at = now()
    WHERE id = me;

    UPDATE public.profiles SET
      email = ghost_email,
      nickname = 'Utente eliminato',
      avatar_url = NULL,
      preferences = DEFAULT,
      onboarded_features = DEFAULT,
      deleted_at = now(),
      updated_at = now()
    WHERE id = me;
  END IF;

  -- Pictures of the caller, except the ones a group still shows.
  SELECT coalesce(array_agg(o.name), '{}') INTO files
  FROM storage.objects o
  WHERE o.bucket_id = 'avatars'
    AND o.owner_id = me::TEXT
    AND NOT EXISTS (SELECT 1 FROM public.groups WHERE position(o.name IN image_url) > 0);
  RETURN files;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.delete_my_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_my_account() TO authenticated;
