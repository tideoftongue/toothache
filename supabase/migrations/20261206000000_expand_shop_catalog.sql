ALTER TABLE public.nations
  ADD COLUMN IF NOT EXISTS gold_storage integer NOT NULL DEFAULT 0;

ALTER TABLE public.shop_items
  ADD COLUMN IF NOT EXISTS roleplay_only boolean NOT NULL DEFAULT false;

ALTER TABLE public.shop_hex_offsets
  ADD COLUMN IF NOT EXISTS anchor_parity smallint NOT NULL DEFAULT -1;

ALTER TABLE public.shop_hex_offsets
  DROP CONSTRAINT IF EXISTS shop_hex_offsets_pkey;

ALTER TABLE public.shop_hex_offsets
  ADD CONSTRAINT shop_hex_offsets_pkey PRIMARY KEY (item_code, anchor_parity, dq, dr);

ALTER TABLE public.shop_hex_offsets
  ADD CONSTRAINT shop_hex_offsets_anchor_parity_check CHECK (anchor_parity IN (-1, 0, 1));

INSERT INTO public.shop_items (
  code, name, category, gold_cost, elixir_cost, footprint_hexes,
  weekly_gold_income, weekly_elixir_income, max_per_week, active,
  placement_type, effect_stat, effect_value_per_item, roleplay_only
) VALUES
  ('territory_tile', 'Territory Tile', 'territory', 5000, 0, 3, 0, 0, 20, true, NULL, NULL, 0, false),
  ('gold_mine', 'Gold Mine', 'structure', 2000, 0, 3, 2000, 0, NULL, true, 'build_gold_mine', 'gold_mines', 2000, false),
  ('elixir_pump', 'Elixir Pump', 'structure', 2000, 0, 3, 0, 2000, NULL, true, 'build_elixir_pump', 'elixir_pumps', 2000, false),
  ('wall', 'Wall', 'structure', 1000, 0, 1, 0, 0, NULL, true, 'build_wall', NULL, 0, true),
  ('gold_storage', 'Gold Storage', 'structure', 10000, 0, 7, 0, 0, NULL, true, 'build_gold_storage', 'gold_storage', 20000, false),
  ('elixir_storage', 'Elixir Storage', 'structure', 10000, 0, 7, 0, 0, NULL, true, 'build_elixir_storage', 'elixir_storage', 20000, false),
  ('military_base', 'Military Base', 'structure', 15000, 0, 7, 0, 0, NULL, true, 'build_m_base', NULL, 0, true),
  ('citadel', 'Citadel', 'structure', 10000, 0, 7, 0, 0, NULL, true, 'build_citadel', NULL, 0, true),
  ('iron_dome', 'Iron Dome', 'structure', 50000, 0, 7, 0, 0, NULL, true, 'build_iron_dome', NULL, 0, true),
  ('artillery_unit', 'Artillery Unit', 'unit', 50000, 0, 7, 0, 0, NULL, true, 'place_artillery', NULL, 0, true),
  ('military_unit', 'Military Unit', 'unit', 0, 2000, 1, 0, 0, NULL, true, 'place_military_unit', NULL, 0, true)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  category = EXCLUDED.category,
  gold_cost = EXCLUDED.gold_cost,
  elixir_cost = EXCLUDED.elixir_cost,
  footprint_hexes = EXCLUDED.footprint_hexes,
  weekly_gold_income = EXCLUDED.weekly_gold_income,
  weekly_elixir_income = EXCLUDED.weekly_elixir_income,
  max_per_week = EXCLUDED.max_per_week,
  active = EXCLUDED.active,
  placement_type = EXCLUDED.placement_type,
  effect_stat = EXCLUDED.effect_stat,
  effect_value_per_item = EXCLUDED.effect_value_per_item,
  roleplay_only = EXCLUDED.roleplay_only;

DELETE FROM public.shop_hex_offsets
WHERE item_code IN (
  'territory_tile', 'gold_mine', 'elixir_pump', 'wall', 'gold_storage',
  'elixir_storage', 'military_base', 'citadel', 'iron_dome',
  'artillery_unit', 'military_unit'
);

INSERT INTO public.shop_hex_offsets (item_code, anchor_parity, dq, dr) VALUES
  ('territory_tile', -1, 0, -1), ('territory_tile', -1, 0, 0), ('territory_tile', -1, 0, 1),
  ('gold_mine', -1, 0, -1), ('gold_mine', -1, 0, 0), ('gold_mine', -1, 0, 1),
  ('elixir_pump', -1, 0, -1), ('elixir_pump', -1, 0, 0), ('elixir_pump', -1, 0, 1),
  ('wall', -1, 0, 0),
  ('military_unit', -1, 0, 0),
  ('gold_storage', 0, -1, 0), ('gold_storage', 0, 0, 0), ('gold_storage', 0, 1, 0),
  ('gold_storage', 0, -1, -1), ('gold_storage', 0, 0, -1), ('gold_storage', 0, -1, 1), ('gold_storage', 0, 0, 1),
  ('gold_storage', 1, -1, 0), ('gold_storage', 1, 0, 0), ('gold_storage', 1, 1, 0),
  ('gold_storage', 1, 0, -1), ('gold_storage', 1, 1, -1), ('gold_storage', 1, 0, 1), ('gold_storage', 1, 1, 1),
  ('elixir_storage', 0, -1, 0), ('elixir_storage', 0, 0, 0), ('elixir_storage', 0, 1, 0),
  ('elixir_storage', 0, -1, -1), ('elixir_storage', 0, 0, -1), ('elixir_storage', 0, -1, 1), ('elixir_storage', 0, 0, 1),
  ('elixir_storage', 1, -1, 0), ('elixir_storage', 1, 0, 0), ('elixir_storage', 1, 1, 0),
  ('elixir_storage', 1, 0, -1), ('elixir_storage', 1, 1, -1), ('elixir_storage', 1, 0, 1), ('elixir_storage', 1, 1, 1),
  ('military_base', 0, -1, 0), ('military_base', 0, 0, 0), ('military_base', 0, 1, 0),
  ('military_base', 0, -1, -1), ('military_base', 0, 0, -1), ('military_base', 0, -1, 1), ('military_base', 0, 0, 1),
  ('military_base', 1, -1, 0), ('military_base', 1, 0, 0), ('military_base', 1, 1, 0),
  ('military_base', 1, 0, -1), ('military_base', 1, 1, -1), ('military_base', 1, 0, 1), ('military_base', 1, 1, 1),
  ('citadel', 0, -1, 0), ('citadel', 0, 0, 0), ('citadel', 0, 1, 0),
  ('citadel', 0, -1, -1), ('citadel', 0, 0, -1), ('citadel', 0, -1, 1), ('citadel', 0, 0, 1),
  ('citadel', 1, -1, 0), ('citadel', 1, 0, 0), ('citadel', 1, 1, 0),
  ('citadel', 1, 0, -1), ('citadel', 1, 1, -1), ('citadel', 1, 0, 1), ('citadel', 1, 1, 1),
  ('iron_dome', 0, -1, 0), ('iron_dome', 0, 0, 0), ('iron_dome', 0, 1, 0),
  ('iron_dome', 0, -1, -1), ('iron_dome', 0, 0, -1), ('iron_dome', 0, -1, 1), ('iron_dome', 0, 0, 1),
  ('iron_dome', 1, -1, 0), ('iron_dome', 1, 0, 0), ('iron_dome', 1, 1, 0),
  ('iron_dome', 1, 0, -1), ('iron_dome', 1, 1, -1), ('iron_dome', 1, 0, 1), ('iron_dome', 1, 1, 1),
  ('artillery_unit', 0, -1, 0), ('artillery_unit', 0, 0, 0), ('artillery_unit', 0, 1, 0),
  ('artillery_unit', 0, -1, -1), ('artillery_unit', 0, 0, -1), ('artillery_unit', 0, -1, 1), ('artillery_unit', 0, 0, 1),
  ('artillery_unit', 1, -1, 0), ('artillery_unit', 1, 0, 0), ('artillery_unit', 1, 1, 0),
  ('artillery_unit', 1, 0, -1), ('artillery_unit', 1, 1, -1), ('artillery_unit', 1, 0, 1), ('artillery_unit', 1, 1, 1);

CREATE OR REPLACE FUNCTION public.shop_footprint_cells(
  p_item_code text,
  p_anchor_tile_id uuid
)
RETURNS TABLE(tile_id uuid, q integer, r integer)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT tile.id, tile.q, tile.r
  FROM public.map_tiles anchor
  JOIN public.shop_hex_offsets offsets
    ON offsets.item_code = p_item_code
   AND offsets.anchor_parity IN (-1, ((mod(anchor.r, 2) + 2) % 2)::smallint)
  JOIN public.map_tiles tile
    ON tile.q = anchor.q + offsets.dq
   AND tile.r = anchor.r + offsets.dr
  WHERE anchor.id = p_anchor_tile_id;
$$;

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
  v_inventory integer;
  v_pending_count integer;
  v_cell_count integer;
  v_conflicting_tiles text;
  v_action_id uuid;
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
  WHERE code = p_item_code AND active AND category IN ('structure', 'unit');
  IF NOT FOUND OR v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'This shop item is not available for placement.';
  END IF;

  SELECT quantity INTO v_inventory FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code;
  SELECT count(*) INTO v_pending_count FROM public.actions
  WHERE nation_id = p_nation_id AND status = 'pending'
    AND type = 'place_shop_item' AND payload ->> 'item_code' = p_item_code;
  IF COALESCE(v_inventory, 0) <= v_pending_count THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No unreserved units of this item remain in your inventory.';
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
  WHERE tile.nation_id IS DISTINCT FROM p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot request placement: footprint tiles not owned by your nation: %s.', v_conflicting_tiles);
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.nation_structures ns ON ns.tile_id = cells.tile_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Cannot request placement: footprint tiles already occupied: %s.', v_conflicting_tiles);
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.actions pending
    CROSS JOIN LATERAL public.shop_footprint_cells(
      pending.payload ->> 'item_code', (pending.payload ->> 'tile_id')::uuid
    ) pending_cell
    CROSS JOIN LATERAL public.shop_footprint_cells(p_item_code, p_tile_id) requested_cell
    WHERE pending.nation_id = p_nation_id AND pending.status = 'pending'
      AND pending.type = 'place_shop_item'
      AND pending_cell.tile_id = requested_cell.tile_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'Another placement request already reserves part of this footprint.';
  END IF;

  INSERT INTO public.actions (nation_id, user_id, type, payload, status)
  VALUES (p_nation_id, p_user_id, 'place_shop_item',
    jsonb_build_object('item_code', p_item_code, 'tile_id', p_tile_id), 'pending')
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
  v_conflicting_tiles text;
BEGIN
  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation no longer exists.';
  END IF;

  SELECT * INTO v_item FROM public.shop_items
  WHERE code = p_item_code AND active AND category IN ('structure', 'unit')
  FOR SHARE;
  IF NOT FOUND OR v_item.placement_type IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Shop item is no longer available.';
  END IF;

  SELECT quantity INTO v_inventory FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code FOR UPDATE;
  IF COALESCE(v_inventory, 0) < 1 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'No purchased units remain in inventory.';
  END IF;

  SELECT count(*) INTO v_cell_count FROM public.shop_footprint_cells(p_item_code, p_tile_id);
  IF v_cell_count <> v_item.footprint_hexes THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'The complete item footprint is outside the map.';
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.map_tiles tile ON tile.id = cells.tile_id
  WHERE tile.nation_id IS DISTINCT FROM p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
      format('Footprint tiles are no longer owned by this nation: %s.', v_conflicting_tiles);
  END IF;

  SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
  INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
  JOIN public.nation_structures ns ON ns.tile_id = cells.tile_id;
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
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_pumps' THEN
    UPDATE public.nations
    SET elixir_pumps = COALESCE(elixir_pumps, 0) + 1,
        elixir_income = (COALESCE(elixir_pumps, 0) + 1) * v_item.effect_value_per_item,
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'gold_storage' THEN
    UPDATE public.nations
    SET gold_storage = COALESCE(gold_storage, 0) + 1,
        gold_max = GREATEST(20000, (COALESCE(gold_storage, 0) + 1) * v_item.effect_value_per_item,
                            COALESCE(gold_mines, 0) * 500),
        updated_at = now()
    WHERE id = p_nation_id;
  ELSIF v_item.effect_stat = 'elixir_storage' THEN
    UPDATE public.nations
    SET elixir_storage = COALESCE(elixir_storage, 0) + 1,
        elixir_max = GREATEST(20000, (COALESCE(elixir_storage, 0) + 1) * v_item.effect_value_per_item,
                              COALESCE(elixir_pumps, 0) * 500),
        updated_at = now()
    WHERE id = p_nation_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.purchase_shop_item(
  p_nation_id integer,
  p_item_code text,
  p_quantity integer DEFAULT 1,
  p_tile_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_nation public.nations%ROWTYPE;
  v_item public.shop_items%ROWTYPE;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
  v_week_count integer;
  v_gold_paid integer;
  v_elixir_paid integer;
  v_cell_count integer;
  v_conflicting_tiles text;
  v_new_tiles integer;
BEGIN
  IF p_quantity < 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'quantity must be positive';
  END IF;

  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'nation not found';
  END IF;
  IF v_nation.user_id IS DISTINCT FROM (auth.jwt() ->> 'sub') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'nation belongs to another user';
  END IF;

  SELECT * INTO v_item FROM public.shop_items WHERE code = p_item_code AND active;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'shop item not found';
  END IF;

  v_gold_paid := v_item.gold_cost * p_quantity;
  v_elixir_paid := v_item.elixir_cost * p_quantity;
  IF COALESCE(v_nation.gold, 0) < v_gold_paid OR COALESCE(v_nation.elixir, 0) < v_elixir_paid THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'insufficient funds';
  END IF;

  IF v_item.category = 'territory' THEN
    IF p_quantity <> 1 OR p_tile_id IS NULL THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'territory purchase requires one anchor tile';
    END IF;

    SELECT count(*) INTO v_cell_count FROM public.shop_footprint_cells(p_item_code, p_tile_id);
    IF v_cell_count <> v_item.footprint_hexes THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'The complete territory footprint is outside the map.';
    END IF;

    SELECT string_agg(format('(%s,%s)', cells.q, cells.r), ', ' ORDER BY cells.r, cells.q)
    INTO v_conflicting_tiles
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    JOIN public.map_tiles tile ON tile.id = cells.tile_id
    WHERE tile.nation_id IS NOT NULL AND tile.nation_id <> p_nation_id;
    IF v_conflicting_tiles IS NOT NULL THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
        format('Territory footprint is unavailable at: %s.', v_conflicting_tiles);
    END IF;

    SELECT count(*) INTO v_new_tiles
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    JOIN public.map_tiles tile ON tile.id = cells.tile_id
    WHERE tile.nation_id IS NULL;
    IF v_new_tiles = 0 THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'All tiles in this territory footprint are already owned.';
    END IF;

    PERFORM tile.id
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    JOIN public.map_tiles tile ON tile.id = cells.tile_id
    ORDER BY tile.id
    FOR UPDATE OF tile;

    SELECT count(*) INTO v_week_count FROM public.shop_purchase_log
    WHERE nation_id = p_nation_id AND item_code = p_item_code AND cycle_key = v_cycle;
    IF v_week_count + p_quantity > COALESCE(v_item.max_per_week, 2147483647) THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'weekly territory limit reached';
    END IF;

    UPDATE public.map_tiles tile
    SET nation_id = p_nation_id
    FROM public.shop_footprint_cells(p_item_code, p_tile_id) cells
    WHERE tile.id = cells.tile_id;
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
    nation_id, item_code, quantity, gold_paid, elixir_paid, cycle_key, anchor_tile_id
  ) VALUES (
    p_nation_id, p_item_code, p_quantity, v_gold_paid, v_elixir_paid, v_cycle,
    CASE WHEN v_item.category = 'territory' THEN p_tile_id ELSE NULL END
  );

  RETURN jsonb_build_object(
    'item_code', p_item_code, 'quantity', p_quantity, 'gold_paid', v_gold_paid,
    'elixir_paid', v_elixir_paid, 'cycle_key', v_cycle,
    'anchor_tile_id', CASE WHEN v_item.category = 'territory' THEN p_tile_id ELSE NULL END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.process_world_tick()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rec_action RECORD;
  rec_nation RECORD;
  v_applied_count integer := 0;
  v_rejected_count integer := 0;
  v_processed_count integer := 0;
  v_cost_gold integer;
  v_cost_elixir integer;
  v_count integer;
  v_tile_id uuid;
  v_structure_type text;
BEGIN
  FOR rec_action IN
    SELECT a.* FROM public.actions a
    WHERE a.status = 'accepted'
    ORDER BY a.submitted_at ASC
  LOOP
    v_processed_count := v_processed_count + 1;
    SELECT * INTO rec_nation FROM public.nations WHERE id = rec_action.nation_id FOR UPDATE;

    IF NOT FOUND OR rec_nation.is_paused THEN
      UPDATE public.actions SET status = 'rejected', applied_at = now() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    v_count := COALESCE((rec_action.payload ->> 'count')::integer, 1);
    v_tile_id := NULLIF(rec_action.payload ->> 'tile_id', '')::uuid;
    v_structure_type := rec_action.type;

    IF v_count < 1 OR v_count > 100 OR v_tile_id IS NULL THEN
      UPDATE public.actions SET status = 'rejected', applied_at = now() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    v_cost_gold := 0;
    v_cost_elixir := 0;
    IF rec_action.type = 'build_gold_mine' THEN
      v_cost_gold := 100 * v_count;
    ELSIF rec_action.type = 'build_elixir_pump' THEN
      v_cost_gold := 100 * v_count;
    ELSIF rec_action.type = 'build_elixir_storage' THEN
      v_cost_gold := 80 * v_count;
    ELSIF rec_action.type = 'build_m_base' THEN
      v_cost_gold := 200 * v_count;
      v_cost_elixir := 50 * v_count;
    ELSE
      UPDATE public.actions SET status = 'rejected', applied_at = now() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    IF COALESCE(rec_nation.gold, 0) < v_cost_gold OR COALESCE(rec_nation.elixir, 0) < v_cost_elixir THEN
      UPDATE public.actions SET status = 'rejected', applied_at = now() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    UPDATE public.nations
    SET gold = COALESCE(gold, 0) - v_cost_gold,
        elixir = COALESCE(elixir, 0) - v_cost_elixir,
        gold_mines = COALESCE(gold_mines, 0) + CASE WHEN rec_action.type = 'build_gold_mine' THEN v_count ELSE 0 END,
        elixir_pumps = COALESCE(elixir_pumps, 0) + CASE WHEN rec_action.type = 'build_elixir_pump' THEN v_count ELSE 0 END,
        elixir_storage = COALESCE(elixir_storage, 0) + CASE WHEN rec_action.type = 'build_elixir_storage' THEN v_count ELSE 0 END,
        m_bases = COALESCE(m_bases, 0) + CASE WHEN rec_action.type = 'build_m_base' THEN v_count ELSE 0 END,
        updated_at = now()
    WHERE id = rec_nation.id;

    INSERT INTO public.nation_structures (id, nation_id, tile_id, structure_type, quantity)
    VALUES (gen_random_uuid(), rec_nation.id, v_tile_id, v_structure_type, v_count)
    ON CONFLICT (nation_id, tile_id, structure_type)
    DO UPDATE SET quantity = public.nation_structures.quantity + EXCLUDED.quantity;

    INSERT INTO public.game_outbox (event_type, payload)
    VALUES ('ACTION_APPLIED', json_build_object('action_id', rec_action.id, 'nation_id', rec_action.nation_id, 'type', rec_action.type));

    UPDATE public.actions SET status = 'applied', applied_at = now() WHERE id = rec_action.id;
    v_applied_count := v_applied_count + 1;
  END LOOP;

  UPDATE public.nations
  SET gold = LEAST(COALESCE(gold, 0) + COALESCE(gold_mines, 0) * 2000,
                   GREATEST(20000, COALESCE(gold_storage, 0) * 20000, COALESCE(gold_mines, 0) * 500)),
      elixir = LEAST(COALESCE(elixir, 0) + COALESCE(elixir_pumps, 0) * 2000,
                     GREATEST(20000, COALESCE(elixir_storage, 0) * 20000, COALESCE(elixir_pumps, 0) * 500)),
      gold_income = COALESCE(gold_mines, 0) * 2000,
      elixir_income = COALESCE(elixir_pumps, 0) * 2000,
      gold_max = GREATEST(20000, COALESCE(gold_storage, 0) * 20000, COALESCE(gold_mines, 0) * 500),
      elixir_max = GREATEST(20000, COALESCE(elixir_storage, 0) * 20000, COALESCE(elixir_pumps, 0) * 500),
      m_units_max = COALESCE(m_bases, 0) * 50,
      updated_at = now()
  WHERE NOT is_paused;

  INSERT INTO public.game_outbox (event_type, payload)
  VALUES ('WORLD_TICK_COMPLETED', json_build_object('processed', v_processed_count, 'applied', v_applied_count, 'rejected', v_rejected_count));

  RETURN json_build_object('processed', v_processed_count, 'applied', v_applied_count, 'rejected', v_rejected_count);
END;
$$;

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
  v_inventory integer;
  v_pending_count integer;
  v_cells integer;
  v_conflicting_tiles text;
  v_action_id uuid;
BEGIN
  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Nation not found.'; END IF;
  IF v_nation.user_id IS DISTINCT FROM p_user_id THEN RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'This nation belongs to another user.'; END IF;
  SELECT * INTO v_item FROM public.shop_items WHERE code = p_item_code AND active AND category IN ('structure','unit');
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Shop item is unavailable.'; END IF;

  SELECT quantity INTO v_inventory FROM public.nation_inventory WHERE nation_id=p_nation_id AND item_code=p_item_code;
  SELECT count(*) INTO v_pending_count FROM public.actions WHERE nation_id=p_nation_id AND status='pending' AND type='place_shop_item' AND payload->>'item_code'=p_item_code;
  IF COALESCE(v_inventory,0) <= v_pending_count THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='No unreserved items remain.'; END IF;

  SELECT count(*) INTO v_cells FROM public.shop_footprint_cells(p_item_code,p_tile_id);
  IF v_cells <> v_item.footprint_hexes THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='The complete item footprint is outside the map.'; END IF;
  SELECT string_agg(format('(%s,%s)',c.q,c.r),', ' ORDER BY c.r,c.q) INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code,p_tile_id) c JOIN public.map_tiles t ON t.id=c.tile_id
  WHERE t.nation_id IS DISTINCT FROM p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE=format('Cannot request placement: footprint tiles not owned: %s.',v_conflicting_tiles); END IF;
  SELECT string_agg(format('(%s,%s)',c.q,c.r),', ' ORDER BY c.r,c.q) INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code,p_tile_id) c JOIN public.nation_structures s ON s.tile_id=c.tile_id;
  IF v_conflicting_tiles IS NOT NULL THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE=format('Cannot request placement: footprint occupied: %s.',v_conflicting_tiles); END IF;

  IF EXISTS (
    SELECT 1 FROM public.actions a
    CROSS JOIN LATERAL public.shop_footprint_cells(a.payload->>'item_code',(a.payload->>'tile_id')::uuid) pc
    CROSS JOIN LATERAL public.shop_footprint_cells(p_item_code,p_tile_id) rc
    WHERE a.nation_id=p_nation_id AND a.status='pending' AND a.type='place_shop_item' AND pc.tile_id=rc.tile_id
  ) THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='Another pending request reserves part of this footprint.'; END IF;

  INSERT INTO public.actions(nation_id,user_id,type,payload,status)
  VALUES(p_nation_id,p_user_id,'place_shop_item',jsonb_build_object('item_code',p_item_code,'tile_id',p_tile_id),'pending')
  RETURNING id INTO v_action_id;
  RETURN jsonb_build_object('action_id',v_action_id,'status','pending');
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
  v_cells integer;
  v_conflicting_tiles text;
BEGIN
  SELECT * INTO v_nation FROM public.nations WHERE id=p_nation_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Nation no longer exists.'; END IF;
  SELECT * INTO v_item FROM public.shop_items WHERE code=p_item_code AND active AND category IN ('structure','unit') FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Shop item is no longer available.'; END IF;
  SELECT quantity INTO v_inventory FROM public.nation_inventory WHERE nation_id=p_nation_id AND item_code=p_item_code FOR UPDATE;
  IF COALESCE(v_inventory,0)<1 THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='No purchased units remain.'; END IF;

  SELECT count(*) INTO v_cells FROM public.shop_footprint_cells(p_item_code,p_tile_id);
  IF v_cells <> v_item.footprint_hexes THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='The complete item footprint is outside the map.'; END IF;
  SELECT string_agg(format('(%s,%s)',c.q,c.r),', ' ORDER BY c.r,c.q) INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code,p_tile_id) c JOIN public.map_tiles t ON t.id=c.tile_id
  WHERE t.nation_id IS DISTINCT FROM p_nation_id;
  IF v_conflicting_tiles IS NOT NULL THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE=format('Footprint tiles no longer owned: %s.',v_conflicting_tiles); END IF;
  SELECT string_agg(format('(%s,%s)',c.q,c.r),', ' ORDER BY c.r,c.q) INTO v_conflicting_tiles
  FROM public.shop_footprint_cells(p_item_code,p_tile_id) c JOIN public.nation_structures s ON s.tile_id=c.tile_id;
  IF v_conflicting_tiles IS NOT NULL THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE=format('Footprint became occupied: %s.',v_conflicting_tiles); END IF;

  UPDATE public.nation_inventory SET quantity=quantity-1,updated_at=now() WHERE nation_id=p_nation_id AND item_code=p_item_code;
  INSERT INTO public.nation_structures(id,nation_id,tile_id,structure_type,quantity,shop_item_code)
  VALUES(gen_random_uuid(),p_nation_id,p_tile_id,v_item.placement_type,1,p_item_code);

  IF v_item.effect_stat='gold_mines' THEN
    UPDATE public.nations SET gold_mines=COALESCE(gold_mines,0)+1,gold_income=(COALESCE(gold_mines,0)+1)*v_item.effect_value_per_item,updated_at=now() WHERE id=p_nation_id;
  ELSIF v_item.effect_stat='elixir_pumps' THEN
    UPDATE public.nations SET elixir_pumps=COALESCE(elixir_pumps,0)+1,elixir_income=(COALESCE(elixir_pumps,0)+1)*v_item.effect_value_per_item,updated_at=now() WHERE id=p_nation_id;
  ELSIF v_item.effect_stat='gold_storage' THEN
    UPDATE public.nations SET gold_storage=COALESCE(gold_storage,0)+1,gold_max=GREATEST(20000,(COALESCE(gold_storage,0)+1)*v_item.effect_value_per_item,COALESCE(gold_mines,0)*500),updated_at=now() WHERE id=p_nation_id;
  ELSIF v_item.effect_stat='elixir_storage' THEN
    UPDATE public.nations SET elixir_storage=COALESCE(elixir_storage,0)+1,elixir_max=GREATEST(20000,(COALESCE(elixir_storage,0)+1)*v_item.effect_value_per_item,COALESCE(elixir_pumps,0)*500),updated_at=now() WHERE id=p_nation_id;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.place_shop_item(integer,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.queue_shop_placement(integer,text,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.queue_shop_placement(integer,text,uuid,text) TO service_role;
REVOKE EXECUTE ON FUNCTION public.apply_shop_placement(integer,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_shop_placement(integer,text,uuid) TO service_role;
