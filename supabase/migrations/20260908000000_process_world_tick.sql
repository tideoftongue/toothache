CREATE OR REPLACE FUNCTION public.process_world_tick()
Returns jsonb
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
  -- process accepted actions
  FOR rec_action IN 
    SELECT a.* FROM public.actions a
    WHERE a.status = 'accepted'
    ORDER BY a.submitted_at ASC
  LOOP
    -- assignment logic
    v_processed_count := v_processed_count + 1;

    SELECT * INTO rec_nation FROM public.nations WHERE id = rec_action.nation_id FOR UPDATE;

    IF NOT FOUND OR rec_nation.is_paused THEN
      UPDATE public.actions SET status = 'rejected', applied_at = NOW() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    v_count := COALESCE((rec_action.payload->>'count')::integer, 1);
    v_tile_id := (rec_action.payload->>'tile_id');
    v_structure_type := rec_action.type;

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
      UPDATE public.actions SET status = 'rejected', applied_at = NOW() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    IF rec_nation.gold < v_cost_gold OR rec_nation.elixir < v_cost_elixir THEN
      UPDATE public.actions SET status = 'rejected', applied_at = NOW() WHERE id = rec_action.id;
      v_rejected_count := v_rejected_count + 1;
      CONTINUE;
    END IF;

    UPDATE public.nations
    SET 
      gold = gold - v_cost_gold,
      elixir = elixir - v_cost_elixir,
      gold_mines = CASE WHEN rec_action.type = 'build_gold_mine' THEN gold_mines + v_count ELSE gold_mines END,
      elixir_pumps = CASE WHEN rec_action.type = 'build_elixir_pump' THEN elixir_pumps + v_count ELSE elixir_pumps END,
      elixir_storage = CASE WHEN rec_action.type = 'build_elixir_storage' THEN elixir_storage + v_count ELSE elixir_storage END,
      m_bases = CASE WHEN rec_action.type = 'build_m_base' THEN m_bases + v_count ELSE m_bases END,
      updated_at = NOW()
    WHERE id = rec_nation.id;

    INSERT INTO public.nation_structures (nation_id, tile_id, structure_type, quantity)
    VALUES (rec_nation.id, v_tile_id, v_structure_type, v_count)
    ON CONFLICT (nation_id, tile_id, structure_type)
    DO UPDATE SET quantity = public.nation_structures.quantity + EXCLUDED.quantity;

    -- send event to outbox table with params (read internally and handled yay)
    INSERT INTO public.game_outbox (event_type, payload)
    VALUES (
      'ACTION_APPLIED', 
      json_build_object('action_id', rec_action.id, 'nation_id', rec_action.nation_id, 'type', rec_action.type)
    );

    UPDATE public.actions SET status = 'applied', applied_at = NOW() WHERE id = rec_action.id;
    v_applied_count := v_applied_count + 1;
  END LOOP;

  -- passive income
  UPDATE public.nations
  SET 
    gold = LEAST(gold + (gold_mines * 10), gold_max),
    elixir = LEAST(elixir + (elixir_pumps * 10), elixir_max),
    gold_income = gold_mines * 10,
    elixir_income = elixir_pumps * 10,
    gold_max = gold_mines * 500,
    elixir_max = elixir_storage * 500,
    m_units_max = m_bases * 50,
    updated_at = NOW()
  WHERE NOT is_paused;

  -- log world tick completion status
  INSERT INTO public.game_outbox (event_type, payload)
  VALUES (
    'WORLD_TICK_COMPLETED', 
    json_build_object('processed', v_processed_count, 'applied', v_applied_count, 'rejected', v_rejected_count)
  );

  RETURN json_build_object(
    'processed', v_processed_count,
    'applied', v_applied_count,
    'rejected', v_rejected_count
  );
END;
$$;