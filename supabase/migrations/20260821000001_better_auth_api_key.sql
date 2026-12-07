-- api key storage required by the better auth apikey plugin

CREATE TABLE IF NOT EXISTS better_auth.apikey (
  id text PRIMARY KEY,
  "configId" text NOT NULL DEFAULT 'default',
  name text,
  start text,
  "referenceId" text NOT NULL,
  prefix text,
  key text NOT NULL,
  "refillInterval" integer,
  "refillAmount" integer,
  "lastRefillAt" timestamptz,
  enabled boolean NOT NULL DEFAULT true,
  "rateLimitEnabled" boolean NOT NULL DEFAULT true,
  "rateLimitTimeWindow" integer NOT NULL DEFAULT 86400000,
  "rateLimitMax" integer NOT NULL DEFAULT 10,
  "requestCount" integer NOT NULL DEFAULT 0,
  remaining integer,
  "lastRequest" timestamptz,
  "expiresAt" timestamptz,
  "createdAt" timestamptz NOT NULL DEFAULT now(),
  "updatedAt" timestamptz NOT NULL DEFAULT now(),
  permissions text,
  metadata text
);

CREATE INDEX IF NOT EXISTS apikey_config_id_idx
  ON better_auth.apikey ("configId");

CREATE INDEX IF NOT EXISTS apikey_reference_id_idx
  ON better_auth.apikey ("referenceId");

CREATE INDEX IF NOT EXISTS apikey_key_idx
  ON better_auth.apikey (key);
