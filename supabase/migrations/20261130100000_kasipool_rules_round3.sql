-- KasiPool / account rules, round 3. Backend enforcement for:
--   3. Every NPO corporate account has an Income, a Wealth and a Retail wallet
--      (on top of the Social wallet all corporates already have). This replaces
--      round 2, which gave the Income wallet to Kasi Lift organisations only.
--   5. The cell phone number given at registration is always saved on the
--      profile, for email and phone registrations alike, and is required for
--      every registration from now on. Existing profiles are backfilled where
--      a number is known.
--  13. Corporates still cannot be given a KasiPool role (Packer, Collector,
--      Dispatcher), but they CAN place orders in a KasiPool. Round 2 also
--      refused the automatic assignment row an order creates for the pool
--      admin (privilage 'All'); that is no longer blocked.
--
-- Needs: 20261122100000_kasipool_rules_round2.sql, the business-account
-- migrations (20261118*) and public.normalize_sa_phone.
-- Run on Dev only until checked: csbmvjcxpsmjjmzuwujz.

-- 3. NPO corporates: Income, Wealth and Retail wallets ------------------------------------------

-- Round 2 withheld the Income wallet from NPOs that are not Kasi Lift
-- organisations. That rule is gone.
DROP TRIGGER IF EXISTS skip_income_wallet_non_kasilift_npo_trigger ON finances.wallet;
DROP FUNCTION IF EXISTS finances.skip_income_wallet_for_non_kasilift_npo();
DROP FUNCTION IF EXISTS finances.income_wallet_allowed(uuid);

-- A corporate account that is strictly an NPO: an approved registered or
-- unregistered NPO, and not also an approved business.
CREATE OR REPLACE FUNCTION public.is_npo_corporate(_user_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
    AS $$
    SELECT EXISTS (
               SELECT 1 FROM public.profile p
               WHERE p.user_id = _user_id
                 AND p.role IN ('Corporate', 'EESUplift-Corporate')
           )
       AND EXISTS (
               SELECT 1 FROM services.get_involved_submissions s
               WHERE s.user_id = _user_id
                 AND s.status = 'approved'
                 AND s.submission_type IN ('registered_npo', 'unregistered_npo')
           )
       AND NOT EXISTS (
               SELECT 1 FROM services.get_involved_submissions s
               WHERE s.user_id = _user_id
                 AND s.status = 'approved'
                 AND s.submission_type IN ('registered_business', 'unregistered_business')
           )
$$;

REVOKE ALL ON FUNCTION public.is_npo_corporate(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_npo_corporate(uuid) TO authenticated, service_role;

-- Gives an NPO corporate the three wallets it is missing. Never touches a
-- wallet that already exists, because it may hold money.
CREATE OR REPLACE FUNCTION finances.provision_npo_wallets(_user_id uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public, finances
    AS $$
DECLARE
    _type text;
BEGIN
    IF NOT public.is_npo_corporate(_user_id) THEN
        RETURN;
    END IF;
    FOREACH _type IN ARRAY ARRAY['income', 'wealth', 'retail'] LOOP
        IF EXISTS (SELECT 1 FROM finances.wallet_type wt WHERE wt.id = _type)
           AND NOT EXISTS (SELECT 1 FROM finances.wallet w WHERE w.user_id = _user_id AND w.type = _type) THEN
            INSERT INTO finances.wallet (type, user_id, balance) VALUES (_type, _user_id, 0.00);
        END IF;
    END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION finances.provision_npo_wallets(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION finances.provision_npo_wallets(uuid) TO service_role;

-- On approval of the NPO application.
CREATE OR REPLACE FUNCTION finances.provision_npo_wallets_on_submission() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.status = 'approved' THEN
        PERFORM finances.provision_npo_wallets(NEW.user_id);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS provision_npo_wallets_on_submission_trigger ON services.get_involved_submissions;
CREATE TRIGGER provision_npo_wallets_on_submission_trigger
    AFTER INSERT OR UPDATE OF status, submission_type ON services.get_involved_submissions
    FOR EACH ROW EXECUTE FUNCTION finances.provision_npo_wallets_on_submission();

-- On creation of the profile and when it is verified or its role is set.
CREATE OR REPLACE FUNCTION finances.provision_npo_wallets_on_profile() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    PERFORM finances.provision_npo_wallets(NEW.user_id);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS provision_npo_wallets_on_profile_trigger ON public.profile;
CREATE TRIGGER provision_npo_wallets_on_profile_trigger
    AFTER INSERT OR UPDATE OF role, is_verified ON public.profile
    FOR EACH ROW
    WHEN (NEW.role IN ('Corporate', 'EESUplift-Corporate'))
    EXECUTE FUNCTION finances.provision_npo_wallets_on_profile();

-- Existing NPO corporates.
DO $$
DECLARE
    r record;
BEGIN
    FOR r IN SELECT DISTINCT s.user_id FROM services.get_involved_submissions s
             WHERE s.status = 'approved' AND s.submission_type IN ('registered_npo', 'unregistered_npo')
    LOOP
        PERFORM finances.provision_npo_wallets(r.user_id);
    END LOOP;
END $$;

-- 5. Cell phone number saved at registration ---------------------------------------------------
-- The sign-up form sends the number as user metadata 'cell_number' (an email
-- registration has no auth phone). It is stored on the profile, like the name
-- and ID number, and registration is refused without one. Sign-ups started
-- before this migration are exempt so they can still be confirmed.

CREATE OR REPLACE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
DECLARE
  ref_name TEXT;
  master_referral_code text;
  is_confirmed BOOLEAN DEFAULT FALSE;
  _cell text;
BEGIN
  -- Business accounts are made by the switch-profile function, not by sign-up.
  IF NEW.raw_app_meta_data ? 'business_of' THEN
    RETURN NEW;
  END IF;

  -- Google / Apple logins never create a Towris profile: registering is only
  -- done through the sign-up form.
  IF COALESCE(NEW.raw_app_meta_data->>'provider', 'email') NOT IN ('email', 'phone') THEN
    RETURN NEW;
  END IF;

  IF NEW.confirmed_at IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.profile WHERE user_id = NEW.id) THEN
      _cell := COALESCE(NULLIF(btrim(NEW.phone), ''),
                        NULLIF(btrim(NEW.raw_user_meta_data->>'cell_number'), ''));
      IF _cell IS NOT NULL THEN
        _cell := COALESCE(public.normalize_sa_phone(_cell), _cell);
      ELSIF NEW.created_at >= timestamptz '2026-11-30 00:00:00+02' THEN
        RAISE EXCEPTION 'A cell phone number is required to register.' USING ERRCODE = 'PT422';
      END IF;

      IF (NEW.raw_user_meta_data->>'is_corp')::BOOLEAN THEN
        is_confirmed := TRUE;
        ref_name := NEW.raw_user_meta_data->>'corp_name';

        INSERT INTO public.profile(user_id, email, phone, corp_name, corp_reg, npc_reg, role, is_approved)
        VALUES (NEW.id, NEW.email, _cell, NEW.raw_user_meta_data->>'corp_name',
                NEW.raw_user_meta_data->>'corp_reg', NEW.raw_user_meta_data->>'npc_reg',
                CAST(NEW.raw_user_meta_data->>'type' AS public.user_role), FALSE);
      ELSE
        INSERT INTO public.profile(user_id, email, phone, first_name, last_name, rsa_id_number, role)
        VALUES (NEW.id, NEW.email, _cell, NEW.raw_user_meta_data->>'first_name', NEW.raw_user_meta_data->>'last_name',
                NEW.raw_user_meta_data->>'id_number', 'Ubuntunist');

        ref_name := CONCAT(NEW.raw_user_meta_data->>'first_name', ' ', NEW.raw_user_meta_data->>'last_name');
      END IF;
    END IF;

    IF EXISTS (SELECT 1 FROM public.profile WHERE user_id = NEW.id) THEN
      IF NEW.raw_user_meta_data->>'referral_code' IS NOT NULL THEN
        PERFORM public.handle_new_referral(NEW.id, (NEW.raw_user_meta_data->>'referral_code')::INTEGER, ref_name, is_confirmed);
      ELSE
        SELECT text_value INTO master_referral_code FROM system_configs.remote_config
        WHERE id = 'master_referral_code';

        PERFORM public.handle_new_referral(NEW.id, master_referral_code::integer, ref_name, is_confirmed);
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- Backfill: profiles with no number whose login already has one. A number that
-- another profile holds is left alone (each phone number belongs to one account).
DO $$
DECLARE
    r record;
BEGIN
    FOR r IN
        SELECT p.user_id, COALESCE(public.normalize_sa_phone(a.phone), a.phone) AS phone
        FROM public.profile p
        JOIN auth.users a ON a.id = p.user_id
        WHERE (p.phone IS NULL OR btrim(p.phone) = '')
          AND NULLIF(btrim(a.phone), '') IS NOT NULL
    LOOP
        BEGIN
            UPDATE public.profile SET phone = r.phone WHERE user_id = r.user_id;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'phone backfill skipped for %: %', r.user_id, SQLERRM;
        END;
    END LOOP;
END $$;

-- 13. Corporates cannot hold a KasiPool role, but can order ---------------------------------
-- Only Packer, Collector and Dispatcher are KasiPool roles. 'Owner' and 'All'
-- are not: placing an order creates an 'All' assignment for the pool admin, and
-- that must work whoever the admin is.

CREATE OR REPLACE FUNCTION communities.block_corporate_order_assignment() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.privilage::text NOT IN ('Packer', 'Collector', 'Dispatcher') THEN
        RETURN NEW;
    END IF;
    IF communities.member_barred_from_roles(NEW.member_id) THEN
        RAISE EXCEPTION 'Corporate accounts cannot be given a role in a KasiPool. Only individuals and Kasi Lift organisations can.'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;
