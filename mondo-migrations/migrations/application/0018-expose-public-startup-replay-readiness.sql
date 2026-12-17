-- The public process may not read any response. At startup it still has to
-- refuse to serve while the response views need replay, so it asks this
-- function, which answers one boolean and no row. It runs as its owner with
-- a fixed search path and fully qualified names, and nobody may execute it
-- until a role script grants it.
CREATE FUNCTION mondo.response_view_needs_replay() RETURNS boolean
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (SELECT 1 FROM mondo.responses WHERE projected_save_count IS NULL)
$$;

REVOKE ALL ON FUNCTION mondo.response_view_needs_replay() FROM PUBLIC;
