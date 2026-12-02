-- AvilonX Clocking: refused clock-ins on the public results' Clock history.
--
-- Public results → Clock history lists who clocked in, in order. It also shows
-- the clock-ins that were NOT accepted (a sticker code or NFC tag sent from
-- Clocking, the app or Telegram): the time, the loft, the code or tag and why
-- (for example "does not match a sticker registered to you"). Taken from the
-- clock log (sticker-log.sql) for the club and the Philippine date chosen.
--
-- Run after sticker-log.sql, nfc-log.sql and chat-clock.sql. Safe to run again.

CREATE OR REPLACE FUNCTION public.public_refused_clocks(p_club_id bigint, p_race_date date)
RETURNS TABLE (attempt_at timestamptz, loft_name text, method text, code text, reason text, race_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT l.created_at, coalesce(m.loft_name, m.full_name, 'Member')::text, l.method, l.code,
    -- The reason without the tries counter ("… 9 tries left.").
    regexp_replace(coalesce(l.message, ''), '\s*\d+ tries left\.?$', '')::text,
    l.race_name
  FROM public.member_sticker_log AS l
  LEFT JOIN public.members AS m ON m.id = l.member_id
  WHERE l.club_id = p_club_id AND l.status IN ('rejected', 'locked')
    AND (l.created_at AT TIME ZONE 'Asia/Manila')::date = p_race_date
  ORDER BY l.created_at
  LIMIT 500;
$$;
REVOKE ALL ON FUNCTION public.public_refused_clocks(bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_refused_clocks(bigint, date) TO anon, authenticated;
COMMENT ON FUNCTION public.public_refused_clocks(bigint, date) IS
  'Public results → Clock history: clock-ins not accepted for a club and Philippine date (time, loft, code or tag, reason, race).';

NOTIFY pgrst, 'reload schema';
