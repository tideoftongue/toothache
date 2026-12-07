ALTER TABLE public.nation_structures
  ADD COLUMN IF NOT EXISTS shop_item_code text REFERENCES public.shop_items(code);

CREATE OR REPLACE FUNCTION public.place_shop_item(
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
  v_unowned_tiles text;
  v_occupied_tiles text;
  v_structure_type text;
BEGIN
  IF p_tile_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Choose a map tile for placement.';
  END IF;

  SELECT * INTO v_nation
  FROM public.nations
  WHERE id = p_nation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.';
  END IF;

  IF v_nation.user_id <> (auth.jwt() ->> 'sub') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'This nation belongs to another user.';
  END IF;

  SELECT * INTO v_item
  FROM public.shop_items
  WHERE code = p_item_code AND active;

  IF NOT FOUND OR v_item.category <> 'structure' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'This shop structure is not available.';
  END IF;

  IF v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'This item cannot be placed on the map.';
  END IF;

  SELECT quantity INTO v_inventory
  FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code
  FOR UPDATE;

  IF COALESCE(v_inventory, 0) < 1 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No units of this item remain in your inventory.';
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
  ) INTO v_unowned_tiles
  FROM public.shop_hex_offsets offsets
  LEFT JOIN public.map_tiles mt
    ON mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr
  WHERE offsets.item_code = p_item_code
    AND (mt.id IS NULL OR mt.nation_id IS DISTINCT FROM p_nation_id);

  IF v_unowned_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot place here: footprint tiles not owned by your nation: %s.', v_unowned_tiles);
  END IF;

  SELECT string_agg(
    format('(%s,%s)', mt.q, mt.r),
    ', ' ORDER BY mt.q, mt.r
  ) INTO v_occupied_tiles
  FROM public.nation_structures ns
  JOIN public.map_tiles mt ON mt.id = ns.tile_id
  JOIN public.shop_hex_offsets offsets
    ON offsets.item_code = p_item_code
   AND mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr;

  IF v_occupied_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot place here: footprint tiles already occupied: %s.', v_occupied_tiles);
  END IF;

  UPDATE public.nation_inventory
  SET quantity = quantity - 1,
      updated_at = now()
  WHERE nation_id = p_nation_id
    AND item_code = p_item_code;

  v_structure_type := v_item.placement_type;

  INSERT INTO public.nation_structures (
    id, nation_id, tile_id, structure_type, quantity, shop_item_code
  ) VALUES (
    gen_random_uuid(), p_nation_id, p_tile_id, v_structure_type, 1, p_item_code
  )
  ON CONFLICT (nation_id, tile_id, structure_type)
  DO UPDATE SET quantity = public.nation_structures.quantity + 1,
                shop_item_code = EXCLUDED.shop_item_code;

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

  RETURN jsonb_build_object(
    'item_code', p_item_code,
    'placement_type', v_structure_type,
    'tile_id', p_tile_id,
    'placed', true
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) TO authenticated, service_role;
