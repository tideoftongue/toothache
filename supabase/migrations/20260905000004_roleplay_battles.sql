ALTER TABLE public.battles
  DROP COLUMN IF EXISTS target_tile_id,
  DROP COLUMN IF EXISTS units_committed;

ALTER TABLE public.battles
  ALTER COLUMN status SET DEFAULT 'pending';
