CREATE TABLE IF NOT EXISTS public.admin_roles (
    user_id text primary key,
    granted_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.admin_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.action_audit ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.admin_roles FROM anon, authenticated;
REVOKE ALL ON public.action_audit FROM anon, authenticated;