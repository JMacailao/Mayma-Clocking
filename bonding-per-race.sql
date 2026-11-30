-- AvilonX Clocking: "Bonded birds only", per race.
--
-- Each race schedule has a "Bonded birds only" checkbox (Race entries and Race
-- schedules). It is ticked by default, which is the old behaviour: every entry
-- must be a bonded bird. Unticked, any pigeon can be entered by ring number
-- with its sticker or NFC tag. Once the race has a release date and time, the
-- setting cannot be changed from the website.
--
-- Run after bird-ring-only.sql. Safe to run again.

ALTER TABLE public.races ADD COLUMN IF NOT EXISTS requires_bonding boolean NOT NULL DEFAULT true;

CREATE OR REPLACE FUNCTION public._race_entry_from_bonded_pigeon()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_pigeon public.pigeons%ROWTYPE;
  v_race_club bigint;
BEGIN
  IF NEW.pigeon_id IS NULL THEN
    -- "Bonded birds only" switched off for this race: any pigeon, by ring number.
    IF EXISTS (SELECT 1 FROM public.races AS r WHERE r.id = NEW.race_id AND r.requires_bonding = false) THEN
      NEW.pigeon_ring := upper(btrim(coalesce(NEW.pigeon_ring, '')));
      IF NEW.pigeon_ring = '' THEN
        RAISE EXCEPTION 'Enter the pigeon''s ring number.' USING ERRCODE = '22023';
      END IF;
      IF coalesce(btrim(NEW.barcode), '') = '' AND NEW.nfc_tag IS NULL THEN
        RAISE EXCEPTION 'Enter the pigeon''s sticker or NFC tag.' USING ERRCODE = '22023';
      END IF;
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Choose a bonded bird. Bond the bird (ring, loft, name, colour and photo) on Bird bonding first.' USING ERRCODE = '22023';
  END IF;
  SELECT p.* INTO v_pigeon FROM public.pigeons AS p WHERE p.id = NEW.pigeon_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'That bonded bird was not found.' USING ERRCODE = '22023'; END IF;
  IF v_pigeon.status <> 'active' THEN
    RAISE EXCEPTION 'Bird % is retired and cannot be entered in a race.', v_pigeon.ring_number USING ERRCODE = '22023';
  END IF;
  IF v_pigeon.nfc_tag IS NULL AND v_pigeon.bond_type <> 'ring' THEN
    RAISE EXCEPTION 'Bird % has no RFID tag. Add its tag on Bird bonding first.', v_pigeon.ring_number USING ERRCODE = '22023';
  END IF;
  SELECT r.club_id INTO v_race_club FROM public.races AS r WHERE r.id = NEW.race_id;
  IF v_race_club IS DISTINCT FROM v_pigeon.club_id THEN
    RAISE EXCEPTION 'Bird % belongs to another club.', v_pigeon.ring_number USING ERRCODE = '22023';
  END IF;
  IF NEW.member_id IS NOT NULL AND NEW.member_id <> v_pigeon.member_id THEN
    RAISE EXCEPTION 'Bird % is bonded to another member.', v_pigeon.ring_number USING ERRCODE = '22023';
  END IF;
  NEW.member_id := v_pigeon.member_id;
  NEW.pigeon_ring := v_pigeon.ring_number;
  IF v_pigeon.bond_type = 'ring' THEN
    IF NEW.barcode IS NULL OR btrim(NEW.barcode) = '' THEN
      RAISE EXCEPTION 'Bird % is bonded by ring number only: scan or type its sticker.', v_pigeon.ring_number USING ERRCODE = '22023';
    END IF;
    NEW.nfc_tag := NULL;
    NEW.nfc_read_with := NULL;
  ELSIF v_pigeon.nfc_tag IS NOT NULL THEN
    NEW.nfc_tag := v_pigeon.nfc_tag;
    NEW.nfc_read_with := coalesce(NEW.nfc_read_with, v_pigeon.nfc_read_with);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS race_entries_0_bonded_pigeon ON public.race_entries;
CREATE TRIGGER race_entries_0_bonded_pigeon BEFORE INSERT OR UPDATE OF pigeon_id ON public.race_entries
  FOR EACH ROW EXECUTE FUNCTION public._race_entry_from_bonded_pigeon();

-- The checkbox is locked once the race has a release date and time.
CREATE OR REPLACE FUNCTION public._race_bonding_lock()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
-- Not SECURITY DEFINER on purpose: current_user is the caller's role.
BEGIN
  IF current_user IN ('authenticated', 'anon') AND OLD.release_at_utc IS NOT NULL
     AND NEW.requires_bonding IS DISTINCT FROM OLD.requires_bonding THEN
    RAISE EXCEPTION 'This race is released (it has a release date and time): "Bonded birds only" can no longer be changed.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS races_bonding_lock ON public.races;
CREATE TRIGGER races_bonding_lock BEFORE UPDATE OF requires_bonding ON public.races
  FOR EACH ROW EXECUTE FUNCTION public._race_bonding_lock();

NOTIFY pgrst, 'reload schema';
