-- Pack BUG-058: the KasiPool admin share was divided by ALL the pool's admins but
-- paid only to those who have an Income wallet, so the share of an admin without
-- one was paid to nobody. It is now divided by the admins that will actually be
-- paid, so the whole admin share is paid out. Nothing else in the function changes.
-- Idempotent.

CREATE OR REPLACE FUNCTION finances.order_earnings_due(_order_id integer)
 RETURNS TABLE(kind text, wallet_id integer, amount numeric, txn_type text, description text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    _o record;
    _e record;
    _f record;
    _admin_total numeric;
    _receiving_total numeric;
    _packing numeric;
    _dispatch numeric;
    _admins integer;
    _receivers integer;
    _daa numeric;
    _kl_wallet integer := finances.kasilift_income_wallet_id();
    _kl_pct numeric := finances.kasilift_daa_share_percent();
BEGIN
    SELECT * INTO _o FROM sales."order" WHERE id = _order_id;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    -- Vouchers earn nothing (same rule as the allocation triggers).
    IF NOT EXISTS (
        SELECT 1 FROM sales.order_product op
        JOIN inventory.product p ON p.id = op.product_id
        WHERE op.order_id = _order_id AND p.class <> 'Crowdfund-voucher'
    ) THEN
        RETURN;
    END IF;

    -- KasiPool roles: not for orders the old pay-on-collection trigger already
    -- paid (claimed, and no pending role line was ever recorded).
    IF _o.eesupool_order_id IS NOT NULL AND NOT (
        EXISTS (SELECT 1 FROM finances.allocation_run ar
                WHERE ar.order_id = _order_id AND ar.kind = 'pool')
        AND NOT EXISTS (SELECT 1 FROM finances.order_pending_earning pe
                        WHERE pe.order_id = _order_id AND pe.kind <> 'kasilift'
                          AND pe.cancelled_at IS NULL)
    ) THEN
        SELECT * INTO _e FROM sales.get_order_summed_food_class_earnings(_order_id);
        SELECT eo.admin_fee, eo.packer_fee, eo.receiver_fee, eo.collection_fee,
               eo.eesupool_id, eo.receivers
        INTO _f
        FROM communities.eesupool_order eo WHERE eo.id = _o.eesupool_order_id;

        _admin_total := FLOOR(COALESCE(_e.eia_total, 0) * COALESCE(_f.admin_fee, 0) / 100.0);
        _receiving_total := FLOOR(COALESCE(_e.eia_total, 0) * COALESCE(_f.receiver_fee, 0) / 100.0);
        _packing := FLOOR(COALESCE(_e.eia_total, 0) * COALESCE(_f.packer_fee, 0) / 100.0);
        _dispatch := FLOOR(COALESCE(_e.eia_total, 0) * COALESCE(_f.collection_fee, 0) / 100.0);

        -- The KasiPool's share: split between the admins that have an Income
        -- wallet to be paid into (Pack BUG-058).
        SELECT COUNT(*) INTO _admins
        FROM communities.eesupool_member m
        JOIN finances.wallet w ON w.user_id = m.user_id AND w.type = 'income'
        WHERE m.eesupool_id = _f.eesupool_id AND m.role = 'Admin';
        IF _admins > 0 AND _admin_total > 0 THEN
            RETURN QUERY
            SELECT 'kasipool_admin'::text, w.id, ROUND(_admin_total / _admins, 2), 'EIA'::text,
                   CONCAT(_order_id, ' - KasiPool Admin Share')
            FROM communities.eesupool_member m
            JOIN finances.wallet w ON w.user_id = m.user_id AND w.type = 'income'
            WHERE m.eesupool_id = _f.eesupool_id AND m.role = 'Admin';
        END IF;

        _receivers := COALESCE(array_length(_f.receivers, 1), 0);
        IF _receivers > 0 AND _receiving_total > 0 THEN
            RETURN QUERY
            SELECT 'receiver'::text, w.id, ROUND(_receiving_total / _receivers, 2), 'EIA'::text,
                   CONCAT(_order_id, ' - Bulk Receiving Share')
            FROM unnest(_f.receivers) r(member_id)
            JOIN communities.eesupool_member m ON m.id = r.member_id
            JOIN finances.wallet w ON w.user_id = m.user_id AND w.type = 'income';
        END IF;

        IF _packing > 0 THEN
            RETURN QUERY
            SELECT 'packer'::text, w.id, _packing, 'EIA'::text, CONCAT(_order_id, ' - Packing Fee')
            FROM communities.member_order_assignment moa
            JOIN communities.eesupool_member m ON m.id = moa.member_id
            JOIN finances.wallet w ON w.user_id = m.user_id AND w.type = 'income'
            WHERE moa.order_id = _order_id AND moa.privilage IN ('Packer', 'All');
        END IF;

        IF _dispatch > 0 THEN
            RETURN QUERY
            SELECT 'dispatcher'::text, w.id, _dispatch, 'EIA'::text, CONCAT(_order_id, ' - Dispatch Fee')
            FROM communities.member_order_assignment moa
            JOIN communities.eesupool_member m ON m.id = moa.member_id
            JOIN finances.wallet w ON w.user_id = m.user_id AND w.type = 'income'
            WHERE moa.order_id = _order_id AND moa.privilage IN ('Dispatcher', 'Collector', 'All');
        END IF;
    END IF;

    -- KasiLift: a share of the platform's DAA, unless the platform share was
    -- paid in full before this existed (claimed, and no KasiLift line was ever
    -- recorded for the order). New orders get their line at placement, before
    -- the platform share is paid at collection.
    IF _kl_wallet IS NOT NULL AND _kl_pct > 0 AND NOT (
        EXISTS (SELECT 1 FROM finances.allocation_run ar
                WHERE ar.order_id = _order_id AND ar.kind = 'eesupreneur')
        AND NOT EXISTS (SELECT 1 FROM finances.order_pending_earning pe
                        WHERE pe.order_id = _order_id AND pe.kind = 'kasilift'
                          AND pe.cancelled_at IS NULL)
    ) THEN
        SELECT s.daa_total INTO _daa FROM sales.calculate_order_profit_splits(_order_id) s;
        IF COALESCE(_daa, 0) > 0 THEN
            RETURN QUERY
            SELECT 'kasilift'::text, _kl_wallet, ROUND(FLOOR(_daa * _kl_pct) / 100.0, 2), 'KLA'::text,
                   CONCAT(_order_id, ' - KasiLift Share');
        END IF;
    END IF;
END;
$function$;
