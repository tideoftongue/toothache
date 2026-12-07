// supabase client creation with JWT token
import { createClient } from "@supabase/supabase-js";

// per-user JWT signing, RLS policies enforce `auth.uid == id`
// and pushes that for every interaction.
export function supabaseForUser(supabaseToken) {
  return createClient(
    process.env.SUPABASE_URL,
    process.env.SUPABASE_ANON_KEY,
    {
      global: {
        headers: { Authorization: `Bearer ${supabaseToken}` },
      },
    }
  );
}

// service-role client for server-side operations that bypass RLS
// (weekly tick, admin actions)
export function supabaseAdmin() {
  if (!process.env.SUPABASE_URL || !process.env.SUPABASE_SERVICE_ROLE_KEY) {
    console.error("FATAL: Missing Supabase environment variables!", {
      url: process.env.SUPABASE_URL ? "Loaded" : "MISSING",
      key: process.env.SUPABASE_SERVICE_ROLE_KEY ? "Loaded" : "MISSING"
    });
  }
  
  return createClient(
    process.env.SUPABASE_URL,
    process.env.SUPABASE_SERVICE_ROLE_KEY,
    { auth: { persistSession: false } }
  );
}
