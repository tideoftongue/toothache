ALTER TABLE public.map_tiles
  DROP COLUMN IF EXISTS continent,
  DROP COLUMN IF EXISTS terrain;
ALTER TABLE public.map_tiles ENABLE ROW LEVEL SECURITY;

DROP TABLE IF EXISTS public.unit_catalog;
DROP TABLE IF EXISTS public.nation_units;
