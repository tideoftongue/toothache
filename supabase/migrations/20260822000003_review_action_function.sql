CREATE OR REPLACE FUNCTION public.review_action(
  action_id uuid,
  admin_user_id text,
  new_status text,
  reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  current_status text;
  act_type text;
  act_nation_id uuid;
  act_payload jsonb;
BEGIN
  IF new_status NOT IN ('accepted', 'rejected') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid review status';
  END IF;

  IF reason IS NULL OR length(trim(reason)) = 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'provide a review reason';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.admin_roles ar
    WHERE ar.user_id = review_action.admin_user_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'reviewer is not admin';
  END IF;

  SELECT a.status, a.type, a.nation_id, a.payload 
  INTO current_status, act_type, act_nation_id, act_payload
  FROM public.actions a
  WHERE a.id = review_action.action_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'action not found';
  END IF;

  IF current_status <> 'pending' THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'action has already been reviewed';
  END IF;

  UPDATE public.actions
  SET status = review_action.new_status
  WHERE id = review_action.action_id;

  IF review_action.new_status = 'accepted' AND act_type LIKE 'build_%' THEN
    INSERT INTO public.nation_structures (nation_id, structure_type, tile_id, quantity)
    VALUES (
      act_nation_id,
      act_type,
      (act_payload->>'tile_id')::uuid,
      COALESCE((act_payload->>'count')::integer, 1)
    );
  END IF;

  INSERT INTO public.action_audit (
    action_id, admin_user_id, previous_status, new_status, reason
  ) VALUES (
    review_action.action_id,
    review_action.admin_user_id,
    current_status,
    review_action.new_status,
    trim(review_action.reason)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) TO service_role;