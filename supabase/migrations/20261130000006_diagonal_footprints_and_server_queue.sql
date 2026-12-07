DELETE FROM public.shop_hex_offsets
WHERE item_code IN ('gold_mine', 'territory_tile');

INSERT INTO public.shop_hex_offsets (item_code, dq, dr) VALUES
  ('gold_mine', 0, -1),
  ('gold_mine', 0, 0),
  ('gold_mine', 0, 1),
  ('territory_tile', 0, -1),
  ('territory_tile', 0, 0),
  ('territory_tile', 0, 1);

REVOKE EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.queue_shop_placement(
  p_nation_id integer,
  p_item_code text,
  p_tile_id uuid,
  p_user_id text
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
  IF p_user_id IS NULL OR p_tile_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Nation owner and map tile are required.';
  END IF;

  SELECT * INTO v_nation
  FROM public.nations
  WHERE id = p_nation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.';
  END IF;

  IF v_nation.user_id IS DISTINCT FROM p_user_id THEN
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

  SELECT * INTO v_anchor FROM public.map_tiles WHERE id = p_tile_id;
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
    p_user_id,
    'place_shop_item',
    jsonb_build_object('item_code', p_item_code, 'tile_id', p_tile_id),
    'pending'
  )
  RETURNING id INTO v_action_id;

  RETURN jsonb_build_object('action_id', v_action_id, 'status', 'pending');
END;
$$;

REVOKE EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid, text) TO service_role;
