// jwt signing

import jwt from "jsonwebtoken";

export function signSupabaseJwt(userId) {
  return jwt.sign(
    {
      sub: userId,
      role: "authenticated",
      iss: "supabase",
      ref: process.env.SUPABASE_PROJECT_REF,
    },
    process.env.SUPABASE_JWT_SECRET,
    { expiresIn: "1h" }
  );
}