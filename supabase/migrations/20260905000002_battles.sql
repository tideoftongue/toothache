CREATE TABLE IF NOT EXISTS public.battles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  war_id uuid NOT NULL REFERENCES public.wars(id) ON DELETE CASCADE,
  attacker_nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  defender_nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  target_tile_id text,
  units_committed integer NOT NULL CHECK (units_committed > 0),
  buildings_destroyed integer NOT NULL DEFAULT 0 CHECK (buildings_destroyed >= 0),
  destroyed_percentage numeric(5, 2) NOT NULL DEFAULT 0 CHECK (destroyed_percentage >= 0 AND destroyed_percentage <= 100),
  status text NOT NULL DEFAULT 'resolved' CHECK (status IN ('pending', 'resolved', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (attacker_nation_id <> defender_nation_id)
);

CREATE INDEX IF NOT EXISTS battles_war_id_idx ON public.battles (war_id);

ALTER TABLE public.battles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "war_members_can_read_battles" ON public.battles
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.wars w
      JOIN public.nations n ON n.id IN (w.init_nation_id, w.targ_nation_id)
      WHERE w.id = war_id AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );

CREATE POLICY "war_members_can_create_battles" ON public.battles
  FOR INSERT TO authenticated WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.wars w
      JOIN public.nations n ON n.id IN (w.init_nation_id, w.targ_nation_id)
      WHERE w.id = battles.war_id
        AND w.status = 'active'
        AND battles.attacker_nation_id = n.id
        AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );
