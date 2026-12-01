-- AvilonX Clocking: the release point's sector on the public results.
--
-- Race headers on Results and the public results show the coordinates as
-- "North · N 13°02'23.67  E 121°28'41.62": the race point's sector (North /
-- South), then the latitude and longitude in degrees, minutes and seconds.
-- public_race_summaries gains release_sector (from the race's race point, or
-- the club's race point with the same location).
--
-- Run after entry-remarks.sql. Safe to run again.

DROP FUNCTION IF EXISTS public.public_race_summaries(bigint, date);
CREATE OR REPLACE FUNCTION public.public_race_summaries(p_club_id bigint, p_race_date date)
RETURNS TABLE(
  race_name text,
  release_location text,
  release_latitude numeric,
  release_longitude numeric,
  release_at_utc timestamp without time zone,
  race_status text,
  birds_entered bigint,
  birds_clocked bigint,
  lap smallint,
  release_sector text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT
    r.name::text,
    r.release_location::text,
    r.release_latitude::numeric,
    r.release_longitude::numeric,
    r.release_at_utc,
    r.status::text,
    (SELECT count(*) FROM public.race_entries AS e WHERE e.race_id = r.id),
    (SELECT count(DISTINCT e.id) FROM public.race_entries AS e
       JOIN public.clock_events AS c ON c.race_entry_id = e.id
      WHERE e.race_id = r.id AND c.verification <> 'rejected'),
    r.lap,
    coalesce(
      (SELECT p.sector::text FROM public.race_points AS p WHERE p.id = r.race_point_id),
      (SELECT p.sector::text FROM public.race_points AS p WHERE p.club_id = r.club_id AND p.location = r.release_location ORDER BY p.id LIMIT 1))
  FROM public.races AS r
  WHERE r.club_id = p_club_id
    AND ((r.release_at_utc AT TIME ZONE 'UTC') AT TIME ZONE 'Asia/Manila')::date = p_race_date
    AND NOT r.is_practice
  ORDER BY r.lap NULLS LAST, r.name;
$function$;
REVOKE ALL ON FUNCTION public.public_race_summaries(bigint, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.public_race_summaries(bigint, date) TO anon, authenticated;
COMMENT ON FUNCTION public.public_race_summaries(bigint, date) IS
  'Public race headers for a club and Philippines-local race date: release point, coordinates, release time, status, birds clocked / entered, lap, sector (North / South); no member data.';

NOTIFY pgrst, 'reload schema';
