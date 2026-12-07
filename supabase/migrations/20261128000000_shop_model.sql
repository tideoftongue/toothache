CREATE TABLE IF NOT EXISTS public.shop_items (
  code text PRIMARY KEY,
  name text NOT NULL,
  category text NOT NULL,
  gold_cost integer NOT NULL DEFAULT 0 CHECK (gold_cost >= 0),
  elixir_cost integer NOT NULL DEFAULT 0 CHECK (elixir_cost >= 0),
  footprint_hexes integer NOT NULL DEFAULT 1 CHECK (footprint_hexes > 0),
  weekly_gold_income integer NOT NULL DEFAULT 0,
  weekly_elixir_income integer NOT NULL DEFAULT 0,
  max_per_week integer,
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS public.nation_inventory (
  nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  item_code text NOT NULL REFERENCES public.shop_items(code),
  quantity integer NOT NULL DEFAULT 0 CHECK (quantity >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (nation_id, item_code)
);

CREATE TABLE IF NOT EXISTS public.shop_purchase_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  item_code text NOT NULL REFERENCES public.shop_items(code),
  quantity integer NOT NULL CHECK (quantity > 0),
  gold_paid integer NOT NULL DEFAULT 0,
  elixir_paid integer NOT NULL DEFAULT 0,
  cycle_key text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.shop_hex_offsets (
  item_code text NOT NULL REFERENCES public.shop_items(code) ON DELETE CASCADE,
  dq integer NOT NULL,
  dr integer NOT NULL,
  PRIMARY KEY (item_code, dq, dr)
);

INSERT INTO public.shop_items (
  code, name, category, gold_cost, elixir_cost, footprint_hexes,
  weekly_gold_income, weekly_elixir_income, max_per_week, active
) VALUES
  ('territory_tile', 'Territory Tile', 'territory', 5000, 0, 1, 0, 0, 20, true),
  ('gold_mine', 'Gold Mine', 'structure', 2000, 0, 3, 2000, 0, NULL, true)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  category = EXCLUDED.category,
  gold_cost = EXCLUDED.gold_cost,
  elixir_cost = EXCLUDED.elixir_cost,
  footprint_hexes = EXCLUDED.footprint_hexes,
  weekly_gold_income = EXCLUDED.weekly_gold_income,
  weekly_elixir_income = EXCLUDED.weekly_elixir_income,
  max_per_week = EXCLUDED.max_per_week,
  active = EXCLUDED.active;

INSERT INTO public.shop_hex_offsets (item_code, dq, dr) VALUES
  ('gold_mine', 0, 0),
  ('gold_mine', 1, 0),
  ('gold_mine', 0, 1)
ON CONFLICT DO NOTHING;

ALTER TABLE public.shop_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nation_inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shop_purchase_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shop_hex_offsets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "authenticated_read_shop_items" ON public.shop_items;
CREATE POLICY "authenticated_read_shop_items" ON public.shop_items
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "owners_read_inventory" ON public.nation_inventory;
CREATE POLICY "owners_read_inventory" ON public.nation_inventory
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = nation_inventory.nation_id
        AND n.user_id = (auth.jwt() ->> 'sub')
    )
  );

DROP POLICY IF EXISTS "owners_read_purchase_log" ON public.shop_purchase_log;
CREATE POLICY "owners_read_purchase_log" ON public.shop_purchase_log
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = shop_purchase_log.nation_id
        AND n.user_id = (auth.jwt() ->> 'sub')
    )
  );

DROP POLICY IF EXISTS "authenticated_read_shop_offsets" ON public.shop_hex_offsets;
CREATE POLICY "authenticated_read_shop_offsets" ON public.shop_hex_offsets
  FOR SELECT TO authenticated USING (true);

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
  v_tile public.map_tiles%ROWTYPE;
  v_cycle text := to_char(date_trunc('week', now()), 'YYYY-MM-DD');
  v_week_count integer;
  v_gold_paid integer;
  v_elixir_paid integer;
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
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'territory purchase requires one tile';
    END IF;

    SELECT * INTO v_tile FROM public.map_tiles WHERE id = p_tile_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'tile not found';
    END IF;
    IF v_tile.nation_id IS NOT NULL THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'tile is already owned';
    END IF;

    IF EXISTS (SELECT 1 FROM public.map_tiles WHERE nation_id = p_nation_id) THEN
      IF NOT EXISTS (
        SELECT 1
        FROM public.map_tiles owned
        WHERE owned.nation_id = p_nation_id
          AND abs(owned.q - v_tile.q) <= 1
          AND abs(owned.r - v_tile.r) <= 1
          AND abs((owned.q + owned.r) - (v_tile.q + v_tile.r)) <= 1
      ) THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'tile must touch your territory';
      END IF;
    END IF;

    SELECT count(*) INTO v_week_count
    FROM public.shop_purchase_log
    WHERE nation_id = p_nation_id
      AND item_code = p_item_code
      AND cycle_key = v_cycle;

    IF v_week_count + p_quantity > COALESCE(v_item.max_per_week, 2147483647) THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'weekly territory limit reached';
    END IF;

    UPDATE public.map_tiles SET nation_id = p_nation_id WHERE id = p_tile_id;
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
    nation_id, item_code, quantity, gold_paid, elixir_paid, cycle_key
  ) VALUES (
    p_nation_id, p_item_code, p_quantity, v_gold_paid, v_elixir_paid, v_cycle
  );

  RETURN jsonb_build_object(
    'item_code', p_item_code,
    'quantity', p_quantity,
    'gold_paid', v_gold_paid,
    'elixir_paid', v_elixir_paid,
    'cycle_key', v_cycle
  );
END;
$$;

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
  v_missing integer;
BEGIN
  SELECT * INTO v_nation FROM public.nations WHERE id = p_nation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'nation not found';
  END IF;
  IF v_nation.user_id <> (auth.jwt() ->> 'sub') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'nation belongs to another user';
  END IF;

  SELECT * INTO v_item FROM public.shop_items WHERE code = p_item_code AND active;
  IF NOT FOUND OR v_item.category <> 'structure' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'structure item not found';
  END IF;

  SELECT quantity INTO v_inventory
  FROM public.nation_inventory
  WHERE nation_id = p_nation_id AND item_code = p_item_code;
  IF COALESCE(v_inventory, 0) < 1 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'item is not in inventory';
  END IF;

  SELECT * INTO v_anchor FROM public.map_tiles WHERE id = p_tile_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'tile not found';
  END IF;

  WITH footprint AS (
    SELECT mt.id
    FROM public.map_tiles mt
    JOIN public.shop_hex_offsets offsets
      ON offsets.item_code = p_item_code
     AND mt.q = v_anchor.q + offsets.dq
     AND mt.r = v_anchor.r + offsets.dr
  )
  SELECT count(*) INTO v_missing
  FROM public.shop_hex_offsets offsets
  LEFT JOIN public.map_tiles mt
    ON mt.q = v_anchor.q + offsets.dq
   AND mt.r = v_anchor.r + offsets.dr
  WHERE offsets.item_code = p_item_code
    AND (mt.id IS NULL OR mt.nation_id <> p_nation_id);

  IF v_missing > 0 THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'all footprint tiles must belong to your nation';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.nation_structures ns
    JOIN public.map_tiles mt ON mt.id = ns.tile_id
    JOIN public.shop_hex_offsets offsets
      ON offsets.item_code = p_item_code
     AND mt.q = v_anchor.q + offsets.dq
     AND mt.r = v_anchor.r + offsets.dr
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'footprint tiles are occupied';
  END IF;

  UPDATE public.nation_inventory
  SET quantity = quantity - 1, updated_at = now()
  WHERE nation_id = p_nation_id AND item_code = p_item_code;

  INSERT INTO public.nation_structures (
    id, nation_id, tile_id, structure_type, quantity
  ) VALUES (
    gen_random_uuid(), p_nation_id, p_tile_id, 'build_' || replace(p_item_code, '_', '_'), 1
  )
  ON CONFLICT (nation_id, tile_id, structure_type)
  DO UPDATE SET quantity = public.nation_structures.quantity + 1;

  IF p_item_code = 'gold_mine' THEN
    UPDATE public.nations
    SET gold_mines = COALESCE(gold_mines, 0) + 1,
        gold_income = (COALESCE(gold_mines, 0) + 1) * 2000,
        gold_max = GREATEST(COALESCE(gold_max, 0), 20000),
        updated_at = now()
    WHERE id = p_nation_id;
  END IF;

  RETURN jsonb_build_object('item_code', p_item_code, 'tile_id', p_tile_id, 'placed', true);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purchase_shop_item(integer, text, integer, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.place_shop_item(integer, text, uuid) TO authenticated, service_role;
