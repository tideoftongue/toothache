CREATE TABLE IF NOT EXISTS public.diplomacy_audit (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entity_type text NOT NULL CHECK (entity_type IN ('war', 'battle')),
  entity_id uuid NOT NULL,
  admin_user_id text NOT NULL,
  previous_status text NOT NULL,
  new_status text NOT NULL,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS diplomacy_audit_entity_idx
  ON public.diplomacy_audit (entity_type, entity_id, created_at DESC);

ALTER TABLE public.diplomacy_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.diplomacy_audit FROM anon, authenticated;

ALTER TABLE public.battles DROP CONSTRAINT IF EXISTS battles_status_check;
ALTER TABLE public.battles
  ADD CONSTRAINT battles_status_check
  CHECK (status IN ('pending', 'approved', 'rejected', 'resolved', 'removed'));

ALTER TABLE public.battles ALTER COLUMN status SET DEFAULT 'pending';

CREATE OR REPLACE FUNCTION public.admin_review_war(
  review_war_id uuid,
  reviewer_id text,
  next_status text,
  review_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  current_status text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.admin_roles WHERE user_id = reviewer_id) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'reviewer is not admin';
  END IF;
  IF review_reason IS NULL OR length(trim(review_reason)) = 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'review reason is required';
  END IF;
  IF next_status NOT IN ('active', 'rejected', 'ended', 'removed') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid war status';
  END IF;

  SELECT status INTO current_status FROM public.wars WHERE id = review_war_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'war not found';
  END IF;
  IF NOT ((current_status = 'pending' AND next_status IN ('active', 'rejected', 'removed'))
       OR (current_status = 'active' AND next_status IN ('ended', 'removed'))) THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'invalid war status transition';
  END IF;

  UPDATE public.wars SET status = next_status WHERE id = review_war_id;
  INSERT INTO public.diplomacy_audit(entity_type, entity_id, admin_user_id, previous_status, new_status, reason)
  VALUES ('war', review_war_id, reviewer_id, current_status, next_status, trim(review_reason));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_battle(
  review_battle_id uuid,
  reviewer_id text,
  next_status text,
  review_reason text,
  destroyed_buildings integer DEFAULT 0,
  destroyed_percent numeric DEFAULT 0
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  current_status text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.admin_roles WHERE user_id = reviewer_id) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'reviewer is not admin';
  END IF;
  
  IF review_reason IS NULL OR length(trim(review_reason)) = 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'review reason is required';
  END IF;
  
  IF next_status NOT IN ('approved', 'rejected', 'resolved', 'removed') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid battle status';
  END IF;
  IF destroyed_buildings < 0 OR destroyed_percent < 0 OR destroyed_percent > 100 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid battle metrics';
  END IF;

  SELECT status INTO current_status FROM public.battles WHERE id = review_battle_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'battle not found';
  END IF;
  IF NOT ((current_status = 'pending' AND next_status IN ('approved', 'rejected', 'removed'))
       OR (current_status = 'approved' AND next_status IN ('resolved', 'removed'))) THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'invalid battle status transition';
  END IF;

  UPDATE public.battles
  SET status = next_status,
      buildings_destroyed = destroyed_buildings,
      destroyed_percentage = destroyed_percent
  WHERE id = review_battle_id;

  INSERT INTO public.diplomacy_audit(entity_type, entity_id, admin_user_id, previous_status, new_status, reason)
  VALUES ('battle', review_battle_id, reviewer_id, current_status, next_status, trim(review_reason));
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_review_war(uuid, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.admin_review_battle(uuid, text, text, text, integer, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_war(uuid, text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.admin_review_battle(uuid, text, text, text, integer, numeric) TO service_role;
