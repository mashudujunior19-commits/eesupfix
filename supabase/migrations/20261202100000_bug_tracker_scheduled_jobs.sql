-- Bug tracker (1 Dec 2026): BUG-006 and BUG-009.

-- BUG-006: the nightly voucher payout job inserted a debug row into
-- public.test_table, which does not exist, so the job failed on its first
-- voucher and no payout ever ran. The debug line is removed; the rest of the
-- function is unchanged.
CREATE OR REPLACE FUNCTION finances.check_voucher_payouts_cron_job_fun()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    vouchers RECORD;
    days_passed INTEGER;
BEGIN
    FOR vouchers IN (
        SELECT v.id, v.balance, v.cycle, v.value, (v.period * 4) AS period_in_weeks,
        vp.interest, v.wallet_id, v.confirmed_at, v.end_date
        FROM finances.voucher v
        JOIN finances.voucher_parameter vp ON v.parameter_id = vp.id
        WHERE v.balance > 0 AND v.confirmed_at IS NOT NULL
    )
    LOOP
        -- Calculate days passed since the voucher was confirmed
        days_passed := DATE_PART('day', CURRENT_DATE - vouchers.confirmed_at)::INTEGER;

        IF vouchers.cycle = 'Weekly' AND days_passed % 7 = 0 THEN
            PERFORM finances.calculate_profit_share_and_withdrawal(vouchers.id, vouchers.wallet_id, vouchers.balance,
            vouchers.interest, vouchers.value, vouchers.period_in_weeks,vouchers.cycle);

        ELSIF vouchers.cycle = 'Monthly' AND days_passed % 28 = 0 THEN
            PERFORM finances.calculate_profit_share_and_withdrawal(vouchers.id, vouchers.wallet_id, vouchers.balance,
            vouchers.interest, vouchers.value, vouchers.period_in_weeks,vouchers.cycle);

        ELSIF vouchers.cycle = 'Once-off' AND (vouchers.end_date <= CURRENT_DATE) THEN
            PERFORM finances.calculate_profit_share_and_withdrawal(vouchers.id, vouchers.wallet_id, vouchers.balance,
            vouchers.interest, vouchers.value, vouchers.period_in_weeks,vouchers.cycle);
        END IF;
    END LOOP;
END;
$function$;

-- BUG-009: warehouse_id kept the previous area's value when an area had no
-- warehouse (the lookup found nothing and left the old value), so that area's
-- orders were linked to another area's warehouse. It is cleared for each area.
CREATE OR REPLACE FUNCTION public.consolidate_eesupool_orders()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    area RECORD;
    warehouse_id UUID;
    new_warehouse_order_id INTEGER;
BEGIN
    RAISE NOTICE 'Starting eesupool order consolidation';

    FOR area IN
        SELECT DISTINCT addr.area_id
        FROM communities.eesupool_order eo
        JOIN geolocations.address addr ON addr.id = eo.address_id
        WHERE eo.delivered_at IS NULL
    LOOP
        RAISE NOTICE 'Processing area_id: %', area.area_id;

        warehouse_id := NULL;

        SELECT w.id INTO warehouse_id
        FROM warehousing.warehouse w
        JOIN geolocations.address addr ON addr.id = w.address_id
        WHERE addr.area_id = area.area_id
        LIMIT 1;

        IF warehouse_id IS NULL THEN
            RAISE NOTICE 'No warehouse found for area_id: %', area.area_id;
            CONTINUE;
        END IF;

        INSERT INTO warehousing.warehouse_order (
            warehouse_id, created_at, schedule_for, closes_at, address_id, status
        )
        VALUES (
            warehouse_id, NOW(), NOW() + INTERVAL '1 day', NOW() + INTERVAL '2 days', NULL, 'Open'
        )
        RETURNING id INTO new_warehouse_order_id;

        RAISE NOTICE 'Created warehouse_order % for warehouse %', new_warehouse_order_id, warehouse_id;

        UPDATE communities.eesupool_order eo
        SET
            consolidated = true,
            warehouse_order_id = new_warehouse_order_id
        WHERE eo.id IN (
            SELECT eo_sub.id
            FROM communities.eesupool_order eo_sub
            JOIN geolocations.address addr ON addr.id = eo_sub.address_id
            WHERE addr.area_id = area.area_id AND eo_sub.delivered_at IS NULL
        );

        RAISE NOTICE 'Updated eesupool orders for area_id: %', area.area_id;
    END LOOP;

    RAISE NOTICE 'Eesupool order consolidation complete';
END;
$function$;
