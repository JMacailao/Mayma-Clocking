-- Races close by themselves at their end date and time (Philippine time; with
-- no end time, at midnight after the end date), even when
-- some pigeons were never clocked. Pigeons not clocked simply get no result;
-- clocked pigeons that did not show up are disqualified as with a manual close.
--
-- close_ended_races() closes them. It runs:
-- * every 5 minutes, when the pg_cron extension is available (Supabase:
--   Database → Extensions → pg_cron; this file turns it on when it can), and
-- * whenever someone opens AvilonX (the app calls it), so it also works without pg_cron.
-- Safe to run again (part of avilonx-update.sql).

-- Optional closing time on the end date (Philippine time); empty = midnight after the end date.
ALTER TABLE public.races ADD COLUMN IF NOT EXISTS end_time time;

CREATE OR REPLACE FUNCTION public.close_ended_races()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_count integer;
BEGIN
  UPDATE public.races SET status = 'closed'
  WHERE status <> 'closed' AND end_date IS NOT NULL
    AND end_date + coalesce(end_time, time '23:59:59.999999') < (now() AT TIME ZONE 'Asia/Manila');
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.close_ended_races() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.close_ended_races() TO authenticated;

-- Every 5 minutes with pg_cron, when it can be turned on here.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
    PERFORM cron.schedule('avilonx-close-ended-races', '*/5 * * * *', 'SELECT public.close_ended_races()');
  END IF;
EXCEPTION WHEN others THEN
  RAISE NOTICE 'pg_cron is not available (%); races are closed when AvilonX is opened.', SQLERRM;
END $$;

DO $$ BEGIN PERFORM public.close_ended_races(); END $$;
