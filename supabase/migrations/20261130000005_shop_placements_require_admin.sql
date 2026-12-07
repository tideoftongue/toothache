CREATE OR REPLACE FUNCTION public.queue_shop_placement(
  p_nation_id integer,
  p_item_code text,
  p_tile_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_nation public.nations%ROWTYPE;
  v_item public.shop_items%ROWTYPE;
  v_anchor public.map_tiles%ROWTYPE;
  v_inventory integer;
  v_pending_count integer;
  v_conflicting_tiles text;
  v_action_id uuid;
BEGIN
  IF p_tile_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Choose a map tile for placement.';
  END IF;

  SELECT * INTO v_nation
  FROM public.nations
  WHERE id = p_nation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.';
  END IF;

  IF v_nation.user_id IS DISTINCT FROM (auth.jwt() ->> 'sub') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'This nation belongs to another user.';
  END IF;

  SELECT * INTO v_item
  FROM public.shop_items
  WHERE code = p_item_code AND active AND category = 'structure';

  IF NOT FOUND OR v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'This shop structure is not available.';
  END IF;

  SELECT quantity INTO v_inventory
  FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code;

  SELECT count(*) INTO v_pending_count
  FROM public.actions
  WHERE nation_id = p_nation_id
    AND status = 'pending'
    AND type = 'place_shop_item'
    AND payload ->> 'item_code' = p_item_code;

  IF COALESCE(v_inventory, 0) <= v_pending_count THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No unreserved units of this item remain in your inventory.';
  END IF;

  SELECT * INTO v_anchor
  FROM public.map_tiles
  WHERE id = p_tile_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'The selected map tile does not exist.';
  END IF;

  SELECT string_agg(
    format('(%s,%s)', v_anchor.q + offsets.dq, v_anchor.r + offsets.dr),
    ', ' ORDER BY offsets.dq, offsets.dr
  ) INTO v_conflicting_tiles
  FROM public.shop_hex_offsets offsets
  LEFT JOIN public.map_tiles mt
    ON mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr
  WHERE offsets.item_code = p_item_code
    AND (mt.id IS NULL OR mt.nation_id IS DISTINCT FROM p_nation_id);

  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot request placement: footprint tiles not owned by your nation: %s.', v_conflicting_tiles);
  END IF;

  SELECT string_agg(format('(%s,%s)', mt.q, mt.r), ', ' ORDER BY mt.q, mt.r)
  INTO v_conflicting_tiles
  FROM public.nation_structures ns
  JOIN public.map_tiles mt ON mt.id = ns.tile_id
  JOIN public.shop_hex_offsets offsets
    ON offsets.item_code = p_item_code
   AND mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr;

  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot request placement: footprint tiles already occupied: %s.', v_conflicting_tiles);
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.actions pending
    JOIN public.map_tiles pending_anchor
      ON pending_anchor.id = (pending.payload ->> 'tile_id')::uuid
    JOIN public.shop_hex_offsets pending_offsets
      ON pending_offsets.item_code = pending.payload ->> 'item_code'
    JOIN public.shop_hex_offsets requested_offsets
      ON requested_offsets.item_code = p_item_code
    WHERE pending.nation_id = p_nation_id
      AND pending.status = 'pending'
      AND pending.type = 'place_shop_item'
      AND pending_anchor.q + pending_offsets.dq = v_anchor.q + requested_offsets.dq
      AND pending_anchor.r + pending_offsets.dr = v_anchor.r + requested_offsets.dr
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Another placement request already reserves part of this footprint.';
  END IF;

  INSERT INTO public.actions (nation_id, user_id, type, payload, status)
  VALUES (
    p_nation_id,
    auth.jwt() ->> 'sub',
    'place_shop_item',
    jsonb_build_object('item_code', p_item_code, 'tile_id', p_tile_id),
    'pending'
  )
  RETURNING id INTO v_action_id;

  RETURN jsonb_build_object('action_id', v_action_id, 'status', 'pending');
END;
$$;

CREATE OR REPLACE FUNCTION public.apply_shop_placement(
  p_nation_id integer,
  p_item_code text,
  p_tile_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_item public.shop_items%ROWTYPE;
  v_anchor public.map_tiles%ROWTYPE;
  v_inventory integer;
  v_conflicting_tiles text;
BEGIN
  SELECT * INTO v_item
  FROM public.shop_items
  WHERE code = p_item_code AND active AND category = 'structure'
  FOR SHARE;

  IF NOT FOUND OR v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Shop structure is no longer available.';
  END IF;

  SELECT * INTO v_anchor FROM public.map_tiles WHERE id = p_tile_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Placement tile no longer exists.';
  END IF;

  SELECT quantity INTO v_inventory
  FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code
  FOR UPDATE;

  IF COALESCE(v_inventory, 0) < 1 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No purchased units remain in inventory.';
  END IF;

  SELECT string_agg(
    format('(%s,%s)', v_anchor.q + offsets.dq, v_anchor.r + offsets.dr),
    ', ' ORDER BY offsets.dq, offsets.dr
  ) INTO v_conflicting_tiles
  FROM public.shop_hex_offsets offsets
  LEFT JOIN public.map_tiles mt
    ON mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr
  WHERE offsets.item_code = p_item_code
    AND (mt.id IS NULL OR mt.nation_id IS DISTINCT FROM p_nation_id);

  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint tiles are no longer owned by this nation: %s.', v_conflicting_tiles);
  END IF;

  SELECT string_agg(format('(%s,%s)', mt.q, mt.r), ', ' ORDER BY mt.q, mt.r)
  INTO v_conflicting_tiles
  FROM public.nation_structures ns
  JOIN public.map_tiles mt ON mt.id = ns.tile_id
  JOIN public.shop_hex_offsets offsets
    ON offsets.item_code = p_item_code
   AND mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr;

  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint tiles became occupied before approval: %s.', v_conflicting_tiles);
  END IF;

  UPDATE public.nation_inventory
  SET quantity = quantity - 1, updated_at = now()
  WHERE nation_id = p_nation_id AND item_code = p_item_code;

  INSERT INTO public.nation_structures (
    id, nation_id, tile_id, structure_type, quantity, shop_item_code
  ) VALUES (
    gen_random_uuid(), p_nation_id, p_tile_id, v_item.placement_type, 1, p_item_code
  );

  IF v_item.effect_stat = 'gold_mines' THEN
    UPDATE public.nations
    SET gold_mines = COALESCE(gold_mines, 0) + 1,
        gold_income = (COALESCE(gold_mines, 0) + 1) * v_item.effect_value_per_item,
        gold_max = GREATEST(COALESCE(gold_max, 0), 20000),
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_pumps' THEN
    UPDATE public.nations
    SET elixir_pumps = COALESCE(elixir_pumps, 0) + 1,
        elixir_income = (COALESCE(elixir_pumps, 0) + 1) * v_item.effect_value_per_item,
        elixir_max = GREATEST(COALESCE(elixir_max, 0), 20000),
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_storage' THEN
    UPDATE public.nations
    SET elixir_storage = COALESCE(elixir_storage, 0) + 1,
        elixir_max = GREATEST(COALESCE(elixir_max, 0), 20000),
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'm_bases' THEN
    UPDATE public.nations
    SET m_bases = COALESCE(m_bases, 0) + 1,
        m_units_max = (COALESCE(m_bases, 0) + 1) * v_item.effect_value_per_item,
        updated_at = now()
    WHERE id = p_nation_id;
  END IF;
END;
$$;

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
  action_type text;
  action_nation_id integer;
  action_payload jsonb;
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
  INTO current_status, action_type, action_nation_id, action_payload
  FROM public.actions a
  WHERE a.id = review_action.action_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'action not found';
  END IF;

  IF current_status <> 'pending' THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'action has already been reviewed';
  END IF;

  IF action_type = 'place_shop_item' AND new_status = 'accepted' THEN
    PERFORM public.apply_shop_placement(
      action_nation_id,
      action_payload ->> 'item_code',
      (action_payload ->> 'tile_id')::uuid
    );
    UPDATE public.actions
    SET status = 'applied', applied_at = now()
    WHERE id = review_action.action_id;
  ELSE
    UPDATE public.actions
    SET status = new_status, applied_at = CASE WHEN new_status = 'rejected' THEN now() ELSE applied_at END
    WHERE id = review_action.action_id;
  END IF;

  INSERT INTO public.action_audit (
    action_id, admin_user_id, previous_status, new_status, reason
  ) VALUES (
    review_action.action_id, review_action.admin_user_id, current_status,
    new_status, trim(review_action.reason)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.apply_shop_placement(integer, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_shop_placement(integer, text, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) TO service_role;
