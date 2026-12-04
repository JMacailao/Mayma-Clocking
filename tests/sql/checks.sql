-- Rules of the database, checked after schema.sql, supabase-auth.sql and
-- avilonx-update.sql (run twice). Each failure stops with an error.
\set ON_ERROR_STOP on

-- Every setup part reports done.
DO $$ DECLARE v jsonb := public.setup_status(); k text; BEGIN
  FOR k IN SELECT jsonb_object_keys(v) LOOP ASSERT (v->>k)::boolean, 'setup part not done: ' || k; END LOOP;
END $$;

-- Test data: a club, a member, two registered tags and stickers.
INSERT INTO public.clubs (name) VALUES ('Test club');
INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) SELECT '161', 'Test member', 'Loft', 13, 121, id FROM public.clubs;
INSERT INTO public.nfc_tags (tag_uid, source) VALUES ('843519DB', 'legacy'), ('6C811F4A', 'legacy');
INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('111', 'manual'), ('222', 'manual'), ('333', 'manual'), ('444', 'manual');
INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, nfc_expiry_days)
  SELECT r, 'Point', 13, 121, (SELECT id FROM public.clubs), current_date, current_date + 2, 3 FROM unnest(ARRAY['Race A', 'Race B']) AS r;
INSERT INTO public.pigeons (club_id, member_id, ring_number, bird_name, color, loft_name, nfc_tag, photo_path, bond_type)
  SELECT c.id, m.id, x.ring, x.name, 'Blue', 'Loft', x.tag, 'x/y.jpg', x.bond FROM public.clubs c, public.members m,
  (VALUES ('PH-1', 'One', '843519DB', 'rfid'), ('PH-2', 'Two', NULL, 'ring'), ('PH-3', 'Three', '6C811F4A', 'rfid')) AS x(ring, name, tag, bond);

-- RFID tag expiry comes from the race.
INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
  SELECT r.id, p.member_id, p.id, 1000, '111' FROM public.races r, public.pigeons p WHERE r.name = 'Race A' AND p.ring_number = 'PH-1';
DO $$ DECLARE e record; BEGIN
  SELECT * INTO e FROM public.race_entries WHERE barcode = '111';
  ASSERT e.nfc_tag = '843519DB', 'the bonded tag is copied to the entry';
  ASSERT abs(extract(epoch FROM e.nfc_expires_at - e.created_at) - 3 * 86400) < 5, 'expiry = saved + 3 days while the release is not set';
END $$;
UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') + interval '1 day' WHERE name = 'Race A';
DO $$ BEGIN
  ASSERT (SELECT e.nfc_expires_at = (r.release_at_utc AT TIME ZONE 'UTC') + interval '3 days' FROM public.race_entries e JOIN public.races r ON r.id = e.race_id WHERE e.barcode = '111'), 'expiry = release + 3 days';
END $$;

-- An RFID tag is used once per race, and not while active in another race.
DO $$ BEGIN
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
      SELECT r.id, p.member_id, p.id, 1000, '222' FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-1';
    RAISE EXCEPTION 'expected: tag still active in Race A';
  EXCEPTION WHEN check_violation THEN ASSERT SQLERRM LIKE '%still active in race "Race A"%', SQLERRM; END;
END $$;
UPDATE public.races SET status = 'closed' WHERE name = 'Race A';
INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
  SELECT r.id, p.member_id, p.id, 1000, '222' FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-1';

-- Ring-number-only birds: sticker required, never an RFID tag.
DO $$ BEGIN
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m)
      SELECT r.id, p.member_id, p.id, 1000 FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-2';
    RAISE EXCEPTION 'expected: sticker required';
  EXCEPTION WHEN invalid_parameter_value THEN ASSERT SQLERRM LIKE '%scan or type its sticker%', SQLERRM; END;
END $$;
INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode, nfc_tag)
  SELECT r.id, p.member_id, p.id, 1000, '333', 'DEADBEEF' FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-2';
DO $$ BEGIN ASSERT (SELECT nfc_tag IS NULL FROM public.race_entries WHERE barcode = '333'), 'ring-only entries never keep a tag'; END $$;
DO $$ BEGIN
  BEGIN UPDATE public.pigeons SET nfc_tag = '6C811F4A' WHERE ring_number = 'PH-2'; RAISE EXCEPTION 'expected: ring-only bird cannot get a tag';
  EXCEPTION WHEN check_violation OR unique_violation THEN NULL; END;
END $$;

-- Club setting: the sticker is required by default; optional lets RFID entries
-- go without it (but never an entry with neither sticker nor tag).
DO $$ BEGIN
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m)
      SELECT r.id, p.member_id, p.id, 1000 FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-3';
    RAISE EXCEPTION 'expected: sticker required';
  EXCEPTION WHEN check_violation THEN ASSERT SQLERRM LIKE '%requires the sticker%', SQLERRM; END;
  UPDATE public.clubs SET rfid_entry_sticker = 'optional';
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m)
    SELECT r.id, p.member_id, p.id, 1000 FROM public.races r, public.pigeons p WHERE r.name = 'Race B' AND p.ring_number = 'PH-3';
  ASSERT (SELECT nfc_tag FROM public.race_entries WHERE pigeon_id = (SELECT id FROM public.pigeons WHERE ring_number = 'PH-3')) = '6C811F4A', 'RFID entry saved without a sticker';
  UPDATE public.clubs SET rfid_entry_sticker = 'required';
END $$;

-- One device per account: a second device is asked first; forcing takes over.
DO $$ DECLARE v_user uuid; r jsonb; BEGIN
  INSERT INTO auth.users (email) VALUES ('device-test@users.mayma.invalid') RETURNING id INTO v_user;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) SELECT v_user, 'admin', 'devicetest', id, true FROM public.clubs LIMIT 1;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  ASSERT (public.claim_account_device('device-AAAA', 'Phone', false)->>'status') = 'ok', 'off by default: always ok';
  UPDATE public.clubs SET single_device = true;
  ASSERT (public.claim_account_device('device-AAAA', 'Phone', false)->>'status') = 'ok', 'first device';
  r := public.claim_account_device('device-BBBB', 'Laptop', false);
  ASSERT r->>'status' = 'other_device' AND r->>'device_label' = 'Phone', 'second device is asked: ' || r::text;
  ASSERT (public.check_account_device('device-AAAA')->>'status') = 'ok', 'first device still holds it';
  ASSERT (public.claim_account_device('device-BBBB', 'Laptop', true)->>'status') = 'ok', 'forcing takes over';
  ASSERT (public.check_account_device('device-AAAA')->>'status') = 'replaced', 'first device learns it was replaced';
  PERFORM public.release_account_device('device-BBBB');
  ASSERT (public.check_account_device('device-BBBB')->>'status') = 'unclaimed', 'signing out frees the account';
  UPDATE public.clubs SET single_device = false;
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Telegram: only loft reader owners who connected Telegram get a message per clock.
DO $$ DECLARE v_member bigint; v_entry bigint; v_code text; r jsonb; BEGIN
  SELECT id INTO v_member FROM public.members WHERE member_no = '161';
  SELECT id INTO v_entry FROM public.race_entries WHERE barcode = '222';
  UPDATE public.members SET telegram_link_code = 'abcdef0123456789abcd', telegram_link_expires_at = now() + interval '5 minutes' WHERE id = v_member;
  r := public.telegram_link_by_code('abcdef0123456789abcd', 987654321);
  ASSERT (r->>'ok')::boolean, 'a valid code connects the chat';
  ASSERT NOT (public.telegram_link_by_code('abcdef0123456789abcd', 1)->>'ok')::boolean, 'a code works once';
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification) VALUES (v_entry, 'PH-1', now() AT TIME ZONE 'UTC', 'barcode', 'provisional');
  ASSERT NOT EXISTS (SELECT 1 FROM public.telegram_outbox), 'no message without a loft reader';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  INSERT INTO public.rfid_devices (club_id, serial, name, member_id, mode, key_hash) SELECT club_id, 'A1B2C3D4E5F6', 'Loft', v_member, 'clock', '\x00'::bytea FROM public.members WHERE id = v_member;
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification) VALUES (v_entry, 'PH-1', now() AT TIME ZONE 'UTC', 'barcode', 'provisional');
  ASSERT (SELECT count(*) FROM public.telegram_outbox WHERE chat_id = 987654321) = 1, 'the reader owner gets one message';
  ASSERT (SELECT text FROM public.telegram_outbox LIMIT 1) LIKE '%PH-1 was clocked%Race: Race B%Clocked with: Sticker%', (SELECT text FROM public.telegram_outbox LIMIT 1);
  ASSERT public.telegram_unlink_chat(987654321) = 1, '/stop disconnects';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  DELETE FROM public.rfid_devices WHERE serial = 'A1B2C3D4E5F6';
END $$;

-- Loading form box counts: defaults, and only sensible numbers.
DO $$ BEGIN
  ASSERT (SELECT form_member_boxes = 5 AND form_prefix_boxes = 6 AND form_number_boxes = 8 FROM public.clubs LIMIT 1), 'default box counts';
  BEGIN UPDATE public.clubs SET form_number_boxes = 0; RAISE EXCEPTION 'expected: at least one number box'; EXCEPTION WHEN check_violation THEN NULL; END;
END $$;

-- Change history records changes, and skips saves that change nothing.
DO $$ DECLARE before bigint := (SELECT count(*) FROM public.audit_log); BEGIN
  UPDATE public.races SET name = 'Race B2' WHERE name = 'Race B';
  UPDATE public.races SET name = 'Race B2' WHERE name = 'Race B2';
  ASSERT (SELECT count(*) FROM public.audit_log) = before + 1, 'one history row for one real change';
  ASSERT (SELECT changed_by_name FROM public.audit_log ORDER BY id DESC LIMIT 1) = 'RFID reader / system', 'records who changed it';
END $$;

-- Practice races never appear in the public results.
DO $$ BEGIN
  UPDATE public.races SET is_practice = true WHERE name = 'Race B2';
  ASSERT NOT EXISTS (SELECT 1 FROM public.public_race_results((SELECT id FROM public.clubs), current_date) WHERE race_name = 'Race B2'), 'practice race hidden';
END $$;

-- Editing a race point recalculates its races and their entries' distances
-- (also for clocked birds, and races linked only by the point's name).
INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('901', 'manual'), ('902', 'manual'), ('903', 'manual'), ('904', 'manual');
INSERT INTO public.race_points (location, sector, latitude, longitude, club_id) SELECT 'Lucena', 'South', 13.7565, 121.0583, id FROM public.clubs;
INSERT INTO public.races (name, race_point_id, release_location, release_latitude, release_longitude, club_id, open_date, end_date, release_at_utc, status)
  SELECT x.name, CASE WHEN x.linked THEN p.id END, x.loc, x.lat, x.lon, p.club_id, current_date - 1, current_date, (now() AT TIME ZONE 'UTC') - interval '3 hours', 'closed'
  FROM public.race_points p, (VALUES ('Race P', true, 'Lucena', 13.7565, 121.0583), ('Race L', false, 'Lucena', 13.7565, 121.0583), ('Race X', false, 'Elsewhere', 10.0, 120.0)) AS x(name, linked, loc, lat, lon)
  WHERE p.location = 'Lucena';
INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
  SELECT r.id, p.member_id, p.id, 1, x.code FROM public.pigeons p, public.races r JOIN (VALUES ('Race P', '901'), ('Race L', '902'), ('Race X', '903')) AS x(name, code) ON x.name = r.name
  WHERE p.ring_number = 'PH-2';
INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
  SELECT id, 'PH-2', now() AT TIME ZONE 'UTC', 'barcode', 'verified' FROM public.race_entries WHERE barcode = '901';
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.race_entries WHERE barcode IN ('901', '902', '903') AND loft_latitude = 13 AND loft_longitude = 121) = 3, 'each entry keeps the loft it was entered with';
END $$;
-- Another point with the same name elsewhere, with an older race (not linked) at it.
INSERT INTO public.race_points (location, sector, latitude, longitude, club_id) SELECT 'Lucena', 'North', 14.1, 121.3, id FROM public.clubs;
INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, release_at_utc, status)
  SELECT 'Race N', 'Lucena', 14.1, 121.3, id, current_date - 1, current_date, (now() AT TIME ZONE 'UTC') - interval '3 hours', 'closed' FROM public.clubs;
INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
  SELECT r.id, p.member_id, p.id, 5, '904' FROM public.races r, public.pigeons p WHERE r.name = 'Race N' AND p.ring_number = 'PH-2';
-- The member moves loft later: their earlier races keep the old loft.
UPDATE public.members SET latitude = 10, longitude = 120;
UPDATE public.race_points SET location = 'Lucena City', latitude = 14.5995, longitude = 120.9842 WHERE location = 'Lucena' AND sector = 'South';
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.races WHERE name IN ('Race P', 'Race L') AND release_location = 'Lucena City'
          AND release_latitude = 14.5995 AND release_longitude = 120.9842 AND race_point_id IS NOT NULL) = 2, 'races using the point (also by name) take its new name and coordinates';
  -- 177864.714 m is what the website's distanceMeters() gives for these points.
  ASSERT (SELECT count(*) FROM public.race_entries WHERE barcode IN ('901', '902') AND distance_m = 177864.714) = 2, 'their entries get the new distance (clocked or not)';
  ASSERT (SELECT distance_m FROM public.race_entries WHERE barcode = '903') = 1, 'a race at another point is not touched';
  ASSERT (SELECT release_latitude = 14.1 AND release_location = 'Lucena' AND race_point_id IS NULL FROM public.races WHERE name = 'Race N'), 'an older race at another point with the same name is not moved';
  ASSERT (SELECT distance_m FROM public.race_entries WHERE barcode = '904') = 5, 'nor its entries';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE table_name = 'race_entries' AND action = 'update') >= 2, 'the recalculation is in the change history';
END $$;
UPDATE public.races SET release_latitude = 13.7565, release_longitude = 121.0583 WHERE name = 'Race X';
DO $$ BEGIN
  ASSERT (SELECT distance_m FROM public.race_entries WHERE barcode = '903') = 84355.165, 'changing a race''s release coordinates recalculates its entries';
END $$;

-- Two race points with the same name: an unlinked race of that name may be the
-- other point's, so editing one of them leaves it alone.
INSERT INTO public.race_points (location, sector, latitude, longitude, club_id) SELECT 'Twin', x.sector, 12.0, 121.0, c.id FROM public.clubs c, (VALUES ('A'), ('B')) AS x(sector);
INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date)
  SELECT 'Race T', 'Twin', 12.0, 121.0, id, current_date, current_date FROM public.clubs;
UPDATE public.race_points SET latitude = 12.5 WHERE location = 'Twin' AND sector = 'A';
DO $$ BEGIN
  ASSERT (SELECT race_point_id IS NULL AND release_latitude = 12.0 FROM public.races WHERE name = 'Race T'), 'a same-named point does not claim unlinked races';
END $$;

-- Public results (home page): rank in the race, race status and Show up verification.
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM public.public_race_results(
    (SELECT id FROM public.clubs LIMIT 1),
    (SELECT ((release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date FROM public.races WHERE name = 'Race P'))
  WHERE race_name = 'Race P';
  ASSERT v.rank = 1, 'the only clocked bird of the race is ranked 1';
  ASSERT v.race_status = 'closed', 'race status is shown';
  ASSERT v.verification = 'verified', 'Show up verification is shown';
  ASSERT has_function_privilege('anon', 'public.public_race_results(bigint, date)', 'EXECUTE'), 'visitors (not signed in) can read the public results';
  ASSERT NOT v.disqualified, 'a verified bird is not DQ';
END $$;
-- Public race headers: release point, coordinates, release time and birds clocked / entered.
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM public.public_race_summaries(
    (SELECT id FROM public.clubs LIMIT 1),
    (SELECT ((release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date FROM public.races WHERE name = 'Race P'))
  WHERE race_name = 'Race P';
  ASSERT v.release_location = 'Lucena City' AND v.release_latitude = 14.5995 AND v.release_longitude = 120.9842, 'header shows the release point and coordinates';
  ASSERT v.release_at_utc IS NOT NULL AND v.race_status = 'closed', 'header shows release time and status';
  ASSERT v.birds_entered = 1 AND v.birds_clocked = 1, 'header counts birds clocked of entered';
  ASSERT has_function_privilege('anon', 'public.public_race_summaries(bigint, date)', 'EXECUTE'), 'visitors can read the race headers';
END $$;
-- A bird clocked in a closed race that never showed up is listed as DQ, not ranked.
INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
  SELECT id, 'PH-2', now() AT TIME ZONE 'UTC', 'barcode', 'provisional' FROM public.race_entries WHERE barcode = '902';
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM public.public_race_results(
    (SELECT id FROM public.clubs LIMIT 1),
    (SELECT ((release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date FROM public.races WHERE name = 'Race L'))
  WHERE race_name = 'Race L';
  ASSERT FOUND, 'the disqualified bird is listed';
  ASSERT v.disqualified AND v.rank IS NULL, 'it is marked DQ and not ranked';
END $$;

-- Show up needed unticked: the same bird counts, ranked, not DQ.
UPDATE public.races SET requires_show_up = false WHERE name = 'Race L';
DO $$ DECLARE v record; BEGIN
  SELECT * INTO v FROM public.public_race_results(
    (SELECT id FROM public.clubs LIMIT 1),
    (SELECT ((release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date FROM public.races WHERE name = 'Race L'))
  WHERE race_name = 'Race L';
  ASSERT NOT v.disqualified AND v.rank = 1 AND v.show_up_required = false, 'no show-up needed: ranked, not DQ';
  ASSERT (SELECT requires_show_up FROM public.races WHERE name = 'Race P'), 'races need a show-up by default';
END $$;

-- Clocking videos: a member saves a video only for their own clock, in their folder.
DO $$ DECLARE v_user uuid; v_other uuid; v_clock bigint; v_member bigint; v_club bigint; v_path text; r jsonb; v_failed boolean; BEGIN
  SELECT c.id, e.member_id, rc.club_id INTO v_clock, v_member, v_club
    FROM public.clock_events c JOIN public.race_entries e ON e.id = c.race_entry_id JOIN public.races rc ON rc.id = e.race_id
   WHERE e.barcode = '901';
  INSERT INTO auth.users (email) VALUES ('video-member@users.mayma.invalid') RETURNING id INTO v_user;
  INSERT INTO public.app_profiles (id, role, username, member_id, club_id, is_active) VALUES (v_user, 'member', 'videomember', v_member, v_club, true);
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  v_path := v_club || '/' || v_member || '/' || v_clock || '/1.mp4';
  r := public.member_save_clock_video(v_clock, v_path, 12.5, 4000000);
  ASSERT r->>'status' = 'saved' AND r->>'replaced_path' IS NULL, 'member saves a video: ' || r::text;
  r := public.member_save_clock_video(v_clock, v_club || '/' || v_member || '/' || v_clock || '/2.mp4', 9, 3000000);
  ASSERT r->>'replaced_path' = v_path, 'a new video replaces the old one';
  ASSERT (SELECT count(*) FROM public.clock_videos WHERE clock_event_id = v_clock) = 1, 'one video per clock';
  v_failed := false; BEGIN PERFORM public.member_save_clock_video(v_clock, v_club || '/999/' || v_clock || '/3.mp4', 5, 1000); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'refused outside the member''s folder';
  v_failed := false; BEGIN PERFORM public.member_save_clock_video(v_clock, v_club || '/' || v_member || '/' || v_clock || '/4.mp4', 45, 1000); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'refused over 30 seconds';
  -- Another member cannot attach a video to this clock.
  INSERT INTO auth.users (email) VALUES ('video-other@users.mayma.invalid') RETURNING id INTO v_other;
  INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) VALUES ('VID-2', 'Other Member', 'Other Loft', 14, 121, v_club);
  INSERT INTO public.app_profiles (id, role, username, member_id, club_id, is_active) SELECT v_other, 'member', 'videoother', id, v_club, true FROM public.members WHERE member_no = 'VID-2';
  PERFORM set_config('request.jwt.claim.sub', v_other::text, true);
  v_failed := false; BEGIN PERFORM public.member_save_clock_video(v_clock, v_club || '/' || (SELECT id FROM public.members WHERE member_no = 'VID-2') || '/' || v_clock || '/5.mp4', 5, 1000); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'another member''s clock is refused';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Forgot password by email.
INSERT INTO auth.users (id, email, encrypted_password) VALUES ('00000000-0000-0000-0000-0000000000a1', 'pw@users.mayma.invalid', extensions.crypt('oldpassword', extensions.gen_salt('bf')));
INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) SELECT 'PW-1', 'Reset member', 'Loft', 13, 121, id FROM public.clubs WHERE name = 'Test club';
INSERT INTO public.app_profiles (id, username, role, member_id, club_id, is_active)
  SELECT '00000000-0000-0000-0000-0000000000a1', 'pwmember', 'member', m.id, m.club_id, true FROM public.members m WHERE m.member_no = 'PW-1';
DO $$
DECLARE v jsonb; v_member bigint := (SELECT id FROM public.members WHERE member_no = 'PW-1'); i int;
BEGIN
  -- No email yet: no reset link; admins cannot mark an email confirmed themselves.
  ASSERT public.password_reset_issue('pwmember') IS NULL, 'no email: no reset link';
  UPDATE public.members SET email = '  Ana@Example.COM ', email_confirmed_at = now() WHERE id = v_member;
  ASSERT (SELECT email = 'ana@example.com' AND email_confirmed_at IS NULL FROM public.members WHERE id = v_member), 'email kept in lower case, not confirmed by an update';
  ASSERT public.password_reset_issue('pwmember') IS NULL, 'unconfirmed email: no reset link';
  -- Confirmation: only the member or the club team may ask; the link confirms once.
  BEGIN PERFORM public.email_confirm_issue(gen_random_uuid(), v_member); RAISE EXCEPTION 'expected: not allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  v := public.email_confirm_issue('00000000-0000-0000-0000-0000000000a1', v_member);
  ASSERT v->>'email' = 'ana@example.com' AND length(v->>'token') = 64, 'confirmation link made';
  ASSERT NOT EXISTS (SELECT 1 FROM public.account_email_tokens WHERE token_hash = v->>'token'), 'links are stored only as hashes';
  PERFORM public.confirm_member_email(v->>'token');
  ASSERT (SELECT email_confirmed_at IS NOT NULL FROM public.members WHERE id = v_member), 'email confirmed';
  BEGIN PERFORM public.confirm_member_email(v->>'token'); RAISE EXCEPTION 'expected: used link';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  -- Reset: case-insensitive username, link works once, sets the password.
  v := public.password_reset_issue('PWMember');
  ASSERT v->>'email' = 'ana@example.com' AND v->>'username' = 'pwmember', 'reset link for the confirmed email';
  BEGIN PERFORM public.password_reset_complete(v->>'token', 'short'); RAISE EXCEPTION 'expected: short password';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  PERFORM public.password_reset_complete(v->>'token', 'newpassword1');
  ASSERT (SELECT encrypted_password = extensions.crypt('newpassword1', encrypted_password) FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000000a1'), 'new password set';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE table_name = 'password_reset' AND row_id = v_member), 'reset in the change history';
  BEGIN PERFORM public.password_reset_complete(v->>'token', 'another123'); RAISE EXCEPTION 'expected: used link';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  -- A newer link replaces the older one; at most 3 a day.
  v := public.password_reset_issue('pwmember');
  ASSERT public.password_reset_issue('pwmember') IS NOT NULL, 'third link of the day';
  BEGIN PERFORM public.password_reset_complete(v->>'token', 'another123'); RAISE EXCEPTION 'expected: replaced link';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  ASSERT public.password_reset_issue('pwmember') IS NULL, 'no fourth reset email in a day';
  -- Changing the email undoes the confirmation and stops links sent to the old one.
  UPDATE public.account_email_tokens SET created_at = now() - interval '2 days' WHERE member_id = v_member;
  v := public.password_reset_issue('pwmember');
  UPDATE public.members SET email = 'other@example.com' WHERE id = v_member;
  ASSERT (SELECT email_confirmed_at IS NULL FROM public.members WHERE id = v_member), 'changed email must be confirmed again';
  BEGIN PERFORM public.password_reset_complete(v->>'token', 'another123'); RAISE EXCEPTION 'expected: email changed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  -- Unknown or disabled usernames get nothing.
  ASSERT public.password_reset_issue('nobody') IS NULL, 'unknown username: nothing';
END $$;
-- Visitors and signed-in users cannot make links or read them.
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.password_reset_issue(text)', 'EXECUTE'), 'visitors cannot make reset links';
  ASSERT NOT has_function_privilege('authenticated', 'public.email_confirm_issue(uuid,bigint)', 'EXECUTE'), 'users cannot make confirmation links';
  ASSERT NOT has_table_privilege('authenticated', 'public.account_email_tokens', 'SELECT'), 'links cannot be read';
  ASSERT has_function_privilege('anon', 'public.password_reset_complete(text,text)', 'EXECUTE'), 'visitors can use a reset link';
END $$;

-- Club administrators and the Super Admin reset by email too; one email per account.
INSERT INTO auth.users (id, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-0000000000b1', 'pwadmin@users.mayma.invalid', extensions.crypt('oldpassword', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-0000000000b2', 'pwsuper@users.mayma.invalid', extensions.crypt('oldpassword', extensions.gen_salt('bf')));
INSERT INTO public.app_profiles (id, username, role, member_id, club_id, is_active)
  SELECT '00000000-0000-0000-0000-0000000000b1', 'pwadmin', 'admin', NULL, id, true FROM public.clubs WHERE name = 'Test club';
INSERT INTO public.app_profiles (id, username, role, member_id, club_id, is_active)
  VALUES ('00000000-0000-0000-0000-0000000000b2', 'pwsuper', 'superadmin', NULL, NULL, true);
DO $$
DECLARE v jsonb; v_failed boolean;
BEGIN
  -- The admin saves an email for their own account and confirms it.
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  v := public.account_set_email('Boss@Club.ph');
  ASSERT v->>'email' = 'boss@club.ph' AND NOT (v->>'confirmed')::boolean, 'admin email saved, not confirmed';
  ASSERT public.account_email_status()->>'email' = 'boss@club.ph', 'admin sees their email';
  -- The same email cannot go on another account or a member.
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b2', true);
  v_failed := false; BEGIN PERFORM public.account_set_email('BOSS@club.ph'); EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%already used by another account%'; END;
  ASSERT v_failed, 'Super Admin cannot take the admin''s email';
  v_failed := false; BEGIN UPDATE public.members SET email = 'boss@club.ph' WHERE member_no = '161'; EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%already used by another account%'; END;
  ASSERT v_failed, 'a member cannot take an account''s email';
  v_failed := false; BEGIN UPDATE public.members SET email = 'other@example.com' WHERE member_no = '161'; EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%already used by another account%'; END;
  ASSERT v_failed, 'two members cannot share an email';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  -- Confirm, then reset the admin's password by email.
  v := public.email_confirm_issue('00000000-0000-0000-0000-0000000000b1', NULL);
  PERFORM public.confirm_member_email(v->>'token');
  ASSERT (SELECT email_confirmed_at IS NOT NULL FROM public.app_profiles WHERE username = 'pwadmin'), 'admin email confirmed';
  v := public.password_reset_issue('pwadmin');
  ASSERT v->>'email' = 'boss@club.ph' AND v->>'role' = 'admin', 'reset link for the admin';
  ASSERT public.password_reset_complete(v->>'token', 'adminpass1')->>'role' = 'admin', 'admin reset done';
  ASSERT (SELECT encrypted_password = extensions.crypt('adminpass1', encrypted_password) FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000000b1'), 'admin password set';
  -- The Super Admin too.
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b2', true);
  PERFORM public.account_set_email('super@avilonx.site');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v := public.email_confirm_issue('00000000-0000-0000-0000-0000000000b2', NULL);
  PERFORM public.confirm_member_email(v->>'token');
  v := public.password_reset_issue('pwsuper');
  PERFORM public.password_reset_complete(v->>'token', 'superpass1');
  ASSERT (SELECT encrypted_password = extensions.crypt('superpass1', encrypted_password) FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000000b2'), 'Super Admin password set';
  -- An admin cannot confirm their account email directly.
  UPDATE public.app_profiles SET email = 'boss2@club.ph' WHERE username = 'pwadmin';
  UPDATE public.app_profiles SET email_confirmed_at = now() WHERE username = 'pwadmin';
  ASSERT (SELECT email_confirmed_at IS NULL FROM public.app_profiles WHERE username = 'pwadmin'), 'confirmation only through the link';
END $$;

-- Club logo: only the club's administrator, only in the club's folder.
DO $$ DECLARE v_admin uuid; v_club bigint := (SELECT id FROM public.clubs ORDER BY id LIMIT 1); r jsonb; v_failed boolean; BEGIN
  INSERT INTO auth.users (email) VALUES ('logo-admin@users.mayma.invalid') RETURNING id INTO v_admin;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admin, 'admin', 'logoadmin', v_club, true);
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  r := public.admin_set_club_logo(v_club || '/1.png');
  ASSERT (SELECT logo_path FROM public.clubs WHERE id = v_club) = v_club || '/1.png' AND r->>'replaced_path' IS NULL, 'admin saves the logo';
  r := public.admin_set_club_logo(v_club || '/2.png');
  ASSERT r->>'replaced_path' = v_club || '/1.png', 'a new logo returns the old file to delete';
  v_failed := false; BEGIN PERFORM public.admin_set_club_logo('999/x.png'); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'another club''s folder is refused';
  PERFORM public.admin_set_club_logo(NULL);
  ASSERT (SELECT logo_path FROM public.clubs WHERE id = v_club) IS NULL, 'logo removed';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_failed := false; BEGIN PERFORM public.admin_set_club_logo(v_club || '/3.png'); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'not signed in: refused';
END $$;

-- Push notifications: queued for the pigeon's owner and the club team, only
-- for people with a subscribed device; race opening tells the club's members.
DO $$ DECLARE v_member bigint; v_entry bigint; v_club bigint; v_owner uuid; v_admin uuid; v_race bigint; BEGIN
  SELECT id, club_id INTO v_member, v_club FROM public.members WHERE member_no = '161';
  SELECT id INTO v_entry FROM public.race_entries WHERE barcode = '222';
  SELECT id INTO v_owner FROM public.app_profiles WHERE member_id = v_member;
  IF v_owner IS NULL THEN
    INSERT INTO auth.users (email) VALUES ('push-member@users.mayma.invalid') RETURNING id INTO v_owner;
    INSERT INTO public.app_profiles (id, role, username, member_id, club_id, is_active) VALUES (v_owner, 'member', 'pushmember', v_member, v_club, true);
  END IF;
  INSERT INTO auth.users (email) VALUES ('push-admin@users.mayma.invalid') RETURNING id INTO v_admin;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admin, 'admin', 'pushadmin', v_club, true);

  ASSERT public.push_public_key() IS NULL, 'no keys before the Edge Function made them';
  ASSERT public.push_save_keys('PUBLICKEY', '{"d":"x"}', 'https://db.example/functions/v1/avilonx-push') = 'PUBLICKEY';
  ASSERT public.push_save_keys('OTHERKEY', '{"d":"y"}', 'https://db.example/functions/v1/avilonx-push') = 'PUBLICKEY', 'the first keys stay';

  -- Nobody subscribed yet: nothing is queued.
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification) VALUES (v_entry, 'PH-1', now() AT TIME ZONE 'UTC', 'barcode', 'provisional');
  ASSERT NOT EXISTS (SELECT 1 FROM public.push_outbox), 'no device, no notification';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM public.push_subscribe('https://fcm.googleapis.com/fcm/send/member-phone', repeat('B', 87), repeat('a', 22), 'Android · Chrome');
  ASSERT (public.push_status('https://fcm.googleapis.com/fcm/send/member-phone')->>'this_device')::boolean, 'this device is on';
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM public.push_subscribe('https://updates.push.services.mozilla.com/wpush/v2/admin-pc', repeat('C', 87), repeat('b', 22), 'Windows · Firefox');
  ASSERT NOT (public.push_status('https://fcm.googleapis.com/fcm/send/member-phone')->>'this_device')::boolean, 'someone else''s device is not yours';
  PERFORM set_config('request.jwt.claim.sub', '', true);

  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification) VALUES (v_entry, 'PH-1', now() AT TIME ZONE 'UTC', 'barcode', 'provisional');
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_owner AND title LIKE '%PH-1 was clocked%' AND url = 'pages/member/history/index.html') = 1, 'the owner is told';
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_admin AND title LIKE '%PH-1 · %' AND url = 'pages/admin/raceday/index.html') = 1, 'the club team is told';
  ASSERT (SELECT jsonb_array_length(public.push_take(id)->'subscriptions') FROM public.push_outbox WHERE user_id = v_owner) = 1, 'sent to the owner''s device';
  PERFORM public.push_done(id, NULL, ARRAY['https://fcm.googleapis.com/fcm/send/member-phone']) FROM public.push_outbox WHERE user_id = v_owner;
  ASSERT (SELECT public.push_take(id) IS NULL FROM public.push_outbox WHERE user_id = v_owner), 'sent once';
  ASSERT NOT EXISTS (SELECT 1 FROM public.push_subscriptions WHERE user_id = v_owner), 'a gone device is forgotten';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;

  -- A race opens: the member (subscribed again) is told once.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM public.push_subscribe('https://fcm.googleapis.com/fcm/send/member-phone', repeat('B', 87), repeat('a', 22), 'Android · Chrome');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  DELETE FROM public.push_outbox;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, status, club_id) VALUES ('Push Derby', 'Lipa', 13.9, 121.1, 'draft', v_club) RETURNING id INTO v_race;
  ASSERT NOT EXISTS (SELECT 1 FROM public.push_outbox), 'a draft race tells nobody';
  UPDATE public.races SET status = 'open', release_at_utc = now() AT TIME ZONE 'UTC' WHERE id = v_race;
  UPDATE public.races SET name = 'Push Derby' WHERE id = v_race;
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_owner AND title = 'New race open: Push Derby') = 1, 'opening tells the member once';
  ASSERT NOT EXISTS (SELECT 1 FROM public.push_outbox WHERE user_id = v_admin), 'the admin who opened it is not told';

  DELETE FROM public.races WHERE id = v_race;
  DELETE FROM public.push_subscriptions; DELETE FROM public.push_outbox;
  DELETE FROM public.app_profiles WHERE id = v_admin;
  DELETE FROM auth.users WHERE id = v_admin;
END $$;

-- Landing page: today's races are public; club requests are checked and limited.
DO $$ DECLARE v_club bigint; v_race bigint; BEGIN
  SELECT id INTO v_club FROM public.clubs LIMIT 1;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, status, club_id, release_at_utc)
  VALUES ('Today Derby', 'Lipa', 13.9, 121.1, 'open', v_club, ((date_trunc('day', now() AT TIME ZONE 'Asia/Manila') + interval '1 minute') AT TIME ZONE 'Asia/Manila') AT TIME ZONE 'UTC') RETURNING id INTO v_race;
  ASSERT EXISTS (SELECT 1 FROM public.public_races_today() WHERE race_name = 'Today Derby' AND clocked = 0), 'today''s race is listed';
  ASSERT has_function_privilege('anon', 'public.public_races_today()', 'EXECUTE'), 'visitors may read it';
  DELETE FROM public.races WHERE id = v_race;
  ASSERT NOT has_function_privilege('anon', 'public.superadmin_club_requests()', 'EXECUTE'), 'visitors cannot read requests';
  ASSERT (public.submit_club_request('Pedro', 'Lipa Flyers', '0917 123 4567', '', 'Hello', '')->>'ok')::boolean;
  ASSERT (public.submit_club_request('Bot', 'Spam', '0917 000 0000', '', '', 'http://spam')->>'ok')::boolean, 'bots get a quiet OK';
  ASSERT (SELECT count(*) FROM public.club_requests) = 1, 'the bot request was not saved';
  BEGIN PERFORM public.submit_club_request('Pedro', 'Lipa Flyers', '', '', '', ''); RAISE EXCEPTION 'expected: contact needed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  PERFORM public.submit_club_request('Pedro', 'Lipa Flyers', '0917 123 4567', '', '', '');
  PERFORM public.submit_club_request('Pedro', 'Lipa Flyers', '0917 123 4567', '', '', '');
  BEGIN PERFORM public.submit_club_request('Pedro', 'Lipa Flyers', '0917 123 4567', '', '', ''); RAISE EXCEPTION 'expected: limit'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  DELETE FROM public.club_requests;
END $$;

-- Season standings: closed, non-practice races; best bird per loft scores by place.
DO $$ DECLARE v_admin uuid; v_club bigint; r jsonb; v_a timestamp; v_b timestamp; BEGIN
  SELECT id INTO v_club FROM public.clubs ORDER BY id LIMIT 1;
  INSERT INTO auth.users (email) VALUES ('season-admin@users.mayma.invalid') RETURNING id INTO v_admin;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admin, 'admin', 'seasonadmin', v_club, true);
  DELETE FROM public.clock_events;  -- start from no clockings
  v_a := date_trunc('year', now() AT TIME ZONE 'Asia/Manila') + interval '10 days';
  v_b := v_a + interval '7 days';
  UPDATE public.races SET release_at_utc = v_a, requires_show_up = false, is_practice = false WHERE name = 'Race A';
  UPDATE public.races SET release_at_utc = v_b, requires_show_up = true, is_practice = false, status = 'closed' WHERE name IN ('Race B', 'Race B2');
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
    SELECT id, 'PH-1', v_a + interval '10 minutes', 'barcode', 'provisional' FROM public.race_entries WHERE barcode = '111';
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification)
    SELECT id, 'PH-1', v_b + interval '20 minutes', 'barcode', 'provisional' FROM public.race_entries WHERE barcode = '222';
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  r := public.season_standings(NULL);
  ASSERT (r->>'races')::int = 1, 'not shown up in a Show up race: not counted ' || r::text;
  UPDATE public.clock_events SET verification = 'verified' WHERE race_entry_id = (SELECT id FROM public.race_entries WHERE barcode = '222');
  r := public.season_standings(NULL);
  ASSERT (r->>'races')::int = 2 AND (r->'lofts'->0->>'points')::int = 20 AND (r->'lofts'->0->>'wins')::int = 2, 'two wins, 20 points: ' || r::text;
  ASSERT jsonb_array_length(r->'aces') = 1 AND r->'aces'->0->>'ring' = 'PH-1' AND (r->'aces'->0->>'races')::int = 2, 'ace pigeon with 2 races';
  ASSERT (public.season_standings(1999)->>'races')::int = 0, 'another year is empty';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN PERFORM public.season_standings(NULL); RAISE EXCEPTION 'expected: sign in'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  DELETE FROM public.clock_events WHERE race_entry_id IN (SELECT id FROM public.race_entries WHERE barcode IN ('111', '222'));
  DELETE FROM public.app_profiles WHERE id = v_admin; DELETE FROM auth.users WHERE id = v_admin;
END $$;

-- App error reports: anyone can send; the same error is counted, not repeated.
DO $$ BEGIN
  ASSERT has_function_privilege('anon', 'public.log_client_error(text, text, text, text, text)', 'EXECUTE');
  ASSERT NOT has_function_privilege('anon', 'public.superadmin_client_errors()', 'EXECUTE');
  PERFORM public.log_client_error('TypeError: x is undefined', 'app.js:1:2', 'pages/member/clocking/index.html', 'Chrome', '1.0.4');
  PERFORM public.log_client_error('TypeError: x is undefined', 'app.js:1:2', 'pages/member/clocking/index.html', 'Chrome', '1.0.4');
  PERFORM public.log_client_error('', '', '', '', '');
  ASSERT (SELECT count(*) FROM public.client_errors) = 1 AND (SELECT count FROM public.client_errors) = 2, 'one row, counted twice';
  DELETE FROM public.client_errors;
END $$;

-- Race lap: 1 to 99, shown in the public race headers.
DO $$ DECLARE v_failed boolean := false; BEGIN
  UPDATE public.races SET lap = 3 WHERE name = 'Race A';
  ASSERT (SELECT s.lap FROM public.races AS r, public.public_race_summaries(r.club_id, ((r.release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date) AS s
           WHERE r.name = 'Race A' AND s.race_name = 'Race A') = 3, 'public race header has the lap';
  BEGIN UPDATE public.races SET lap = 0 WHERE name = 'Race A'; EXCEPTION WHEN check_violation THEN v_failed := true; END;
  ASSERT v_failed, 'lap must be 1 to 99';
END $$;

-- Credits (credits.sql): every club starts with 500; each bird entered uses the
-- club's price in credits (practice free, edits free, deleting gives nothing back);
-- without enough credits an entry is refused; the club buys credits and the
-- Super Admin approves or declines; warnings and closing a club as before.
DO $$ DECLARE v_super uuid; v_admin uuid; v_member uuid; v_club bigint; v_race bigint; v_practice bigint; v_entry bigint; v_balance numeric; v_failed boolean; v_status jsonb; v_req public.credit_purchases; v_new_club bigint; BEGIN
  SELECT id INTO v_club FROM public.clubs ORDER BY id LIMIT 1;
  ASSERT (SELECT count(*) FROM public.credit_ledger WHERE club_id = v_club AND kind = 'starter' AND change = 500) = 1, 'every club got its 500 starting credits once';
  INSERT INTO public.clubs (name) VALUES ('Brand new club') RETURNING id INTO v_new_club;
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_new_club) = 500, 'a new club starts with 500 credits';
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id) VALUES ('Bill race', 'Point', 13, 121, v_club) RETURNING id INTO v_race;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, is_practice) VALUES ('Practice', 'Point', 13, 121, v_club, true) RETURNING id INTO v_practice;
  INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('9871', 'manual'), ('9872', 'manual'), ('9874', 'manual');
  INSERT INTO public.pigeons (club_id, member_id, ring_number, bird_name, color, loft_name, photo_path, bond_type)
    SELECT v_club, m.id, ring, 'Bill', 'Blue', 'Loft', 'x/y.jpg', 'ring' FROM public.members m, unnest(ARRAY['PH-B1', 'PH-B2']) AS ring WHERE m.member_no = '161';
  SELECT credit_balance INTO v_balance FROM public.clubs WHERE id = v_club;
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_race, p.member_id, p.id, 1000, '9871' FROM public.pigeons p WHERE p.ring_number = 'PH-B1' RETURNING id INTO v_entry;
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_practice, p.member_id, p.id, 1000, '9872' FROM public.pigeons p WHERE p.ring_number = 'PH-B1';
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = v_balance - 5, 'a bird uses 5 credits; practice is free';
  ASSERT (SELECT change = -5 AND race_name = 'Bill race' AND member_no = '161' AND pigeon_ring = 'PH-B1' FROM public.credit_ledger WHERE race_entry_id = v_entry AND kind = 'entry'), 'the history shows the bird';
  UPDATE public.race_entries SET distance_m = 1200 WHERE id = v_entry;
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = v_balance - 5, 'editing is free';
  DELETE FROM public.race_entries WHERE id = v_entry;
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = v_balance - 5, 'deleting gives no credits back (non-refundable)';

  INSERT INTO auth.users (email) VALUES ('bill-super@users.mayma.invalid') RETURNING id INTO v_super;
  INSERT INTO public.app_profiles (id, role, username, is_active) VALUES (v_super, 'superadmin', 'billsuper', true);
  INSERT INTO auth.users (email) VALUES ('bill-admin@users.mayma.invalid') RETURNING id INTO v_admin;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admin, 'admin', 'billadmin', v_club, true);
  SELECT p.id INTO v_member FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161';
  IF v_member IS NULL THEN
    INSERT INTO auth.users (email) VALUES ('bill-member@users.mayma.invalid') RETURNING id INTO v_member;
    INSERT INTO public.app_profiles (id, role, username, club_id, member_id, is_active) SELECT v_member, 'member', 'billmember', v_club, id, true FROM public.members WHERE member_no = '161';
  END IF;
  UPDATE public.app_profiles SET is_active = true WHERE id = v_member;

  -- Not enough credits: the entry is refused.
  UPDATE public.clubs SET credit_balance = 3 WHERE id = v_club;
  v_failed := false;
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
      SELECT v_race, p.member_id, p.id, 1000, '9874' FROM public.pigeons p WHERE p.ring_number = 'PH-B2';
  EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE 'Not enough credits%';
  END;
  ASSERT v_failed, 'not enough credits: the entry is refused';
  ASSERT NOT EXISTS (SELECT 1 FROM public.race_entries e JOIN public.pigeons p ON p.id = e.pigeon_id WHERE p.ring_number = 'PH-B2'), 'the refused entry is not saved';

  -- The club admin asks for credits; they cannot approve; members see nothing.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_status := public.club_credit_status();
  ASSERT (v_status->>'balance')::numeric = 3 AND (v_status->>'birds_left')::int = 0 AND (v_status->>'low')::boolean, 'club admin: balance, birds left, low';
  v_failed := false; BEGIN PERFORM public.club_request_credits(50, 'GCash', 'REF1'); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'at least 100 credits';
  v_failed := false; BEGIN PERFORM public.club_request_credits(5000, 'GCash', ''); EXCEPTION WHEN invalid_parameter_value THEN v_failed := SQLERRM LIKE '%reference%'; END;
  ASSERT v_failed, 'GCash needs the reference or a receipt photo';
  v_req := public.club_request_credits(5000, 'GCash', 'GC-5000', 'For the derby');
  ASSERT v_req.status = 'pending' AND v_req.amount = 5000 AND v_req.receipt_no IS NULL, 'request waits for approval';
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = 3, 'waiting credits cannot be used';
  v_failed := false; BEGIN PERFORM public.superadmin_approve_credits(v_req.id); EXCEPTION WHEN insufficient_privilege THEN v_failed := true; END;
  ASSERT v_failed, 'the club admin cannot approve';
  v_failed := false; BEGIN PERFORM public.superadmin_adjust_credits(v_club, 1000, 'free'); EXCEPTION WHEN insufficient_privilege THEN v_failed := true; END;
  ASSERT v_failed, 'the club admin cannot add credits';
  SET LOCAL ROLE authenticated;
  v_failed := false; BEGIN UPDATE public.clubs SET credit_balance = 99999 WHERE id = v_club; EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  RESET ROLE;
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = 3, 'the club admin cannot change the balance directly';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  v_failed := false; BEGIN PERFORM public.club_credit_status(); EXCEPTION WHEN insufficient_privilege THEN v_failed := true; END;
  ASSERT v_failed, 'members do not see credits';

  -- The Super Admin approves (credits added, receipt number) or declines.
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  ASSERT (SELECT pending = 1 AND pending_credits = 5000 AND balance = 3 FROM public.superadmin_credit_overview() WHERE club_id = v_club), 'overview: balance and waiting';
  v_req := public.superadmin_approve_credits(v_req.id, 'Checked GCash');
  ASSERT v_req.status = 'approved' AND v_req.receipt_no ~ '^AVX-\d{4}-\d{4}$', 'approved with a receipt number: ' || coalesce(v_req.receipt_no, '');
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = 5003, 'approved credits are added';
  ASSERT (SELECT count(*) FROM public.credit_ledger WHERE purchase_id = v_req.id AND kind = 'purchase' AND change = 5000) = 1, 'the purchase is in the history';
  v_failed := false; BEGIN PERFORM public.superadmin_approve_credits(v_req.id); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'a request is approved once';
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_req := public.club_request_credits(1000, 'Cash', '');
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  v_failed := false; BEGIN PERFORM public.superadmin_decline_credits(v_req.id, ''); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'declining needs a reason';
  v_req := public.superadmin_decline_credits(v_req.id, 'No payment received');
  ASSERT v_req.status = 'declined' AND (SELECT credit_balance FROM public.clubs WHERE id = v_club) = 5003, 'declined: no credits';
  ASSERT public.superadmin_adjust_credits(v_club, -3, 'Correction') = 5000, 'the Super Admin removes credits with a reason';
  v_failed := false; BEGIN PERFORM public.superadmin_adjust_credits(v_club, -99999, 'Too much'); EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE 'Not enough credits%'; END;
  ASSERT v_failed, 'the balance never goes below 0';
  -- With credits again, the bird can be entered.
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_race, p.member_id, p.id, 1000, '9874' FROM public.pigeons p WHERE p.ring_number = 'PH-B2';
  ASSERT (SELECT credit_balance FROM public.clubs WHERE id = v_club) = 4995, 'with credits the entry is saved and uses 5';
  -- The club admin sees their club's history only.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.credit_ledger WHERE club_id <> v_club) = 0 AND (SELECT count(*) FROM public.credit_ledger) > 0, 'club admin reads only their club''s credit history';
  ASSERT (SELECT count(*) FROM public.credit_purchases) = 2, 'club admin reads their requests';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);

  -- Warnings pop up for the club admin until closed.
  PERFORM public.superadmin_send_warning(v_club, 'Please buy credits.', NULL);
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_status := public.club_account_status();
  ASSERT jsonb_array_length(v_status->'warnings') = 1 AND NOT (v_status->>'is_closed')::boolean, 'club admin sees the warning';
  PERFORM public.club_dismiss_warning((v_status->'warnings'->0->>'id')::bigint);
  ASSERT jsonb_array_length(public.club_account_status()->'warnings') = 0, 'a closed warning does not pop up again';

  -- Closing the club locks out its admin; members keep clocking; reopening unlocks.
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  PERFORM public.superadmin_set_club_closed(v_club, true, 'Unpaid bill');
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  ASSERT public.current_app_role() IS NULL AND NOT public.is_app_admin() AND NOT public.can_manage_club_data(), 'closed: the club admin has no access';
  ASSERT (public.club_account_status()->>'is_closed')::boolean AND public.club_account_status()->>'closed_reason' = 'Unpaid bill', 'closed: the lock screen knows why';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  ASSERT public.current_app_role() = 'member', 'closed: members keep their access';
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  PERFORM public.superadmin_set_club_closed(v_club, false, '');
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  ASSERT public.is_app_admin(), 'reopened: the club admin is back';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Deleting a race: one with pigeons only 6 months after its race day (entries and clockings go too; credits used stay).
DO $$ DECLARE v_admin uuid; v_club bigint; v_race bigint; v_entry bigint; v_failed boolean; r jsonb; BEGIN
  SELECT id INTO v_club FROM public.clubs ORDER BY id LIMIT 1;
  SELECT id INTO v_admin FROM public.app_profiles WHERE username = 'billadmin';
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date)
    VALUES ('Old race', 'Point', 13, 121, v_club, current_date - 10, current_date - 10) RETURNING id INTO v_race;
  INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('9873', 'manual');
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_race, p.member_id, p.id, 1000, '9873' FROM public.pigeons p WHERE p.ring_number = 'PH-B1' RETURNING id INTO v_entry;
  INSERT INTO public.clock_events (race_entry_id, pigeon_ring, received_at_utc, source, verification) VALUES (v_entry, 'PH-B1', now() AT TIME ZONE 'UTC', 'barcode', 'provisional');
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_failed := false; BEGIN PERFORM public.admin_delete_race(v_race); EXCEPTION WHEN invalid_parameter_value THEN v_failed := SQLERRM LIKE '%6 months after%'; END;
  ASSERT v_failed, 'a recent race with pigeons cannot be deleted';
  UPDATE public.races SET open_date = current_date - 200, end_date = current_date - 200 WHERE id = v_race;
  r := public.admin_delete_race(v_race);
  ASSERT (r->>'entries')::int = 1 AND (r->>'clocks')::int = 1, 'deleted with its entry and clocking: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.races WHERE id = v_race) AND NOT EXISTS (SELECT 1 FROM public.race_entries WHERE id = v_entry), 'race and entries gone';
  ASSERT EXISTS (SELECT 1 FROM public.credit_ledger WHERE race_entry_id = v_entry AND kind = 'entry'), 'the credits used stay in the history';
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id) VALUES ('Empty race', 'Point', 13, 121, v_club) RETURNING id INTO v_race;
  ASSERT (public.admin_delete_race(v_race)->>'entries')::int = 0, 'an empty race is deleted';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Races close by themselves after their end date (even with pigeons not clocked).
DO $$ DECLARE v_club bigint; v_old bigint; v_today bigint; BEGIN
  SELECT id INTO v_club FROM public.clubs ORDER BY id LIMIT 1;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('Ended race', 'Point', 13, 121, v_club, current_date - 3, current_date - 2, 'open', (now() AT TIME ZONE 'UTC') - interval '3 days') RETURNING id INTO v_old;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('Ends today', 'Point', 13, 121, v_club, (now() AT TIME ZONE 'Asia/Manila')::date, (now() AT TIME ZONE 'Asia/Manila')::date, 'open', now() AT TIME ZONE 'UTC') RETURNING id INTO v_today;
  ASSERT public.close_ended_races() >= 1, 'an ended race is closed';
  ASSERT (SELECT status FROM public.races WHERE id = v_old) = 'closed', 'closed after its end date';
  ASSERT (SELECT status FROM public.races WHERE id = v_today) = 'open', 'still open on its end date';
  UPDATE public.races SET end_time = ((now() AT TIME ZONE 'Asia/Manila') - interval '1 minute')::time WHERE id = v_today
    AND ((now() AT TIME ZONE 'Asia/Manila') - interval '1 minute')::date = end_date;
  IF FOUND THEN
    PERFORM public.close_ended_races();
    ASSERT (SELECT status FROM public.races WHERE id = v_today) = 'closed', 'closed at its end time';
  END IF;
END $$;

-- Members in several clubs: join request, approval with a Member ID, On / Off.
DO $$ DECLARE v_member uuid; v_adminb uuid; v_clubb bigint; v_clubc bigint; v_adminc uuid; v_raceb bigint; v_req jsonb; v_ids bigint[]; v_failed boolean; v_msg text; BEGIN
  INSERT INTO public.clubs (name) VALUES ('Club B') RETURNING id INTO v_clubb;
  INSERT INTO auth.users (email) VALUES ('adminb@users.mayma.invalid') RETURNING id INTO v_adminb;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_adminb, 'admin', 'adminb', v_clubb, true);
  INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) VALUES ('100', 'B member', 'B loft', 13, 121, v_clubb);
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('B race', 'Point', 13, 121, v_clubb, current_date, current_date + 3, 'open', (now() AT TIME ZONE 'UTC') - interval '1 hour') RETURNING id INTO v_raceb;
  SELECT p.id INTO v_member FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  ASSERT NOT (v_clubb = ANY(public.current_member_club_ids())) AND public.member_id_in_race(v_raceb) IS NULL, 'not a member of Club B yet';
  PERFORM public.member_join_club(v_clubb, 'Sky Loft B', 'Hello');
  ASSERT jsonb_array_length(public.member_my_clubs()->'requests') = 1, 'the request is waiting';
  v_failed := false; BEGIN PERFORM public.member_join_club(v_clubb, 'Sky Loft B'); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'one request per club';
  v_failed := false; BEGIN PERFORM public.admin_join_requests(); EXCEPTION WHEN insufficient_privilege THEN v_failed := true; END;
  ASSERT v_failed, 'members cannot see join requests';
  PERFORM set_config('request.jwt.claim.sub', v_adminb::text, true);
  v_req := public.admin_join_requests();
  ASSERT jsonb_array_length(v_req->'requests') = 1 AND (v_req->>'next_member_no')::int = 101, 'admin sees the request and the next Member ID: ' || v_req::text;
  ASSERT v_req->'requests'->0->'same_name' = '[]'::jsonb AND v_req->'requests'->0->'same_loft_name' = '[]'::jsonb, 'no name or loft name in Club B yet';
  INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id)
    SELECT '99', '  ' || upper(m.full_name) || ' ', 'sky   LOFT b', 13, 121, v_clubb FROM public.members m WHERE m.member_no = '161' AND m.club_id <> v_clubb;
  v_req := public.admin_join_requests();
  ASSERT v_req->'requests'->0->'same_name'->0->>'member_no' = '99' AND v_req->'requests'->0->'same_loft_name'->0->>'member_no' = '99',
    'the name and the loft name already in the club are shown (any case and spacing): ' || v_req::text;
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  ASSERT public.member_join_check(v_clubb, ' SKY loft  B') = '{"same_name": true, "same_loft_name": true}'::jsonb, 'the member is warned before sending';
  ASSERT public.member_join_check(v_clubb, 'Another Loft') = '{"same_name": true, "same_loft_name": false}'::jsonb, 'a new loft name is not flagged';
  v_msg := (public.member_my_clubs()->'requests'->0)::text;
  ASSERT v_msg LIKE '%"same_name": true%' AND v_msg LIKE '%"same_loft_name": true%' AND v_msg NOT LIKE '%member_no%', 'the waiting request warns the member, yes / no only: ' || v_msg;
  v_msg := NULL;
  PERFORM set_config('request.jwt.claim.sub', v_adminb::text, true);
  DELETE FROM public.members WHERE club_id = v_clubb AND member_no = '99';
  SELECT array_agg((r->>'id')::bigint) INTO v_ids FROM jsonb_array_elements(v_req->'requests') r;
  v_failed := false; BEGIN PERFORM public.admin_decide_join_requests(v_ids, true, ARRAY['100']); EXCEPTION WHEN unique_violation THEN v_failed := true; END;
  ASSERT v_failed, 'a used Member ID is refused';
  ASSERT (public.admin_decide_join_requests(v_ids, true, ARRAY['101'])->>'done')::int = 1, 'approved';
  ASSERT EXISTS (SELECT 1 FROM public.members WHERE club_id = v_clubb AND member_no = '101' AND loft_name = 'Sky Loft B'), 'member record made in Club B';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  ASSERT jsonb_array_length(public.member_my_clubs()->'clubs') = 2, 'two clubs in My clubs';
  -- On / Off is automatic: "racing" while the member has a bird in a race of that club that is not closed.
  v_req := (SELECT x FROM jsonb_array_elements(public.member_my_clubs()->'clubs') x WHERE (x->>'club_id')::bigint = v_clubb);
  ASSERT (v_req->>'racing')::boolean = false AND v_req->>'racing_race' IS NULL, 'Club B: no bird entered, not racing: ' || v_req::text;
  ASSERT v_clubb = ANY(public.current_member_club_ids()) AND public.member_id_in_race(v_raceb) IS NOT NULL, 'nothing is hidden: Club B races are open to the member';
  PERFORM public.member_set_club_on(v_clubb, false);
  ASSERT public.member_id_in_race(v_raceb) IS NOT NULL, 'the old switch does nothing';
  BEGIN PERFORM public.submit_member_clock(v_raceb, '000000'); EXCEPTION WHEN others THEN v_msg := SQLERRM; END;
  ASSERT coalesce(v_msg, '') NOT LIKE '%not a member of this race%' AND coalesce(v_msg, '') NOT LIKE '%switched off%', 'clocking passes the club check (' || coalesce(v_msg, 'ok') || ')';
  -- The club enters the member's bird: Club B is racing, and the member is told once.
  INSERT INTO public.push_subscriptions (user_id, endpoint, p256dh, auth) VALUES (v_member, 'https://push.invalid/racing', repeat('p', 60), repeat('a', 20));
  INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('RC-1', 'manual'), ('RC-2', 'manual');
  INSERT INTO public.pigeons (club_id, member_id, ring_number, bird_name, color, loft_name, photo_path, bond_type)
    SELECT v_clubb, m.id, ring, 'Racer', 'Blue', 'Loft', 'x/y.jpg', 'ring' FROM public.members m, unnest(ARRAY['PH-RC-1', 'PH-RC-2']) ring WHERE m.club_id = v_clubb AND m.member_no = '101';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_raceb, p.member_id, p.id, 1000, 'RC-' || right(p.ring_number, 1) FROM public.pigeons p WHERE p.ring_number IN ('PH-RC-1', 'PH-RC-2') AND p.club_id = v_clubb;
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_member AND title = 'Club B entered your bird' AND body = 'B race') = 1, 'the member is told once, for the first bird';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  v_req := (SELECT x FROM jsonb_array_elements(public.member_my_clubs()->'clubs') x WHERE (x->>'club_id')::bigint = v_clubb);
  ASSERT (v_req->>'racing')::boolean AND v_req->>'racing_race' = 'B race' AND (v_req->>'is_on')::boolean, 'Club B racing: ' || v_req::text;
  -- The race closes: not racing any more, but the member still sees the race and the bird.
  UPDATE public.races SET status = 'closed' WHERE id = v_raceb;
  v_req := (SELECT x FROM jsonb_array_elements(public.member_my_clubs()->'clubs') x WHERE (x->>'club_id')::bigint = v_clubb);
  ASSERT NOT (v_req->>'racing')::boolean, 'race closed: Club B not racing: ' || v_req::text;
  EXECUTE 'SET LOCAL ROLE authenticated';
  ASSERT (SELECT count(*) FROM public.race_entries WHERE race_id = v_raceb) = 2, 'past entries still visible after the race closed';
  ASSERT (SELECT count(*) FROM public.members WHERE member_no = '161') = 1, 'own first-club record readable';
  EXECUTE 'RESET ROLE';
  UPDATE public.races SET status = 'open' WHERE id = v_raceb;
  DELETE FROM public.race_entries WHERE race_id = v_raceb AND barcode IN ('RC-1', 'RC-2');
  DELETE FROM public.push_subscriptions WHERE endpoint = 'https://push.invalid/racing';
  -- Season standings: the member can choose Club B.
  ASSERT (public.season_standings(NULL, v_clubb)->>'club_id')::bigint = v_clubb AND jsonb_array_length(public.season_standings(NULL, NULL)->'clubs') = 2, 'standings for either club';
  ASSERT (public.season_standings(NULL, 999999)->>'club_id')::bigint <> 999999, 'not for a club the member is not in';
  -- A different loft: its location goes with the request and onto the new member record.
  INSERT INTO public.clubs (name) VALUES ('Club C') RETURNING id INTO v_clubc;
  v_failed := false; BEGIN PERFORM public.member_join_club(v_clubc, 'Lipa Loft', '', 13.94, NULL); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'latitude without longitude is refused';
  PERFORM public.member_join_club(v_clubc, 'Lipa Loft', '', 13.9411, 121.1631);
  INSERT INTO auth.users (email) VALUES ('adminc@users.mayma.invalid') RETURNING id INTO v_adminc;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_adminc, 'admin', 'adminc', v_clubc, true);
  PERFORM set_config('request.jwt.claim.sub', v_adminc::text, true);
  v_req := public.admin_join_requests();
  ASSERT (v_req->'requests'->0->>'same_loft')::boolean = false AND (v_req->'requests'->0->>'latitude')::numeric = 13.9411, 'admin sees the different loft: ' || v_req::text;
  PERFORM public.admin_decide_join_requests(ARRAY[(v_req->'requests'->0->>'id')::bigint], true, ARRAY['1']);
  ASSERT EXISTS (SELECT 1 FROM public.members WHERE club_id = v_clubc AND latitude = 13.9411 AND longitude = 121.1631), 'new member record at the new loft';
  -- Notifications for clocks in another club reach the member's login.
  ASSERT public._member_link_user((SELECT id FROM public.members WHERE club_id = v_clubb AND member_no = '101')) = v_member, 'second-club record leads to the login';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Sticker clocking without choosing a race: the server finds it from the sticker.
DO $$ DECLARE v_user uuid; v_entry bigint; v_race bigint; v_club bigint; r jsonb; i int; BEGIN
  SELECT e.id, e.race_id INTO v_entry, v_race FROM public.race_entries e WHERE e.barcode = '222';
  SELECT club_id INTO v_club FROM public.races WHERE id = v_race;
  SELECT p.id INTO v_user FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161' AND m.club_id = v_club;
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  UPDATE public.races SET status = 'open', release_at_utc = (now() AT TIME ZONE 'UTC') + interval '1 hour', end_date = current_date + 3 WHERE id = v_race;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  r := public.submit_member_sticker_clock('222');
  ASSERT r->>'status' = 'rejected' AND r->>'message' LIKE '%not been released yet%', 'not released yet: ' || r::text;
  UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') - interval '1 hour' WHERE id = v_race;
  r := public.submit_member_sticker_clock('222');
  ASSERT r->>'status' = 'accepted' AND r->>'club_name' = 'Test club' AND r->>'race' IS NOT NULL, 'clocked in the race found from the sticker: ' || r::text;
  ASSERT (public.submit_member_sticker_clock('222'))->>'status' = 'duplicate', 'second time: the receipt';
  -- Wrong codes: 10, then a 30-minute pause.
  FOR i IN 1 .. 9 LOOP r := public.submit_member_sticker_clock('NOPE' || i); END LOOP;
  ASSERT r->>'status' = 'rejected' AND (r->>'tries_left')::int = 1, '1 try left: ' || r::text;
  r := public.submit_member_sticker_clock('NOPE10');
  ASSERT r->>'message' LIKE '%paused for 30 minutes%', 'paused: ' || r::text;
  ASSERT (public.submit_member_sticker_clock('222'))->>'status' = 'locked', 'even the right code waits while paused';
  -- Sticker log: every code sent, with its result, time, reason, race and ring.
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND status = 'accepted' AND code = '222' AND race_id = v_race AND pigeon_ring IS NOT NULL AND club_id = v_club) = 1, 'log: the clocking';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND status = 'duplicate') >= 1, 'log: already clocked';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND status = 'rejected' AND message LIKE '%not been released yet%' AND race_name IS NOT NULL) = 1, 'log: not released, with the race';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND status = 'rejected' AND code LIKE 'NOPE%' AND race_id IS NULL) = 10, 'log: the 10 wrong codes';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND status = 'locked') = 1, 'log: paused';
  ASSERT (SELECT bool_and(created_at IS NOT NULL AND member_id IS NOT NULL) FROM public.member_sticker_log WHERE user_id = v_user), 'log: time and member on every row';
  DELETE FROM public.member_sticker_attempts;
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Entry lock: an admin edits / deletes entries until the race has a release date and time.
DO $$ DECLARE v_admin uuid := (SELECT id FROM public.app_profiles WHERE username = 'logoadmin'); v_entry bigint; v_race bigint; v_failed boolean; BEGIN
  SELECT e.id, e.race_id INTO v_entry, v_race FROM public.race_entries e JOIN public.races r ON r.id = e.race_id
    WHERE r.club_id = (SELECT club_id FROM public.app_profiles WHERE id = v_admin) AND NOT EXISTS (SELECT 1 FROM public.clock_events c WHERE c.race_entry_id = e.id) ORDER BY e.id LIMIT 1;
  ASSERT v_entry IS NOT NULL, 'an entry to edit';
  UPDATE public.races SET status = 'draft', release_at_utc = NULL WHERE id = v_race;
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  SET LOCAL ROLE authenticated;
  UPDATE public.race_entries SET category = 'Young Bird' WHERE id = v_entry;
  ASSERT FOUND, 'not released: the admin edits the entry';
  RESET ROLE;
  UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') + interval '2 hours' WHERE id = v_race;
  SET LOCAL ROLE authenticated;
  v_failed := false; BEGIN UPDATE public.race_entries SET category = 'Old Bird' WHERE id = v_entry; EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%released%'; END;
  ASSERT v_failed, 'released: editing is refused';
  v_failed := false; BEGIN DELETE FROM public.race_entries WHERE id = v_entry; EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%released%'; END;
  ASSERT v_failed, 'released: deleting is refused';
  RESET ROLE;
  UPDATE public.race_entries SET distance_m = distance_m WHERE id = v_entry;
  ASSERT FOUND, 'the system still updates entries (distance recalculation)';
  ASSERT (SELECT category FROM public.race_entries WHERE id = v_entry) = 'Young Bird', 'the locked edit was not saved';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Bonded birds only, per race: off = any pigeon by ring number; locked once released.
DO $$ DECLARE v_admin uuid := (SELECT id FROM public.app_profiles WHERE username = 'logoadmin'); v_club bigint; v_race bigint; v_member bigint; v_failed boolean; v_id bigint; BEGIN
  SELECT club_id INTO v_club FROM public.app_profiles WHERE id = v_admin;
  SELECT id INTO v_member FROM public.members WHERE club_id = v_club ORDER BY id LIMIT 1;
  INSERT INTO public.races (club_id, name, release_location, release_latitude, release_longitude, status)
    VALUES (v_club, 'Bonding toss', 'Lipa', 13.94, 121.16, 'draft') RETURNING id INTO v_race;
  ASSERT (SELECT requires_bonding FROM public.races WHERE id = v_race), 'bonded birds only by default';
  INSERT INTO public.barcode_stickers (barcode_number, source) VALUES ('BOND-OFF-1', 'manual') ON CONFLICT DO NOTHING;
  v_failed := false; BEGIN INSERT INTO public.race_entries (race_id, member_id, pigeon_ring, barcode, distance_m) VALUES (v_race, v_member, 'PHA-FREE-1', 'BOND-OFF-1', 1000); EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%bonded bird%'; END;
  ASSERT v_failed, 'ticked: an unbonded pigeon is refused';
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  SET LOCAL ROLE authenticated;
  UPDATE public.races SET requires_bonding = false WHERE id = v_race;
  RESET ROLE;
  INSERT INTO public.race_entries (race_id, member_id, pigeon_ring, barcode, distance_m) VALUES (v_race, v_member, ' pha-free-1 ', 'BOND-OFF-1', 1000) RETURNING id INTO v_id;
  ASSERT (SELECT pigeon_ring FROM public.race_entries WHERE id = v_id) = 'PHA-FREE-1', 'unticked: any pigeon by ring number';
  v_failed := false; BEGIN INSERT INTO public.race_entries (race_id, member_id, pigeon_ring, distance_m) VALUES (v_race, v_member, 'PHA-FREE-2', 1000); EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%sticker or NFC tag%'; END;
  ASSERT v_failed, 'unticked: still needs a sticker or NFC tag';
  UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') + interval '1 day' WHERE id = v_race;
  SET LOCAL ROLE authenticated;
  v_failed := false; BEGIN UPDATE public.races SET requires_bonding = true WHERE id = v_race; EXCEPTION WHEN OTHERS THEN v_failed := SQLERRM LIKE '%released%'; END;
  ASSERT v_failed, 'released: the checkbox is locked';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  DELETE FROM public.race_entries WHERE race_id = v_race; DELETE FROM public.races WHERE id = v_race;
END $$;

-- Sticker log: a member reads only their own rows; the club admin reads the club's.
DO $$ DECLARE v_member_user uuid; v_club bigint; v_other uuid; v_admin uuid; n bigint; BEGIN
  SELECT user_id, club_id INTO v_member_user, v_club FROM public.member_sticker_log ORDER BY id LIMIT 1;
  INSERT INTO auth.users (email) VALUES ('log-other@users.mayma.invalid') RETURNING id INTO v_other;
  INSERT INTO public.member_sticker_log (user_id, club_id, code, status) VALUES (v_other, v_club, 'OTHER', 'rejected');
  INSERT INTO auth.users (email) VALUES ('log-admin@users.mayma.invalid') RETURNING id INTO v_admin;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admin, 'admin', 'logadmin', v_club, true);
  PERFORM set_config('request.jwt.claim.sub', v_member_user::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.member_sticker_log WHERE user_id <> v_member_user;
  ASSERT n = 0, 'a member sees only their own sticker log';
  SELECT count(*) INTO n FROM public.member_sticker_log;
  ASSERT n > 0, 'a member sees their sticker log';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.member_sticker_log WHERE code = 'OTHER';
  ASSERT n = 1, 'the club admin sees the club''s sticker log';
  SELECT count(*) INTO n FROM public.member_sticker_log WHERE club_id IS DISTINCT FROM v_club;
  ASSERT n = 0, 'the club admin sees no other club''s log';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- NFC taps are logged like sticker codes; a refused tap is answered, not an error.
DO $$ DECLARE v_user uuid; v_entry bigint; v_race bigint; v_club bigint; r jsonb; BEGIN
  SELECT e.id, e.race_id INTO v_entry, v_race FROM public.race_entries e WHERE e.barcode = '222';
  SELECT club_id INTO v_club FROM public.races WHERE id = v_race;
  SELECT p.id INTO v_user FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161' AND m.club_id = v_club;
  INSERT INTO public.nfc_tags (tag_uid, source) VALUES ('04A2B3C4', 'manual') ON CONFLICT DO NOTHING;
  UPDATE public.race_entries SET nfc_tag = '04A2B3C4', nfc_expires_at = NULL WHERE id = v_entry;
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  UPDATE public.races SET status = 'open', release_at_utc = (now() AT TIME ZONE 'UTC') + interval '1 hour' WHERE id = v_race;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  r := public.submit_member_nfc_clock('04:a2:b3:c4');
  ASSERT r->>'status' = 'rejected' AND r->>'message' LIKE '%not been released yet%' AND (r->>'race_id')::bigint = v_race, 'NFC: not released, answered: ' || r::text;
  r := public.submit_member_nfc_clock('DEADBEEF');
  ASSERT r->>'status' = 'rejected' AND r->>'message' LIKE '%not on any of your pigeons%', 'NFC: unknown tag, answered: ' || r::text;
  r := public.submit_member_nfc_clock('12');
  ASSERT r->>'status' = 'rejected', 'NFC: not a tag ID, answered: ' || r::text;
  UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') - interval '1 hour' WHERE id = v_race;
  r := public.submit_member_nfc_clock('04A2B3C4');
  ASSERT r->>'status' = 'accepted' AND r->>'race' IS NOT NULL AND r->>'pigeon_ring' IS NOT NULL, 'NFC: clocked: ' || r::text;
  ASSERT (public.submit_member_nfc_clock('04A2B3C4'))->>'status' = 'duplicate', 'NFC: second tap, the receipt';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND method = 'nfc') = 5, 'NFC: every tap logged';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND method = 'nfc' AND status = 'accepted' AND code = '04A2B3C4' AND race_id = v_race AND club_id = v_club AND pigeon_ring IS NOT NULL) = 1, 'NFC: the clocking with tag, race, ring and club';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND method = 'nfc' AND status = 'rejected' AND code = 'DEADBEEF') = 1, 'NFC: a refused tap with its tag ID';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND method = 'sticker') > 0, 'sticker rows keep method sticker';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  UPDATE public.race_entries SET nfc_tag = NULL WHERE id = v_entry;
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Payment details: the Super Admin writes them; club admins read the active ones; members nothing.
DO $$ DECLARE v_super uuid := (SELECT id FROM public.app_profiles WHERE username = 'billsuper'); v_admin uuid := (SELECT id FROM public.app_profiles WHERE username = 'billadmin');
  v_member uuid := (SELECT id FROM public.app_profiles WHERE role = 'member' AND is_active LIMIT 1); v_failed boolean; n int; BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  SET LOCAL ROLE authenticated;
  INSERT INTO public.payment_methods (label, account_name, account_number, qr_path) VALUES ('GCash', 'AvilonX', '0917 000 0000', 'gcash.png');
  INSERT INTO public.payment_methods (label, account_name, account_number, is_active) VALUES ('Old bank', 'AvilonX', '123', false);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.payment_methods;
  ASSERT n = 1, 'club admin sees the active payment details only: ' || n;
  v_failed := false; BEGIN INSERT INTO public.payment_methods (label) VALUES ('Mine'); EXCEPTION WHEN OTHERS THEN v_failed := true; END;
  ASSERT v_failed, 'club admin cannot add payment details';
  UPDATE public.payment_methods SET account_number = '999';
  RESET ROLE;
  ASSERT (SELECT account_number FROM public.payment_methods WHERE label = 'GCash') = '0917 000 0000', 'club admin cannot change payment details';
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.payment_methods;
  RESET ROLE;
  ASSERT n = 0, 'members see no payment details';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Credit notifications: the Super Admin when a club asks for credits; the club admin when approved or declined.
DO $$ DECLARE v_super uuid := (SELECT id FROM public.app_profiles WHERE username = 'billsuper'); v_admin uuid := (SELECT id FROM public.app_profiles WHERE username = 'billadmin'); v_req public.credit_purchases; BEGIN
  INSERT INTO public.push_subscriptions (user_id, endpoint, p256dh, auth) VALUES
    (v_super, 'https://push.test/super', repeat('a', 60), repeat('b', 20)), (v_admin, 'https://push.test/admin', repeat('a', 60), repeat('b', 20));
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_req := public.club_request_credits(2500, 'GCash', 'GC-NOTIFY');
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_super AND title LIKE '%bought 2,500 credits' AND title NOT LIKE '💳%' AND tag LIKE 'credit-request-%' AND body LIKE '%GC-NOTIFY%' AND url = 'pages/superadmin/billing/index.html') = 1, 'the Super Admin is notified of the request';
  ASSERT NOT EXISTS (SELECT 1 FROM public.push_outbox WHERE user_id = v_admin AND tag LIKE 'credit-%' || v_req.id), 'the club admin is not notified of their own request';
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  PERFORM public.superadmin_approve_credits(v_req.id);
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_admin AND title = '2,500 credits added' AND tag LIKE 'credit-ok-%' AND url = 'pages/admin/billing/index.html') = 1, 'the club admin is notified when approved';
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_req := public.club_request_credits(300, 'Cash', '');
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  PERFORM public.superadmin_decline_credits(v_req.id, 'Not received');
  ASSERT (SELECT count(*) FROM public.push_outbox WHERE user_id = v_admin AND title = 'Credit request declined' AND tag LIKE 'credit-no-%' AND body LIKE '%Not received%') = 1, 'the club admin is notified when declined';
  DELETE FROM public.push_subscriptions WHERE endpoint LIKE 'https://push.test/%';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- Telegram clocking: a connected chat sends the scratch code; same rules as the website; the club can turn it off.
DO $$ DECLARE v_user uuid; v_member bigint; v_entry bigint; v_race bigint; v_club bigint; r jsonb; BEGIN
  SELECT e.id, e.race_id INTO v_entry, v_race FROM public.race_entries e WHERE e.barcode = '222';
  SELECT club_id INTO v_club FROM public.races WHERE id = v_race;
  SELECT p.id, p.member_id INTO v_user, v_member FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161' AND m.club_id = v_club;
  -- Every member can connect Telegram now (not only loft reader owners).
  INSERT INTO public.telegram_settings (id, bot_username, function_url, secret) VALUES (1, 'AvilonXBot', 'https://x.test/fn', 's') ON CONFLICT (id) DO UPDATE SET bot_username = 'AvilonXBot', function_url = 'https://x.test/fn';
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  ASSERT (public.member_telegram_status()->>'eligible')::boolean, 'every member can connect Telegram';
  r := public.member_telegram_link();
  ASSERT r->>'url' LIKE 'https://t.me/AvilonXBot?start=%', 'connect link: ' || r::text;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT (public.telegram_link_by_code(split_part(r->>'url', '=', 2), 777001))->>'ok' = 'true', 'the chat is connected';
  ASSERT public.telegram_sticker_clock(777999, '222')->>'status' = 'not_linked', 'an unknown chat cannot clock';
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  DELETE FROM public.member_sticker_attempts;
  UPDATE public.races SET status = 'open', release_at_utc = (now() AT TIME ZONE 'UTC') - interval '1 hour', end_date = current_date + 3 WHERE id = v_race;
  -- The club turned chat clocking off: refused, nothing clocked.
  UPDATE public.clubs SET chat_clocking = false WHERE id = v_club;
  r := public.telegram_sticker_clock(777001, '222', now() - interval '2 seconds');
  ASSERT r->>'status' = 'rejected' AND r->>'message' LIKE '%does not allow clocking by chat%', 'club off: refused: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.clock_events WHERE race_entry_id = v_entry), 'club off: not clocked';
  UPDATE public.clubs SET chat_clocking = true WHERE id = v_club;
  r := public.telegram_sticker_clock(777001, '222', now() - interval '2 seconds');
  ASSERT r->>'status' = 'accepted' AND r->>'race' IS NOT NULL AND r->>'member' IS NOT NULL, 'clocked from Telegram: ' || r::text;
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND method = 'telegram' AND status = 'accepted' AND code = '222' AND sent_at IS NOT NULL) = 1, 'in the clock log as Telegram, with the sent time';
  ASSERT public.telegram_sticker_clock(777001, '222')->>'status' = 'duplicate', 'second time: the receipt';
  ASSERT public.telegram_sticker_clock(777001, 'WRONG1')->>'message' LIKE '%tries left%', 'a wrong code counts like on the website';
  ASSERT current_setting('avilonx.clock_channel', true) IS DISTINCT FROM 'nothing', 'settings stay inside the call';
  -- Website clocking is still logged as Sticker.
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE method = 'sticker') > 0, 'website codes stay Sticker';
  DELETE FROM public.member_sticker_attempts;
  DELETE FROM public.clock_events WHERE race_entry_id = v_entry;
  UPDATE public.members SET telegram_chat_id = NULL WHERE id = v_member;
END $$;

-- Member ID given automatically when left blank: the club's highest number plus one, same width.
DO $$ DECLARE v_club bigint; v_no text; v_no2 text; BEGIN
  INSERT INTO public.clubs (name) VALUES ('Auto ID club') RETURNING id INTO v_club;
  INSERT INTO public.members (club_id, member_no, full_name, loft_name, latitude, longitude) VALUES (v_club, NULL, 'First', 'L', 13, 121) RETURNING member_no INTO v_no;
  ASSERT v_no = '001', 'first member of a club: 001, got ' || v_no;
  INSERT INTO public.members (club_id, member_no, full_name, loft_name, latitude, longitude) VALUES (v_club, '020', 'Typed', 'L', 13, 121);
  INSERT INTO public.members (club_id, member_no, full_name, loft_name, latitude, longitude) VALUES (v_club, '  ', 'Blank', 'L', 13, 121) RETURNING member_no INTO v_no;
  ASSERT v_no = '021', 'next after 020: 021, got ' || v_no;
  INSERT INTO public.members (club_id, member_no, full_name, loft_name, latitude, longitude) VALUES (v_club, 'M-9', 'Letters', 'L', 13, 121);
  INSERT INTO public.members (club_id, member_no, full_name, loft_name, latitude, longitude) VALUES (v_club, '', 'Empty', 'L', 13, 121) RETURNING member_no INTO v_no2;
  ASSERT v_no2 = '022', 'IDs with letters are skipped: 022, got ' || v_no2;
  UPDATE public.members SET member_no = NULL WHERE club_id = v_club AND full_name = 'Typed' RETURNING member_no INTO v_no;
  ASSERT v_no = '020', 'clearing the ID when editing keeps it';
  ASSERT (SELECT member_no FROM public.members WHERE club_id = v_club AND full_name = 'Letters') = 'M-9', 'a typed ID is kept';
  DELETE FROM public.members WHERE club_id = v_club; DELETE FROM public.credit_ledger WHERE club_id = v_club; DELETE FROM public.clubs WHERE id = v_club;
END $$;

-- Public Clock history: refused clock-ins for a club and date, without the tries counter; anyone can read.
DO $$ DECLARE v_club bigint; v_member bigint; v_user uuid; n int; r record; BEGIN
  SELECT m.club_id, m.id INTO v_club, v_member FROM public.members m WHERE m.member_no = '161' LIMIT 1;
  INSERT INTO auth.users (email) VALUES ('refused-log@users.mayma.invalid') RETURNING id INTO v_user;
  INSERT INTO public.member_sticker_log (user_id, member_id, club_id, method, code, status, message, created_at) VALUES
    (v_user, v_member, v_club, 'sticker', '1234', 'rejected', 'This code does not match a sticker registered to you in any race. 9 tries left.', now()),
    (v_user, v_member, v_club, 'sticker', 'OK1', 'accepted', 'Clocked.', now()),
    (v_user, v_member, v_club, 'sticker', 'OLD', 'rejected', 'Old.', now() - interval '3 days');
  SET LOCAL ROLE anon;
  SELECT count(*) INTO n FROM public.public_refused_clocks(v_club, (now() AT TIME ZONE 'Asia/Manila')::date);
  SELECT * INTO r FROM public.public_refused_clocks(v_club, (now() AT TIME ZONE 'Asia/Manila')::date) WHERE code = '1234';
  RESET ROLE;
  ASSERT n >= 1 AND r.code = '1234' AND r.reason = 'This code does not match a sticker registered to you in any race.' AND r.loft_name IS NOT NULL AND r.attempt_at IS NOT NULL, 'refused code with its time, loft and reason: ' || coalesce(r.reason, 'none');
  ASSERT NOT EXISTS (SELECT 1 FROM public.public_refused_clocks(v_club, (now() AT TIME ZONE 'Asia/Manila')::date) WHERE code IN ('OK1', 'OLD')), 'only refused codes of that day';
  DELETE FROM public.member_sticker_log WHERE user_id = v_user;
END $$;

-- One price per bird for all clubs (Super Admin only).
DO $$ DECLARE v_super uuid := (SELECT id FROM public.app_profiles WHERE username = 'billsuper'); v_admin uuid := (SELECT id FROM public.app_profiles WHERE username = 'billadmin'); v_failed boolean; BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_failed := false; BEGIN PERFORM public.superadmin_set_bird_price_all(1); EXCEPTION WHEN insufficient_privilege THEN v_failed := true; END;
  ASSERT v_failed, 'a club admin cannot set the price for all clubs';
  PERFORM set_config('request.jwt.claim.sub', v_super::text, true);
  v_failed := false; BEGIN PERFORM public.superadmin_set_bird_price_all(-1); EXCEPTION WHEN invalid_parameter_value THEN v_failed := true; END;
  ASSERT v_failed, 'a negative price is refused';
  PERFORM public.superadmin_set_bird_price_all(7.5);
  ASSERT NOT EXISTS (SELECT 1 FROM public.clubs WHERE bird_price <> 7.5), 'every club now has 7.50 per bird';
  PERFORM public.superadmin_set_bird_price_all(5);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

-- One sticker, many clubs: one scan clocks every club's race at the same time.
DO $$ DECLARE v_user uuid; v_clubA bigint; v_clubB bigint; v_memA bigint; v_memB bigint; v_raceA bigint; v_raceB bigint; v_raceA2 bigint;
  v_eA bigint; v_eB bigint; v_eA2 bigint; r jsonb; v_failed boolean; v_msg text; BEGIN
  SELECT m.id, m.club_id, p.id INTO v_memA, v_clubA, v_user FROM public.members m JOIN public.app_profiles p ON p.member_id = m.id WHERE m.member_no = '161' LIMIT 1;
  SELECT id INTO v_clubB FROM public.clubs WHERE name = 'Club B';
  SELECT member_id INTO v_memB FROM public.member_links WHERE user_id = v_user AND club_id = v_clubB;
  ASSERT v_memB IS NOT NULL, 'the member has a Club B record';
  INSERT INTO public.barcode_stickers (barcode_number, scratch_code, source) VALUES ('MC-1', 'SCR-MC1', 'manual'), ('MC-2', 'SCR-MC2', 'manual');
  INSERT INTO public.pigeons (club_id, member_id, ring_number, bird_name, color, loft_name, photo_path, bond_type)
    VALUES (v_clubA, v_memA, 'PH-MC-A', 'Many', 'Blue', 'Loft', 'x/y.jpg', 'ring'), (v_clubB, v_memB, 'PH-MC-A', 'Many', 'Blue', 'Loft', 'x/y.jpg', 'ring');
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('A Sunday', 'Point', 13, 121, v_clubA, current_date, current_date + 3, 'open', (now() AT TIME ZONE 'UTC') - interval '2 hours') RETURNING id INTO v_raceA;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('B Sunday', 'Point', 13, 121, v_clubB, current_date, current_date + 3, 'open', (now() AT TIME ZONE 'UTC') + interval '1 hour') RETURNING id INTO v_raceB;
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('A Monday', 'Point', 13, 121, v_clubA, current_date, current_date + 3, 'open', (now() AT TIME ZONE 'UTC') - interval '1 hour') RETURNING id INTO v_raceA2;
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_raceA, v_memA, p.id, 120000, 'MC-1' FROM public.pigeons p WHERE p.ring_number = 'PH-MC-A' AND p.club_id = v_clubA RETURNING id INTO v_eA;
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_raceB, v_memB, p.id, 110000, 'MC-1' FROM public.pigeons p WHERE p.ring_number = 'PH-MC-A' AND p.club_id = v_clubB RETURNING id INTO v_eB;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  -- Club B not released yet: Club A is clocked, Club B says why.
  r := public.submit_member_sticker_clock('SCR-MC1');
  ASSERT r->>'status' = 'accepted' AND jsonb_array_length(r->'results') = 2, 'two results: ' || r::text;
  ASSERT r->'results'->0->>'status' = 'accepted' AND r->'results'->0->>'club_name' = (SELECT name FROM public.clubs WHERE id = v_clubA), 'Club A first, accepted: ' || r::text;
  ASSERT r->'results'->1->>'status' = 'rejected' AND r->'results'->1->>'message' LIKE '%not been released yet%', 'Club B not released: ' || r::text;
  -- Club B released: the next scan clocks Club B and shows Club A as already clocked.
  DELETE FROM public.clock_events WHERE race_entry_id = v_eA;
  UPDATE public.races SET release_at_utc = (now() AT TIME ZONE 'UTC') - interval '3 hours' WHERE id = v_raceB;
  r := public.submit_member_sticker_clock('SCR-MC1');
  ASSERT (SELECT count(*) FROM public.clock_events WHERE race_entry_id IN (v_eA, v_eB)) = 2, 'both clubs clocked';
  ASSERT (SELECT count(DISTINCT received_at_utc) FROM public.clock_events WHERE race_entry_id IN (v_eA, v_eB)) = 1, 'the same arrival time in both clubs';
  ASSERT (SELECT bool_and(x->>'status' = 'accepted' AND x->>'speed_m_per_min' IS NOT NULL AND x->>'receipt_id' IS NOT NULL) FROM jsonb_array_elements(r->'results') x), 'each club its own receipt and speed: ' || r::text;
  ASSERT (SELECT count(DISTINCT x->>'speed_m_per_min') FROM jsonb_array_elements(r->'results') x) = 2, 'each club its own speed (own release and distance)';
  ASSERT (SELECT count(*) FROM public.member_sticker_log WHERE user_id = v_user AND code = 'SCR-MC1' AND status = 'accepted' AND club_id IN (v_clubA, v_clubB) AND created_at > now() - interval '1 minute') = 3, 'one log line per club and scan';
  ASSERT (SELECT count(DISTINCT club_id) FROM public.member_sticker_log WHERE user_id = v_user AND code = 'SCR-MC1') = 2, 'each club its own log line';
  r := public.submit_member_sticker_clock('SCR-MC1');
  ASSERT r->>'status' = 'duplicate' AND (SELECT bool_and(x->>'status' = 'duplicate') FROM jsonb_array_elements(r->'results') x), 'third scan: both already clocked: ' || r::text;
  -- Two races of the same club with the same sticker... cannot happen after clocking (task 2); a second sticker in two races of club A:
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_raceA2, v_memA, p.id, 120000, 'MC-2' FROM public.pigeons p WHERE p.ring_number = 'PH-MC-A' AND p.club_id = v_clubA RETURNING id INTO v_eA2;
  r := public.submit_member_sticker_clock('SCR-MC2');
  ASSERT r->>'status' = 'accepted' AND jsonb_array_length(r->'results') = 1 AND r->>'race' = 'A Monday', 'a single race: same answer as before: ' || r::text;
  -- A wrong code counts one try, with no results list.
  DELETE FROM public.member_sticker_attempts;
  r := public.submit_member_sticker_clock('NOPE-MC');
  ASSERT r->>'status' = 'rejected' AND (r->>'tries_left')::int = 9 AND r->'results' IS NULL, 'wrong code: one try: ' || r::text;
  DELETE FROM public.member_sticker_attempts;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  -- A clocked sticker cannot be entered in a new race (any club), by insert or by changing an entry's sticker.
  INSERT INTO public.barcode_stickers (barcode_number, scratch_code, source) VALUES ('MC-3', 'SCR-MC3', 'manual');
  INSERT INTO public.races (name, release_location, release_latitude, release_longitude, club_id, open_date, end_date, status, release_at_utc)
    VALUES ('A Tuesday', 'Point', 13, 121, v_clubA, current_date, current_date + 3, 'open', (now() AT TIME ZONE 'UTC') + interval '1 day') RETURNING id INTO v_raceA2;
  v_msg := NULL;
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
      SELECT v_raceA2, v_memA, p.id, 120000, 'MC-1' FROM public.pigeons p WHERE p.ring_number = 'PH-MC-A' AND p.club_id = v_clubA;
  EXCEPTION WHEN check_violation THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'Sticker MC-1 was already clocked on % in A Sunday (%). Use a new sticker.', 'a clocked sticker is refused: ' || coalesce(v_msg, 'accepted');
  INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
    SELECT v_raceA2, v_memA, p.id, 120000, 'MC-3' FROM public.pigeons p WHERE p.ring_number = 'PH-MC-A' AND p.club_id = v_clubA RETURNING id INTO v_eA2;
  v_msg := NULL;
  BEGIN UPDATE public.race_entries SET barcode = 'MC-1' WHERE id = v_eA2; EXCEPTION WHEN check_violation THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%already clocked%Use a new sticker.', 'changing an entry to a clocked sticker is refused: ' || coalesce(v_msg, 'accepted');
  v_msg := NULL;
  BEGIN
    INSERT INTO public.race_entries (race_id, member_id, pigeon_id, distance_m, barcode)
      SELECT r.id, v_memB, p.id, 110000, 'MC-1' FROM public.races r, public.pigeons p WHERE r.name = 'B race' AND p.ring_number = 'PH-MC-A' AND p.club_id = v_clubB;
  EXCEPTION WHEN check_violation THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%already clocked%in another club%', 'another club is told without the other club''s name: ' || coalesce(v_msg, 'accepted');
END $$;

-- Join approval can merge the login into the club's existing record for that member.
DO $$ DECLARE v_member uuid; v_name text; v_clubd bigint; v_admind uuid; v_other uuid; v_rec bigint; v_taken bigint; v_req jsonb; v_id bigint; v_msg text; v_count int; BEGIN
  SELECT p.id, m.full_name INTO v_member, v_name FROM public.app_profiles p JOIN public.members m ON m.id = p.member_id WHERE m.member_no = '161' LIMIT 1;
  INSERT INTO public.clubs (name) VALUES ('Club D') RETURNING id INTO v_clubd;
  INSERT INTO auth.users (email) VALUES ('admind@users.mayma.invalid') RETURNING id INTO v_admind;
  INSERT INTO public.app_profiles (id, role, username, club_id, is_active) VALUES (v_admind, 'admin', 'admind', v_clubd, true);
  INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) VALUES ('7', v_name, 'Old Loft', 14.1, 121.2, v_clubd) RETURNING id INTO v_rec;
  INSERT INTO public.members (member_no, full_name, loft_name, latitude, longitude, club_id) VALUES ('8', v_name, 'Other Loft', 14.2, 121.3, v_clubd) RETURNING id INTO v_taken;
  INSERT INTO auth.users (email) VALUES ('other8@users.mayma.invalid') RETURNING id INTO v_other;
  INSERT INTO public.app_profiles (id, role, username, club_id, member_id, is_active) VALUES (v_other, 'member', 'other8', v_clubd, v_taken, true);
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  PERFORM public.member_join_club(v_clubd, 'Hill Loft', '');
  PERFORM set_config('request.jwt.claim.sub', v_admind::text, true);
  v_req := public.admin_join_requests()->'requests'->0;
  v_id := (v_req->>'id')::bigint;
  ASSERT jsonb_array_length(v_req->'same_name') = 2
    AND (SELECT x->>'has_account' FROM jsonb_array_elements(v_req->'same_name') x WHERE (x->>'member_id')::bigint = v_rec) = 'false'
    AND (SELECT x->>'has_account' FROM jsonb_array_elements(v_req->'same_name') x WHERE (x->>'member_id')::bigint = v_taken) = 'true', 'matches show the record id and whether it has an account: ' || v_req::text;
  -- A record with its own account cannot be merged.
  BEGIN PERFORM public.admin_decide_join_requests(ARRAY[v_id], true, ARRAY[NULL::text], ARRAY[v_taken]); EXCEPTION WHEN others THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%(ID 8) already has an AvilonX account. Choose Create a new member.', 'record with an account refused: ' || coalesce(v_msg, 'merged');
  -- A record of another club cannot be merged.
  v_msg := NULL;
  BEGIN PERFORM public.admin_decide_join_requests(ARRAY[v_id], true, ARRAY[NULL::text], ARRAY[(SELECT id FROM public.members WHERE member_no = '161' LIMIT 1)]); EXCEPTION WHEN others THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NOT NULL, 'a record of another club is refused';
  -- Merge: the login joins record 7; ID, loft and location stay; no new record.
  SELECT count(*) INTO v_count FROM public.members WHERE club_id = v_clubd;
  ASSERT (public.admin_decide_join_requests(ARRAY[v_id], true, ARRAY[NULL::text], ARRAY[v_rec])->>'done')::int = 1, 'merged';
  ASSERT (SELECT count(*) FROM public.members WHERE club_id = v_clubd) = v_count, 'no second record';
  ASSERT EXISTS (SELECT 1 FROM public.member_links WHERE user_id = v_member AND club_id = v_clubd AND member_id = v_rec), 'login linked to record 7';
  ASSERT (SELECT member_no || '|' || loft_name || '|' || latitude FROM public.members WHERE id = v_rec) = '7|Old Loft|14.1000000', 'record keeps its ID, loft and location';
  ASSERT (SELECT member_id FROM public.club_join_requests WHERE id = v_id) = v_rec AND (SELECT status FROM public.club_join_requests WHERE id = v_id) = 'approved', 'request approved with record 7';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

SELECT 'All database checks passed.' AS result;
