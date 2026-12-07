// middleware for admin-role authority to database
import { auth } from "./auth.js";
import { supabaseAdmin } from "./supabase.js";

export async function requireAdmin(c, next) {
  // note: keep server-side only. client should never see this
  const session = await auth.api.getSession({
    headers: c.req.raw.headers,
  });

  if (!session) return c.json({ error: 'unauthorized' }, 401);

  const admin = supabaseAdmin();
  const { data, error } = await admin
    .from('admin_roles')
    .select('user_id')
    .eq('user_id', session.user.id)
    .maybeSingle();

  if (error) {
    console.error('admin role lookup failed:', error.message);
    return c.json({ error: 'failed to verify admin role' }, 500);
  }

  if (!data) return c.json({ error: 'forbidden' }, 403);

  c.set('session', session);
  await next();
};