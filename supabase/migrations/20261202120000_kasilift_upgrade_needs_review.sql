-- Bug tracker (1 Dec 2026): Pack BUG-088.
-- "Upgrade to KasiLift Organisation" used to flip is_kasilift on an ALREADY
-- APPROVED registration, so the organisation became a KasiLift organisation (and
-- could receive Social-wallet donations) without anyone reviewing it. A member
-- can no longer turn is_kasilift on for an approved registration. The request is
-- recorded in kasilift_requested instead, and a reviewer sets is_kasilift once
-- they have checked the organisation.
ALTER TABLE services.get_involved_submissions
    ADD COLUMN IF NOT EXISTS kasilift_requested boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION services.guard_kasilift_upgrade()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF current_user IN ('authenticated', 'anon')
       AND OLD.status = 'approved'
       AND NEW.is_kasilift IS TRUE
       AND OLD.is_kasilift IS DISTINCT FROM TRUE THEN
        NEW.is_kasilift := false;
        NEW.kasilift_requested := true;
    END IF;
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS guard_kasilift_upgrade_trigger ON services.get_involved_submissions;
CREATE TRIGGER guard_kasilift_upgrade_trigger
    BEFORE UPDATE OF is_kasilift ON services.get_involved_submissions
    FOR EACH ROW EXECUTE FUNCTION services.guard_kasilift_upgrade();
