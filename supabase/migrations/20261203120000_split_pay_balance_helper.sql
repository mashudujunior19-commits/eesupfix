-- Fix for 20261202130000_checkout_payment_fixes: sales.create_order runs as the signed-in
-- user (it is not SECURITY DEFINER), but the split-payment branch called
-- finances.wallet_available_balance, which only the service role may execute. A split
-- payment would have failed with "permission denied for function".
--
-- finances.wallet_available_balance stays closed (it answers for ANY wallet id). Instead
-- this adds finances.my_wallet_available_balance, which answers only for the caller's own
-- wallet, and create_order uses that. Everything else in create_order is unchanged.
-- Idempotent.

CREATE OR REPLACE FUNCTION finances.my_wallet_available_balance(_wallet_id integer)
RETURNS numeric
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'finances', 'public'
AS $$
BEGIN
    -- A signed-in caller may only ask about their own wallet. (No signed-in user means a
    -- trusted server-side caller.)
    IF auth.uid() IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM finances.wallet w WHERE w.id = _wallet_id AND w.user_id = auth.uid()
    ) THEN
        RAISE EXCEPTION 'That wallet does not belong to you.';
    END IF;
    RETURN finances.wallet_available_balance(_wallet_id);
END;
$$;

REVOKE ALL ON FUNCTION finances.my_wallet_available_balance(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION finances.my_wallet_available_balance(integer) TO authenticated, service_role;


CREATE OR REPLACE FUNCTION sales.create_order(_customer_id uuid, _eesupreneur_id uuid, _eesupool_order_id integer, _wallet_id integer, _total_amount numeric, _payment_method finances.payment_method, _address_id integer, _delivery_fee numeric, _card_fee numeric, _pay_fees_with_retail boolean, _products jsonb[])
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
    _card_fee := 0;

    INSERT INTO sales.order (customer_id, eesupreneur_id, eesupool_order_id, payment_method,
     delivery_address_id, delivery_fee, value, card_fee)
    VALUES (_customer_id, _eesupreneur_id, _eesupool_order_id,
    _payment_method, _address_id, _delivery_fee, _total_amount, ROUND(_card_fee, 2))
    RETURNING id INTO _order_id;

    PERFORM sales.INSERT_order_products(_order_id, _products);

    _outstanding_amount := _total_amount;
    IF _delivery_fee IS NOT NULL THEN
        _outstanding_amount := _outstanding_amount + _delivery_fee;
    END IF;

    IF _payment_method IN ('Ozow', 'Instapay', 'Yoco') THEN

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'DEP', _outstanding_amount,
        false, CONCAT(_order_id, '- Deposit'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_outstanding_amount,
        false, CONCAT(_order_id, '- Invoice'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        INSERT INTO finances.online_payment(reference_id, amount, user_id, type)
        VALUES (_order_id, _outstanding_amount, _customer_id, 'Order')
        RETURNING payment_id, secondary_id INTO _payment;

        RETURN (_order_id, _outstanding_amount, _payment.payment_id, _payment.secondary_id);

    ELSIF _payment_method IN ('Split-Ozow', 'Split-Instapay', 'Split-Yoco') THEN

        _wallet_part := GREATEST(
            LEAST(COALESCE(finances.my_wallet_available_balance(_wallet_id), 0), _outstanding_amount),
            0);

        IF _wallet_part > 0 THEN
            SELECT * INTO _transaction_id
            FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_wallet_part,
            false, CONCAT(_order_id, '- Invoice'));

            PERFORM finances.create_order_transaction(_order_id, _transaction_id);
        END IF;

        _outstanding_amount := _outstanding_amount - _wallet_part;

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

        INSERT INTO finances.online_payment(reference_id, amount, user_id, type)
        VALUES (_order_id, _outstanding_amount, _customer_id, 'Order')
        RETURNING payment_id, secondary_id INTO _payment;

        RETURN (_order_id, _outstanding_amount, _payment.payment_id, _payment.secondary_id);

    ELSIF _payment_method = 'Retail wallet' THEN

        SELECT * INTO _transaction_id
        FROM finances.create_wallet_transaction(_wallet_id, 'ORD', -_outstanding_amount,
        false, CONCAT(_order_id, '- Invoice'));

        PERFORM finances.create_order_transaction(_order_id, _transaction_id);

        PERFORM sales.place_confirmed_order(_order_id, true);

        _outstanding_amount := 0.00;

        RETURN (_order_id, _outstanding_amount);
    END IF;
END;
$function$;
