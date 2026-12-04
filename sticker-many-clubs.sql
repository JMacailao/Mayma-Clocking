-- One sticker, many clubs (docs/superpowers/specs/2026-12-04-one-sticker-many-clubs-design.md).
--
-- 1. One scan of the scratch code clocks every open race where the sticker is
--    entered for this member, in every club, at the same arrival time. The
--    answer keeps the old fields (from the first result) for old apps and adds
--    `results`: one object per race.
-- 2. A sticker that was clocked cannot be entered in a new race.
-- 3. Clubs are On / Off by themselves: "Racing" while the member has a bird in
--    a race that is not closed. Off never hides anything.
-- 4. Approving a join request can merge the login into the club's existing
--    record for that member (keeps its Member ID, loft and history).

-- 1. Clocking ---------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._member_sticker_clock_core(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user uuid := (SELECT auth.uid());
  v_code text := public.normalize_sticker_code(p_code);
  v_all bigint[];
  v_entry public.race_entries%ROWTYPE; v_race public.races%ROWTYPE; v_club text;
  v_clock public.clock_events%ROWTYPE; v_now timestamp without time zone;
  v_try public.member_sticker_attempts%ROWTYPE;
  v_limit constant integer := 10; v_window constant interval := interval '30 minutes';
  v_message text; v_one jsonb; v_results jsonb := '[]'::jsonb; v_first jsonb; v_accepted int;
  v_chat boolean := coalesce(current_setting('avilonx.clock_channel', true), '') IN ('telegram', 'messenger');
BEGIN
  IF public.current_member_id() IS NULL THEN RAISE EXCEPTION 'Member account required.' USING ERRCODE = '42501'; END IF;
  IF v_code IS NULL OR length(v_code) > 120 THEN RAISE EXCEPTION 'Scan or type the scratch code.' USING ERRCODE = '22023'; END IF;
  -- Every member record of this login (all clubs).
  IF to_regprocedure('public.current_member_all_ids()') IS NOT NULL THEN
    EXECUTE 'SELECT public.current_member_all_ids()' INTO v_all;
  ELSE
    v_all := ARRAY[public.current_member_id()];
  END IF;

  SELECT * INTO v_try FROM public.member_sticker_attempts WHERE user_id = v_user FOR UPDATE;
  IF v_try.locked_until > now() THEN
    RETURN jsonb_build_object('status', 'locked', 'message', format('Too many wrong codes. Sticker clocking is paused until %s. Ask your club to record this clocking.',
      to_char(v_try.locked_until AT TIME ZONE 'Asia/Manila', 'HH12:MI AM')));
  END IF;

  -- One arrival time for every club.
  v_now := clock_timestamp() AT TIME ZONE 'UTC';
  FOR v_entry IN
    SELECT e.*
    FROM public.race_entries AS e
    JOIN public.races AS r ON r.id = e.race_id
    LEFT JOIN public.barcode_stickers AS s ON s.barcode_number = e.barcode
    WHERE e.member_id = ANY(v_all) AND r.status = 'open'
      AND (s.scratch_code = v_code OR (s.barcode_number IS NOT NULL AND s.scratch_code IS NULL AND e.barcode = v_code))
    ORDER BY e.id
    FOR UPDATE OF e
  LOOP
    SELECT * INTO v_race FROM public.races WHERE id = v_entry.race_id;
    SELECT c.name INTO v_club FROM public.clubs AS c WHERE c.id = v_race.club_id;
    v_one := jsonb_build_object('race_id', v_race.id, 'race', v_race.name, 'club_name', v_club, 'pigeon_ring', v_entry.pigeon_ring, 'barcode', v_entry.barcode);
    SELECT c.* INTO v_clock FROM public.clock_events AS c WHERE c.race_entry_id = v_entry.id;
    IF FOUND THEN
      v_one := v_one || jsonb_build_object('status', 'duplicate', 'message', 'This pigeon already has a receipt.', 'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc)
        || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
    ELSIF v_chat AND (SELECT (to_jsonb(c) ->> 'chat_clocking') FROM public.clubs AS c WHERE c.id = v_race.club_id) = 'false' THEN
      v_one := v_one || jsonb_build_object('status', 'rejected', 'message', format('%s does not allow clocking by chat. Clock in the AvilonX app or on the website.', v_club));
    ELSIF v_race.release_at_utc IS NULL OR v_now <= v_race.release_at_utc THEN
      v_one := v_one || jsonb_build_object('status', 'rejected', 'message', format('%s (%s) has not been released yet.', v_race.name, v_club));
    ELSE
      INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
      VALUES (v_entry.id, v_entry.pigeon_ring, v_now, 'barcode', 'provisional') RETURNING * INTO v_clock;
      v_one := v_one || jsonb_build_object('status', 'accepted', 'message', format('Clocked in %s (%s). Server time recorded, provisional until the club verifies it.', v_race.name, v_club),
          'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc)
        || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
    END IF;
    v_results := v_results || jsonb_build_array(v_one);
  END LOOP;

  IF jsonb_array_length(v_results) > 0 THEN
    -- Accepted first, then already clocked, then not clocked; by club name.
    SELECT jsonb_agg(x ORDER BY CASE x->>'status' WHEN 'accepted' THEN 0 WHEN 'duplicate' THEN 1 ELSE 2 END, x->>'club_name', x->>'race')
      INTO v_results FROM jsonb_array_elements(v_results) AS x;
    v_first := v_results->0;
    SELECT count(*) INTO v_accepted FROM jsonb_array_elements(v_results) AS x WHERE x->>'status' = 'accepted';
    IF v_accepted > 1 THEN
      v_first := v_first || jsonb_build_object('message', format('Clocked in %s races at the same time. Server time recorded, provisional until each club verifies it.', v_accepted));
    END IF;
    RETURN v_first || jsonb_build_object('results', v_results);
  END IF;

  -- Not in an open race: the newest entry with this sticker (its receipt, or why not).
  SELECT e.* INTO v_entry
  FROM public.race_entries AS e
  JOIN public.races AS r ON r.id = e.race_id
  LEFT JOIN public.barcode_stickers AS s ON s.barcode_number = e.barcode
  WHERE e.member_id = ANY(v_all)
    AND (s.scratch_code = v_code OR (s.barcode_number IS NOT NULL AND s.scratch_code IS NULL AND e.barcode = v_code))
  ORDER BY r.release_at_utc DESC NULLS LAST, e.id DESC
  LIMIT 1;

  IF NOT FOUND THEN
    -- The reference barcode (the sticker's own number) scanned by mistake: not a guess.
    IF EXISTS (SELECT 1 FROM public.race_entries AS e JOIN public.races AS r ON r.id = e.race_id
               JOIN public.barcode_stickers AS s ON s.barcode_number = e.barcode
               WHERE e.member_id = ANY(v_all) AND e.barcode = v_code AND s.scratch_code IS NOT NULL AND r.status = 'open') THEN
      RETURN jsonb_build_object('status', 'rejected', 'message', 'That is the reference barcode. Scan the clocking barcode on the right-hand piece of the sticker.');
    END IF;
    INSERT INTO public.member_sticker_attempts AS a (user_id, failed, window_start) VALUES (v_user, 1, now())
    ON CONFLICT (user_id) DO UPDATE SET
      failed = CASE WHEN a.window_start < now() - v_window THEN 1 ELSE a.failed + 1 END,
      window_start = CASE WHEN a.window_start < now() - v_window THEN now() ELSE a.window_start END
    RETURNING * INTO v_try;
    IF v_try.failed >= v_limit THEN
      UPDATE public.member_sticker_attempts SET locked_until = now() + v_window, failed = 0, window_start = now() WHERE user_id = v_user;
      v_message := 'This code does not match a sticker registered to you in any race. Too many wrong codes: sticker clocking is paused for 30 minutes. Ask your club to record this clocking.';
    ELSE
      v_message := format('This code does not match a sticker registered to you in any race. %s tries left.', v_limit - v_try.failed);
    END IF;
    RETURN jsonb_build_object('status', 'rejected', 'message', v_message, 'tries_left', GREATEST(v_limit - v_try.failed, 0));
  END IF;

  SELECT * INTO v_race FROM public.races WHERE id = v_entry.race_id;
  SELECT c.name INTO v_club FROM public.clubs AS c WHERE c.id = v_race.club_id;
  SELECT c.* INTO v_clock FROM public.clock_events AS c WHERE c.race_entry_id = v_entry.id;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'duplicate', 'race_id', v_race.id, 'message', 'This pigeon already has a receipt.', 'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc,
      'pigeon_ring', v_entry.pigeon_ring, 'barcode', v_entry.barcode, 'race', v_race.name, 'club_name', v_club)
      || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
  END IF;
  RETURN jsonb_build_object('status', 'rejected', 'race_id', v_race.id, 'race', v_race.name, 'club_name', v_club, 'pigeon_ring', v_entry.pigeon_ring,
    'message', format('This sticker is entered in %s (%s), which is not open for clocking.', v_race.name, v_club));
END;
$$;
REVOKE ALL ON FUNCTION public._member_sticker_clock_core(text) FROM PUBLIC, anon, authenticated;

-- The clocking, then one Clock log row per race (each club sees its own line).
CREATE OR REPLACE FUNCTION public.submit_member_sticker_clock(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_result jsonb := public._member_sticker_clock_core(p_code);
  v_one jsonb; v_club bigint;
  v_channel text := coalesce(nullif(current_setting('avilonx.clock_channel', true), ''), 'sticker');
BEGIN
  BEGIN
    FOR v_one IN SELECT x FROM jsonb_array_elements(coalesce(v_result->'results', jsonb_build_array(v_result))) AS x LOOP
      v_club := NULL;
      IF (v_one ->> 'race_id') IS NOT NULL THEN SELECT club_id INTO v_club FROM public.races WHERE id = (v_one ->> 'race_id')::bigint; END IF;
      INSERT INTO public.member_sticker_log (user_id, member_id, club_id, method, code, status, message, race_id, race_name, pigeon_ring, sent_at)
      VALUES ((SELECT auth.uid()), public.current_member_id(), COALESCE(v_club, public.current_club_id()), v_channel,
              left(btrim(p_code), 120), v_one ->> 'status', v_one ->> 'message',
              (v_one ->> 'race_id')::bigint, v_one ->> 'race', v_one ->> 'pigeon_ring',
              nullif(current_setting('avilonx.sent_at', true), '')::timestamptz);
    END LOOP;
    DELETE FROM public.member_sticker_log WHERE user_id = (SELECT auth.uid()) AND created_at < now() - interval '90 days';
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Clock log not written: %', SQLERRM;
  END;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_member_sticker_clock(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_member_sticker_clock(text) TO authenticated;

-- 2. A clocked sticker cannot be entered again --------------------------------------------------------
-- Same rules as sticker-barcodes.sql, plus: a sticker that already has a
-- clocking (any race, any club) cannot go on a new or changed entry.
CREATE OR REPLACE FUNCTION public.require_registered_race_barcode()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $function$
DECLARE
  v_sticker public.barcode_stickers%ROWTYPE;
  v_used record;
BEGIN
  IF NEW.barcode IS NULL OR btrim(NEW.barcode) = '' THEN
    -- Entries clocked by NFC tag (nfc-tags.sql) do not need a sticker.
    IF NULLIF(to_jsonb(NEW) ->> 'nfc_tag', '') IS NOT NULL THEN
      NEW.barcode := NULL;
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Choose a barcode registered by the Super Admin, or tap the pigeon''s NFC tag.' USING ERRCODE = '23514';
  END IF;

  NEW.barcode := public.normalize_sticker_code(NEW.barcode);
  SELECT s.* INTO v_sticker FROM public.barcode_stickers AS s
  WHERE s.barcode_number = NEW.barcode AND s.is_registered;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sticker % is not registered this season. Ask the Super Admin to register it first.', NEW.barcode USING ERRCODE = '23514';
  END IF;

  IF TG_OP = 'INSERT' OR NEW.barcode IS DISTINCT FROM OLD.barcode OR NEW.race_id IS DISTINCT FROM OLD.race_id OR NEW.member_id IS DISTINCT FROM OLD.member_id THEN
    SELECT c.received_at_utc, r.name AS race_name, r.club_id, cl.name AS club_name INTO v_used
    FROM public.clock_events AS c
    JOIN public.race_entries AS o ON o.id = c.race_entry_id
    JOIN public.races AS r ON r.id = o.race_id
    JOIN public.clubs AS cl ON cl.id = r.club_id
    WHERE o.barcode = NEW.barcode AND o.id IS DISTINCT FROM NEW.id
    ORDER BY c.received_at_utc LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'Sticker % was already clocked on % in %. Use a new sticker.', NEW.barcode,
        to_char(v_used.received_at_utc + interval '8 hours', 'Mon DD'),
        CASE WHEN v_used.club_id = (SELECT club_id FROM public.races WHERE id = NEW.race_id) THEN v_used.race_name || ' (' || v_used.club_name || ')' ELSE 'another club' END
        USING ERRCODE = '23514';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.race_entries AS e
    JOIN public.barcode_stickers AS o ON o.barcode_number = e.barcode
    WHERE e.race_id = NEW.race_id AND e.member_id = NEW.member_id AND e.id IS DISTINCT FROM NEW.id
      AND (
        (v_sticker.scratch_code IS NOT NULL AND (o.scratch_code = v_sticker.scratch_code OR o.barcode_number = v_sticker.scratch_code))
        OR o.scratch_code = NEW.barcode
      )
  ) THEN
    RAISE EXCEPTION 'Sticker % clashes with another sticker this member already has in this race. Use a different sticker for this pigeon.', NEW.barcode USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

-- 3. On / Off by itself -------------------------------------------------------------------------------
-- Every club of the member is readable (Off never hides anything any more).
CREATE OR REPLACE FUNCTION public.current_member_ids()
RETURNS bigint[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.current_member_all_ids();
$$;

-- The old switch (apps 1.1.1 and older): does nothing now.
CREATE OR REPLACE FUNCTION public.member_set_club_on(p_club_id bigint, p_on boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid := public._member_user();
BEGIN
  RETURN;
END;
$$;

-- My clubs: "racing" while the member has a bird in a race of that club that
-- is not closed (racing_race: the soonest one). is_on = racing for old apps.
CREATE OR REPLACE FUNCTION public.member_my_clubs()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid := public._member_user(); v_primary bigint := public.current_member_id();
  v_name text := (SELECT m.full_name FROM public.members m WHERE m.id = public.current_member_id());
BEGIN
  RETURN jsonb_build_object(
    'clubs', coalesce((SELECT jsonb_agg(jsonb_build_object('club_id', c.id, 'club_name', c.name, 'member_id', m.id, 'member_no', m.member_no,
        'loft_name', m.loft_name, 'is_on', nr.name IS NOT NULL, 'racing', nr.name IS NOT NULL, 'racing_race', nr.name, 'is_first', m.id = v_primary)
        ORDER BY m.id = v_primary DESC, c.name)
      FROM public.member_links l JOIN public.members m ON m.id = l.member_id JOIN public.clubs c ON c.id = l.club_id
      LEFT JOIN LATERAL (SELECT r.name FROM public.race_entries e JOIN public.races r ON r.id = e.race_id
        WHERE e.member_id = m.id AND r.club_id = c.id AND r.status <> 'closed'
        ORDER BY r.release_at_utc NULLS LAST, r.open_date NULLS LAST, r.id LIMIT 1) nr ON true
      WHERE l.user_id = v_user), '[]'::jsonb),
    'requests', coalesce((SELECT jsonb_agg(jsonb_build_object('id', r.id, 'club_id', r.club_id, 'club_name', c.name, 'status', r.status, 'created_at', r.created_at, 'loft_name', r.loft_name)
        || CASE WHEN r.status = 'pending' THEN public._join_matches(r.club_id, v_name, r.loft_name) ELSE '{}'::jsonb END ORDER BY r.created_at DESC)
      FROM public.club_join_requests r JOIN public.clubs c ON c.id = r.club_id WHERE r.user_id = v_user AND (r.status = 'pending' OR r.decided_at > now() - interval '30 days')), '[]'::jsonb));
END;
$$;

-- A club enters the member's first bird in a race that is not closed: tell the
-- member (only when they are in more than one club).
CREATE OR REPLACE FUNCTION public._race_entry_member_racing()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_race public.races%ROWTYPE; v_club text; v_user uuid;
BEGIN
  SELECT * INTO v_race FROM public.races WHERE id = NEW.race_id;
  IF v_race.status = 'closed' OR to_regprocedure('public._push_queue(uuid,text,text,text,text)') IS NULL THEN RETURN NULL; END IF;
  IF EXISTS (SELECT 1 FROM public.race_entries e JOIN public.races r ON r.id = e.race_id
             WHERE e.member_id = NEW.member_id AND r.club_id = v_race.club_id AND r.status <> 'closed' AND e.id < NEW.id) THEN RETURN NULL; END IF;
  v_user := public._member_link_user(NEW.member_id);
  IF v_user IS NULL OR (SELECT count(*) FROM public.member_links WHERE user_id = v_user) < 2 THEN RETURN NULL; END IF;
  SELECT name INTO v_club FROM public.clubs WHERE id = v_race.club_id;
  PERFORM public._push_queue(v_user, v_club || ' entered your bird', v_race.name, 'pages/member/settings/index.html', 'racing-' || NEW.member_id || '-' || v_race.id);
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'Racing notice not queued: %', SQLERRM;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public._race_entry_member_racing() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS race_entries_zz_member_racing ON public.race_entries;
CREATE TRIGGER race_entries_zz_member_racing AFTER INSERT ON public.race_entries
  FOR EACH ROW EXECUTE FUNCTION public._race_entry_member_racing();

-- 4. Join requests: merge into the club's existing record -------------------------------------------
-- A record "has an account" when a login already uses it.
CREATE OR REPLACE FUNCTION public._member_has_account(p_member bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.member_links WHERE member_id = p_member)
      OR EXISTS (SELECT 1 FROM public.app_profiles WHERE member_id = p_member);
$$;
REVOKE ALL ON FUNCTION public._member_has_account(bigint) FROM PUBLIC, anon, authenticated;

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
      'same_name', coalesce((SELECT jsonb_agg(jsonb_build_object('member_id', m.id, 'member_no', m.member_no, 'full_name', m.full_name, 'loft_name', m.loft_name,
          'has_account', public._member_has_account(m.id)) ORDER BY m.member_no)
        FROM public.members m WHERE m.club_id = v_club AND public._join_key(m.full_name) = public._join_key(pm.full_name)), '[]'::jsonb),
      'same_loft_name', coalesce((SELECT jsonb_agg(jsonb_build_object('member_no', m.member_no, 'full_name', m.full_name, 'loft_name', m.loft_name) ORDER BY m.member_no)
        FROM public.members m WHERE m.club_id = v_club AND public._join_key(m.loft_name) = public._join_key(r.loft_name)), '[]'::jsonb)) ORDER BY r.created_at)
    FROM public.club_join_requests r JOIN public.app_profiles p ON p.id = r.user_id LEFT JOIN public.members pm ON pm.id = p.member_id
    WHERE r.club_id = v_club AND r.status = 'pending'), '[]'::jsonb));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_join_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_join_requests() TO authenticated;

-- Approve: p_merge_member_ids[i] = the club's existing record to link this login
-- to (keeps its Member ID, loft, location and history), or NULL to create a new
-- record as before (name and contact from the member's first club).
DROP FUNCTION IF EXISTS public.admin_decide_join_requests(bigint[], boolean, text[]);
CREATE OR REPLACE FUNCTION public.admin_decide_join_requests(p_ids bigint[], p_approve boolean, p_member_nos text[] DEFAULT NULL, p_merge_member_ids bigint[] DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_club bigint := public.current_club_id(); v_req public.club_join_requests; v_src public.members; v_target public.members;
  v_no text; v_member bigint; v_done int := 0; i int; v_merge bigint;
BEGIN
  IF NOT public.is_app_admin() THEN RAISE EXCEPTION 'Club administrator account required.' USING ERRCODE = '42501'; END IF;
  IF p_ids IS NULL OR array_length(p_ids, 1) IS NULL THEN RAISE EXCEPTION 'Select the requests first.' USING ERRCODE = '22023'; END IF;
  FOR i IN 1 .. array_length(p_ids, 1) LOOP
    SELECT * INTO v_req FROM public.club_join_requests WHERE id = p_ids[i] AND club_id = v_club AND status = 'pending' FOR UPDATE;
    IF v_req.id IS NULL THEN CONTINUE; END IF;
    IF NOT p_approve THEN
      UPDATE public.club_join_requests SET status = 'declined', decided_at = now(), decided_by = (SELECT auth.uid()) WHERE id = v_req.id;
      v_done := v_done + 1; CONTINUE;
    END IF;
    v_merge := p_merge_member_ids[i];
    IF v_merge IS NOT NULL THEN
      SELECT * INTO v_target FROM public.members WHERE id = v_merge AND club_id = v_club FOR UPDATE;
      IF v_target.id IS NULL THEN RAISE EXCEPTION 'Choose a member of your club to merge with.' USING ERRCODE = '22023'; END IF;
      IF public._member_has_account(v_target.id) THEN
        RAISE EXCEPTION '% (ID %) already has an AvilonX account. Choose Create a new member.', coalesce(v_target.full_name, 'This member'), v_target.member_no USING ERRCODE = '22023';
      END IF;
      v_member := v_target.id;
    ELSE
      v_no := btrim(coalesce(p_member_nos[i], ''));
      IF v_no = '' THEN RAISE EXCEPTION 'Give each member a Member ID.' USING ERRCODE = '22023'; END IF;
      IF EXISTS (SELECT 1 FROM public.members WHERE club_id = v_club AND member_no = v_no) THEN
        RAISE EXCEPTION 'Member ID % is already used in your club.', v_no USING ERRCODE = '23505';
      END IF;
      SELECT m.* INTO v_src FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE p.id = v_req.user_id;
      INSERT INTO public.members (member_no, full_name, first_name, middle_name, last_name, loft_name, address, phone, latitude, longitude, club_id)
      VALUES (v_no, coalesce(v_src.full_name, v_req.loft_name), v_src.first_name, v_src.middle_name, v_src.last_name, v_req.loft_name,
        v_src.address, v_src.phone, coalesce(v_req.latitude, v_src.latitude), coalesce(v_req.longitude, v_src.longitude), v_club)
      RETURNING id INTO v_member;
    END IF;
    INSERT INTO public.member_links (user_id, club_id, member_id) VALUES (v_req.user_id, v_club, v_member) ON CONFLICT DO NOTHING;
    IF NOT EXISTS (SELECT 1 FROM public.member_links WHERE user_id = v_req.user_id AND club_id = v_club AND member_id = v_member) THEN
      RAISE EXCEPTION 'This member is already in your club.' USING ERRCODE = '23505';
    END IF;
    UPDATE public.club_join_requests SET status = 'approved', decided_at = now(), decided_by = (SELECT auth.uid()), member_id = v_member WHERE id = v_req.id;
    IF to_regprocedure('public._push_queue(uuid,text,text,text,text)') IS NOT NULL THEN
      PERFORM public._push_queue(v_req.user_id, 'Welcome to ' || (SELECT name FROM public.clubs WHERE id = v_club), 'You are now a member. Your clubs are in Settings.', 'pages/member/settings/index.html', 'joined-' || v_member);
    END IF;
    v_done := v_done + 1;
  END LOOP;
  RETURN jsonb_build_object('done', v_done);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_decide_join_requests(bigint[], boolean, text[], bigint[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_join_requests(bigint[], boolean, text[], bigint[]) TO authenticated;

NOTIFY pgrst, 'reload schema';
