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
  SET gold = COALESCE(n.gold, 0) + LEAST(
        COALESCE(n.gold_mines, 0) * 2000,
        GREATEST(0, COALESCE(n.gold_storage, 0) * 20000 - COALESCE(n.gold, 0))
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
