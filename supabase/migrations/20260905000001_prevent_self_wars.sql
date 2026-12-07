DELETE FROM public.wars
WHERE init_nation_id = targ_nation_id;

ALTER TABLE public.wars
  ADD CONSTRAINT wars_distinct_nations
  CHECK (init_nation_id <> targ_nation_id);
