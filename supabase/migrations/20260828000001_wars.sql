CREATE TABLE IF NOT EXISTS public.wars (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    init_nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
    targ_nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
    status text NOT NULL, -- pending, active, rejected, ended
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX unique_active_pending_war 
ON public.wars (LEAST(init_nation_id, GREATEST(init_nation_id, targ_nation_id)), 
                GREATEST(init_nation_id, GREATEST(init_nation_id, targ_nation_id))) 
WHERE status IN ('pending', 'active');