-- AvilonX Clocking: sticker clocking without choosing a race.
--
-- Clocking → Sticker: the member only scans or types the scratch code. The
-- server finds the race where that sticker is entered for this member, in any
-- of their clubs (member-clubs.sql), and clocks it there with the server time.
--   * A sticker in a club switched Off (Settings → My clubs) is refused.
--   * A race not open, or not released yet, is refused with its name.
--   * 10 wrong codes in 30 minutes pause sticker clocking for 30 minutes.
-- The older submit_member_clock(race, code) stays for apps not reloaded yet.
-- The work is done by _member_sticker_clock_core(); submit_member_sticker_clock()
-- calls it (sticker-log.sql adds the member's Sticker log around it).
--
-- Run after sticker-barcodes.sql and member-clubs.sql. Safe to run again.

CREATE TABLE IF NOT EXISTS public.member_sticker_attempts (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  failed integer NOT NULL DEFAULT 0,
  window_start timestamptz NOT NULL DEFAULT now(),
  locked_until timestamptz
);
ALTER TABLE public.member_sticker_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.member_sticker_attempts FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._member_sticker_clock_core(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user uuid := (SELECT auth.uid());
  v_code text := public.normalize_sticker_code(p_code);
  v_all bigint[]; v_on bigint[];
  v_entry public.race_entries%ROWTYPE; v_race public.races%ROWTYPE; v_club text;
  v_clock public.clock_events%ROWTYPE; v_now timestamp without time zone;
  v_try public.member_sticker_attempts%ROWTYPE;
  v_limit constant integer := 10; v_window constant interval := interval '30 minutes';
  v_message text;
BEGIN
  IF public.current_member_id() IS NULL THEN RAISE EXCEPTION 'Member account required.' USING ERRCODE = '42501'; END IF;
  IF v_code IS NULL OR length(v_code) > 120 THEN RAISE EXCEPTION 'Scan or type the scratch code.' USING ERRCODE = '22023'; END IF;
  -- Every member record of this login (all clubs) and the ones switched On.
  IF to_regprocedure('public.current_member_all_ids()') IS NOT NULL THEN
    EXECUTE 'SELECT public.current_member_all_ids(), public.current_member_ids()' INTO v_all, v_on;
  ELSE
    v_all := ARRAY[public.current_member_id()]; v_on := v_all;
  END IF;

  SELECT * INTO v_try FROM public.member_sticker_attempts WHERE user_id = v_user FOR UPDATE;
  IF v_try.locked_until > now() THEN
    RETURN jsonb_build_object('status', 'locked', 'message', format('Too many wrong codes. Sticker clocking is paused until %s. Ask your club to record this clocking.',
      to_char(v_try.locked_until AT TIME ZONE 'Asia/Manila', 'HH12:MI AM')));
  END IF;

  -- The sticker among this member's entries (an open race first).
  SELECT e.* INTO v_entry
  FROM public.race_entries AS e
  JOIN public.races AS r ON r.id = e.race_id
  LEFT JOIN public.barcode_stickers AS s ON s.barcode_number = e.barcode
  WHERE e.member_id = ANY(v_all)
    AND (s.scratch_code = v_code OR (s.barcode_number IS NOT NULL AND s.scratch_code IS NULL AND e.barcode = v_code))
  ORDER BY (r.status = 'open') DESC, (e.member_id = ANY(v_on)) DESC, r.release_at_utc DESC NULLS LAST, e.id DESC
  LIMIT 1
  FOR UPDATE OF e;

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
  -- Clocking by chat (chat-clock.sql): only where the club allows it.
  IF coalesce(current_setting('avilonx.clock_channel', true), '') IN ('telegram', 'messenger')
     AND (SELECT (to_jsonb(c) ->> 'chat_clocking') FROM public.clubs AS c WHERE c.id = v_race.club_id) = 'false' THEN
    RETURN jsonb_build_object('status', 'rejected', 'race_id', v_race.id, 'race', v_race.name, 'pigeon_ring', v_entry.pigeon_ring,
      'message', format('%s does not allow clocking by chat. Clock in the AvilonX app or on the website.', v_club));
  END IF;
  IF NOT (v_entry.member_id = ANY(v_on)) THEN
    RETURN jsonb_build_object('status', 'rejected', 'race_id', v_race.id, 'race', v_race.name, 'pigeon_ring', v_entry.pigeon_ring, 'message', format('This sticker is entered in %s (%s), which is switched Off. Turn it On in Settings → My clubs, then try again.', v_race.name, v_club));
  END IF;

  -- Already clocked: its receipt (even after the race closed).
  SELECT c.* INTO v_clock FROM public.clock_events AS c WHERE c.race_entry_id = v_entry.id;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'duplicate', 'race_id', v_race.id, 'message', 'This pigeon already has a receipt.', 'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc,
      'pigeon_ring', v_entry.pigeon_ring, 'barcode', v_entry.barcode, 'race', v_race.name, 'club_name', v_club)
      || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
  END IF;
  IF v_race.status <> 'open' THEN
    RETURN jsonb_build_object('status', 'rejected', 'race_id', v_race.id, 'race', v_race.name, 'pigeon_ring', v_entry.pigeon_ring, 'message', format('This sticker is entered in %s (%s), which is not open for clocking.', v_race.name, v_club));
  END IF;
  v_now := clock_timestamp() AT TIME ZONE 'UTC';
  IF v_race.release_at_utc IS NULL OR v_now <= v_race.release_at_utc THEN
    RETURN jsonb_build_object('status', 'rejected', 'race_id', v_race.id, 'race', v_race.name, 'pigeon_ring', v_entry.pigeon_ring, 'message', format('%s (%s) has not been released yet.', v_race.name, v_club));
  END IF;

  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
  VALUES (v_entry.id, v_entry.pigeon_ring, v_now, 'barcode', 'provisional') RETURNING * INTO v_clock;
  RETURN jsonb_build_object('status', 'accepted', 'race_id', v_race.id, 'message', format('Clocked in %s (%s). Server time recorded, provisional until the club verifies it.', v_race.name, v_club),
    'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc, 'pigeon_ring', v_entry.pigeon_ring, 'barcode', v_entry.barcode,
    'race', v_race.name, 'club_name', v_club)
    || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public._member_sticker_clock_core(text) FROM PUBLIC, anon, authenticated;

-- What the app calls. sticker-log.sql replaces it with one that also writes
-- the Sticker log.
CREATE OR REPLACE FUNCTION public.submit_member_sticker_clock(p_code text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public._member_sticker_clock_core(p_code);
$$;
REVOKE ALL ON FUNCTION public.submit_member_sticker_clock(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_member_sticker_clock(text) TO authenticated;

NOTIFY pgrst, 'reload schema';
