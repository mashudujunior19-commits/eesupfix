-- Bug tracker (1 Dec 2026): wallet fixes.
--   Pack BUG-063  vesting only when verification actually changes
--   Pack BUG-064  Wealth lines vest when the member verifies
--   R5-07 / R4-13 / Pack BUG-035  payout requests debit the wallet, with limits
--   R5-05 / R5-06  one rule for what "Balance" and "Available" count

-- Smallest payout a member can request (R). Change it here, not in the app.
INSERT INTO system_configs.remote_config (id, num_value)
VALUES ('min_payout_amount', 500)
ON CONFLICT (id) DO NOTHING;

-- Pack BUG-063 / BUG-064 -----------------------------------------------------
-- The old trigger ran on EVERY profile update and vested every pending Income
-- line (including cancelled ones and lines still waiting for a KasiPool order
-- to complete), so a name change released money early. It now runs only when
-- is_verified is set, and only releases lines that are positive, not
-- cancelled/deleted, and not tracked as a pending order earning. Wealth lines
-- are released with Income lines.
CREATE OR REPLACE FUNCTION public.on_profile_verified_update_confirm_income_txns()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.is_verified IS TRUE
       AND (TG_OP = 'INSERT' OR OLD.is_verified IS DISTINCT FROM TRUE) THEN
        UPDATE finances.transaction t
           SET vested = true, confirmed_at = NOW()
          FROM finances.wallet_transaction wt
          JOIN finances.wallet w ON w.id = wt.wallet_id
         WHERE t.id = wt.transaction_id
           AND w.user_id = NEW.user_id
           AND w.type IN ('income', 'wealth')
           AND t.vested = false
           AND t.confirmed_at IS NULL
           AND t.cancelled_at IS NULL
           AND COALESCE(t.is_deleted, false) = false
           AND t.value > 0
           AND NOT EXISTS (
               SELECT 1 FROM finances.order_pending_earning pe
                WHERE pe.transaction_id = t.id
                  AND pe.released_at IS NULL
                  AND pe.cancelled_at IS NULL);
    END IF;
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS on_profile_verified_update_confirm_income_txns_trigger ON public.profile;
CREATE TRIGGER on_profile_verified_update_confirm_income_txns_trigger
    AFTER UPDATE OF is_verified ON public.profile
    FOR EACH ROW
    WHEN (NEW.is_verified IS TRUE AND OLD.is_verified IS DISTINCT FROM TRUE)
    EXECUTE FUNCTION public.on_profile_verified_update_confirm_income_txns();

-- R5-07 / R4-13 / Pack BUG-035 -------------------------------------------------
-- A payout request used to create a POSITIVE, unvested "Cash withdrawal": it
-- looked like a credit, never reserved the money, and had no limits. Now the
-- request is checked (positive, at least the minimum, not more than the
-- wallet's available balance, and the caller's own wallet) and records a
-- negative, vested withdrawal, so the money leaves the available balance at
-- once.
CREATE OR REPLACE FUNCTION finances.on_payout_request_create_transaction()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'finances', 'public', 'system_configs'
AS $function$
DECLARE
    _transaction_id integer;
    _min numeric;
    _available numeric;
BEGIN
    IF auth.uid() IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM finances.wallet w
         WHERE w.id = NEW.wallet_id AND w.user_id = auth.uid()) THEN
        RAISE EXCEPTION 'You can only request a payout from your own wallet.';
    END IF;

    IF NEW.amount IS NULL OR NEW.amount <= 0 THEN
        RAISE EXCEPTION 'Enter a payout amount greater than zero.';
    END IF;

    _min := COALESCE((SELECT num_value FROM system_configs.remote_config
                       WHERE id = 'min_payout_amount'), 500);
    IF NEW.amount < _min THEN
        RAISE EXCEPTION 'The minimum payout is R%.', trim(to_char(_min, 'FM999999990.00'));
    END IF;

    _available := finances.wallet_available_balance(NEW.wallet_id);
    IF NEW.amount > _available THEN
        RAISE EXCEPTION 'Your payout cannot be more than your available balance (R%).',
            trim(to_char(GREATEST(_available, 0), 'FM999999990.00'));
    END IF;

    SELECT finances.create_wallet_transaction(NEW.wallet_id, 'TRF', -NEW.amount, true, 'Cash withdrawal')
      INTO _transaction_id;

    NEW.transaction_id := _transaction_id;
    RETURN NEW;
END;
$function$;

-- Pack BUG-035: whatever the route, a transfer or payout cannot take a Retail
-- or Income wallet below zero when it is confirmed.
CREATE OR REPLACE FUNCTION finances.block_overdraw_on_confirm()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'finances', 'public'
AS $function$
DECLARE
    _wallet_id integer;
    _type text;
BEGIN
    IF NEW.type = 'TRF'
       AND NEW.value < 0
       AND NEW.vested IS TRUE
       AND OLD.vested IS NOT TRUE
       AND NEW.cancelled_at IS NULL
       AND COALESCE(NEW.is_deleted, false) = false THEN
        SELECT wt.wallet_id, w.type INTO _wallet_id, _type
          FROM finances.wallet_transaction wt
          JOIN finances.wallet w ON w.id = wt.wallet_id
         WHERE wt.transaction_id = NEW.id
         LIMIT 1;
        IF _wallet_id IS NOT NULL AND _type IN ('retail', 'income')
           AND finances.wallet_available_balance(_wallet_id) + NEW.value < 0 THEN
            RAISE EXCEPTION 'There is not enough available balance in this wallet.';
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS block_overdraw_on_confirm_trigger ON finances.transaction;
CREATE TRIGGER block_overdraw_on_confirm_trigger
    BEFORE UPDATE ON finances.transaction
    FOR EACH ROW EXECUTE FUNCTION finances.block_overdraw_on_confirm();

-- R5-05 / R5-06 ------------------------------------------------------------------
-- "Available" ignored cancelled lines in one function and counted them in
-- another, and "Balance" counted unvested and cancelled lines. Now:
--   available_balance = vested money that is not cancelled or deleted (spendable)
--   total_balance     = available + money still pending (not cancelled/deleted)
CREATE OR REPLACE FUNCTION finances.get_wallet_balance_by_type(user_uuid uuid, wallet_type_param text)
 RETURNS TABLE(wallet_id integer, wallet_type text, available_balance numeric, total_balance numeric)
 LANGUAGE plpgsql
AS $function$
BEGIN
    RETURN QUERY
    SELECT
        w.id AS wallet_id,
        w.type AS wallet_type,
        COALESCE(SUM(CASE WHEN t.vested = TRUE THEN t.value ELSE 0 END), 0) AS available_balance,
        COALESCE(SUM(t.value), 0) AS total_balance
    FROM finances.wallet w
    LEFT JOIN finances.wallet_transaction wt ON w.id = wt.wallet_id
    LEFT JOIN finances.transaction t ON wt.transaction_id = t.id
        AND COALESCE(t.is_deleted, FALSE) = FALSE
        AND t.cancelled_at IS NULL
    WHERE w.user_id = user_uuid
    AND w.type = wallet_type_param
    GROUP BY w.id, w.type;
END;
$function$;
