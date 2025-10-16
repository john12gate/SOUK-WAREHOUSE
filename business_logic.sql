BEGIN;

-- ==========================================================
-- SAFETY: Ensure needed schemas exist (no-op if already)
-- ==========================================================
CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS ops;
CREATE SCHEMA IF NOT EXISTS analytics;

-- ==========================================================
-- 0) CONSTRAINTS / INDEXES required by logic
-- ==========================================================

-- Ensure order_items has a single line per (order, product)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'uq_order_items_order_product'
  ) THEN
    ALTER TABLE core.order_items
    ADD CONSTRAINT uq_order_items_order_product UNIQUE (order_id, product_id);
  END IF;
END$$;

-- Index to speed up pending PO search in auto-reorder
CREATE INDEX IF NOT EXISTS idx_po_pending_supplier_wh
  ON core.purchase_orders (supplier_id, warehouse_id)
  WHERE status = 'pending' AND is_deleted = FALSE;

-- Helpful FK-driven indexes (if not present)
CREATE INDEX IF NOT EXISTS idx_psl_product ON core.product_stock_levels (product_id);
CREATE INDEX IF NOT EXISTS idx_psl_warehouse ON core.product_stock_levels (warehouse_id);
CREATE INDEX IF NOT EXISTS idx_oi_order ON core.order_items (order_id);
CREATE INDEX IF NOT EXISTS idx_oi_product ON core.order_items (product_id);

-- ==========================================================
-- 1) AUTO REORDER: drop + recreate function & trigger
--    - supplier-aware, capacity-aware, idempotent
--    - writes/merges order_items
--    - guarded WHEN clause to avoid reorder “storms”
-- ==========================================================

-- Drop old trigger safely
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_auto_reorder'
      AND tgrelid = 'core.product_stock_levels'::regclass
  ) THEN
    DROP TRIGGER trg_auto_reorder ON core.product_stock_levels;
  END IF;
END$$;

-- Drop old function if exists
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_proc
    WHERE proname = 'auto_reorder'
      AND pg_function_is_visible(oid)
      AND pg_get_function_identity_arguments(oid) = ''
  ) THEN
    DROP FUNCTION core.auto_reorder();
  END IF;
END$$;

CREATE OR REPLACE FUNCTION core.auto_reorder()
RETURNS TRIGGER AS $$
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
  -- warehouse context
  v_wh := NEW.warehouse_id;

  -- Supplier + cost from product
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

  -- Capacity info (row lock reduces jitter in high concurrency)
  SELECT capacity, (capacity - current_utilization)
    INTO v_capacity, v_available
  FROM core.warehouses
  WHERE warehouse_id = v_wh
  FOR UPDATE;

  v_available := GREATEST(COALESCE(v_available, 0), 0);

  -- Lead time
  SELECT COALESCE(lead_time_days, 3)
    INTO v_lead_days
  FROM core.suppliers
  WHERE supplier_id = v_supplier;

  -- Policy: target 2x threshold
  v_needed := (NEW.reorder_threshold * 2) - NEW.quantity_in_stock;

  IF v_needed <= 0 THEN
    RETURN NEW;
  END IF;

  -- Capacity clamp
  IF v_available < v_needed THEN
    INSERT INTO ops.alerts (type, severity, message, entity_ref, created_at)
    VALUES ('Capacity Alert', 'warning',
            CONCAT('Warehouse ', v_wh, ' cannot fit full reorder for product ', NEW.product_id,
                   '. Requested=', v_needed, ', Available=', v_available),
            v_wh, now());
    v_needed := v_available;
  END IF;

  IF v_needed <= 0 THEN
    RETURN NEW;
  END IF;

  -- Idempotency: reuse a pending PO for same supplier & warehouse if present
  SELECT po.order_id
    INTO v_existing_order_id
  FROM core.purchase_orders po
  WHERE po.supplier_id = v_supplier
    AND po.warehouse_id = v_wh
    AND po.status = 'pending'
    AND po.is_deleted = FALSE
  ORDER BY po.created_at DESC
  LIMIT 1;

  IF v_existing_order_id IS NOT NULL THEN
    -- Merge/Upsert line
    INSERT INTO core.order_items (order_id, product_id, quantity, unit_cost)
    VALUES (v_existing_order_id, NEW.product_id, v_needed, v_unit_cost)
    ON CONFLICT (order_id, product_id)
    DO UPDATE SET
      quantity = core.order_items.quantity + EXCLUDED.quantity,
      unit_cost = COALESCE(EXCLUDED.unit_cost, core.order_items.unit_cost);

    -- Re-total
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
    -- Create new PO + line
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

-- Recreate trigger with guarded WHEN clause to avoid storms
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

-- ==========================================================
-- 2) UTILIZATION: delete-safe + correct target row
-- ==========================================================

-- Drop old trigger safely
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_update_utilization'
      AND tgrelid = 'core.product_stock_levels'::regclass
  ) THEN
    DROP TRIGGER trg_update_utilization ON core.product_stock_levels;
  END IF;
END$$;

-- Drop old function if exists
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_proc
    WHERE proname = 'update_warehouse_utilization'
      AND pg_function_is_visible(oid)
      AND pg_get_function_identity_arguments(oid) = ''
  ) THEN
    DROP FUNCTION core.update_warehouse_utilization();
  END IF;
END$$;

CREATE OR REPLACE FUNCTION core.update_warehouse_utilization()
RETURNS TRIGGER AS $$
DECLARE
  v_total BIGINT;
  v_wh    UUID;
BEGIN
  v_wh := COALESCE(NEW.warehouse_id, OLD.warehouse_id);

  SELECT SUM(quantity_in_stock)
    INTO v_total
    FROM core.product_stock_levels
    WHERE warehouse_id = v_wh;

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

-- ==========================================================
-- 3) ANALYTICS: fix supplier performance view
--    (no 'delayed' status; compute delay by dates)
-- ==========================================================

-- Drop and recreate view idempotently
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class WHERE relname = 'v_supplier_performance' AND relkind = 'm') THEN
    DROP MATERIALIZED VIEW analytics.v_supplier_performance;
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

-- ==========================================================
-- 4) AUDIT COVERAGE: add audit triggers for critical tables
--    (reuses existing ops.log_change())
-- ==========================================================

-- Helper to add audit trigger if missing
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT 'core.products' AS tbl, 'trg_products_audit' AS trg
    UNION ALL SELECT 'core.purchase_orders','trg_purchase_orders_audit'
    UNION ALL SELECT 'core.order_items','trg_order_items_audit'
    UNION ALL SELECT 'core.product_stock_levels','trg_stock_levels_audit'
    UNION ALL SELECT 'core.suppliers','trg_suppliers_audit'
    UNION ALL SELECT 'core.warehouses','trg_warehouses_audit'
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger
      WHERE tgname = r.trg AND tgrelid = r.tbl::regclass
    ) THEN
      EXECUTE format(
        'CREATE TRIGGER %I
           AFTER INSERT OR UPDATE OR DELETE ON %s
           FOR EACH ROW EXECUTE FUNCTION ops.log_change();',
        r.trg, r.tbl
      );
    END IF;
  END LOOP;
END$$;

COMMIT;
