// authorization module

import { betterAuth } from "better-auth";
// import { admin } from "better-auth/plugins";
import { apiKey } from "@better-auth/api-key";
import { Kysely, PostgresDialect } from "kysely";
import { jwt } from "better-auth/plugins";
import { Pool } from "pg";

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  options: '-c search_path=better_auth,public',
});

pool.on('error', (err, client) => {
  console.error('Unexpected error, likely idle database client: ', err);
  // this happens with supabase due to realtime server demanding
});

const kysely = new Kysely({ dialect: new PostgresDialect({ pool }) });
const appUrl = (process.env.APP_URL || 'http://localhost:5173').replace(/\/$/, '');
const allowedOrigins = [...new Set([appUrl, 'http://localhost:5173', 'http://localhost:3000'])];

async function sendVerificationEmail({ user, url }) {
  const apiKey = process.env.RESEND_API_KEY;
  const from = process.env.EMAIL_FROM;
  if (!apiKey || !from) {
    throw new Error('Email verification requires RESEND_API_KEY and EMAIL_FROM.');
  }

  const safeUrl = url.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  const response = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from,
      to: [user.email],
      subject: 'Verify your Toothache account',
      text: `Verify your email address by opening this link: ${url}`,
      html: `<p>Verify your Toothache account to finish signing up.</p><p><a href="${safeUrl}">Verify email address</a></p>`,
    }),
  });

  if (!response.ok) {
    console.error('Verification email delivery failed with status:', response.status);
    throw new Error('Unable to send the verification email. Please try again later.');
  }
}

export const auth = betterAuth({
  database: {
    db: kysely,
    type: "postgres",
  },
  plugins: [
    /* admin(), */
    jwt(),
    apiKey({
      enableSessionForAPIKeys: true,
    }),
  ],
  // no database hooks because JWT tokens are signed on 
  // demand rather than asynchronously somewhere in the database
  trustedOrigins: allowedOrigins,
  cors: {
    enabled: true,
    origin: allowedOrigins,
    allowedHeaders: ["Content-Type", "Authorization",],
    allowedMethods: ["GET", "POST", "PUT", "DELETE", "OPTIONS"],
  },
  baseURL: process.env.BETTER_AUTH_URL || 'http://localhost:3000',
  emailAndPassword: {
    enabled: true,
    requireEmailVerification: false,
  },
});
