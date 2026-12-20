CREATE FUNCTION mondo.valid_rate_usage(smallint[], smallint[], bytea[], bigint[])
RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT
SET search_path = pg_catalog
AS $$
    SELECT cardinality($1) <= 100000
       AND cardinality($1) = cardinality($2)
       AND cardinality($1) = cardinality($3)
       AND cardinality($1) = cardinality($4)
       AND (cardinality($1) = 0 OR (
           array_ndims($1) = 1 AND array_lower($1, 1) = 1
           AND array_ndims($2) = 1 AND array_lower($2, 1) = 1
           AND array_ndims($3) = 1 AND array_lower($3, 1) = 1
           AND array_ndims($4) = 1 AND array_lower($4, 1) = 1
       ))
       AND NOT EXISTS (
           SELECT FROM unnest($1, $2, $3, $4) AS entry(scope, class, digest, count)
           WHERE scope IS NULL OR scope NOT BETWEEN 0 AND 3
              OR class IS NULL OR class NOT BETWEEN 0 AND 1
              OR count IS NULL OR count <= 0
              OR digest IS NULL
              OR octet_length(digest) <> CASE WHEN scope < 2 THEN 16 ELSE 0 END
       );
$$;

CREATE UNLOGGED TABLE mondo.public_rate_usage (
    batch_id bytea PRIMARY KEY CHECK (octet_length(batch_id) = 16),
    replica bytea NOT NULL CHECK (octet_length(replica) = 16),
    published_at timestamptz NOT NULL DEFAULT statement_timestamp(),
    process_spent bigint NOT NULL CHECK (process_spent >= 0),
    scopes smallint[] NOT NULL,
    classes smallint[] NOT NULL,
    digests bytea[] NOT NULL,
    spent bigint[] NOT NULL,
    CHECK (mondo.valid_rate_usage(scopes, classes, digests, spent))
);

CREATE INDEX public_rate_usage_published ON mondo.public_rate_usage (published_at, batch_id);

COMMENT ON TABLE mondo.public_rate_usage IS
    'Short-lived rate usage batches. Contains hourly keyed client and network digests and aggregate counts. Never store an address, form identifier, token or answer here.';
