-- AvilonX Clocking: clock a pigeon by Telegram.
--
-- Every member can connect their Telegram (Settings → Telegram). After that
-- they clock by sending the sticker's scratch code to the AvilonX bot. The bot
-- answers right away: clocked (with arrival time, flying time and speed),
-- already clocked, or why not. Same rules as the website: the race is found
-- from the sticker, the arrival time is when AvilonX receives the message, 10
-- wrong codes pause clocking for 30 minutes. Each code is in the Clock log as
-- "Telegram", with the time Telegram says it was sent.
-- A club can turn chat clocking off (Club settings → Clocking by chat).
-- Results messages on Telegram stay for loft reader owners (telegram.sql).
--
-- Run after telegram.sql, sticker-auto-race.sql, sticker-log.sql and
-- nfc-log.sql. Safe to run again.

-- 1. The club switch -------------------------------------------------------------------------------
ALTER TABLE public.clubs ADD COLUMN IF NOT EXISTS chat_clocking boolean NOT NULL DEFAULT true;
CREATE OR REPLACE FUNCTION public.admin_set_chat_clocking(p_on boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_club bigint := public.current_club_id();
BEGIN
  IF NOT public.is_app_admin() OR v_club IS NULL THEN RAISE EXCEPTION 'Only the club administrator can change the club settings.' USING ERRCODE = '42501'; END IF;
  UPDATE public.clubs SET chat_clocking = coalesce(p_on, true) WHERE id = v_club;
  RETURN jsonb_build_object('chat_clocking', coalesce(p_on, true));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_set_chat_clocking(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_chat_clocking(boolean) TO authenticated;

-- 2. The clock log: which way, and when the chat app says it was sent -----------------------------
ALTER TABLE public.member_sticker_log ADD COLUMN IF NOT EXISTS sent_at timestamptz;
ALTER TABLE public.member_sticker_log DROP CONSTRAINT IF EXISTS member_sticker_log_method_valid;
ALTER TABLE public.member_sticker_log ADD CONSTRAINT member_sticker_log_method_valid CHECK (method IN ('sticker', 'nfc', 'telegram', 'messenger'));

-- Sticker clocking (website, app, chat): the clocking, then one log row.
CREATE OR REPLACE FUNCTION public.submit_member_sticker_clock(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_result jsonb := public._member_sticker_clock_core(p_code);
  v_race public.races%ROWTYPE;
  v_channel text := coalesce(nullif(current_setting('avilonx.clock_channel', true), ''), 'sticker');
BEGIN
  BEGIN
    IF (v_result ->> 'race_id') IS NOT NULL THEN
      SELECT * INTO v_race FROM public.races WHERE id = (v_result ->> 'race_id')::bigint;
    END IF;
    INSERT INTO public.member_sticker_log (user_id, member_id, club_id, method, code, status, message, race_id, race_name, pigeon_ring, sent_at)
    VALUES ((SELECT auth.uid()), public.current_member_id(), COALESCE(v_race.club_id, public.current_club_id()), v_channel,
            left(btrim(p_code), 120), v_result ->> 'status', v_result ->> 'message',
            v_race.id, COALESCE(v_result ->> 'race', v_race.name), v_result ->> 'pigeon_ring',
            nullif(current_setting('avilonx.sent_at', true), '')::timestamptz);
    DELETE FROM public.member_sticker_log WHERE user_id = (SELECT auth.uid()) AND created_at < now() - interval '90 days';
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'Clock log not written: %', SQLERRM;
  END;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_member_sticker_clock(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_member_sticker_clock(text) TO authenticated;

-- 3. Telegram for every member ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.member_telegram_status()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_member bigint := public.current_member_id(); m public.members%ROWTYPE;
BEGIN
  IF v_member IS NULL THEN RETURN jsonb_build_object('eligible', false); END IF;
  SELECT * INTO m FROM public.members WHERE id = v_member;
  RETURN jsonb_build_object('eligible', true, 'reader_owner', public._member_owns_reader(v_member),
    'linked', m.telegram_chat_id IS NOT NULL, 'linked_at', m.telegram_linked_at,
    'bot_username', (SELECT bot_username FROM public.telegram_settings WHERE id = 1),
    'ready', EXISTS (SELECT 1 FROM public.telegram_settings WHERE id = 1 AND bot_username <> '' AND function_url <> ''));
END;
$$;

CREATE OR REPLACE FUNCTION public.member_telegram_link()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_member bigint := public.current_member_id(); v_bot text; v_code text := encode(extensions.gen_random_bytes(12), 'hex');
BEGIN
  IF v_member IS NULL THEN RAISE EXCEPTION 'Member account required.' USING ERRCODE = '42501'; END IF;
  SELECT bot_username INTO v_bot FROM public.telegram_settings WHERE id = 1 AND bot_username <> '' AND function_url <> '';
  IF v_bot IS NULL THEN RAISE EXCEPTION 'Telegram is not set up yet. Ask the AvilonX Super Admin.' USING ERRCODE = '22023'; END IF;
  UPDATE public.members SET telegram_link_code = v_code, telegram_link_expires_at = now() + interval '30 minutes' WHERE id = v_member;
  RETURN jsonb_build_object('url', 'https://t.me/' || v_bot || '?start=' || v_code, 'bot_username', v_bot);
END;
$$;

-- 4. Clocking from a Telegram chat (the Edge Function, service role only) --------------------------
-- The member connected to this chat sends a scratch code: clocked as if they
-- typed it on Clocking → Sticker, logged as "telegram".
CREATE OR REPLACE FUNCTION public.telegram_sticker_clock(p_chat_id bigint, p_code text, p_sent_at timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid; v_name text; v_result jsonb;
BEGIN
  SELECT p.id, m.full_name INTO v_user, v_name
  FROM public.members AS m JOIN public.app_profiles AS p ON p.member_id = m.id AND p.role = 'member' AND p.is_active
  WHERE m.telegram_chat_id = p_chat_id ORDER BY p.created_at NULLS LAST LIMIT 1;
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'not_linked'); END IF;
  -- Act as that member for this one clocking (this transaction only).
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  PERFORM set_config('avilonx.clock_channel', 'telegram', true);
  PERFORM set_config('avilonx.sent_at', coalesce(p_sent_at::text, ''), true);
  BEGIN
    v_result := public.submit_member_sticker_clock(p_code);
  EXCEPTION WHEN OTHERS THEN
    v_result := jsonb_build_object('status', 'rejected', 'message', SQLERRM);
  END;
  RETURN v_result || jsonb_build_object('member', v_name);
END;
$$;
REVOKE ALL ON FUNCTION public.telegram_sticker_clock(bigint, text, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.telegram_sticker_clock(bigint, text, timestamptz) TO service_role;

NOTIFY pgrst, 'reload schema';
