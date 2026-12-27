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

-- ==============================================================================
-- STEP 3: Deletion
-- ==============================================================================

-- What belongs to a group stays in it. Everything else of the caller goes.
CREATE OR REPLACE FUNCTION public.delete_my_account()
RETURNS VOID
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
  heir UUID;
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
  IF NOT FOUND THEN
    RETURN;
  END IF;

  -- Groups created by the caller go to the member who has been there longest,
  -- admins first. With nobody left in it, the group is deleted.
  FOR g IN SELECT id FROM public.groups WHERE created_by = me LOOP
    SELECT user_id INTO heir
    FROM public.group_members
    WHERE group_id = g.id AND user_id <> me
    ORDER BY (role = 'admin') DESC, joined_at, id
    LIMIT 1;

    IF heir IS NULL THEN
      DELETE FROM public.groups WHERE id = g.id;
    ELSE
      UPDATE public.groups SET created_by = heir WHERE id = g.id;
      UPDATE public.group_members SET role = 'admin' WHERE group_id = g.id AND user_id = heir;
    END IF;
  END LOOP;
  DELETE FROM public.group_members WHERE user_id = me;
  DELETE FROM public.group_invites
    WHERE inviter_id = me OR invitee_id = me OR lower(invitee_email) = lower(my_email);

  -- Money. Shares and expenses of the groups stay: the others' balances use them.
  DELETE FROM public.expenses WHERE user_id = me::TEXT AND group_id IS NULL;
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
    WHERE t.user_id = me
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
END;
$$;

REVOKE EXECUTE ON FUNCTION public.delete_my_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_my_account() TO authenticated;
