CREATE TABLE IF NOT EXISTS public.nation_structures (
  id uuid NOT NULL,
  nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  tile_id uuid NOT NULL REFERENCES public.map_tiles(id),
  structure_type text NOT NULL,
  quantity integer NOT NULL DEFAULT 1 CHECK (quantity > 0),
  UNIQUE (nation_id, tile_id, structure_type)
);

ALTER TABLE public.nation_structures ENABLE ROW LEVEL SECURITY;

CREATE POLICY "owners_can_read_structures" ON public.nation_structures
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = nation_id AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );

DROP TABLE IF EXISTS public.nation_units;
DROP TABLE IF EXISTS public.unit_catalog;