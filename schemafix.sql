-- ========== PATCH: extensions + hypertable PK fix ==========
-- Run this in the 'inventory' database.

-- 0) Ensure required extensions exist (ok to re-run)
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- 1) If the hypertable exists with a bad PK, drop & recreate correctly.
DO $$
BEGIN
  -- If table exists, drop it so we can recreate with the right PK
  IF to_regclass('core.shipment_tracking_points') IS NOT NULL THEN
    DROP TABLE core.shipment_tracking_points CASCADE;
  END IF;
END$$;

-- 2) Recreate the shipment_tracking_points table with PK that includes 'recorded_at'
--    (requirement for Timescale hypertables)
CREATE TABLE IF NOT EXISTS core.shipment_tracking_points (
    tracking_id    BIGSERIAL,
    shipment_id    UUID REFERENCES core.goods_shipments(shipment_id) ON DELETE CASCADE,
    recorded_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    position       GEOGRAPHY(Point,4326) NOT NULL,
    speed_kph      NUMERIC(6,2),
    heading_deg    NUMERIC(5,2),
    temperature    NUMERIC(5,2),
    status_text    TEXT,
    PRIMARY KEY (tracking_id, recorded_at)
);

-- 3) Make it a hypertable on recorded_at (idempotent)
SELECT create_hypertable('core.shipment_tracking_points','recorded_at', if_not_exists => TRUE);

-- 4) Recreate GIST index for geo queries (idempotent)
CREATE INDEX IF NOT EXISTS idx_tracking_geom
  ON core.shipment_tracking_points USING GIST(position);
