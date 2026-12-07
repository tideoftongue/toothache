ALTER TABLE public.wars ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "nation_members_can_read_wars" ON public.wars;
CREATE POLICY "nation_members_can_read_wars" ON public.wars
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id IN (init_nation_id, targ_nation_id)
        AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );

DROP POLICY IF EXISTS "nation_owners_can_create_wars" ON public.wars;
CREATE POLICY "nation_owners_can_create_wars" ON public.wars
  FOR INSERT TO authenticated WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = init_nation_id
        AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );

DROP POLICY IF EXISTS "target_owners_can_review_wars" ON public.wars;
CREATE POLICY "target_owners_can_review_wars" ON public.wars
  FOR UPDATE TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = targ_nation_id
        AND (auth.jwt() ->> 'sub') = n.user_id
    )
  ) WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.nations n
      WHERE n.id = targ_nation_id
        AND (auth.jwt() ->> 'sub') = n.user_id
    )
  );
