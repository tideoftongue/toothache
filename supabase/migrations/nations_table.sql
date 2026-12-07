/*

--// overview //--
; stores nation-state data authenticated through the user who owns it, which is handled by better auth

--// important data //--
; user_id is significant and to always be checked against auth.uid(), because it determines which user owns that nation
; RLS on `nations` for security
; user_id set to auth.id() by default so that it still passes for INSERT's WITH CHECK policy

--// notes //--
; for security and optimization concerns, supabase's auth is completely    overwritten by the better auth implementation,
  so all information handed to the api goes to `better_auth` (and its correspondences, such as the JWT signing) as a catch-all
; this means that the users live exclusively in better auth

*/

CREATE TABLE IF NOT EXISTS nations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid(),
  name text NOT NULL,
  
  gold integer NOT NULL DEFAULT 0,
  gold_income integer NOT NULL DEFAULT 0,
  gold_max integer NOT NULL DEFAULT 0,

  elixir integer NOT NULL DEFAULT 0,
  elixir_income integer NOT NULL DEFAULT 0,
  elixir_max integer NOT NULL DEFAULT 0,

  m_units integer NOT NULL DEFAULT 0,
  m_units_max integer NOT NULL DEFAULT 0,

  gold_mines integer NOT NULL DEFAULT 0,
  
  elixir_pumps integer NOT NULL DEFAULT 0,
  elixir_storage integer NOT NULL DEFAULT 0,
  m_bases integer NOT NULL DEFAULT 0,

  is_paused boolean NOT NULL DEFAULT false,
  
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE nations ENABLE ROW LEVEL SECURITY;

/* 4 policies, enable dynamic security interactions through RLS and better auth */
DROP POLICY IF EXISTS "select_own_nations" ON nations;
CREATE POLICY "select_own_nations" ON nations FOR SELECT
  TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "insert_own_nations" ON nations;
CREATE POLICY "insert_own_nations" ON nations FOR INSERT
  TO authenticated WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "update_own_nations" ON nations;
CREATE POLICY "update_own_nations" ON nations FOR UPDATE
  TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "delete_own_nations" ON nations;
CREATE POLICY "delete_own_nations" ON nations FOR DELETE
  TO authenticated USING (auth.uid() = user_id);
