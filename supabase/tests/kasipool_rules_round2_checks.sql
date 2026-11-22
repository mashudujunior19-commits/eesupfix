-- Checks for migration 20261122100000_kasipool_rules_round2.sql.
-- Run on Dev only (csbmvjcxpsmjjmzuwujz), in the SQL editor, AFTER the migration.
-- Everything is inside one transaction that is rolled back, so nothing is kept.
-- Each DO block raises an exception if a rule is not enforced; a block that
-- finishes quietly has passed. These were written, not run: there is no
-- database test setup in this repository.

BEGIN;

-- 9. No dispatch without a collection PIN (checked as the table owner, so it
--    proves the rule holds for every database role, not only app users).
DO $$
DECLARE _o integer;
BEGIN
    SELECT o.id INTO _o
    FROM sales."order" o
    WHERE o.eesupool_order_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM sales.order_collection_pin p WHERE p.order_id = o.id)
      AND o.status NOT IN ('Dispatched', 'Collected', 'Cancelled')
    LIMIT 1;
    IF _o IS NULL THEN
        RAISE NOTICE 'SKIPPED (9): no KasiPool order without a PIN to test with';
        RETURN;
    END IF;
    BEGIN
        UPDATE sales."order" SET status = 'Dispatched' WHERE id = _o;
        RAISE EXCEPTION 'FAILED (9): order % was dispatched without a PIN', _o;
    EXCEPTION WHEN sqlstate 'P0001' THEN
        IF SQLERRM NOT LIKE '%no collection PIN%' THEN
            RAISE EXCEPTION 'FAILED (9): wrong message: %', SQLERRM;
        END IF;
        RAISE NOTICE 'PASSED (9): %', SQLERRM;
    END;
END $$;

-- 3. An NPO that is not a Kasi Lift organisation gets no Income wallet.
DO $$
DECLARE _u uuid; _before integer; _after integer;
BEGIN
    SELECT s.user_id INTO _u
    FROM services.get_involved_submissions s
    WHERE s.status = 'approved'
      AND s.submission_type IN ('registered_npo', 'unregistered_npo')
      AND NOT public.is_kasilift_organisation(s.user_id)
      AND NOT EXISTS (SELECT 1 FROM finances.wallet w WHERE w.user_id = s.user_id AND w.type = 'income')
    LIMIT 1;
    IF _u IS NULL THEN
        RAISE NOTICE 'SKIPPED (3): no approved non-Kasi-Lift NPO without an income wallet';
        RETURN;
    END IF;
    SELECT count(*) INTO _before FROM finances.wallet WHERE user_id = _u AND type = 'income';
    INSERT INTO finances.wallet (user_id, type, balance) VALUES (_u, 'income', 0);
    SELECT count(*) INTO _after FROM finances.wallet WHERE user_id = _u AND type = 'income';
    IF _after <> _before THEN
        RAISE EXCEPTION 'FAILED (3): an income wallet was created for NPO %', _u;
    END IF;
    RAISE NOTICE 'PASSED (3): no income wallet created';
END $$;

-- 11. A corporate member cannot be given a role.
DO $$
DECLARE _m uuid; _o integer; _po integer;
BEGIN
    SELECT m.id INTO _m
    FROM communities.eesupool_member m
    WHERE communities.member_barred_from_roles(m.id) LIMIT 1;
    SELECT o.id, o.eesupool_order_id INTO _o, _po
    FROM sales."order" o WHERE o.eesupool_order_id IS NOT NULL LIMIT 1;
    IF _m IS NULL OR _o IS NULL THEN
        RAISE NOTICE 'SKIPPED (11): no corporate member or no KasiPool order to test with';
        RETURN;
    END IF;
    BEGIN
        INSERT INTO communities.member_order_assignment (order_id, eesupool_ord_id, member_id, privilage)
        VALUES (_o, _po, _m, 'Packer');
        RAISE EXCEPTION 'FAILED (11): a corporate member was given a role';
    EXCEPTION WHEN sqlstate 'P0001' THEN
        RAISE NOTICE 'PASSED (11): %', SQLERRM;
    END;
END $$;

-- 4/5/8. Closing: the entry is on the timeline with an actor, and a new order opens.
--        (Needs an open order at or above the minimum and a signed-in pool admin,
--        so it is a manual check: call communities.close_pool_order(<id>) as that
--        admin, then confirm:)
--   SELECT stage, actor_name, occurred_at FROM communities.pool_order_event
--   WHERE eesupool_order_id = <id> ORDER BY occurred_at DESC;      -- pool_order_closed first
--   SELECT id, status FROM communities.eesupool_order
--   WHERE eesupool_id = <pool> AND status = 'Open';                -- exactly one, the new order

-- 10. Speed: compare before and after the indexes with, for example:
--   EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM communities.get_role_checklist(<pool_order>, <order>);
--   EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM communities.get_pool_order_timeline(<pool_order>);

ROLLBACK;
