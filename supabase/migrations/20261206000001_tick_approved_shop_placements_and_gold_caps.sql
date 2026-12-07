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

  SELECT a.status INTO current_status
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
  SET status = review_action.new_status,
      applied_at = CASE WHEN review_action.new_status = 'rejected' THEN now() ELSE NULL END
  WHERE id = review_action.action_id;

  INSERT INTO public.action_audit (
    action_id, admin_user_id, previous_status, new_status, reason
  ) VALUES (
    review_action.action_id, review_action.admin_user_id, current_status,
    review_action.new_status, trim(review_action.reason)
  );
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
  v_reserved_count integer;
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
  SELECT count(*) INTO v_reserved_count FROM public.actions
  WHERE nation_id = p_nation_id
    AND status IN ('pending', 'accepted')
    AND type = 'place_shop_item'
    AND payload ->> 'item_code' = p_item_code;
  IF COALESCE(v_inventory, 0) <= v_reserved_count THEN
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
    WHERE pending.nation_id = p_nation_id
      AND pending.status IN ('pending', 'accepted')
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
  v_tick_error text;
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

    IF rec_action.type = 'place_shop_item' THEN
      BEGIN
        PERFORM public.apply_shop_placement(
          rec_nation.id,
          rec_action.payload ->> 'item_code',
          (rec_action.payload ->> 'tile_id')::uuid
        );

        UPDATE public.actions SET status = 'applied', applied_at = now() WHERE id = rec_action.id;
        INSERT INTO public.game_outbox (event_type, payload)
        VALUES ('ACTION_APPLIED', json_build_object(
          'action_id', rec_action.id,
          'nation_id', rec_action.nation_id,
          'type', rec_action.type,
          'item_code', rec_action.payload ->> 'item_code'
        ));
        v_applied_count := v_applied_count + 1;
      EXCEPTION WHEN OTHERS THEN
        v_tick_error := SQLERRM;
        UPDATE public.actions SET status = 'rejected', applied_at = now() WHERE id = rec_action.id;
        INSERT INTO public.game_outbox (event_type, payload)
        VALUES ('ACTION_REJECTED', json_build_object(
          'action_id', rec_action.id,
          'nation_id', rec_action.nation_id,
          'type', rec_action.type,
          'reason', v_tick_error
        ));
        v_rejected_count := v_rejected_count + 1;
      END;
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

  UPDATE public.nations n
  SET gold = LEAST(
        COALESCE(n.gold, 0) + LEAST(
          COALESCE(n.gold_mines, 0) * 2000,
          GREATEST(0, COALESCE(n.gold_storage, 0) * 20000 - COALESCE(n.gold, 0))
        ),
        COALESCE(n.gold_storage, 0) * 20000
      ),
      gold_income = LEAST(
        COALESCE(n.gold_mines, 0) * 2000,
        GREATEST(0, COALESCE(n.gold_storage, 0) * 20000 - COALESCE(n.gold, 0))
      ),
      gold_max = COALESCE(n.gold_storage, 0) * 20000,
      elixir = LEAST(COALESCE(n.elixir, 0) + COALESCE(n.elixir_pumps, 0) * 2000,
                     GREATEST(20000, COALESCE(n.elixir_storage, 0) * 20000, COALESCE(n.elixir_pumps, 0) * 500)),
      elixir_income = COALESCE(n.elixir_pumps, 0) * 2000,
      elixir_max = GREATEST(20000, COALESCE(n.elixir_storage, 0) * 20000, COALESCE(n.elixir_pumps, 0) * 500),
      m_units_max = COALESCE(n.m_bases, 0) * 50,
      updated_at = now()
  WHERE NOT n.is_paused;

  INSERT INTO public.game_outbox (event_type, payload)
  VALUES ('WORLD_TICK_COMPLETED', json_build_object('processed', v_processed_count, 'applied', v_applied_count, 'rejected', v_rejected_count));

  RETURN json_build_object('processed', v_processed_count, 'applied', v_applied_count, 'rejected', v_rejected_count);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_action(uuid, text, text, text) TO service_role;
REVOKE EXECUTE ON FUNCTION public.apply_shop_placement(integer, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_shop_placement(integer, text, uuid) TO service_role;
