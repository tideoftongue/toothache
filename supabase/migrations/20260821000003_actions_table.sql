/*

--// overview //--
; stores pending game actions submitted by nation owners, queued for update every week

--// important data //--
; nation_id delete coupled with actions, so no leaks
; type defines the action, payload holds action data like building or units
; status is a union of pending to applied, and either accepted or rejected
; weekly update supplies time for applied_at

--// notes //--
; actions also go through better auth internal authentication on auth.uid
; admins can review and override the queue before the tick runs

*/

CREATE TABLE IF NOT EXISTS actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  
  nation_id integer NOT NULL REFERENCES nations(id) ON DELETE CASCADE,
  
  user_id text NOT NULL,
  
  type text NOT NULL,
  
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  
  status text NOT NULL DEFAULT 'pending',
  
  submitted_at timestamptz NOT NULL DEFAULT now(),
  applied_at timestamptz
);

ALTER TABLE actions ENABLE ROW LEVEL SECURITY;

/* 4 policies, secured through the better auth user id in the jwt subject */
DROP POLICY IF EXISTS "select_own_actions" ON actions;
CREATE POLICY "select_own_actions" ON actions FOR SELECT
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "insert_own_actions" ON actions;
CREATE POLICY "insert_own_actions" ON actions FOR INSERT
  TO authenticated WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "update_own_actions" ON actions;
CREATE POLICY "update_own_actions" ON actions FOR UPDATE
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id)
  WITH CHECK ((auth.jwt() ->> 'sub') = user_id);

DROP POLICY IF EXISTS "delete_own_actions" ON actions;
CREATE POLICY "delete_own_actions" ON actions FOR DELETE
  TO authenticated USING ((auth.jwt() ->> 'sub') = user_id);

CREATE INDEX IF NOT EXISTS idx_actions_nation_id ON actions(nation_id);
CREATE INDEX IF NOT EXISTS idx_actions_status ON actions(status);
