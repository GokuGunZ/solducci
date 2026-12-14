-- ==============================================================================
-- Migration: Group access rules
-- Date: 2026-12-15
-- Description:
--   1. A user joins a group only as its creator or through a valid invite.
--   2. Only group members can invite, and an invite cannot be moved or reopened.
--   3. Groups, members, invites and profiles are visible only to people involved.
--   4. Helper RPCs the app does not use are no longer callable by clients.
--
-- No table data is changed.
-- ==============================================================================

-- ==============================================================================
-- STEP 1: Helpers
-- SECURITY DEFINER avoids RLS recursion. Each one answers only about the caller.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.is_group_creator(p_group_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.groups g
    WHERE g.id = p_group_id AND g.created_by = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION public.shares_group_with(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members mine
    JOIN public.group_members theirs ON theirs.group_id = mine.group_id
    WHERE mine.user_id = auth.uid() AND theirs.user_id = p_user_id
  );
$$;

-- The address comes from auth.users: profiles.email can be edited by its owner.
CREATE OR REPLACE FUNCTION public.is_my_email(p_email TEXT)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM auth.users u
    WHERE u.id = auth.uid()
      AND u.email_confirmed_at IS NOT NULL
      AND lower(u.email) = lower(p_email)
  );
$$;

-- Pending invites addressed to the caller, sent by someone still in the group.
-- Expired ones are included: the app lists them so they can be dismissed.
-- invitee_id is set only by answering: if already set, the invite was altered.
CREATE OR REPLACE FUNCTION public.my_pending_invites()
RETURNS TABLE (group_id UUID, inviter_id UUID, expires_at TIMESTAMPTZ)
LANGUAGE sql SECURITY DEFINER STABLE
SET search_path = ''
AS $$
  SELECT i.group_id, i.inviter_id, i.expires_at
  FROM public.group_invites i
  WHERE i.status = 'pending'
    AND i.invitee_id IS NULL
    AND public.is_my_email(i.invitee_email)
    AND EXISTS (
      SELECT 1 FROM public.group_members m
      WHERE m.group_id = i.group_id AND m.user_id = i.inviter_id
    );
$$;

REVOKE EXECUTE ON FUNCTION
  public.is_group_creator(UUID),
  public.shares_group_with(UUID),
  public.is_my_email(TEXT),
  public.my_pending_invites()
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  public.is_group_creator(UUID),
  public.shares_group_with(UUID),
  public.is_my_email(TEXT),
  public.my_pending_invites()
TO authenticated;

-- ==============================================================================
-- STEP 2: Remove every existing policy on the four tables
-- Policies add up, so one left over from a manual change would undo this file.
-- ==============================================================================

DO $$
DECLARE
  p RECORD;
BEGIN
  FOR p IN
    SELECT tablename, policyname FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('profiles', 'groups', 'group_members', 'group_invites')
  LOOP
    RAISE NOTICE 'Replacing policy "%" on %', p.policyname, p.tablename;
    EXECUTE format('DROP POLICY %I ON public.%I', p.policyname, p.tablename);
  END LOOP;
END $$;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_invites ENABLE ROW LEVEL SECURITY;

-- ==============================================================================
-- STEP 3: Profiles
-- ==============================================================================

CREATE POLICY "Users can view profiles of people they deal with"
  ON public.profiles FOR SELECT TO authenticated
  USING (
    id = auth.uid()
    OR public.shares_group_with(id)
    OR id IN (SELECT i.inviter_id FROM public.my_pending_invites() i)
  );

CREATE POLICY "Users can insert their own profile"
  ON public.profiles FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid());

CREATE POLICY "Users can update their own profile"
  ON public.profiles FOR UPDATE TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

-- ==============================================================================
-- STEP 4: Groups
-- ==============================================================================

-- created_by: the app reads a new group back before adding its first member.
CREATE POLICY "Users can view their groups"
  ON public.groups FOR SELECT TO authenticated
  USING (
    created_by = auth.uid()
    OR public.is_group_member(id)
    OR id IN (SELECT i.group_id FROM public.my_pending_invites() i)
  );

CREATE POLICY "Users can create groups"
  ON public.groups FOR INSERT TO authenticated
  WITH CHECK (created_by = auth.uid());

CREATE POLICY "Creators can update their groups"
  ON public.groups FOR UPDATE TO authenticated
  USING (created_by = auth.uid())
  WITH CHECK (created_by = auth.uid());

CREATE POLICY "Creators can delete their groups"
  ON public.groups FOR DELETE TO authenticated
  USING (created_by = auth.uid());

-- ==============================================================================
-- STEP 5: Group members
-- ==============================================================================

CREATE POLICY "Members can view members of their groups"
  ON public.group_members FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_group_member(group_id)
    OR public.is_group_creator(group_id)
  );

CREATE POLICY "Users can join as creator or with a valid invite"
  ON public.group_members FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND (
      public.is_group_creator(group_id)
      OR (
        role = 'member'
        AND group_id IN (
          SELECT i.group_id FROM public.my_pending_invites() i
          WHERE i.expires_at > now()
        )
      )
    )
  );

CREATE POLICY "Users can leave groups"
  ON public.group_members FOR DELETE TO authenticated
  USING (user_id = auth.uid());

-- ==============================================================================
-- STEP 6: Group invites
-- ==============================================================================

CREATE POLICY "People involved can view invites"
  ON public.group_invites FOR SELECT TO authenticated
  USING (
    inviter_id = auth.uid()
    OR invitee_id = auth.uid()
    OR public.is_my_email(invitee_email)
    OR public.is_group_member(group_id)
  );

CREATE POLICY "Members can invite to their groups"
  ON public.group_invites FOR INSERT TO authenticated
  WITH CHECK (
    inviter_id = auth.uid()
    AND public.is_group_member(group_id)
    AND status = 'pending'
    AND invitee_id IS NULL
  );

CREATE POLICY "Invitees can answer their invites"
  ON public.group_invites FOR UPDATE TO authenticated
  USING (status = 'pending' AND public.is_my_email(invitee_email))
  WITH CHECK (status IN ('accepted', 'rejected') AND invitee_id = auth.uid());

-- RLS cannot compare old and new values, so limit which columns can change:
-- group, sender, address and expiry stay as they were sent.
REVOKE UPDATE ON public.group_invites FROM PUBLIC, anon, authenticated;
GRANT UPDATE (status, invitee_id, responded_at)
  ON public.group_invites TO authenticated;

-- ==============================================================================
-- STEP 7: Helper RPCs that accept any id and bypass RLS
-- No released version of the app calls them. Owner and service role keep access.
-- ==============================================================================

REVOKE EXECUTE ON FUNCTION
  public.calculate_group_debts(UUID),
  public.get_user_groups(UUID),
  public.create_default_wallets_for_user(UUID)
FROM PUBLIC, anon, authenticated;
