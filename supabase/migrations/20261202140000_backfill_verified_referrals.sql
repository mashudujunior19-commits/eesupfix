-- BUG-034: referrals created before the verification trigger existed could stay
-- "Not Completed" although the referred person was already verified. Complete
-- them now (idempotent: only referrals that are still open and whose referred
-- person is verified are touched). The trigger
-- public.on_profile_verified_complete_referral handles all later ones.

UPDATE finances.transaction t
SET vested = true, confirmed_at = COALESCE(t.confirmed_at, now())
FROM public.referral r
JOIN public.profile p ON p.user_id = r.refereed_user_id
WHERE r.transaction_id = t.id
  AND r.is_completed = false
  AND p.is_verified = true
  AND t.cancelled_at IS NULL;

UPDATE public.referral r
SET is_completed = true
FROM public.profile p
WHERE p.user_id = r.refereed_user_id
  AND r.is_completed = false
  AND p.is_verified = true;
