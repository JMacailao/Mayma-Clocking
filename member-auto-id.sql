-- AvilonX Clocking: Member ID given automatically.
--
-- On Members & lofts → Add a member, the Member ID can be left blank. The
-- database then gives the next number in the club: the club's highest number
-- plus one, with leading zeros to the same width (at least 3 digits). For
-- example 200 → 201, 020 → 021, none → 001. Clearing the ID when editing a
-- member keeps the old one.
--
-- Run after multi-club.sql. Safe to run again.

CREATE OR REPLACE FUNCTION public._member_auto_id()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_max numeric; v_width integer;
BEGIN
  IF NEW.member_no IS NOT NULL AND btrim(NEW.member_no) <> '' THEN NEW.member_no := btrim(NEW.member_no); RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' THEN NEW.member_no := OLD.member_no; RETURN NEW; END IF;
  -- One at a time per club, so two admins adding members never get the same number.
  PERFORM pg_advisory_xact_lock(hashtext('avilonx.member_no'), coalesce(NEW.club_id, 0)::integer);
  SELECT max(m.member_no::numeric), max(length(m.member_no)) INTO v_max, v_width
  FROM public.members AS m WHERE m.club_id IS NOT DISTINCT FROM NEW.club_id AND m.member_no ~ '^[0-9]{1,18}$';
  NEW.member_no := lpad((coalesce(v_max, 0) + 1)::text, greatest(coalesce(v_width, 3), 3), '0');
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public._member_auto_id() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS members_a_auto_id ON public.members;
CREATE TRIGGER members_a_auto_id BEFORE INSERT OR UPDATE OF member_no ON public.members
  FOR EACH ROW EXECUTE FUNCTION public._member_auto_id();

NOTIFY pgrst, 'reload schema';
