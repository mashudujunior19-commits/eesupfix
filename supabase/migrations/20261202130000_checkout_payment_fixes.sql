-- Checkout / payment fixes (Pack BUG-048, BUG-031).
--
-- 1. sales.create_order, split-payment branch:
--      * `returning id, secondary_id INTO _payment` named a column that does not
--        exist on finances.online_payment (it is payment_id), so every
--        Split-Ozow / Split-Yoco order failed. Now returns payment_id.
--      * The wallet part used the drifting `wallet.balance` column and could be
--        larger than the order (negative amount to pay) or NULL. It now uses
--        finances.wallet_available_balance, is capped at what is owed, and when
--        the wallet covers everything the order is placed straight away.
-- 2. finances.confirm_voucher_eft: the cancel branch referenced `trans_id.di`
--    (typo) and never set cancelled_at, so a cancelled voucher EFT always failed.
-- 3. sales.cancel_unpaid_order: lets the app cancel an order whose online
--    payment failed or was abandoned (BUG-031), removing its unconfirmed wallet
--    entries the same way the payment confirmation does.

CREATE OR REPLACE FUNCTION sales.create_order(
    _customer_id uuid,
    _eesupreneur_id uuid,
    _eesupool_order_id integer,
    _wallet_id integer,
    _total_amount numeric,
    _payment_method finances.payment_method,
    _address_id integer,
    _delivery_fee numeric,
    _card_fee numeric,
    _pay_fees_with_retail boolean,
    _products jsonb[]
)
RETURNS record
LANGUAGE plpgsql
AS $function$
DECLARE
    _transaction_id INTEGER;
    _order_id INTEGER;
    _outstanding_amount numeric;
    _wallet_part numeric;
    _payment record;
BEGIN
    -- Payment (card) fees are no longer charged or shown.
    _card_fee := 0;

    -- Create sales.order
    INSERT INTO sales.order (customer_id, eesupreneur_id, eesupool_order_id, payment_method,
     delivery_address_id, delivery_fee, value, card_fee)
    VALUES (_customer_id, _eesupreneur_id, _eesupool_order_id,
    _payment_method, _address_id, _delivery_fee, _total_amount, ROUND(_card_fee, 2))
    RETURNING id INTO _order_id;

    PERFORM sales.INSERT_order_products(_order_id, _products);

    -- Start from the order total, plus delivery when it was chosen.
    _outstanding_amount := _total_amount;
    IF _delivery_fee IS NOT NULL THEN
        _outstanding_amount := _outstanding_amount + _delivery_fee;
    END IF;

    -- Process based on payment method
    IF _payment_method IN ('Ozow', 'Instapay', 'Yoco') THEN

        -- EFT / card for the whole amount
        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'DEP', _outstanding_amount,
        false, CONCAT(_order_id, '- Deposit'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_outstanding_amount,
        false, CONCAT(_order_id, '- Invoice'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        -- create payment row
        INSERT INTO finances.online_payment(reference_id, amount, user_id, type)
        VALUES (_order_id, _outstanding_amount, _customer_id, 'Order')
        RETURNING payment_id, secondary_id INTO _payment;

        RETURN (_order_id, _outstanding_amount, _payment.payment_id, _payment.secondary_id);

    ELSIF _payment_method IN ('Split-Ozow', 'Split-Instapay', 'Split-Yoco') THEN

        -- The retail wallet pays as much as it can (never more than is owed);
        -- the rest is paid online.
        _wallet_part := GREATEST(
            LEAST(COALESCE(finances.wallet_available_balance(_wallet_id), 0), _outstanding_amount),
            0);

        IF _wallet_part > 0 THEN
            SELECT * INTO _transaction_id
            FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_wallet_part,
            false, CONCAT(_order_id, '- Invoice'));

            PERFORM finances.create_order_transaction(_order_id, _transaction_id);
        END IF;

        _outstanding_amount := _outstanding_amount - _wallet_part;

        -- The wallet covered everything: nothing to pay online.
        IF _outstanding_amount <= 0 THEN
            PERFORM sales.place_confirmed_order(_order_id, true);
            RETURN (_order_id, 0.00::numeric);
        END IF;

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'DEP', _outstanding_amount,
        false, CONCAT(_order_id, '- Deposit'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_outstanding_amount,
        false, CONCAT(_order_id, '- Invoice'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        -- create payment row
        INSERT INTO finances.online_payment(reference_id, amount, user_id, type)
        VALUES (_order_id, _outstanding_amount, _customer_id, 'Order')
        RETURNING payment_id, secondary_id INTO _payment;

        RETURN (_order_id, _outstanding_amount, _payment.payment_id, _payment.secondary_id);

    ELSIF _payment_method = 'Retail wallet' THEN

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_outstanding_amount,
        false, CONCAT(_order_id, '- Invoice'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        -- CONFIRM THE ORDER NOW
        PERFORM sales.place_confirmed_order(_order_id, true);

        _outstanding_amount := 0.00;

        RETURN (_order_id, _outstanding_amount);
    END IF;
END;
$function$;


CREATE OR REPLACE FUNCTION finances.confirm_voucher_eft(reference integer, is_confirmed boolean)
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
    trans_id record;
BEGIN
    IF is_confirmed THEN
        UPDATE finances.voucher SET confirmed_at = now(), cancelled_at = NULL WHERE id = reference;

        FOR trans_id IN
            SELECT t.id
            FROM finances.transaction t
            JOIN finances.voucher_ledger vl ON t.id = vl.transaction_id
            WHERE vl.voucher_id = reference
        LOOP
            UPDATE finances.transaction SET vested = TRUE, confirmed_at = now() WHERE id = trans_id.id;
        END LOOP;

    ELSE
        UPDATE finances.voucher SET cancelled_at = now(), confirmed_at = NULL WHERE id = reference;

        FOR trans_id IN
            SELECT t.id
            FROM finances.transaction t
            JOIN finances.voucher_ledger vl ON t.id = vl.transaction_id
            WHERE vl.voucher_id = reference
        LOOP
            UPDATE finances.transaction SET vested = FALSE, cancelled_at = now() WHERE id = trans_id.id;
        END LOOP;
    END IF;
END;
$function$;


-- Cancels the signed-in customer's own order while it is still waiting for an
-- online payment that failed or was abandoned. Removes its unconfirmed wallet
-- entries (same as sales.place_confirmed_order(id, false)) and marks the
-- online payment cancelled. Returns true when the order was cancelled.
CREATE OR REPLACE FUNCTION sales.cancel_unpaid_order(_order_id integer)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'sales', 'finances', 'public'
AS $function$
DECLARE
    _order record;
BEGIN
    SELECT o.id, o.status, o.customer_id INTO _order
    FROM sales.order o
    WHERE o.id = _order_id
    FOR UPDATE;

    IF NOT FOUND OR _order.customer_id IS DISTINCT FROM auth.uid() THEN
        RETURN false;
    END IF;

    -- Only an order that has not been paid or placed.
    IF _order.status <> 'Pending' THEN
        RETURN false;
    END IF;

    -- Never cancel once the payment provider confirmed the money.
    IF EXISTS (
        SELECT 1 FROM finances.online_payment p
        WHERE p.reference_id = _order_id AND p.type = 'Order' AND p.status = 'Complete'
    ) THEN
        RETURN false;
    END IF;

    UPDATE finances.online_payment
    SET status = 'Cancelled'
    WHERE reference_id = _order_id AND type = 'Order' AND status = 'Pending';

    PERFORM sales.place_confirmed_order(_order_id, false);
    RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION sales.cancel_unpaid_order(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION sales.cancel_unpaid_order(integer) TO authenticated;
