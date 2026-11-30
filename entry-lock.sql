-- Race entries are locked once the race has a release date and time.
-- Until then a club admin can edit or delete an entry. After that the
-- database refuses changes made through the website. The system's own updates
-- still work: they run inside SECURITY DEFINER functions as the owner. Examples
-- are distance recalculation, the RFID tag expiry and Delete race.
-- Safe to run more than once.
CREATE OR REPLACE FUNCTION public._race_entry_release_lock()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
-- Not SECURITY DEFINER on purpose: current_user is the caller's role.
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF EXISTS (SELECT 1 FROM public.races r WHERE r.id = OLD.race_id AND r.release_at_utc IS NOT NULL)
       OR (TG_OP = 'UPDATE' AND NEW.race_id IS DISTINCT FROM OLD.race_id
           AND EXISTS (SELECT 1 FROM public.races r WHERE r.id = NEW.race_id AND r.release_at_utc IS NOT NULL)) THEN
      RAISE EXCEPTION 'This race is released (it has a release date and time): its entries can no longer be edited or deleted.'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;

DROP TRIGGER IF EXISTS race_entries_a_release_lock ON public.race_entries;
CREATE TRIGGER race_entries_a_release_lock
  BEFORE UPDATE OR DELETE ON public.race_entries
  FOR EACH ROW EXECUTE FUNCTION public._race_entry_release_lock();

NOTIFY pgrst, 'reload schema';
