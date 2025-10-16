-- ==========================================================
-- INVENTORY MANAGEMENT SYSTEM (Enterprise + PostGIS + RLS)
-- Author: Alpha Global (GPT-5)
-- Version: 1.0
-- ==========================================================

CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS ops;
CREATE SCHEMA IF NOT EXISTS analytics;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "postgis";
CREATE EXTENSION IF NOT EXISTS "timescaledb";

-- ==========================================================
-- ===============  CORE  ===================================
-- ==========================================================

-- ------------------ USERS ------------------
CREATE TABLE core.users (
    user_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name           VARCHAR(120) NOT NULL,
    email               CITEXT UNIQUE NOT NULL,
    role                VARCHAR(50) DEFAULT 'operator',
    is_active           BOOLEAN DEFAULT TRUE,
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- ------------------ ROLES ------------------
CREATE TABLE core.roles (
    role_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                VARCHAR(100) UNIQUE NOT NULL,
    description         TEXT,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- ------------------ SUPPLIERS ------------------
CREATE TABLE core.suppliers (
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

-- ------------------ WAREHOUSES ------------------
CREATE TABLE core.warehouses (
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
CREATE INDEX idx_warehouse_geom ON core.warehouses USING GIST(geom);

-- ------------------ PRODUCTS ------------------
CREATE TABLE core.products (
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

-- ------------------ PRODUCT STOCK LEVELS ------------------
CREATE TABLE core.product_stock_levels (
    stock_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id          UUID NOT NULL REFERENCES core.products(product_id),
    warehouse_id        UUID NOT NULL REFERENCES core.warehouses(warehouse_id),
    quantity_in_stock   BIGINT DEFAULT 0,
    reserved_stock      BIGINT DEFAULT 0,
    reorder_threshold   INT DEFAULT 10,
    last_restocked_at   TIMESTAMPTZ,
    CONSTRAINT uq_product_warehouse UNIQUE (product_id, warehouse_id),
    created_at          TIMESTAMPTZ DEFAULT now(),
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- ------------------ PURCHASE ORDERS ------------------
CREATE TYPE core.order_status AS ENUM ('pending','in_transit','received','cancelled');

CREATE TABLE core.purchase_orders (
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

-- ------------------ ORDER ITEMS ------------------
CREATE TABLE core.order_items (
    item_id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id            UUID NOT NULL REFERENCES core.purchase_orders(order_id) ON DELETE CASCADE,
    product_id          UUID NOT NULL REFERENCES core.products(product_id),
    quantity            INT NOT NULL CHECK (quantity > 0),
    unit_cost           NUMERIC(12,2),
    total_cost          NUMERIC(14,2) GENERATED ALWAYS AS (quantity * unit_cost) STORED
);

-- ------------------ STOCK MOVEMENTS ------------------
CREATE TYPE core.movement_type AS ENUM ('sale','restock','transfer_in','transfer_out','adjustment');

CREATE TABLE core.stock_movements (
    movement_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id          UUID REFERENCES core.products(product_id),
    warehouse_id        UUID REFERENCES core.warehouses(warehouse_id),
    movement_type       core.movement_type NOT NULL,
    quantity            INT NOT NULL,
    reference_id        UUID,
    created_at          TIMESTAMPTZ DEFAULT now(),
    created_by          UUID REFERENCES core.users(user_id)
);

-- ------------------ GOODS SHIPMENTS ------------------
CREATE TYPE core.shipment_status AS ENUM ('pending','in_transit','arrived','delayed','cancelled');

CREATE TABLE core.goods_shipments (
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

-- ------------------ SHIPMENT TRACKING POINTS ------------------
CREATE TABLE core.shipment_tracking_points (
    tracking_id         BIGSERIAL PRIMARY KEY,
    shipment_id         UUID REFERENCES core.goods_shipments(shipment_id) ON DELETE CASCADE,
    recorded_at         TIMESTAMPTZ DEFAULT now(),
    position            GEOGRAPHY(Point,4326) NOT NULL,
    speed_kph           NUMERIC(6,2),
    heading_deg         NUMERIC(5,2),
    temperature         NUMERIC(5,2),
    status_text         TEXT
);
SELECT create_hypertable('core.shipment_tracking_points','recorded_at',if_not_exists=>TRUE);
CREATE INDEX idx_tracking_geom ON core.shipment_tracking_points USING GIST(position);

-- ==========================================================
-- ===============  OPS  ====================================
-- ==========================================================

-- ------------------ ALERTS ------------------
CREATE TABLE ops.alerts (
    alert_id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    type                VARCHAR(50),
    severity            VARCHAR(20) CHECK (severity IN ('info','warning','critical')),
    message             TEXT,
    entity_ref          UUID,
    resolved            BOOLEAN DEFAULT FALSE,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- ------------------ AUDIT LOG ------------------
CREATE TABLE ops.audit_log (
    log_id              BIGSERIAL PRIMARY KEY,
    table_name          TEXT NOT NULL,
    record_id           UUID,
    action              VARCHAR(20),
    before_state        JSONB,
    after_state         JSONB,
    changed_at          TIMESTAMPTZ DEFAULT now(),
    changed_by          UUID REFERENCES core.users(user_id)
);

-- ------------------ SYSTEM SETTINGS ------------------
CREATE TABLE ops.system_settings (
    key                 TEXT PRIMARY KEY,
    value               JSONB NOT NULL,
    updated_at          TIMESTAMPTZ DEFAULT now()
);

-- ==========================================================
-- ===============  ANALYTICS  ==============================
-- ==========================================================

-- ------------------ DAILY INVENTORY SNAPSHOT ------------------
CREATE TABLE analytics.daily_inventory_snapshot (
    snapshot_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    warehouse_id        UUID REFERENCES core.warehouses(warehouse_id),
    product_id          UUID REFERENCES core.products(product_id),
    stock_quantity      BIGINT,
    recorded_on         DATE DEFAULT CURRENT_DATE,
    utilization_percent NUMERIC(6,2)
);

-- ------------------ SUPPLIER PERFORMANCE ------------------
CREATE TABLE analytics.supplier_performance (
    report_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    supplier_id         UUID REFERENCES core.suppliers(supplier_id),
    avg_lead_time_days  NUMERIC(6,2),
    fulfillment_rate    NUMERIC(5,2),
    delayed_orders      INT,
    report_date         DATE DEFAULT CURRENT_DATE
);


-- ==========================================================
-- SCHEMA: analytics
-- PURPOSE: Warehousing, KPIs, dashboards, insights
-- ==========================================================

CREATE SCHEMA IF NOT EXISTS analytics;

-- ------------------ DAILY INVENTORY SNAPSHOT ------------------
CREATE TABLE IF NOT EXISTS analytics.daily_inventory_snapshot (
    snapshot_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    warehouse_id        UUID REFERENCES core.warehouses(warehouse_id),
    product_id          UUID REFERENCES core.products(product_id),
    stock_quantity      BIGINT,
    recorded_on         DATE DEFAULT CURRENT_DATE,
    utilization_percent NUMERIC(6,2),
    avg_reorder_threshold NUMERIC(6,2),
    created_at          TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX idx_inventory_snapshot_day ON analytics.daily_inventory_snapshot(recorded_on);

-- Materialized View: Warehouse utilization summary
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.v_warehouse_utilization AS
SELECT
  w.name AS warehouse_name,
  ROUND((SUM(psl.quantity_in_stock)::NUMERIC / w.capacity) * 100, 2) AS utilization_percent,
  COUNT(DISTINCT psl.product_id) AS total_products,
  CURRENT_DATE AS snapshot_date
FROM core.warehouses w
JOIN core.product_stock_levels psl ON w.warehouse_id = psl.warehouse_id
GROUP BY w.name, w.capacity
WITH NO DATA;

-- ------------------ SUPPLIER PERFORMANCE ------------------
CREATE TABLE IF NOT EXISTS analytics.supplier_performance (
    report_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    supplier_id         UUID REFERENCES core.suppliers(supplier_id),
    avg_lead_time_days  NUMERIC(6,2),
    fulfillment_rate    NUMERIC(5,2),
    delayed_orders      INT,
    report_date         DATE DEFAULT CURRENT_DATE
);

-- Materialized View: Monthly Supplier Performance
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.v_supplier_performance AS
SELECT
  s.name AS supplier_name,
  COUNT(po.order_id) AS total_orders,
  AVG(EXTRACT(DAY FROM (po.expected_arrival_date - po.order_date))) AS avg_lead_days,
  SUM(CASE WHEN po.status = 'received' THEN 1 ELSE 0 END)::float / COUNT(*) * 100 AS fulfillment_rate,
  SUM(CASE WHEN po.status = 'delayed' THEN 1 ELSE 0 END) AS delayed_orders,
  CURRENT_DATE AS report_date
FROM core.purchase_orders po
JOIN core.suppliers s ON po.supplier_id = s.supplier_id
GROUP BY s.name
WITH NO DATA;


-- ==========================================================
-- PURPOSE: Business logic automation (audit, reorder, tracking)
-- ==========================================================

CREATE SCHEMA IF NOT EXISTS ops;

-- ------------------ 1. AUDIT LOG TRIGGER ------------------
CREATE OR REPLACE FUNCTION ops.log_change() RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO ops.audit_log(table_name, record_id, action, before_state, after_state, changed_by)
  VALUES (
    TG_TABLE_NAME,
    COALESCE(NEW.product_id, OLD.product_id),
    TG_OP,
    to_jsonb(OLD),
    to_jsonb(NEW),
    current_setting('app.current_user_id', true)::uuid
  );
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_products_audit
AFTER INSERT OR UPDATE OR DELETE ON core.products
FOR EACH ROW EXECUTE FUNCTION ops.log_change();

-- ------------------ 2. AUTO REORDER TRIGGER ------------------
CREATE OR REPLACE FUNCTION core.auto_reorder() RETURNS TRIGGER AS $$
DECLARE
  v_needed INT;
  v_available BIGINT;
  v_warehouse_cap BIGINT;
BEGIN
  IF NEW.quantity_in_stock < NEW.reorder_threshold THEN
    SELECT capacity - current_utilization INTO v_available
    FROM core.warehouses WHERE warehouse_id = NEW.warehouse_id;

    v_needed := (NEW.reorder_threshold * 2) - NEW.quantity_in_stock;
    IF v_needed > v_available THEN
      v_needed := v_available;
    END IF;

    IF v_needed > 0 THEN
      INSERT INTO core.purchase_orders (supplier_id, warehouse_id, expected_arrival_date, total_amount)
      VALUES (
        NEW.product_id, NEW.warehouse_id,
        NOW() + INTERVAL '3 days', v_needed * (SELECT unit_cost FROM core.products WHERE product_id = NEW.product_id)
      );
      RAISE NOTICE 'Auto reorder triggered for product %', NEW.product_id;
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_auto_reorder
AFTER UPDATE OF quantity_in_stock ON core.product_stock_levels
FOR EACH ROW EXECUTE FUNCTION core.auto_reorder();

-- ------------------ 3. SHIPMENT TRACKING LOG ------------------
CREATE OR REPLACE FUNCTION core.track_shipment_location()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE core.goods_shipments
  SET updated_at = now(),
      status = 'in_transit'
  WHERE shipment_id = NEW.shipment_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_track_shipment
AFTER INSERT ON core.shipment_tracking_points
FOR EACH ROW EXECUTE FUNCTION core.track_shipment_location();

-- ------------------ 4. DAILY SNAPSHOT JOB ------------------
CREATE OR REPLACE FUNCTION analytics.capture_daily_inventory_snapshot()
RETURNS VOID AS $$
BEGIN
  INSERT INTO analytics.daily_inventory_snapshot (warehouse_id, product_id, stock_quantity, utilization_percent)
  SELECT w.warehouse_id, psl.product_id, psl.quantity_in_stock,
         ROUND((SUM(psl.quantity_in_stock)::NUMERIC / w.capacity) * 100, 2)
  FROM core.product_stock_levels psl
  JOIN core.warehouses w ON psl.warehouse_id = w.warehouse_id
  GROUP BY w.warehouse_id, psl.product_id, w.capacity;
END;
$$ LANGUAGE plpgsql;


-- ==========================================================
-- OPS: Jobs, Notifications, Integration Logs
-- ==========================================================

-- ------------------ SYSTEM JOBS ------------------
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

-- ------------------ NOTIFICATIONS ------------------
CREATE TABLE IF NOT EXISTS ops.notifications (
    notification_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id             UUID REFERENCES core.users(user_id),
    title               VARCHAR(255),
    body                TEXT,
    priority            VARCHAR(10) DEFAULT 'info',
    is_read             BOOLEAN DEFAULT FALSE,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- ------------------ INTEGRATION LOGS ------------------
CREATE TABLE IF NOT EXISTS ops.integration_logs (
    log_id              BIGSERIAL PRIMARY KEY,
    service_name        VARCHAR(100),
    request_payload     JSONB,
    response_payload    JSONB,
    success             BOOLEAN,
    error_message       TEXT,
    created_at          TIMESTAMPTZ DEFAULT now()
);

-- ==========================================================
-- END OF SCHEMA
-- ==========================================================
