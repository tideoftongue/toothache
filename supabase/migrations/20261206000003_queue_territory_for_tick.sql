CREATE OR REPLACE FUNCTION public.purchase_shop_item(
  p_nation_id integer,
  p_item_code text,
  p_quantity integer,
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
  v_gold_paid integer;
  v_elixir_paid integer;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
BEGIN
  IF p_user_id IS NULL OR p_quantity < 1 OR p_quantity > 100 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Valid owner and quantity are required.';
  END IF;

  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.';
  END IF;
  IF v_nation.user_id IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'This nation belongs to another user.';
  END IF;

  SELECT * INTO v_item FROM public.shop_items WHERE code = p_item_code AND active;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Shop item is not available.';
  END IF;
  IF v_item.category = 'territory' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Territory purchases must be submitted for admin review from the map.';
  END IF;
  IF p_tile_id IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Choose a map tile only when submitting a placement request.';
  END IF;

  v_gold_paid := v_item.gold_cost * p_quantity;
  v_elixir_paid := v_item.elixir_cost * p_quantity;
  IF COALESCE(v_nation.gold, 0) < v_gold_paid OR COALESCE(v_nation.elixir, 0) < v_elixir_paid THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'insufficient funds';
  END IF;

  UPDATE public.nations
  SET gold = gold - v_gold_paid, elixir = elixir - v_elixir_paid, updated_at = now()
  WHERE id = p_nation_id;

  IF v_item.category IN ('structure', 'unit') THEN
    INSERT INTO public.nation_inventory (nation_id, item_code, quantity)
    VALUES (p_nation_id, p_item_code, p_quantity)
    ON CONFLICT (nation_id, item_code)
    DO UPDATE SET quantity = public.nation_inventory.quantity + EXCLUDED.quantity,
                  updated_at = now();
  END IF;

  INSERT INTO public.shop_purchase_log (
    nation_id, item_code, quantity, gold_paid, elixir_paid, cycle_key
  ) VALUES (p_nation_id, p_item_code, p_quantity, v_gold_paid, v_elixir_paid, v_cycle);

  RETURN jsonb_build_object(
    'item_code', p_item_code,
    'quantity', p_quantity,
    'gold_paid', v_gold_paid,
    'elixir_paid', v_elixir_paid,
    'cycle_key', v_cycle
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.queue_territory_purchase(
  p_nation_id integer,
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
  v_reserved_count integer;
  v_week_count integer;
  v_cell_count integer;
  v_new_cells integer;
  v_conflicting_tiles text;
  v_action_id uuid;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
BEGIN
  IF p_user_id IS NULL OR p_tile_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Nation owner and map tile are required.';
  END IF;

  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.';
  END IF;
  IF v_nation.user_id IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'This nation belongs to another user.';
  END IF;

  SELECT * INTO v_item FROM public.shop_items
  WHERE code = 'territory_tile' AND active AND category = 'territory';
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Territory Tile is not available.';
  END IF;

  SELECT count(*) INTO v_reserved_count
  FROM public.actions
  WHERE nation_id = p_nation_id
    AND status IN ('pending', 'accepted')
    AND type = 'place_shop_item'
    AND payload ->> 'item_code' = 'territory_tile';

  IF COALESCE(v_nation.gold, 0) < (v_reserved_count + 1) * v_item.gold_cost THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Insufficient unreserved gold for this territory purchase.';
  END IF;

  SELECT count(*) INTO v_cell_count
  FROM public.shop_footprint_cells('territory_tile', p_tile_id);
  IF v_cell_count <> v_item.footprint_hexes THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'The complete territory footprint is outside the map.';
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells('territory_tile', p_tile_id) cells
  JOIN public.map_tiles tile ON tile.id = cells.tile_id
  WHERE tile.nation_id IS NOT NULL AND tile.nation_id <> p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Territory footprint unavailable at: %s.', v_conflicting_tiles);
  END IF;

  SELECT count(*) INTO v_new_cells
  FROM public.shop_footprint_cells('territory_tile', p_tile_id) cells
  JOIN public.map_tiles tile ON tile.id = cells.tile_id
  WHERE tile.nation_id IS NULL;
  IF v_new_cells = 0 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'All tiles in this territory footprint are already owned.';
  END IF;

  SELECT count(*) INTO v_week_count
  FROM public.shop_purchase_log
  WHERE nation_id = p_nation_id AND item_code = 'territory_tile' AND cycle_key = v_cycle;
  IF v_week_count + v_reserved_count + 1 > COALESCE(v_item.max_per_week, 2147483647) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Weekly territory limit reached.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.actions pending
    CROSS JOIN LATERAL public.shop_footprint_cells(
      'territory_tile', (pending.payload ->> 'tile_id')::uuid
    ) pending_cell
    CROSS JOIN LATERAL public.shop_footprint_cells('territory_tile', p_tile_id) requested_cell
    WHERE pending.nation_id = p_nation_id
      AND pending.status IN ('pending', 'accepted')
      AND pending.type = 'place_shop_item'
      AND pending.payload ->> 'item_code' = 'territory_tile'
      AND pending_cell.tile_id = requested_cell.tile_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Another territory request already reserves part of this footprint.';
  END IF;

  INSERT INTO public.actions (nation_id, user_id, type, payload, status)
  VALUES (
    p_nation_id,
    p_user_id,
    'place_shop_item',
    jsonb_build_object('item_code', 'territory_tile', 'tile_id', p_tile_id),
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
  v_nation public.nations%ROWTYPE;
  v_item public.shop_items%ROWTYPE;
  v_inventory integer;
  v_cell_count integer;
  v_new_cells integer;
  v_reserved_count integer;
  v_week_count integer;
  v_conflicting_tiles text;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
BEGIN
  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation no longer exists.';
  END IF;

  SELECT * INTO v_item FROM public.shop_items
  WHERE code = p_item_code AND active
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Shop item is no longer available.';
  END IF;

  SELECT count(*) INTO v_cell_count
  FROM public.shop_footprint_cells(p_item_code, p_tile_id);
  IF v_cell_count <> v_item.footprint_hexes THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'The complete item footprint is outside the map.';
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.map_tiles tile ON tile.id = cells.tile_id
  WHERE tile.nation_id IS NOT NULL AND tile.nation_id <> p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint tiles are owned by another nation: %s.', v_conflicting_tiles);
  END IF;

  IF p_item_code = 'territory_tile' THEN
    SELECT count(*) INTO v_new_cells
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    JOIN public.map_tiles tile ON tile.id = cells.tile_id
    WHERE tile.nation_id IS NULL;
    IF v_new_cells = 0 THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'All tiles in this territory footprint are already owned.';
    END IF;

    IF COALESCE(v_nation.gold, 0) < v_item.gold_cost THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Nation no longer has enough gold for this territory purchase.';
    END IF;

    SELECT count(*) INTO v_week_count FROM public.shop_purchase_log
    WHERE nation_id = p_nation_id AND item_code = p_item_code AND cycle_key = v_cycle;
    SELECT count(*) INTO v_reserved_count FROM public.actions
    WHERE nation_id = p_nation_id
      AND status = 'accepted'
      AND type = 'place_shop_item'
      AND payload ->> 'item_code' = p_item_code;
    IF v_week_count + v_reserved_count > COALESCE(v_item.max_per_week, 2147483647) THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Weekly territory limit reached before tick.';
    END IF;

    PERFORM tile.id
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    JOIN public.map_tiles tile ON tile.id = cells.tile_id
    ORDER BY tile.id
    FOR UPDATE OF tile;

    UPDATE public.map_tiles tile
    SET nation_id = p_nation_id
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    WHERE tile.id = cells.tile_id;

    UPDATE public.nations
    SET gold = gold - v_item.gold_cost,
        updated_at = now()
    WHERE id = p_nation_id;

    INSERT INTO public.shop_purchase_log (
      nation_id, item_code, quantity, gold_paid, elixir_paid, cycle_key, anchor_tile_id
    ) VALUES (p_nation_id, p_item_code, 1, v_item.gold_cost, 0, v_cycle, p_tile_id);
    RETURN;
  END IF;

  IF v_item.category NOT IN ('structure', 'unit') OR v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'This item cannot be placed.';
  END IF;

  SELECT quantity INTO v_inventory FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code FOR UPDATE;
  IF COALESCE(v_inventory, 0) < 1 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No purchased units remain in inventory.';
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.map_tiles tile ON tile.id = cells.tile_id
  WHERE tile.nation_id IS DISTINCT FROM p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint tiles are not owned by this nation: %s.', v_conflicting_tiles);
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.nation_structures ns ON ns.tile_id = cells.tile_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint became occupied before approval: %s.', v_conflicting_tiles);
  END IF;

  UPDATE public.nation_inventory SET quantity = quantity - 1, updated_at = now()
  WHERE nation_id = p_nation_id AND item_code = p_item_code;
  INSERT INTO public.nation_structures (
    id, nation_id, tile_id, structure_type, quantity, shop_item_code
  ) VALUES (
    gen_random_uuid(), p_nation_id, p_tile_id, v_item.placement_type, 1, p_item_code
  );

  IF v_item.effect_stat = 'gold_mines' THEN
    UPDATE public.nations SET gold_mines = COALESCE(gold_mines, 0) + 1,
      gold_income = (COALESCE(gold_mines, 0) + 1) * v_item.effect_value_per_item, updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_pumps' THEN
    UPDATE public.nations SET elixir_pumps = COALESCE(elixir_pumps, 0) + 1,
      elixir_income = (COALESCE(elixir_pumps, 0) + 1) * v_item.effect_value_per_item, updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'gold_storage' THEN
    UPDATE public.nations SET gold_storage = COALESCE(gold_storage, 0) + 1,
      gold_max = (COALESCE(gold_storage, 0) + 1) * v_item.effect_value_per_item, updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_storage' THEN
    UPDATE public.nations SET elixir_storage = COALESCE(elixir_storage, 0) + 1,
      elixir_max = GREATEST(20000, (COALESCE(elixir_storage, 0) + 1) * v_item.effect_value_per_item), updated_at = now()
    WHERE id = p_nation_id;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.queue_territory_purchase(integer, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.queue_territory_purchase(integer, uuid, text) TO service_role;
REVOKE EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid, text) TO service_role;
