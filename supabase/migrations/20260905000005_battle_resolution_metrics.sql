ALTER TABLE public.battles
  ADD COLUMN IF NOT EXISTS buildings_at_start integer NOT NULL DEFAULT 0 CHECK (buildings_at_start >= 0);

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
  defender_id integer;
  buildings_start integer;
  buildings_remaining integer;
  computed_destroyed integer;
  computed_percent numeric(5, 2);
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

  SELECT status, defender_nation_id, buildings_at_start
  INTO current_status, defender_id, buildings_start
  FROM public.battles
  WHERE id = review_battle_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'battle not found';
  END IF;
  IF NOT ((current_status = 'pending' AND next_status IN ('approved', 'rejected', 'removed'))
       OR (current_status = 'approved' AND next_status IN ('resolved', 'removed'))) THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'invalid battle status transition';
  END IF;

  computed_destroyed := 0;
  computed_percent := 0;
  IF next_status = 'resolved' THEN
    SELECT COALESCE(SUM(quantity), 0)::integer
    INTO buildings_remaining
    FROM public.nation_structures
    WHERE nation_id = defender_id;

    computed_destroyed := GREATEST(buildings_start - buildings_remaining, 0);
    IF buildings_start > 0 THEN
      computed_percent := ROUND((computed_destroyed::numeric / buildings_start::numeric) * 100, 2);
    END IF;
  END IF;

  UPDATE public.battles
  SET status = next_status,
      buildings_destroyed = computed_destroyed,
      destroyed_percentage = computed_percent
  WHERE id = review_battle_id;

  INSERT INTO public.diplomacy_audit(entity_type, entity_id, admin_user_id, previous_status, new_status, reason)
  VALUES ('battle', review_battle_id, reviewer_id, current_status, next_status, trim(review_reason));
END;
$$;
