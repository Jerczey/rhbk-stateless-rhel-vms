-- Run once on the primary after the keycloak role/db exist.
-- Passwords come from secrets/postgres.env (replace placeholders when applying).

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'replicator') THEN
    CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'ReplicatorPoC2026!';
  END IF;
END
$$;

SELECT pg_create_physical_replication_slot('site_b_standby')
WHERE NOT EXISTS (
  SELECT 1 FROM pg_replication_slots WHERE slot_name = 'site_b_standby'
);
