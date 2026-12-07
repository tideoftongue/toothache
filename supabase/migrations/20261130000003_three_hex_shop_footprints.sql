ALTER TABLE public.shop_purchase_log
  ADD COLUMN IF NOT EXISTS anchor_tile_id uuid REFERENCES public.map_tiles(id) ON DELETE SET NULL;

UPDATE public.shop_items
SET footprint_hexes = 3
WHERE code = 'territory_tile';

DELETE FROM public.shop_hex_offsets
WHERE item_code = 'territory_tile';

INSERT INTO public.shop_hex_offsets (item_code, dq, dr) VALUES
  ('territory_tile', 0, 0),
  ('territory_tile', -1, 0),
  ('territory_tile', -2, 0);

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
  v_anchor public.map_tiles%ROWTYPE;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
  v_week_count integer;
  v_gold_paid integer;
  v_elixir_paid integer;
  v_new_tiles integer;
  v_foreign_tiles text;
BEGIN
  IF p_quantity < 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'quantity must be positive';
  END IF;

  SELECT * INTO v_nation
  FROM public.nations
  WHERE id = p_nation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'nation not found';
  END IF;

  IF v_nation.user_id <> (auth.jwt() ->> 'sub') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'nation belongs to another user';
  END IF;

  SELECT * INTO v_item
  FROM public.shop_items
  WHERE code = p_item_code AND active;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'shop item not found';
  END IF;

  v_gold_paid := v_item.gold_cost * p_quantity;
  v_elixir_paid := v_item.elixir_cost * p_quantity;

  IF COALESCE(v_nation.gold, 0) < v_gold_paid
     OR COALESCE(v_nation.elixir, 0) < v_elixir_paid THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'insufficient funds';
  END IF;

  IF v_item.category = 'territory' THEN
    IF p_quantity <> 1 OR p_tile_id IS NULL THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'territory purchase requires one anchor tile';
    END IF;

    SELECT * INTO v_anchor
    FROM public.map_tiles
    WHERE id = p_tile_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'tile not found';
    END IF;

    PERFORM mt.id
    FROM public.map_tiles mt
    JOIN public.shop_hex_offsets offsets
      ON offsets.item_code = p_item_code
     AND mt.q = v_anchor.q + offsets.dq
     AND mt.r = v_anchor.r + offsets.dr
    ORDER BY mt.id
    FOR UPDATE OF mt;

    SELECT string_agg(
      format('(%s,%s)', v_anchor.q + offsets.dq, v_anchor.r + offsets.dr),
      ', ' ORDER BY offsets.dq, offsets.dr
    ) INTO v_foreign_tiles
    FROM public.shop_hex_offsets offsets
    LEFT JOIN public.map_tiles mt
      ON mt.q = v_anchor.q + offsets.dq
     AND mt.r = v_anchor.r + offsets.dr
    WHERE offsets.item_code = p_item_code
      AND (mt.id IS NULL OR (mt.nation_id IS NOT NULL AND mt.nation_id <> p_nation_id));

    IF v_foreign_tiles IS NOT NULL THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE =
        format('territory footprint unavailable at: %s', v_foreign_tiles);
    END IF;

    SELECT count(*) INTO v_new_tiles
    FROM public.shop_hex_offsets offsets
    JOIN public.map_tiles mt
      ON mt.q = v_anchor.q + offsets.dq
     AND mt.r = v_anchor.r + offsets.dr
    WHERE offsets.item_code = p_item_code
      AND mt.nation_id IS NULL;

    IF v_new_tiles = 0 THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'all tiles in this territory footprint are already owned';
    END IF;

    SELECT count(*) INTO v_week_count
    FROM public.shop_purchase_log
    WHERE nation_id = p_nation_id
      AND item_code = p_item_code
      AND cycle_key = v_cycle;

    IF v_week_count + p_quantity > COALESCE(v_item.max_per_week, 2147483647) THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'weekly territory limit reached';
    END IF;

    UPDATE public.map_tiles mt
    SET nation_id = p_nation_id
    FROM public.shop_hex_offsets offsets
    WHERE offsets.item_code = p_item_code
      AND mt.q = v_anchor.q + offsets.dq
      AND mt.r = v_anchor.r + offsets.dr;
  END IF;

  UPDATE public.nations
  SET gold = gold - v_gold_paid,
      elixir = elixir - v_elixir_paid,
      updated_at = now()
  WHERE id = p_nation_id;

  IF v_item.category = 'structure' THEN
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
    'item_code', p_item_code,
    'quantity', p_quantity,
    'gold_paid', v_gold_paid,
    'elixir_paid', v_elixir_paid,
    'cycle_key', v_cycle,
    'anchor_tile_id', CASE WHEN v_item.category = 'territory' THEN p_tile_id ELSE NULL END
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid) TO authenticated, service_role;
