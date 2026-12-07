REVOKE EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid, text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.queue_shop_placement(integer, text, uuid, text)
TO service_role;
