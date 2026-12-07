CREATE TABLE IF NOT EXISTS public.map_tiles (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    q int NOT NULL, -- hex coordinate q
    r int NOT NULL, -- hex coordinate r
    nation_id integer REFERENCES public.nations(id) ON DELETE SET NULL,
    CONSTRAINT unique_hex_coord UNIQUE (q, r)
);

ALTER TABLE public.map_tiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "authenticated_can_read_map_tiles" ON public.map_tiles
  FOR SELECT TO authenticated USING (true);

CREATE OR REPLACE FUNCTION public.seed_hex_map(max_q int, max_r int)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
    qi int;
    ri int;
BEGIN
    FOR qi IN 0..max_q LOOP
        FOR ri IN 0..max_r LOOP
            INSERT INTO public.map_tiles (q, r)
            VALUES (qi, ri)
            ON CONFLICT (q, r) DO NOTHING;
        END LOOP;
    END LOOP;
END;
$$;