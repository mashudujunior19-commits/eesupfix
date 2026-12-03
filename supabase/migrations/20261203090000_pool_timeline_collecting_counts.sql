-- Pack BUG-061: the KasiPool timeline's "Collecting (x/y)" counted only the member
-- orders the viewer may see, so a member usually saw 1/1. The server now also
-- returns the pool-wide counts (numbers only, no names), and the app shows those.
-- The original function is kept as get_pool_order_timeline_base. Idempotent.

DO $$
BEGIN
    IF to_regprocedure('communities.get_pool_order_timeline_base(integer)') IS NULL THEN
        ALTER FUNCTION communities.get_pool_order_timeline(integer)
            RENAME TO get_pool_order_timeline_base;
    END IF;
END $$;

REVOKE ALL ON FUNCTION communities.get_pool_order_timeline_base(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION communities.get_pool_order_timeline_base(integer) TO service_role;

CREATE OR REPLACE FUNCTION communities.get_pool_order_timeline(_eesupool_order_id integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
AS $$
DECLARE
    _base jsonb;
BEGIN
    -- Does the visibility check and raises when the caller may not see it.
    _base := communities.get_pool_order_timeline_base(_eesupool_order_id);

    RETURN _base || (
        SELECT jsonb_build_object(
            'collected_count', COUNT(o.id) FILTER (WHERE o.collected_at IS NOT NULL
                                                    AND o.cancelled_at IS NULL
                                                    AND o.status <> 'Cancelled'),
            'active_count', COUNT(o.id) FILTER (WHERE o.cancelled_at IS NULL
                                                 AND o.status <> 'Cancelled'))
        FROM sales."order" o
        WHERE o.eesupool_order_id = _eesupool_order_id
          AND o.placed_at IS NOT NULL
    );
END;
$$;

REVOKE ALL ON FUNCTION communities.get_pool_order_timeline(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION communities.get_pool_order_timeline(integer) TO authenticated, service_role;
