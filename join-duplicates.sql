-- Join requests: tell the club admin when the member's name or loft name is
-- already used by a member of this club (maybe the same person added by hand,
-- or another member's loft). Adds 'same_name' and 'same_loft_name' (lists of
-- {member_no, full_name, loft_name}) to admin_join_requests(); members get
-- yes / no only (member_join_check, member_my_clubs).
CREATE OR REPLACE FUNCTION public._join_key(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT nullif(lower(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g')), '');
$$;
REVOKE ALL ON FUNCTION public._join_key(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_join_requests()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_club bigint := public.current_club_id(); v_next bigint;
BEGIN
  IF NOT public.is_app_admin() THEN RAISE EXCEPTION 'Club administrator account required.' USING ERRCODE = '42501'; END IF;
  SELECT coalesce(max(m.member_no::bigint), 0) + 1 INTO v_next FROM public.members m WHERE m.club_id = v_club AND m.member_no ~ '^\d{1,15}$';
  RETURN jsonb_build_object('next_member_no', v_next, 'requests', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id', r.id, 'loft_name', r.loft_name, 'message', r.message, 'created_at', r.created_at,
      'full_name', pm.full_name, 'phone', pm.phone,
      'same_loft', r.latitude IS NULL, 'latitude', coalesce(r.latitude, pm.latitude), 'longitude', coalesce(r.longitude, pm.longitude),
      'clubs', (SELECT string_agg(c.name, ', ' ORDER BY c.name) FROM public.member_links l JOIN public.clubs c ON c.id = l.club_id WHERE l.user_id = r.user_id),
      'same_name', coalesce((SELECT jsonb_agg(jsonb_build_object('member_no', m.member_no, 'full_name', m.full_name, 'loft_name', m.loft_name) ORDER BY m.member_no)
        FROM public.members m WHERE m.club_id = v_club AND public._join_key(m.full_name) = public._join_key(pm.full_name)), '[]'::jsonb),
      'same_loft_name', coalesce((SELECT jsonb_agg(jsonb_build_object('member_no', m.member_no, 'full_name', m.full_name, 'loft_name', m.loft_name) ORDER BY m.member_no)
        FROM public.members m WHERE m.club_id = v_club AND public._join_key(m.loft_name) = public._join_key(r.loft_name)), '[]'::jsonb)) ORDER BY r.created_at)
    FROM public.club_join_requests r JOIN public.app_profiles p ON p.id = r.user_id LEFT JOIN public.members pm ON pm.id = p.member_id
    WHERE r.club_id = v_club AND r.status = 'pending'), '[]'::jsonb));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_join_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_join_requests() TO authenticated;

-- The member is warned too, before sending (member_join_check) and on their
-- waiting requests (member_my_clubs). Only yes / no: a member never sees
-- other members' names or Member IDs.
CREATE OR REPLACE FUNCTION public._join_matches(p_club bigint, p_full_name text, p_loft text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'same_name', EXISTS (SELECT 1 FROM public.members m WHERE m.club_id = p_club AND public._join_key(m.full_name) = public._join_key(p_full_name)),
    'same_loft_name', EXISTS (SELECT 1 FROM public.members m WHERE m.club_id = p_club AND public._join_key(m.loft_name) = public._join_key(p_loft)));
$$;
REVOKE ALL ON FUNCTION public._join_matches(bigint, text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.member_join_check(p_club_id bigint, p_loft_name text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid := public._member_user();
BEGIN
  RETURN public._join_matches(p_club_id, (SELECT m.full_name FROM public.members m WHERE m.id = public.current_member_id()), p_loft_name);
END;
$$;
REVOKE ALL ON FUNCTION public.member_join_check(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.member_join_check(bigint, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.member_my_clubs()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid := public._member_user(); v_primary bigint := public.current_member_id();
  v_name text := (SELECT m.full_name FROM public.members m WHERE m.id = public.current_member_id());
BEGIN
  RETURN jsonb_build_object(
    'clubs', coalesce((SELECT jsonb_agg(jsonb_build_object('club_id', c.id, 'club_name', c.name, 'member_id', m.id, 'member_no', m.member_no,
        'loft_name', m.loft_name, 'is_on', l.is_on, 'is_first', m.id = v_primary) ORDER BY m.id = v_primary DESC, c.name)
      FROM public.member_links l JOIN public.members m ON m.id = l.member_id JOIN public.clubs c ON c.id = l.club_id WHERE l.user_id = v_user), '[]'::jsonb),
    'requests', coalesce((SELECT jsonb_agg(jsonb_build_object('id', r.id, 'club_id', r.club_id, 'club_name', c.name, 'status', r.status, 'created_at', r.created_at, 'loft_name', r.loft_name)
        || CASE WHEN r.status = 'pending' THEN public._join_matches(r.club_id, v_name, r.loft_name) ELSE '{}'::jsonb END ORDER BY r.created_at DESC)
      FROM public.club_join_requests r JOIN public.clubs c ON c.id = r.club_id WHERE r.user_id = v_user AND (r.status = 'pending' OR r.decided_at > now() - interval '30 days')), '[]'::jsonb));
END;
$$;
