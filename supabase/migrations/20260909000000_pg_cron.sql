create extension if not exists pg_cron;

select cron.schedule(
  'weekly-game-tick',
  '59 23 * * 0',
  $$ select public.process_world_tick(); $$
);

-- outbox table that tick status stuff gets sent into
CREATE TABLE public.game_outbox (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type text NOT NULL, -- ACTION_APPROVED, TICK_COMPLETED
    payload jsonb NOT NULL,
    processed boolean DEFAULT false,
    created_at timestamptz DEFAULT now()
);

