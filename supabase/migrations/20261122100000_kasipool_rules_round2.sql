-- KasiPool rules, round 2. Backend enforcement for:
--   3. NPOs / voluntary organisations only get an Income wallet when they are
--      a Kasi Lift organisation.
--   4/5/8. "Close order" is one validated call: it checks the admin and the
--      minimum, closes the order, and the existing triggers then write the
--      "order closed" timeline entry (with the acting user) and open the next
--      order for the same KasiPool.
--   7. The tables the admin dashboard follows are in the realtime publication.
--   9. A KasiPool order cannot be dispatched or collected without a collection
--      PIN, for every database role (before, only app users were blocked).
--  10. Indexes for the columns the checklist, PIN and timeline queries filter on.
--  11. Corporates cannot hold a role in a KasiPool; only individuals and
--      Kasi Lift organisations can.
--
-- Needs: public.is_kasilift_organisation (20261109140000), the collection PIN
-- migration (20261120130000), the order timeline (20261120120000) and the
-- business account migrations (20261118*).
-- Run on Dev only until checked: csbmvjcxpsmjjmzuwujz.

-- 3. Income wallet: Kasi Lift organisations only for NPOs -----------------------------------

CREATE OR REPLACE FUNCTION finances.income_wallet_allowed(_user_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public, services
    AS $$
    SELECT NOT EXISTS (
        SELECT 1 FROM services.get_involved_submissions s
        WHERE s.user_id = _user_id
          AND s.status = 'approved'
          AND s.submission_type IN ('registered_npo', 'unregistered_npo')
    ) OR public.is_kasilift_organisation(_user_id)
$$;

REVOKE ALL ON FUNCTION finances.income_wallet_allowed(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION finances.income_wallet_allowed(uuid) TO authenticated, service_role;

-- Skips the insert (no error, so approvals and sign-up keep working) when an
-- NPO or voluntary organisation that is not a Kasi Lift organisation would get
-- an Income wallet. Existing wallets are left alone: they may hold money.
CREATE OR REPLACE FUNCTION finances.skip_income_wallet_for_non_kasilift_npo() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.type = 'income' AND NOT finances.income_wallet_allowed(NEW.user_id) THEN
        RETURN NULL;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS skip_income_wallet_non_kasilift_npo_trigger ON finances.wallet;
CREATE TRIGGER skip_income_wallet_non_kasilift_npo_trigger
    BEFORE INSERT ON finances.wallet
    FOR EACH ROW WHEN (NEW.type = 'income')
    EXECUTE FUNCTION finances.skip_income_wallet_for_non_kasilift_npo();

-- 4/5/8. Validated close ------------------------------------------------------------------

CREATE OR REPLACE FUNCTION communities.close_pool_order(_order_id integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public, communities
    AS $$
DECLARE
    _pool integer;
    _status public.order_type;
    _master integer;
    _total numeric;
    _min numeric := communities.min_kasipool_order();
    _next integer;
BEGIN
    SELECT eo.eesupool_id, eo.status, eo.consolidated_into
    INTO _pool, _status, _master
    FROM communities.eesupool_order eo WHERE eo.id = _order_id;

    IF _pool IS NULL THEN
        RAISE EXCEPTION 'Order #% was not found.', _order_id;
    END IF;
    IF NOT (communities.is_pool_admin(_pool) OR communities.is_app_admin()) THEN
        RAISE EXCEPTION 'Only a KasiPool admin can close an order.';
    END IF;
    IF _status IS DISTINCT FROM 'Open' THEN
        RAISE EXCEPTION 'Order #% is already closed.', _order_id;
    END IF;
    IF _master IS NOT NULL THEN
        RAISE EXCEPTION 'Order #% is part of order #% and closes together with it.', _order_id, _master;
    END IF;

    _total := communities.order_total(_order_id);
    IF _total < _min THEN
        RAISE EXCEPTION 'Order #% cannot close: its total (R%) is below the R% minimum.',
            _order_id, round(_total, 2), _min;
    END IF;

    -- The triggers on this update log "pool_order_closed" (acting user and
    -- time) on the KasiPool timeline and open the next order for the pool.
    UPDATE communities.eesupool_order
    SET status = 'Closed',
        closes_at = LEAST(closes_at, now()),
        schedule_for = now() + INTERVAL '3 days'
    WHERE id = _order_id;

    SELECT id INTO _next FROM communities.eesupool_order
    WHERE eesupool_id = _pool AND status = 'Open'
    ORDER BY id DESC LIMIT 1;

    RETURN jsonb_build_object('ok', true, 'closed_order_id', _order_id,
                              'next_order_id', _next);
END;
$$;

REVOKE ALL ON FUNCTION communities.close_pool_order(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION communities.close_pool_order(integer) TO authenticated, service_role;

-- 7. Realtime for the admin dashboard -----------------------------------------------------

DO $$
DECLARE _t text;
BEGIN
    FOREACH _t IN ARRAY ARRAY['sales.order', 'communities.eesupool_order', 'communities.pool_order_event'] LOOP
        IF to_regclass(_t) IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = split_part(_t, '.', 1)
              AND tablename = split_part(_t, '.', 2)
        ) THEN
            EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE %s', _t);
        END IF;
    END LOOP;
END $$;

-- 9. No dispatch without a collection PIN ------------------------------------------------

CREATE OR REPLACE FUNCTION sales.guard_pool_order_collection() RETURNS trigger
    LANGUAGE plpgsql
AS $$
DECLARE
    _moving boolean;
BEGIN
    IF NEW.eesupool_order_id IS NULL THEN
        RETURN NEW;
    END IF;

    _moving := (NEW.collected_at IS NOT NULL AND OLD.collected_at IS NULL)
            OR (NEW.status IN ('Dispatched', 'Collected') AND OLD.status IS DISTINCT FROM NEW.status);
    IF NOT _moving THEN
        RETURN NEW;
    END IF;

    -- Every database role, not only app users: no PIN, no dispatch.
    IF NOT EXISTS (SELECT 1 FROM sales.order_collection_pin WHERE order_id = NEW.id) THEN
        RAISE EXCEPTION 'Order #% cannot be dispatched: no collection PIN has been generated for it yet.', NEW.id
            USING ERRCODE = 'P0001';
    END IF;

    IF current_user IN ('authenticated', 'anon') THEN
        RAISE EXCEPTION 'A KasiPool order can only be marked collected when the Dispatcher enters the customer''s collection PIN.'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;

-- 10. Indexes for the checklist, PIN and timeline lookups ---------------------------------

CREATE INDEX IF NOT EXISTS order_pool_order_idx ON sales."order" (eesupool_order_id);
CREATE INDEX IF NOT EXISTS order_product_order_idx ON sales.order_product (order_id);
CREATE INDEX IF NOT EXISTS member_order_assignment_order_idx
    ON communities.member_order_assignment (order_id);
CREATE INDEX IF NOT EXISTS member_order_assignment_pool_order_idx
    ON communities.member_order_assignment (eesupool_ord_id);
CREATE INDEX IF NOT EXISTS eesupool_order_pool_status_idx
    ON communities.eesupool_order (eesupool_id, status);

-- 11. Corporates cannot hold a KasiPool role ---------------------------------------------
-- Barred: a business account, or a Corporate profile, that is not a Kasi Lift
-- organisation. Allowed: individuals and Kasi Lift organisations (the
-- 'EESUplift-Corporate' role or an approved Kasi Lift organisation).

CREATE OR REPLACE FUNCTION communities.member_barred_from_roles(_member_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public, communities
    AS $$
    SELECT COALESCE(
        (COALESCE(m.as_business, false)
            OR (p.role = 'Corporate' AND p.individual_role IS NULL))
        AND p.role IS DISTINCT FROM 'EESUplift-Corporate'
        AND NOT public.is_kasilift_organisation(m.user_id),
        false)
    FROM communities.eesupool_member m
    LEFT JOIN public.profile p ON p.user_id = m.user_id
    WHERE m.id = _member_id
$$;

REVOKE ALL ON FUNCTION communities.member_barred_from_roles(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION communities.member_barred_from_roles(uuid) TO authenticated, service_role;

-- The members of a pool who cannot be given a role (the member picker hides them).
CREATE OR REPLACE FUNCTION communities.get_role_ineligible_members(_eesupool_id integer) RETURNS uuid[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public, communities
    AS $$
    SELECT COALESCE(array_agg(m.id), '{}'::uuid[])
    FROM communities.eesupool_member m
    WHERE m.eesupool_id = _eesupool_id
      AND communities.member_barred_from_roles(m.id)
$$;

REVOKE ALL ON FUNCTION communities.get_role_ineligible_members(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION communities.get_role_ineligible_members(integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION communities.block_corporate_order_assignment() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- "Owner" marks whose order it is; it is not a role a corporate is given,
    -- and a corporate member must still be able to place an order.
    IF NEW.privilage::text = 'Owner' THEN
        RETURN NEW;
    END IF;
    IF communities.member_barred_from_roles(NEW.member_id) THEN
        RAISE EXCEPTION 'Corporate accounts cannot be given a role in a KasiPool. Only individuals and Kasi Lift organisations can.'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS a_block_corporate_order_assignment_trigger ON communities.member_order_assignment;
CREATE TRIGGER a_block_corporate_order_assignment_trigger
    BEFORE INSERT OR UPDATE OF member_id ON communities.member_order_assignment
    FOR EACH ROW EXECUTE FUNCTION communities.block_corporate_order_assignment();

CREATE OR REPLACE FUNCTION communities.block_corporate_receiver_roles() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    _k text;
BEGIN
    IF NEW.receiver_roles IS NULL OR jsonb_typeof(NEW.receiver_roles) <> 'object' THEN
        RETURN NEW;
    END IF;
    FOR _k IN SELECT jsonb_object_keys(NEW.receiver_roles) LOOP
        IF _k ~ '^[0-9a-fA-F-]{36}$'
           AND (OLD.receiver_roles IS NULL OR NOT (OLD.receiver_roles ? _k))
           AND communities.member_barred_from_roles(_k::uuid) THEN
            RAISE EXCEPTION 'Corporate accounts cannot be given a role in a KasiPool. Only individuals and Kasi Lift organisations can.'
                USING ERRCODE = 'P0001';
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS a_block_corporate_receiver_roles_trigger ON communities.eesupool_order;
CREATE TRIGGER a_block_corporate_receiver_roles_trigger
    BEFORE UPDATE OF receiver_roles ON communities.eesupool_order
    FOR EACH ROW EXECUTE FUNCTION communities.block_corporate_receiver_roles();
