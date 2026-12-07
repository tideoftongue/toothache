-- TODO: prevent audit mutation on UPDATE or DELETE. pls dont touch this lol
CREATE TABLE IF NOT EXISTS public.action_audit (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    action_id uuid NOT NULL,
    admin_user_id text NOT NULL,
    previous_status text NOT NULL DEFAULT 'pending',
    new_status text NOT NULL DEFAULT 'pending',
    reason text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.review_action(action_id uuid, admin_user_id text, new_status text, reason text)
RETURNS TABLE()
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    current_status text;
BEGIN
    IF new_status NOT IN ('accepted', 'rejected') THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'invalid review status';
    END IF;

    IF reason IS NULL OR length(trim(reason)) = 0 THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'provide a review reason';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.admin_roles ar
        WHERE ar.user_id = review_action.admin_user_id
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'reviewer is not admin!';
    END IF;

    SELECT a.status
    INTO current_status
    FROM public.actions a
    WHERE a.id = review_action.action_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = 'P0002',
            MESSAGE = 'action not found';
    END IF;

    IF current_status <> 'pending' THEN
        RAISE EXCEPTION USING
            ERRCODE = '55000',
            MESSAGE = 'action has already been reviewed!';
    END IF;

    UPDATE public.actions a
    SET status = review_action.new_status
    WHERE a.id = review_action.action_id;

    INSERT INTO public.action_audit(
        action_id,
        admin_user_id,
        previous_status,
        new_status,
        reason
    )
    VALUES(
        review_action.action_id,
        review_action.admin_user_id,
        current_status,
        review_action.new_status,
        trim(review_action.reason)
    );
    RETURN;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.review_action(uuid, text, text, text)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.review_action(uuid, text, text, text)
TO service_role;

ALTER TABLE public.action_audit
ADD CONSTRAINT action_audit_action_id_fkey
FOREIGN KEY (action_id)
REFERENCES public.actions(id)
ON DELETE RESTRICT; -- do not allow deletion
-- TODO: do not keep mutation restriction implicit, throw appropriate error code for mutation attempt