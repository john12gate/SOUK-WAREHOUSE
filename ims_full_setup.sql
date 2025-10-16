docker cp .\ims_full_setup.sql ims-db:/tmp/ims_full_setup.sql
-- ============================================================================
-- INVENTORY MANAGEMENT SYSTEM (Enterprise + PostGIS + Timescale + Idempotent)
-- Author: Alpha Global (GPT-5)
-- Version: 1.0 (Unified: Schema + Patch + Seeder)
-- Safe to re-run: uses IF NOT EXISTS and guarded DO blocks.
-- ============================================================================

-- ---------- Safety & session ----------
SET client_min_messages = WARNING;
SET search_path = public, core, ops, analytics;

-- ---------- Extensions (must exist before objects that use them) ----------
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- ---------- Schemas ----------
CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS ops;
CREATE SCHEMA IF NOT EXISTS analytics;

-- ============================================================================
-- CORE TYPES
-- ============================================================================
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'order_status' AND typnamespace = 'core'::regnamespace) THEN
    EXECUTE 'CREATE TYPE core.order_status AS ENUM (''pending'',''in_transit'',''received'',''cancelled'')';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'movement_type' AND typnamespace = 'core'::regnamespace) THEN
    EXECUTE 'CREATE TYPE core.movement_type AS ENUM (''sale'',''restock'',''transfer_in'',''transfer_out'',''adjustment'')';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'shipment_status' AND typnamespace = 'core'::regnamespace) THEN
    EXECUTE 'CREATE TYPE core.shipment_status AS ENUM (''pending'',''in_transit'',''arrived'',''delayed'',''cancelled'')';
  END IF;
END$$;

-- ============================================================================
-- CORE TABLES
-- ============================================================================

-- Users
CREATE TABLE IF NOT EXISTS core.users (
    user_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name           VARCHAR(120) NOT NULL,
    email               CITEXT UNIQUE NOT NULL,
    role                VARCHAR(50) DEFAULT 'operator',
    is_active           BOOLEAN DEFAULT TRUE,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- Roles
CREATE TABLE IF NOT EXISTS core.roles (
    role_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                VARCHAR(100) UNIQUE NOT NULL,
    description         TEXT,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- Suppliers
CREATE TABLE IF NOT EXISTS core.suppliers (
    supplier_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                VARCHAR(150) NOT NULL,
    contact_email       CITEXT,
    contact_phone       VARCHAR(30),
    rating              NUMERIC(3,2) DEFAULT 5.00 CHECK (rating BETWEEN 0 AND 5),
    lead_time_days      INT DEFAULT 3,
    preferred           BOOLEAN DEFAULT FALSE,
    metadata            JSONB DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now(),
    created_by          UUID REFERENCES core.users(user_id),
    updated_by          UUID REFERENCES core.users(user_id)
);

-- Warehouses
CREATE TABLE IF NOT EXISTS core.warehouses (
    warehouse_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                VARCHAR(120) NOT NULL,
    location            VARCHAR(255),
    country_code        CHAR(2) DEFAULT 'NG',
    capacity            BIGINT CHECK (capacity > 0),
    current_utilization BIGINT DEFAULT 0,
    is_active           BOOLEAN DEFAULT TRUE,
    address_line        TEXT,
    city                TEXT,
    postal_code         TEXT,
    timezone            TEXT DEFAULT 'Africa/Lagos',
    service_radius_km   NUMERIC(6,2) DEFAULT 50,
    geom                GEOGRAPHY(Point,4326),
    metadata            JSONB DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_warehouse_geom ON core.warehouses USING GIST(geom);

-- Products
CREATE TABLE IF NOT EXISTS core.products (
    product_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    sku                 VARCHAR(64) UNIQUE NOT NULL,
    name                VARCHAR(150) NOT NULL,
    description         TEXT,
    reorder_threshold   INT DEFAULT 10,
    default_supplier_id UUID REFERENCES core.suppliers(supplier_id),
    unit_cost           NUMERIC(12,2) DEFAULT 0,
    unit_price          NUMERIC(12,2) DEFAULT 0,
    currency            CHAR(3) DEFAULT 'USD',
    is_active           BOOLEAN DEFAULT TRUE,
    metadata            JSONB DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- Product stock levels
CREATE TABLE IF NOT EXISTS core.product_stock_levels (
    stock_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id          UUID NOT NULL REFERENCES core.products(product_id),
    warehouse_id        UUID NOT NULL REFERENCES core.warehouses(warehouse_id),
    quantity_in_stock   BIGINT DEFAULT 0,
    reserved_stock      BIGINT DEFAULT 0,
    reorder_threshold   INT DEFAULT 10,
    last_restocked_at   TIMESTAMPTZ,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now(),
    CONSTRAINT uq_product_warehouse UNIQUE (product_id, warehouse_id)
);
CREATE INDEX IF NOT EXISTS idx_psl_product ON core.product_stock_levels (product_id);
CREATE INDEX IF NOT EXISTS idx_psl_warehouse ON core.product_stock_levels (warehouse_id);

-- Purchase orders
CREATE TABLE IF NOT EXISTS core.purchase_orders (
    order_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    supplier_id         UUID NOT NULL REFERENCES core.suppliers(supplier_id),
    warehouse_id        UUID NOT NULL REFERENCES core.warehouses(warehouse_id),
    order_date          TIMESTAMPTZ DEFAULT now(),
    expected_arrival_date TIMESTAMPTZ,
    status              core.order_status DEFAULT 'pending',
    total_amount        NUMERIC(14,2),
    currency            CHAR(3) DEFAULT 'USD',
    created_by          UUID REFERENCES core.users(user_id),
    updated_by          UUID REFERENCES core.users(user_id),
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now(),
    is_deleted          BOOLEAN DEFAULT FALSE
);
-- Hotfix: column referenced by analytics patch
ALTER TABLE core.purchase_orders
  ADD COLUMN IF NOT EXISTS actual_arrival TIMESTAMPTZ;

-- Order items
CREATE TABLE IF NOT EXISTS core.order_items (
    item_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id            UUID NOT NULL REFERENCES core.purchase_orders(order_id) ON DELETE CASCADE,
    product_id          UUID NOT NULL REFERENCES core.products(product_id),
    quantity            INT NOT NULL CHECK (quantity > 0),
    unit_cost           NUMERIC(12,2),
    total_cost          NUMERIC(14,2) GENERATED ALWAYS AS (quantity * unit_cost) STORED
);
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'uq_order_items_order_product') THEN
    ALTER TABLE core.order_items ADD CONSTRAINT uq_order_items_order_product UNIQUE (order_id, product_id);
  END IF;
END$$;
CREATE INDEX IF NOT EXISTS idx_oi_order ON core.order_items (order_id);
CREATE INDEX IF NOT EXISTS idx_oi_product ON core.order_items (product_id);

-- Stock movements
CREATE TABLE IF NOT EXISTS core.stock_movements (
    movement_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id          UUID REFERENCES core.products(product_id),
    warehouse_id        UUID REFERENCES core.warehouses(warehouse_id),
    movement_type       core.movement_type NOT NULL,
    quantity            INT NOT NULL,
    reference_id        UUID,
    created_at          TIMESTAMPTZ DEFAULT now(),
    created_by          UUID REFERENCES core.users(user_id)
);

-- Goods shipments
CREATE TABLE IF NOT EXISTS core.goods_shipments (
    shipment_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    origin_warehouse_id UUID REFERENCES core.warehouses(warehouse_id),
    destination_warehouse_id UUID REFERENCES core.warehouses(warehouse_id),
    carrier_name        VARCHAR(100),
    tracking_number     VARCHAR(100) UNIQUE,
    dispatched_at       TIMESTAMPTZ DEFAULT now(),
    expected_arrival    TIMESTAMPTZ,
    actual_arrival      TIMESTAMPTZ,
    status              core.shipment_status DEFAULT 'pending',
    total_weight_kg     NUMERIC(10,2),
    vehicle_gps_id      TEXT,
    metadata            JSONB DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- Shipment tracking points (Hypertable)
-- Timescale rule: any UNIQUE/PK must include the time column.
CREATE TABLE IF NOT EXISTS core.shipment_tracking_points (
    tracking_id         BIGSERIAL,
    shipment_id         UUID REFERENCES core.goods_shipments(shipment_id) ON DELETE CASCADE,
    recorded_at         TIMESTAMPTZ DEFAULT now(),
    position            GEOGRAPHY(Point,4326) NOT NULL,
    speed_kph           NUMERIC(6,2),
    heading_deg         NUMERIC(5,2),
    temperature         NUMERIC(5,2),
    status_text         TEXT,
    CONSTRAINT shipment_tracking_points_pkey PRIMARY KEY (tracking_id, recorded_at)  -- composite includes time
);
CREATE INDEX IF NOT EXISTS idx_tracking_geom ON core.shipment_tracking_points USING GIST(position);

-- Create hypertable (idempotent)
SELECT create_hypertable('core.shipment_tracking_points','recorded_at', if_not_exists=>TRUE);

-- ============================================================================
-- OPS TABLES
-- ============================================================================
CREATE TABLE IF NOT EXISTS ops.alerts (
    alert_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    type                VARCHAR(50),
    severity            VARCHAR(20) CHECK (severity IN ('info','warning','critical')),
    message             TEXT,
    entity_ref          UUID,
    resolved            BOOLEAN DEFAULT FALSE,
    created_at          TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ops.audit_log (
    log_id              BIGSERIAL PRIMARY KEY,
    table_name          TEXT NOT NULL,
    record_id           UUID,
    action              VARCHAR(20),
    before_state        JSONB,
    after_state         JSONB,
    changed_at          TIMESTAMPTZ DEFAULT now(),
    changed_by          UUID REFERENCES core.users(user_id)
);

CREATE TABLE IF NOT EXISTS ops.system_settings (
    key                 TEXT PRIMARY KEY,
    value               JSONB NOT NULL,
    updated_at          TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ops.jobs (
    job_id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    job_name            VARCHAR(100),
    schedule_cron       VARCHAR(50),
    last_run_at         TIMESTAMPTZ,
    next_run_at         TIMESTAMPTZ,
    status              VARCHAR(20) DEFAULT 'idle',
    last_error          TEXT,
    created_at          TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ops.notifications (
    notification_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id             UUID REFERENCES core.users(user_id),
    title               VARCHAR(255),
    body                TEXT,
    priority            VARCHAR(10) DEFAULT 'info',
    is_read             BOOLEAN DEFAULT FALSE,
    created_at          TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ops.integration_logs (
    log_id              BIGSERIAL PRIMARY KEY,
    service_name        VARCHAR(100),
    request_payload     JSONB,
    response_payload    JSONB,
    success             BOOLEAN,
    error_message       TEXT,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- ============================================================================
-- ANALYTICS TABLES & MATERIALIZED VIEWS
-- ============================================================================
-- Daily inventory snapshot (table used by seeder)
CREATE TABLE IF NOT EXISTS analytics.daily_inventory_snapshot (
    snapshot_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    warehouse_id          UUID REFERENCES core.warehouses(warehouse_id),
    product_id            UUID REFERENCES core.products(product_id),
    stock_quantity        BIGINT,
    recorded_on           DATE DEFAULT CURRENT_DATE,
    utilization_percent   NUMERIC(6,2),
    avg_reorder_threshold NUMERIC(6,2),
    created_at            TIMESTAMPTZ DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inventory_snapshot_day ON analytics.daily_inventory_snapshot(recorded_on);

-- Supplier performance (table used by seeder)
CREATE TABLE IF NOT EXISTS analytics.supplier_performance (
    report_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    supplier_id         UUID REFERENCES core.suppliers(supplier_id),
    avg_lead_time_days  NUMERIC(6,2),
    fulfillment_rate    NUMERIC(5,2),
    delayed_orders      INT,
    report_date         DATE DEFAULT CURRENT_DATE
);

-- MVs (populate later with REFRESH as needed)
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.v_warehouse_utilization AS
SELECT
  w.name AS warehouse_name,
  ROUND((SUM(psl.quantity_in_stock)::NUMERIC / NULLIF(w.capacity,0)) * 100, 2) AS utilization_percent,
  COUNT(DISTINCT psl.product_id) AS total_products,
  CURRENT_DATE AS snapshot_date
FROM core.warehouses w
JOIN core.product_stock_levels psl ON w.warehouse_id = psl.warehouse_id
GROUP BY w.name, w.capacity
WITH NO DATA;

-- Recreate supplier MV to match latest logic (idempotent drop if exists)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
             WHERE n.nspname='analytics' AND c.relname='v_supplier_performance' AND c.relkind='m') THEN
    EXECUTE 'DROP MATERIALIZED VIEW analytics.v_supplier_performance';
  END IF;
END$$;

CREATE MATERIALIZED VIEW analytics.v_supplier_performance AS
SELECT
  s.name AS supplier_name,
  COUNT(po.order_id) AS total_orders,
  AVG(EXTRACT(DAY FROM (po.expected_arrival_date - po.order_date))) AS avg_lead_days,
  SUM(CASE WHEN po.status = 'received' THEN 1 ELSE 0 END)::float / NULLIF(COUNT(*),0) * 100 AS fulfillment_rate,
  SUM(
    CASE
      WHEN po.status <> 'cancelled'
       AND po.expected_arrival_date IS NOT NULL
       AND COALESCE(po.actual_arrival, po.updated_at, NOW()) > po.expected_arrival_date
      THEN 1 ELSE 0
    END
  ) AS delayed_orders,
  CURRENT_DATE AS report_date
FROM core.purchase_orders po
JOIN core.suppliers s ON po.supplier_id = s.supplier_id
WHERE po.is_deleted = FALSE
GROUP BY s.name
WITH NO DATA;

-- ============================================================================
-- FUNCTIONS & TRIGGERS (Idempotent)
-- ============================================================================

-- Audit trigger function
CREATE OR REPLACE FUNCTION ops.log_change() RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO ops.audit_log(table_name, record_id, action, before_state, after_state, changed_by)
  VALUES (
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    COALESCE((CASE WHEN TG_OP IN ('INSERT','UPDATE') THEN NEW.product_id END),
             (CASE WHEN TG_OP = 'DELETE' THEN OLD.product_id END)),
    TG_OP,
    to_jsonb(OLD),
    to_jsonb(NEW),
    NULLIF(current_setting('app.current_user_id', true), '')::uuid
  );
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;

-- Attach audit triggers where missing
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT 'core.products' AS tbl, 'trg_products_audit' AS trg
    UNION ALL SELECT 'core.purchase_orders','trg_purchase_orders_audit'
    UNION ALL SELECT 'core.order_items','trg_order_items_audit'
    UNION ALL SELECT 'core.product_stock_levels','trg_stock_levels_audit'
    UNION ALL SELECT 'core.suppliers','trg_suppliers_audit'
    UNION ALL SELECT 'core.warehouses','trg_warehouses_audit'
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = r.trg AND tgrelid = r.tbl::regclass) THEN
      EXECUTE format(
        'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %s
           FOR EACH ROW EXECUTE FUNCTION ops.log_change();', r.trg, r.tbl);
    END IF;
  END LOOP;
END$$;

-- Auto reorder (fresh version; drop old trigger/function if exist)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_auto_reorder' AND tgrelid='core.product_stock_levels'::regclass) THEN
    EXECUTE 'DROP TRIGGER trg_auto_reorder ON core.product_stock_levels';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname='auto_reorder' AND pg_function_is_visible(oid)
             AND pg_get_function_identity_arguments(oid)='') THEN
    EXECUTE 'DROP FUNCTION core.auto_reorder()';
  END IF;
END$$;

CREATE OR REPLACE FUNCTION core.auto_reorder() RETURNS TRIGGER AS $$
DECLARE
  v_needed            INT;
  v_available         BIGINT;
  v_capacity          BIGINT;
  v_lead_days         INT;
  v_supplier          UUID;
  v_unit_cost         NUMERIC(12,2);
  v_currency          CHAR(3) := 'USD';
  v_existing_order_id UUID;
  v_new_order_id      UUID;
  v_wh                UUID;
BEGIN
  v_wh := NEW.warehouse_id;

  SELECT default_supplier_id, unit_cost
    INTO v_supplier, v_unit_cost
  FROM core.products
  WHERE product_id = NEW.product_id;

  IF v_supplier IS NULL THEN
    INSERT INTO ops.alerts (type, severity, message, entity_ref, created_at)
    VALUES ('Auto Reorder', 'warning',
            CONCAT('Reorder skipped: product ', NEW.product_id, ' has no default supplier'),
            NEW.product_id, now());
    RETURN NEW;
  END IF;

  SELECT capacity, (capacity - current_utilization)
    INTO v_capacity, v_available
  FROM core.warehouses
  WHERE warehouse_id = v_wh
  FOR UPDATE;
  v_available := GREATEST(COALESCE(v_available, 0), 0);

  SELECT COALESCE(lead_time_days, 3)
    INTO v_lead_days
  FROM core.suppliers
  WHERE supplier_id = v_supplier;

  v_needed := (NEW.reorder_threshold * 2) - NEW.quantity_in_stock;
  IF v_needed <= 0 THEN RETURN NEW; END IF;

  IF v_available < v_needed THEN
    INSERT INTO ops.alerts (type, severity, message, entity_ref, created_at)
    VALUES ('Capacity Alert', 'warning',
            CONCAT('Warehouse ', v_wh, ' cannot fit full reorder for product ', NEW.product_id,
                   '. Requested=', v_needed, ', Available=', v_available),
            v_wh, now());
    v_needed := v_available;
  END IF;
  IF v_needed <= 0 THEN RETURN NEW; END IF;

  SELECT po.order_id INTO v_existing_order_id
  FROM core.purchase_orders po
  WHERE po.supplier_id = v_supplier
    AND po.warehouse_id = v_wh
    AND po.status = 'pending'
    AND po.is_deleted = FALSE
  ORDER BY po.created_at DESC
  LIMIT 1;

  IF v_existing_order_id IS NOT NULL THEN
    INSERT INTO core.order_items (order_id, product_id, quantity, unit_cost)
    VALUES (v_existing_order_id, NEW.product_id, v_needed, v_unit_cost)
    ON CONFLICT (order_id, product_id)
    DO UPDATE SET
      quantity = core.order_items.quantity + EXCLUDED.quantity,
      unit_cost = COALESCE(EXCLUDED.unit_cost, core.order_items.unit_cost);

    UPDATE core.purchase_orders
    SET total_amount = (
          SELECT COALESCE(SUM(oi.quantity * COALESCE(oi.unit_cost,0)),0)
          FROM core.order_items oi WHERE oi.order_id = v_existing_order_id
        ),
        expected_arrival_date = COALESCE(expected_arrival_date, now() + (v_lead_days || ' days')::interval),
        updated_at = now()
    WHERE order_id = v_existing_order_id;

    INSERT INTO ops.alerts (type, severity, message, entity_ref, created_at)
    VALUES ('Auto Reorder', 'info',
            CONCAT('Updated pending PO ', v_existing_order_id, ' with product ', NEW.product_id,
                   ' (+', v_needed, ') for warehouse ', v_wh),
            v_existing_order_id, now());
  ELSE
    INSERT INTO core.purchase_orders (
      supplier_id, warehouse_id, order_date, expected_arrival_date,
      status, total_amount, currency, created_at, updated_at, is_deleted
    )
    VALUES (
      v_supplier, v_wh, now(), now() + (v_lead_days || ' days')::interval,
      'pending', v_needed * COALESCE(v_unit_cost,0), v_currency, now(), now(), FALSE
    )
    RETURNING order_id INTO v_new_order_id;

    INSERT INTO core.order_items (order_id, product_id, quantity, unit_cost)
    VALUES (v_new_order_id, NEW.product_id, v_needed, v_unit_cost);

    INSERT INTO ops.alerts (type, severity, message, entity_ref, created_at)
    VALUES ('Auto Reorder', 'info',
            CONCAT('Auto PO ', v_new_order_id, ' created for product ', NEW.product_id,
                   ' (Qty ', v_needed, ') in warehouse ', v_wh),
            v_new_order_id, now());
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_auto_reorder
AFTER UPDATE OF quantity_in_stock ON core.product_stock_levels
FOR EACH ROW
WHEN (
  (OLD.quantity_in_stock IS DISTINCT FROM NEW.quantity_in_stock) AND
  (
    (OLD.quantity_in_stock >= NEW.reorder_threshold AND NEW.quantity_in_stock < NEW.reorder_threshold)
    OR
    (OLD.quantity_in_stock < NEW.reorder_threshold AND NEW.quantity_in_stock < OLD.quantity_in_stock)
  )
)
EXECUTE FUNCTION core.auto_reorder();

-- Update warehouse utilization trigger
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_update_utilization' AND tgrelid='core.product_stock_levels'::regclass) THEN
    EXECUTE 'DROP TRIGGER trg_update_utilization ON core.product_stock_levels';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname='update_warehouse_utilization' AND pg_function_is_visible(oid)
             AND pg_get_function_identity_arguments(oid)='') THEN
    EXECUTE 'DROP FUNCTION core.update_warehouse_utilization()';
  END IF;
END$$;

CREATE OR REPLACE FUNCTION core.update_warehouse_utilization() RETURNS TRIGGER AS $$
DECLARE v_total BIGINT; v_wh UUID;
BEGIN
  v_wh := COALESCE(NEW.warehouse_id, OLD.warehouse_id);
  SELECT SUM(quantity_in_stock) INTO v_total FROM core.product_stock_levels WHERE warehouse_id = v_wh;
  UPDATE core.warehouses
     SET current_utilization = COALESCE(v_total,0),
         updated_at = now()
   WHERE warehouse_id = v_wh;
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_update_utilization
AFTER INSERT OR UPDATE OR DELETE ON core.product_stock_levels
FOR EACH ROW EXECUTE FUNCTION core.update_warehouse_utilization();

-- Shipment tracking trigger
CREATE OR REPLACE FUNCTION core.track_shipment_location() RETURNS TRIGGER AS $$
BEGIN
  UPDATE core.goods_shipments
     SET updated_at = now(),
         status = 'in_transit'
   WHERE shipment_id = NEW.shipment_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='trg_track_shipment' AND tgrelid='core.shipment_tracking_points'::regclass) THEN
    EXECUTE 'CREATE TRIGGER trg_track_shipment AFTER INSERT ON core.shipment_tracking_points
             FOR EACH ROW EXECUTE FUNCTION core.track_shipment_location();';
  END IF;
END$$;

-- Daily snapshot function
CREATE OR REPLACE FUNCTION analytics.capture_daily_inventory_snapshot() RETURNS VOID AS $$
BEGIN
  INSERT INTO analytics.daily_inventory_snapshot (warehouse_id, product_id, stock_quantity, utilization_percent)
  SELECT w.warehouse_id, psl.product_id, psl.quantity_in_stock,
         ROUND((SUM(psl.quantity_in_stock)::NUMERIC / NULLIF(w.capacity,0)) * 100, 2)
  FROM core.product_stock_levels psl
  JOIN core.warehouses w ON psl.warehouse_id = w.warehouse_id
  GROUP BY w.warehouse_id, psl.product_id, w.capacity;
END;
$$ LANGUAGE plpgsql;

-- ============================================================================
-- SEEDER (Idempotent: TRUNCATE + INSERT)
-- ============================================================================

BEGIN;

TRUNCATE TABLE
  analytics.supplier_performance,
  analytics.daily_inventory_snapshot,
  ops.integration_logs,
  ops.notifications,
  ops.jobs,
  ops.alerts,
  core.shipment_tracking_points,
  core.goods_shipments,
  core.stock_movements,
  core.order_items,
  core.purchase_orders,
  core.product_stock_levels,
  core.products,
  core.warehouses,
  core.suppliers,
  core.roles,
  core.users
RESTART IDENTITY CASCADE;

-- Users & Roles
INSERT INTO core.users (full_name, email, role) VALUES
('Super Admin','admin@alpha-global.org','superadmin'),
('Ops Director','ops@alpha-global.org','manager'),
('Automation Bot','bot@alpha-global.org','service');

INSERT INTO core.roles (name, description) VALUES
('superadmin','Root access'),
('manager','Regional operations'),
('operator','Warehouse operator'),
('service','Automation & jobs');

-- Suppliers (50)
INSERT INTO core.suppliers (name, contact_email, contact_phone, rating, lead_time_days, preferred)
SELECT
  concat('Supplier_', i),
  concat('supplier', i, '@alpha-global.org'),
  '+234-80' || lpad((random()*9999999)::int::text,7,'0'),
  round((3.5 + random()*1.5)::numeric,2),
  (2 + (random()*5))::int,
  (random()<0.2)
FROM generate_series(1,50) AS s(i);

-- Warehouses (50)
INSERT INTO core.warehouses (name, location, country_code, capacity, current_utilization, city, geom)
SELECT
  concat('Warehouse_', i),
  concat('Zone_', (i%10)+1),
  (ARRAY['NG','NL','US','DE','SG','IN','GB','ZA'])[ceil(random()*8)],
  (50000 + (random()*500000))::int,
  (random()*300000)::int,
  concat('City_', i),
  ST_GeogFromText(
    'SRID=4326;POINT(' ||
    (-120 + random()*240)::text || ' ' ||
    (-60 + random()*120)::text || ')')
FROM generate_series(1,50) AS s(i);

-- Products (10,000)
INSERT INTO core.products (sku, name, description, reorder_threshold, default_supplier_id, unit_cost, unit_price, metadata)
SELECT
  'SKU-'||LPAD(i::text,6,'0'),
  concat('Product_', i),
  'High-volume stocked item for enterprise operations.',
  (5 + random()*25)::int,
  (SELECT supplier_id FROM core.suppliers ORDER BY random() LIMIT 1),
  round((random()*200)::numeric,2)+10,
  round((random()*300)::numeric,2)+50,
  jsonb_build_object('category','Category_'||(i%20),'warranty_months',(6 + (random()*24))::int)
FROM generate_series(1,10000) AS s(i);

-- Product stock levels (~10% coverage per warehouse)
INSERT INTO core.product_stock_levels (product_id, warehouse_id, quantity_in_stock, reserved_stock, reorder_threshold, last_restocked_at)
SELECT
  p.product_id,
  w.warehouse_id,
  (random()*1000)::int,
  (random()*50)::int,
  (5 + random()*25)::int,
  now() - (random()*INTERVAL '120 days')
FROM core.products p
JOIN core.warehouses w ON random() < 0.1;

-- Purchase orders (~100k)
INSERT INTO core.purchase_orders (supplier_id, warehouse_id, order_date, expected_arrival_date, status, total_amount)
SELECT
  (SELECT supplier_id FROM core.suppliers ORDER BY random() LIMIT 1),
  (SELECT warehouse_id FROM core.warehouses ORDER BY random() LIMIT 1),
  now() - (random()*INTERVAL '180 days'),
  now() - (random()*INTERVAL '150 days'),
  (ARRAY['pending','in_transit','received','cancelled'])[ceil(random()*4)],
  round((random()*20000)::numeric,2)
FROM generate_series(1,100000);

-- Order items (~250k)
INSERT INTO core.order_items (order_id, product_id, quantity, unit_cost)
SELECT
  po.order_id,
  p.product_id,
  (1 + random()*100)::int,
  p.unit_cost
FROM core.purchase_orders po
JOIN core.products p ON random()<0.002
LIMIT 250000;

-- Stock movements (~200k)
INSERT INTO core.stock_movements (product_id, warehouse_id, movement_type, quantity, created_by)
SELECT
  p.product_id,
  w.warehouse_id,
  (ARRAY['sale','restock','transfer_in','transfer_out','adjustment'])[ceil(random()*5)],
  (random()*150)::int,
  (SELECT user_id FROM core.users WHERE role='manager' LIMIT 1)
FROM core.products p, core.warehouses w
WHERE random()<0.002;

-- Goods shipments (10k)
INSERT INTO core.goods_shipments
(origin_warehouse_id, destination_warehouse_id, carrier_name, tracking_number, dispatched_at, expected_arrival, status, total_weight_kg)
SELECT
  w1.warehouse_id,
  w2.warehouse_id,
  'DHL Logistics',
  'TRACK-'||substr(md5(random()::text),1,10),
  now()-(random()*INTERVAL'10 days'),
  now()+(random()*INTERVAL'3 days'),
  (ARRAY['pending','in_transit','arrived','delayed'])[ceil(random()*4)],
  (random()*1500)::numeric(10,2)
FROM core.warehouses w1, core.warehouses w2
WHERE w1.warehouse_id<>w2.warehouse_id AND random()<0.002;

-- Shipment tracking points (~120k)
INSERT INTO core.shipment_tracking_points
(shipment_id,position,speed_kph,heading_deg,temperature,status_text,recorded_at)
SELECT
  s.shipment_id,
  ST_GeogFromText('SRID=4326;POINT('||(3.0+random()*10)::text||' '||(5.0+random()*10)::text||')'),
  40+(random()*60),
  0+(random()*360),
  20+(random()*10),
  'In transit',
  now()-(random()*INTERVAL'48 hours')
FROM core.goods_shipments s, generate_series(1,12);

-- OPS logs & jobs & notifications
INSERT INTO ops.alerts (type, severity, message, entity_ref)
SELECT
  'Stock Alert',
  (ARRAY['info','warning','critical'])[ceil(random()*3)],
  concat('Threshold event at ', to_char(now(),'YYYY-MM-DD'), ' for warehouse ', w.name),
  p.product_id
FROM core.product_stock_levels psl
JOIN core.products p USING(product_id)
JOIN core.warehouses w USING(warehouse_id)
WHERE random()<0.01;

INSERT INTO ops.jobs (job_name,schedule_cron,last_run_at,next_run_at,status)
SELECT
  concat('Job_', i),'*/10 * * * *',
  now()-INTERVAL'1 hour',now()+INTERVAL'10 min',
  (ARRAY['running','idle','failed'])[ceil(random()*3)]
FROM generate_series(1,100) i;

INSERT INTO ops.notifications (user_id,title,body,priority)
SELECT
  u.user_id,
  concat('System Alert_',i),
  'Automated system message for operational tracking.',
  (ARRAY['low','medium','high'])[ceil(random()*3)]
FROM core.users u, generate_series(1,50) i;

INSERT INTO ops.integration_logs (service_name,request_payload,response_payload,success)
SELECT
  'API_'||i,
  jsonb_build_object('request','ping','time',now()),
  jsonb_build_object('response','ok'),
  (random()<0.9)
FROM generate_series(1,1000) i;

-- Analytics: rolling daily snapshots (~ every 3 days across ~180 days)
DO $$
DECLARE i int := 0;
BEGIN
  WHILE i < 180 LOOP
    INSERT INTO analytics.daily_inventory_snapshot
    (warehouse_id,product_id,stock_quantity,utilization_percent,recorded_on)
    SELECT
      psl.warehouse_id,
      psl.product_id,
      (psl.quantity_in_stock-(random()*50))::int,
      ROUND((SUM(psl.quantity_in_stock)::NUMERIC / NULLIF(w.capacity,0))*100,2),
      CURRENT_DATE - i
    FROM core.product_stock_levels psl
    JOIN core.warehouses w ON psl.warehouse_id=w.warehouse_id
    WHERE random()<0.02
    GROUP BY psl.warehouse_id,psl.product_id,w.capacity;
    i := i + 3;
  END LOOP;
END$$;

-- Analytics: supplier performance sample rows
INSERT INTO analytics.supplier_performance
(supplier_id,avg_lead_time_days,fulfillment_rate,delayed_orders,report_date)
SELECT supplier_id,
       (3+random()*4)::numeric(4,2),
       (80+random()*20)::numeric(5,2),
       (random()*10)::int,
       CURRENT_DATE - (random()*INTERVAL'90 days')
FROM core.suppliers;

COMMIT;




-- =====================================================================
-- PATCH: Audit log compatibility (generic trigger + flexible record_id)
-- Place after: CREATE TABLE ops.audit_log (...);
-- Safe to re-run.
-- =====================================================================

-- 1) Ensure ops schema exists (no-op if already there)
CREATE SCHEMA IF NOT EXISTS ops;

-- 2) Make ops.audit_log.record_id a TEXT (if not already)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'ops'
      AND table_name  = 'audit_log'
      AND column_name = 'record_id'
      AND data_type  <> 'text'
  ) THEN
    EXECUTE 'ALTER TABLE ops.audit_log ALTER COLUMN record_id TYPE text USING record_id::text';
  END IF;
END
$$;

-- 3) Generic audit trigger function (no assumption about column names)
CREATE OR REPLACE FUNCTION ops.log_change() RETURNS trigger
LANGUAGE plpgsql
AS $func$
DECLARE
  v_new   jsonb := to_jsonb(NEW);
  v_old   jsonb := to_jsonb(OLD);
  v_id    text;
BEGIN
  -- Try common id fields (NEW first, then OLD); extend list as needed
  v_id := COALESCE(
    v_new->>'user_id', v_new->>'role_id', v_new->>'supplier_id', v_new->>'warehouse_id',
    v_new->>'product_id', v_new->>'stock_id', v_new->>'order_id', v_new->>'item_id',
    v_new->>'movement_id', v_new->>'shipment_id', v_new->>'tracking_id',
    v_new->>'alert_id', v_new->>'notification_id', v_new->>'job_id', v_new->>'log_id',
    v_new->>'report_id', v_new->>'snapshot_id',
    v_old->>'user_id', v_old->>'role_id', v_old->>'supplier_id', v_old->>'warehouse_id',
    v_old->>'product_id', v_old->>'stock_id', v_old->>'order_id', v_old->>'item_id',
    v_old->>'movement_id', v_old->>'shipment_id', v_old->>'tracking_id',
    v_old->>'alert_id', v_old->>'notification_id', v_old->>'job_id', v_old->>'log_id',
    v_old->>'report_id', v_old->>'snapshot_id'
  );

  INSERT INTO ops.audit_log(table_name, record_id, action, before_state, after_state, changed_by)
  VALUES (
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    v_id,
    TG_OP,
    to_jsonb(OLD),
    to_jsonb(NEW),
    NULLIF(current_setting('app.current_user_id', true), '')::uuid
  );

  RETURN COALESCE(NEW, OLD);
END;
$func$;



-- ==========================================================
-- PATCH: allow text -> enum for seeder convenience (idempotent)
-- This lets expressions like ARRAY['pending', ...][..] insert
-- into enum columns without manual ::enum casts.
-- ==========================================================

DO $$
BEGIN
  -- text -> core.order_status
  IF NOT EXISTS (
    SELECT 1 FROM pg_cast c
    JOIN pg_type s ON s.oid = c.castsource
    JOIN pg_type t ON t.oid = c.casttarget
    WHERE s.typname = 'text'
      AND t.typname = 'order_status'
      AND t.typnamespace = 'core'::regnamespace
  ) THEN
    EXECUTE 'CREATE CAST (text AS core.order_status) WITH INOUT AS IMPLICIT';
  END IF;

  -- text -> core.movement_type
  IF NOT EXISTS (
    SELECT 1 FROM pg_cast c
    JOIN pg_type s ON s.oid = c.castsource
    JOIN pg_type t ON t.oid = c.casttarget
    WHERE s.typname = 'text'
      AND t.typname = 'movement_type'
      AND t.typnamespace = 'core'::regnamespace
  ) THEN
    EXECUTE 'CREATE CAST (text AS core.movement_type) WITH INOUT AS IMPLICIT';
  END IF;

  -- text -> core.shipment_status
  IF NOT EXISTS (
    SELECT 1 FROM pg_cast c
    JOIN pg_type s ON s.oid = c.castsource
    JOIN pg_type t ON t.oid = c.casttarget
    WHERE s.typname = 'text'
      AND t.typname = 'shipment_status'
      AND t.typnamespace = 'core'::regnamespace
  ) THEN
    EXECUTE 'CREATE CAST (text AS core.shipment_status) WITH INOUT AS IMPLICIT';
  END IF;
END
$$;



-- Optional: refresh MVs if you want them populated immediately
-- REFRESH MATERIALIZED VIEW analytics.v_supplier_performance;
-- REFRESH MATERIALIZED VIEW analytics.v_warehouse_utilization;

\echo '✅ COMPLETE — Schema + Patch + Massive Seed applied successfully.'
