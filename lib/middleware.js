import { auth } from "./auth.js";
import { signSupabaseJwt } from "./jwt.js";
import { supabaseForUser } from "./supabase.js";

export async function authMiddleware(c, next) {
  if (c.req.method === 'OPTIONS') {
    return await next();
  }

  const session = await auth.api.getSession({ headers: c.req.raw.headers });
  if (!session) return c.json({ error: "unauthorized" }, 401);

  const token = signSupabaseJwt(session.user.id);
  const supabase = supabaseForUser(token);

  c.set("supabase", supabase);
  c.set("session", session);

  await next();
}
