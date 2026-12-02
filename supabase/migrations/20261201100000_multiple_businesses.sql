-- Several businesses per person (up to 5).
--
-- Until now one person could only ever have ONE business account:
--   * public.business_account was UNIQUE per owner, and
--   * public.business_profile was keyed by the owner, so approving a second
--     business silently overwrote the first one's details.
--
-- From here on every approved Get Involved application is its own business:
--   * public.business_profile is keyed by the application (submission_id);
--     user_id stays the owner.
--   * public.business_account gets submission_id (the application it was made
--     for) and may have up to 5 rows per owner.
--   * The approval trigger adds a row instead of overwriting.
--   * public.get_my_profiles() lists the person's businesses for the Switch
--     Profile screen. get_profile_switch_state() keeps working for older apps
--     (it reports the first business).
--   * provision_business_account takes the application to provision. The old
--     two-argument form still works for older functions (first business).
--   * At most 5 businesses (pending + approved applications) per person.
--
-- Existing data: each existing business account stays with the business its
-- name says it is (the earliest application, matched by name), keeping its
-- wallets, orders and referral code. A person's other approved businesses get
-- their own profile rows with new referral codes; their accounts are created
-- the first time the person opens the Switch Profile screen.
--
-- Idempotent.

-- 1. The limit ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION services.max_businesses_per_person() RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT 5 $$;
GRANT EXECUTE ON FUNCTION services.max_businesses_per_person() TO authenticated, service_role;

-- 2. business_account: many per owner, one per application ----------------------
ALTER TABLE public.business_account DROP CONSTRAINT IF EXISTS business_account_owner_user_id_key;
ALTER TABLE public.business_account ADD COLUMN IF NOT EXISTS submission_id uuid;
CREATE INDEX IF NOT EXISTS business_account_owner_idx ON public.business_account (owner_user_id);

-- 3. business_profile: one row per business (application) ------------------------
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'business_profile_pkey'
          AND conrelid = 'public.business_profile'::regclass
          AND pg_get_constraintdef(oid) = 'PRIMARY KEY (user_id)'
    ) THEN
        ALTER TABLE public.business_profile DROP CONSTRAINT business_profile_pkey;
        ALTER TABLE public.business_profile ALTER COLUMN submission_id SET NOT NULL;
        ALTER TABLE public.business_profile ADD CONSTRAINT business_profile_pkey PRIMARY KEY (submission_id);
    END IF;
END;
$$;
CREATE INDEX IF NOT EXISTS business_profile_owner_idx ON public.business_profile (user_id);

-- 4. Existing data -----------------------------------------------------------------
-- 4a. Tie every existing business account to the application it was made for
--     (matched by name, otherwise the earliest approved one) and give that
--     business a profile row carrying the account's own referral code.
DO $$
DECLARE
    r record;
    _first uuid;
BEGIN
    FOR r IN
        SELECT ba.business_user_id AS bid, ba.owner_user_id AS oid,
               p.corp_name, p.referral_code
        FROM public.business_account ba
        JOIN public.profile p ON p.user_id = ba.business_user_id
        WHERE ba.submission_id IS NULL
    LOOP
        SELECT s.id INTO _first
        FROM services.get_involved_submissions s
        WHERE s.user_id = r.oid AND s.status = 'approved'
        ORDER BY (lower(btrim(s.organisation_name)) = lower(btrim(COALESCE(r.corp_name, '')))) DESC,
                 s.created_at, s.id
        LIMIT 1;
        IF _first IS NULL THEN
            CONTINUE;
        END IF;

        UPDATE public.business_account SET submission_id = _first WHERE business_user_id = r.bid;

        -- The owner's single profile row may belong to a LATER business that
        -- took this account's referral code over: give that row a fresh code
        -- so the code stays with the account that already uses it.
        UPDATE public.business_profile
        SET referral_code = nextval('public.profile_referral_code_seq1')
        WHERE user_id = r.oid AND submission_id <> _first AND referral_code = r.referral_code;

        INSERT INTO public.business_profile (
            user_id, submission_id, business_name, referral_code, registration_number,
            vat_number, tax_number, social_development_number, industry_type,
            business_type, address, province, about_us, submission_type)
        SELECT s.user_id, s.id, s.organisation_name, r.referral_code,
               COALESCE(NULLIF(s.registration_number, ''), NULLIF(s.social_development_number, '')),
               NULLIF(s.vat_number, ''), NULLIF(s.tax_number, ''),
               NULLIF(s.social_development_number, ''), s.industry_type, s.business_type,
               s.address, s.province, s.about_us, s.submission_type
        FROM services.get_involved_submissions s
        WHERE s.id = _first
        ON CONFLICT (submission_id) DO NOTHING;
    END LOOP;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS business_account_submission_key
    ON public.business_account (submission_id) WHERE submission_id IS NOT NULL;

-- 4b. Every other approved business gets its own profile row (new referral code).
INSERT INTO public.business_profile (
    user_id, submission_id, business_name, registration_number, vat_number,
    tax_number, social_development_number, industry_type, business_type,
    address, province, about_us, submission_type)
SELECT s.user_id, s.id, s.organisation_name,
       COALESCE(NULLIF(s.registration_number, ''), NULLIF(s.social_development_number, '')),
       NULLIF(s.vat_number, ''), NULLIF(s.tax_number, ''),
       NULLIF(s.social_development_number, ''), s.industry_type, s.business_type,
       s.address, s.province, s.about_us, s.submission_type
FROM services.get_involved_submissions s
JOIN public.profile p ON p.user_id = s.user_id
WHERE s.status = 'approved'
ORDER BY s.created_at, s.id
ON CONFLICT (submission_id) DO NOTHING;

-- 5. Approval adds a business instead of overwriting the previous one -------------
CREATE OR REPLACE FUNCTION services.sync_business_profile() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public
    AS $$
BEGIN
    IF NEW.status = 'approved' THEN
        INSERT INTO public.business_profile AS b (
            user_id, submission_id, business_name, registration_number, vat_number,
            tax_number, social_development_number, industry_type, business_type,
            address, province, about_us, submission_type)
        VALUES (
            NEW.user_id, NEW.id, NEW.organisation_name,
            COALESCE(NULLIF(NEW.registration_number, ''), NULLIF(NEW.social_development_number, '')),
            NULLIF(NEW.vat_number, ''), NULLIF(NEW.tax_number, ''),
            NULLIF(NEW.social_development_number, ''), NEW.industry_type, NEW.business_type,
            NEW.address, NEW.province, NEW.about_us, NEW.submission_type)
        ON CONFLICT (submission_id) DO UPDATE SET
            business_name = EXCLUDED.business_name,
            registration_number = EXCLUDED.registration_number,
            vat_number = EXCLUDED.vat_number,
            tax_number = EXCLUDED.tax_number,
            social_development_number = EXCLUDED.social_development_number,
            industry_type = EXCLUDED.industry_type,
            business_type = EXCLUDED.business_type,
            address = EXCLUDED.address,
            province = EXCLUDED.province,
            about_us = EXCLUDED.about_us,
            submission_type = EXCLUDED.submission_type,
            updated_at = now();
    END IF;
    RETURN NEW;
END;
$$;

-- 6. At most 5 businesses per person ---------------------------------------------
-- Pending and approved applications count; a decided-against one does not.
CREATE OR REPLACE FUNCTION services.enforce_business_limit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public
    AS $$
DECLARE
    _others integer;
BEGIN
    IF NEW.status NOT IN ('pending', 'approved') THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status IN ('pending', 'approved') THEN
        RETURN NEW;   -- already counted
    END IF;

    SELECT count(*) INTO _others
    FROM services.get_involved_submissions s
    WHERE s.user_id = NEW.user_id AND s.status IN ('pending', 'approved') AND s.id <> NEW.id;

    IF _others >= services.max_businesses_per_person() THEN
        RAISE EXCEPTION 'You can have at most % businesses.', services.max_businesses_per_person()
            USING ERRCODE = 'PT409';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS enforce_business_limit_trigger ON services.get_involved_submissions;
CREATE TRIGGER enforce_business_limit_trigger
    BEFORE INSERT OR UPDATE OF status ON services.get_involved_submissions
    FOR EACH ROW EXECUTE FUNCTION services.enforce_business_limit();

-- 7. Provisioning: one account per application ---------------------------------------
CREATE OR REPLACE FUNCTION public.add_business_account_address(_business_user_id uuid, _owner uuid)
    RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public, geolocations
    AS $$
DECLARE
    _bp public.business_profile%ROWTYPE;
    _owner_phone text;
BEGIN
    SELECT bp.* INTO _bp
    FROM public.business_profile bp
    JOIN public.business_account ba ON ba.submission_id = bp.submission_id
    WHERE ba.business_user_id = _business_user_id;
    IF NOT FOUND THEN
        SELECT * INTO _bp FROM public.business_profile
        WHERE user_id = _owner ORDER BY created_at, submission_id LIMIT 1;
    END IF;

    IF NULLIF(btrim(COALESCE(_bp.address, '')), '') IS NULL THEN
        RETURN;
    END IF;
    IF EXISTS (SELECT 1 FROM geolocations.address WHERE user_id = _business_user_id) THEN
        RETURN;
    END IF;
    SELECT phone INTO _owner_phone FROM public.profile WHERE user_id = _owner;

    INSERT INTO geolocations.address (user_id, recipient_name, recipient_phone, street_address,
                                      type, province, is_primary)
    VALUES (_business_user_id,
            COALESCE(NULLIF(btrim(_bp.business_name), ''), 'My business'),
            COALESCE(_owner_phone, ''),
            btrim(_bp.address),
            'Business',
            COALESCE(NULLIF(btrim(_bp.province), ''), ''),
            true);
END;
$$;
REVOKE ALL ON FUNCTION public.add_business_account_address(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.add_business_account_address(uuid, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.provision_business_account(_owner uuid, _business_user_id uuid, _submission_id uuid)
    RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public
    AS $$
DECLARE
    _existing uuid;
    _bp public.business_profile%ROWTYPE;
BEGIN
    SELECT business_user_id INTO _existing
    FROM public.business_account WHERE submission_id = _submission_id;
    IF _existing IS NOT NULL THEN
        RETURN _existing;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM services.get_involved_submissions s
        WHERE s.id = _submission_id AND s.user_id = _owner AND s.status = 'approved'
    ) THEN
        RAISE EXCEPTION 'Your business profile is available once your Get Involved application is approved.'
            USING ERRCODE = 'PT403';
    END IF;
    IF public.business_owner_of(_owner) IS NOT NULL THEN
        RAISE EXCEPTION 'A business account cannot have a business profile of its own.' USING ERRCODE = 'PT403';
    END IF;
    IF (SELECT count(*) FROM public.business_account WHERE owner_user_id = _owner)
           >= services.max_businesses_per_person() THEN
        RAISE EXCEPTION 'You can have at most % businesses.', services.max_businesses_per_person()
            USING ERRCODE = 'PT409';
    END IF;

    SELECT * INTO _bp FROM public.business_profile WHERE submission_id = _submission_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'The details of this business were not found.' USING ERRCODE = 'PT404';
    END IF;

    -- Approved by an admin, so verified (a business has no ID number).
    INSERT INTO public.profile (user_id, role, corp_name, corp_reg, corp_vat_no, referral_code,
                                accepted_ts_and_cs, is_approved, is_verified, foreigner, is_active)
    VALUES (_business_user_id, 'Corporate',
            COALESCE(NULLIF(btrim(_bp.business_name), ''), 'My business'),
            _bp.registration_number, _bp.vat_number,
            _bp.referral_code,
            true, true, true, false, true)
    ON CONFLICT (user_id) DO NOTHING;

    UPDATE public.profile
    SET role = 'Corporate',
        individual_role = NULL,
        first_name = NULL,
        last_name = NULL,
        corp_name = COALESCE(NULLIF(btrim(_bp.business_name), ''), 'My business'),
        corp_reg = _bp.registration_number,
        corp_vat_no = _bp.vat_number,
        referral_code = _bp.referral_code,
        is_verified = true,
        foreigner = false,
        accepted_ts_and_cs = true
    WHERE user_id = _business_user_id;

    INSERT INTO public.business_account (business_user_id, owner_user_id, submission_id)
    VALUES (_business_user_id, _owner, _submission_id);

    PERFORM public.add_business_account_address(_business_user_id, _owner);
    RETURN _business_user_id;
END;
$$;
REVOKE ALL ON FUNCTION public.provision_business_account(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.provision_business_account(uuid, uuid, uuid) TO service_role;

-- The earlier two-argument form (older switch-profile function): the owner's
-- first business.
CREATE OR REPLACE FUNCTION public.provision_business_account(_owner uuid, _business_user_id uuid)
    RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public
    AS $$
DECLARE
    _existing uuid;
    _first uuid;
BEGIN
    SELECT business_user_id INTO _existing
    FROM public.business_account WHERE owner_user_id = _owner
    ORDER BY created_at LIMIT 1;
    IF _existing IS NOT NULL THEN
        RETURN _existing;
    END IF;

    SELECT s.id INTO _first
    FROM services.get_involved_submissions s
    WHERE s.user_id = _owner AND s.status = 'approved'
    ORDER BY s.created_at, s.id LIMIT 1;
    IF _first IS NULL THEN
        RAISE EXCEPTION 'Your business profile is available once your Get Involved application is approved.'
            USING ERRCODE = 'PT403';
    END IF;
    RETURN public.provision_business_account(_owner, _business_user_id, _first);
END;
$$;
REVOKE ALL ON FUNCTION public.provision_business_account(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.provision_business_account(uuid, uuid) TO service_role;

-- 8. What the app reads ------------------------------------------------------------------
-- The details of the business in use (from a business account), or of all the
-- owner's businesses (from the owner's own account).
CREATE OR REPLACE FUNCTION public.get_business_profile()
    RETURNS SETOF public.business_profile
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
    AS $$
    WITH acct AS (
        SELECT ba.* FROM public.business_account ba WHERE ba.business_user_id = auth.uid()
    )
    SELECT bp.*
    FROM public.business_profile bp
    WHERE EXISTS (SELECT 1 FROM acct WHERE acct.submission_id = bp.submission_id)
       OR EXISTS (SELECT 1 FROM acct WHERE acct.submission_id IS NULL AND acct.owner_user_id = bp.user_id)
       OR (NOT EXISTS (SELECT 1 FROM acct) AND bp.user_id = auth.uid())
    ORDER BY bp.created_at, bp.submission_id
$$;
REVOKE ALL ON FUNCTION public.get_business_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_business_profile() TO authenticated, service_role;

-- Every approved business of the person (from either side), with which one is
-- in use. business_user_id is null until that business's account is created
-- (the switch-profile function does that on first use).
CREATE OR REPLACE FUNCTION public.get_my_profiles()
    RETURNS TABLE("submission_id" uuid, "business_user_id" uuid, "business_name" text,
                  "referral_code" integer, "is_active" boolean, "owner_name" text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
    AS $$
    WITH me AS (
        SELECT auth.uid() AS uid, COALESCE(public.business_owner_of(auth.uid()), auth.uid()) AS owner_id
    )
    SELECT bp.submission_id,
           ba.business_user_id,
           bp.business_name,
           bp.referral_code,
           COALESCE(ba.business_user_id = me.uid, false),
           (SELECT NULLIF(btrim(concat_ws(' ', p.first_name, p.last_name)), '')
              FROM public.profile p WHERE p.user_id = me.owner_id)
    FROM me
    JOIN public.business_profile bp ON bp.user_id = me.owner_id
    JOIN services.get_involved_submissions s ON s.id = bp.submission_id AND s.status = 'approved'
    LEFT JOIN public.business_account ba ON ba.submission_id = bp.submission_id
    ORDER BY bp.created_at, bp.submission_id
    LIMIT services.max_businesses_per_person()
$$;
REVOKE ALL ON FUNCTION public.get_my_profiles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_profiles() TO authenticated, service_role;

-- Older apps: the first business only.
CREATE OR REPLACE FUNCTION public.get_profile_switch_state()
    RETURNS TABLE("available" boolean, "active_profile" text, "business_name" text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
    AS $$
    WITH me AS (
        SELECT auth.uid() AS uid, public.business_owner_of(auth.uid()) AS owner
    )
    SELECT
        CASE WHEN me.owner IS NOT NULL THEN true
             ELSE public.has_approved_business_profile(me.uid) END,
        CASE WHEN me.owner IS NOT NULL THEN 'business' ELSE 'individual' END,
        COALESCE(
            (SELECT bp.business_name FROM public.get_business_profile() bp LIMIT 1),
            (SELECT s.organisation_name FROM services.get_involved_submissions s
              WHERE s.user_id = COALESCE(me.owner, me.uid) AND s.status = 'approved'
              ORDER BY s.reviewed_at DESC NULLS LAST LIMIT 1))
    FROM me
$$;
REVOKE ALL ON FUNCTION public.get_profile_switch_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profile_switch_state() TO authenticated, service_role;
