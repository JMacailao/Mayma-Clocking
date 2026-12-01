-- AvilonX Clocking: NFC taps in the member's clock log.
--
-- Like sticker codes (sticker-log.sql), every NFC tag a member taps on
-- Clocking → Eclock is logged, clocked or not: the tag ID, the server time, the
-- result and the reason, and the race and ring when the tag matched an entry.
-- member_sticker_log.method says which way: 'sticker' or 'nfc'.
--
-- submit_member_nfc_clock now answers a refused tap with
-- {status: 'rejected', message} instead of an error, so the log row is kept.
-- "Member account required" is still an error.
--
-- Run after sticker-log.sql and member-clubs.sql. Safe to run again.

ALTER TABLE public.member_sticker_log ADD COLUMN IF NOT EXISTS method text NOT NULL DEFAULT 'sticker';
ALTER TABLE public.member_sticker_log DROP CONSTRAINT IF EXISTS member_sticker_log_method_valid;
ALTER TABLE public.member_sticker_log ADD CONSTRAINT member_sticker_log_method_valid CHECK (method IN ('sticker', 'nfc'));

-- The NFC clocking itself: the member's entries in every club switched On.
CREATE OR REPLACE FUNCTION public._member_nfc_clock_core(p_tag text, p_race_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_members bigint[];
  v_uid text;
  v_matches integer;
  v_entry public.race_entries%ROWTYPE;
  v_race public.races%ROWTYPE;
  v_now timestamp without time zone;
  v_clock public.clock_events%ROWTYPE;
  v_found jsonb;
BEGIN
  IF public.current_member_id() IS NULL THEN
    RAISE EXCEPTION 'Member account required.' USING ERRCODE = '42501';
  END IF;
  IF to_regprocedure('public.current_member_ids()') IS NOT NULL THEN
    EXECUTE 'SELECT public.current_member_ids()' INTO v_members;
  ELSE
    v_members := ARRAY[public.current_member_id()];
  END IF;
  BEGIN
    v_uid := public.normalize_nfc_uid(p_tag);
  EXCEPTION WHEN OTHERS THEN
    v_uid := NULL;
  END;
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('status', 'rejected', 'message', 'That is not a valid NFC tag ID. Tap the tag again.');
  END IF;

  SELECT count(*) INTO v_matches
  FROM public.race_entries AS e
  JOIN public.races AS r ON r.id = e.race_id
  WHERE e.member_id = ANY(v_members) AND e.nfc_tag = v_uid
    AND (p_race_id IS NULL AND r.status = 'open' OR e.race_id = p_race_id);
  IF v_matches = 0 THEN
    RETURN jsonb_build_object('status', 'rejected', 'tag', v_uid, 'message', 'This NFC tag is not on any of your pigeons in an open race.');
  END IF;
  IF v_matches > 1 THEN
    RETURN jsonb_build_object('status', 'rejected', 'tag', v_uid, 'message', 'This tag is entered in more than one open race. Choose the race, then tap again.');
  END IF;

  SELECT e.* INTO v_entry
  FROM public.race_entries AS e
  JOIN public.races AS r ON r.id = e.race_id
  WHERE e.member_id = ANY(v_members) AND e.nfc_tag = v_uid
    AND (p_race_id IS NULL AND r.status = 'open' OR e.race_id = p_race_id)
  FOR UPDATE OF e;
  SELECT r.* INTO v_race FROM public.races AS r WHERE r.id = v_entry.race_id;
  v_found := jsonb_build_object('tag', v_uid, 'race_id', v_race.id, 'race', v_race.name, 'pigeon_ring', v_entry.pigeon_ring);

  IF v_race.status <> 'open' THEN
    RETURN v_found || jsonb_build_object('status', 'rejected', 'message', format('%s is not open for clocking.', v_race.name));
  END IF;
  v_now := clock_timestamp() AT TIME ZONE 'UTC';
  IF v_race.release_at_utc IS NULL OR v_now <= v_race.release_at_utc THEN
    RETURN v_found || jsonb_build_object('status', 'rejected', 'message', format('%s has not been released yet.', v_race.name));
  END IF;
  IF v_entry.nfc_expires_at IS NOT NULL AND now() > v_entry.nfc_expires_at THEN
    RETURN v_found || jsonb_build_object('status', 'rejected', 'message', format('The RFID tag on ring %s expired on %s. Clock this pigeon with its sticker.', v_entry.pigeon_ring,
      to_char(v_entry.nfc_expires_at AT TIME ZONE 'Asia/Manila', 'Mon DD, YYYY HH12:MI AM')));
  END IF;

  SELECT c.* INTO v_clock FROM public.clock_events AS c WHERE c.race_entry_id = v_entry.id;
  IF FOUND THEN
    RETURN v_found || jsonb_build_object('status', 'duplicate', 'message', 'Ring ' || v_entry.pigeon_ring || ' already has a receipt.',
      'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc)
      || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
  END IF;

  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
  VALUES (v_entry.id, v_entry.pigeon_ring, v_now, 'nfc', 'provisional')
  RETURNING * INTO v_clock;
  RETURN v_found || jsonb_build_object('status', 'accepted', 'message', 'Ring ' || v_entry.pigeon_ring || ' clocked for ' || v_race.name || '. Marked provisional.',
    'receipt_id', v_clock.id, 'received_at_utc', v_clock.received_at_utc)
    || COALESCE(public._clock_receipt_details(v_entry.id, v_clock.id), '{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public._member_nfc_clock_core(text, bigint) FROM PUBLIC, anon, authenticated;

-- What the app calls: the clocking, then one log row (never fails the clocking).
CREATE OR REPLACE FUNCTION public.submit_member_nfc_clock(p_tag text, p_race_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_result jsonb := public._member_nfc_clock_core(p_tag, p_race_id);
  v_race public.races%ROWTYPE;
BEGIN
  BEGIN
    IF (v_result ->> 'race_id') IS NOT NULL THEN
      SELECT * INTO v_race FROM public.races WHERE id = (v_result ->> 'race_id')::bigint;
    END IF;
    INSERT INTO public.member_sticker_log (user_id, member_id, club_id, method, code, status, message, race_id, race_name, pigeon_ring)
    VALUES ((SELECT auth.uid()), public.current_member_id(), COALESCE(v_race.club_id, public.current_club_id()), 'nfc',
            COALESCE(v_result ->> 'tag', left(btrim(coalesce(p_tag, '')), 120)), v_result ->> 'status', v_result ->> 'message',
            v_race.id, COALESCE(v_result ->> 'race', v_race.name), v_result ->> 'pigeon_ring');
    DELETE FROM public.member_sticker_log WHERE user_id = (SELECT auth.uid()) AND created_at < now() - interval '90 days';
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Clock log not written: %', SQLERRM;
  END;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_member_nfc_clock(text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_member_nfc_clock(text, bigint) TO authenticated;

NOTIFY pgrst, 'reload schema';
