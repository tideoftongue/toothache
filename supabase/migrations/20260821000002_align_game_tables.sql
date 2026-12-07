-- align existing tables with the better auth identity model and api

ALTER TABLE public.nations RENAME COLUMN nation TO name;
ALTER TABLE public.nations ADD COLUMN user_id text;

ALTER TABLE public.nations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "select_own_nations" ON public.nations;
CREATE POLICY "select_own_nations" ON public.nations FOR SELECT
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "insert_own_nations" ON public.nations;
CREATE POLICY "insert_own_nations" ON public.nations FOR INSERT
  TO authenticated WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "update_own_nations" ON public.nations;
CREATE POLICY "update_own_nations" ON public.nations FOR UPDATE
  TO authenticated
  USING ((auth.jwt() ->> 'sub') = user_id)
  WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "delete_own_nations" ON public.nations;
CREATE POLICY "delete_own_nations" ON public.nations FOR DELETE
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

CREATE TABLE IF NOT EXISTS public.actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nation_id integer NOT NULL REFERENCES public.nations(id) ON DELETE CASCADE,
  user_id text NOT NULL,
  type text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'pending',
  submitted_at timestamptz NOT NULL DEFAULT now(),
  applied_at timestamptz
);

ALTER TABLE public.actions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "select_own_actions" ON public.actions;
CREATE POLICY "select_own_actions" ON public.actions FOR SELECT
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "insert_own_actions" ON public.actions;
CREATE POLICY "insert_own_actions" ON public.actions FOR INSERT
  TO authenticated WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "update_own_actions" ON public.actions;
CREATE POLICY "update_own_actions" ON public.actions FOR UPDATE
  TO authenticated
  USING ((auth.jwt() ->> 'sub') = user_id)
  WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "delete_own_actions" ON public.actions;
CREATE POLICY "delete_own_actions" ON public.actions FOR DELETE
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

CREATE INDEX IF NOT EXISTS actions_nation_id_idx ON public.actions (nation_id);
CREATE INDEX IF NOT EXISTS actions_status_idx ON public.actions (status);
