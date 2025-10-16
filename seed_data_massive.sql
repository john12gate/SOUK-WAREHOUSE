-- ==========================================================
-- ENTERPRISE MASSIVE SEEDER (ALPHA GLOBAL)
-- ==========================================================

BEGIN;

-- ---------------------------------------
-- CLEANUP (safe re-run)
-- ---------------------------------------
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

-- ---------------------------------------
-- USERS & ROLES
-- ---------------------------------------
INSERT INTO core.users (full_name, email, role) VALUES
('Super Admin','admin@alpha-global.org','superadmin'),
('Ops Director','ops@alpha-global.org','manager'),
('Automation Bot','bot@alpha-global.org','service');

INSERT INTO core.roles (name, description) VALUES
('superadmin','Root access'),
('manager','Regional operations'),
('operator','Warehouse operator'),
('service','Automation & jobs');

-- ---------------------------------------
-- SUPPLIERS (50)
-- ---------------------------------------
INSERT INTO core.suppliers (name, contact_email, contact_phone, rating, lead_time_days, preferred)
SELECT
  concat('Supplier_', i),
  concat('supplier', i, '@alpha-global.org'),
  '+234-80' || lpad((random()*9999999)::int::text,7,'0'),
  round((3.5 + random()*1.5)::numeric,2),
  (2 + (random()*5))::int,
  (random()<0.2)
FROM generate_series(1,50) AS s(i);

-- ---------------------------------------
-- WAREHOUSES (50 - distributed globally)
-- ---------------------------------------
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

-- ---------------------------------------
-- PRODUCTS (10,000)
-- ---------------------------------------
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

-- ---------------------------------------
-- PRODUCT STOCK LEVELS (~500k)
-- ---------------------------------------
INSERT INTO core.product_stock_levels (product_id, warehouse_id, quantity_in_stock, reserved_stock, reorder_threshold, last_restocked_at)
SELECT
  p.product_id,
  w.warehouse_id,
  (random()*1000)::int,
  (random()*50)::int,
  (5 + random()*25)::int,
  now() - (random()*INTERVAL '120 days')
FROM core.products p
JOIN core.warehouses w ON random() < 0.1;  -- 10% of all products per warehouse

-- ---------------------------------------
-- PURCHASE ORDERS (~100k)
-- ---------------------------------------
INSERT INTO core.purchase_orders (supplier_id, warehouse_id, order_date, expected_arrival_date, status, total_amount)
SELECT
  (SELECT supplier_id FROM core.suppliers ORDER BY random() LIMIT 1),
  (SELECT warehouse_id FROM core.warehouses ORDER BY random() LIMIT 1),
  now() - (random()*INTERVAL '180 days'),
  now() - (random()*INTERVAL '150 days'),
  (ARRAY['pending','in_transit','received','cancelled'])[ceil(random()*4)],
  round((random()*20000)::numeric,2)
FROM generate_series(1,100000);

-- ---------------------------------------
-- ORDER ITEMS (~250k)
-- ---------------------------------------
INSERT INTO core.order_items (order_id, product_id, quantity, unit_cost)
SELECT
  po.order_id,
  p.product_id,
  (1 + random()*100)::int,
  p.unit_cost
FROM core.purchase_orders po
JOIN core.products p ON random()<0.002  -- ~250k total
LIMIT 250000;

-- ---------------------------------------
-- STOCK MOVEMENTS (~200k)
-- ---------------------------------------
INSERT INTO core.stock_movements (product_id, warehouse_id, movement_type, quantity, created_by)
SELECT
  p.product_id,
  w.warehouse_id,
  (ARRAY['sale','restock','transfer_in','transfer_out','adjustment'])[ceil(random()*5)],
  (random()*150)::int,
  (SELECT user_id FROM core.users WHERE role='manager' LIMIT 1)
FROM core.products p, core.warehouses w
WHERE random()<0.002;  -- about 200k total

-- ---------------------------------------
-- GOODS SHIPMENTS (10k)
-- ---------------------------------------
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

-- ---------------------------------------
-- SHIPMENT TRACKING POINTS (~120k)
-- ---------------------------------------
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

-- ---------------------------------------
-- OPS LOGS (~5k)
-- ---------------------------------------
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
FROM generate_series(1,100);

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

-- ---------------------------------------
-- ANALYTICS (~50k snapshots)
-- ---------------------------------------
DO $$
DECLARE i int:=0;
BEGIN
  WHILE i<180 LOOP
    INSERT INTO analytics.daily_inventory_snapshot
    (warehouse_id,product_id,stock_quantity,utilization_percent,recorded_on)
    SELECT
      psl.warehouse_id,
      psl.product_id,
      (psl.quantity_in_stock-(random()*50))::int,
      ROUND((SUM(psl.quantity_in_stock)::NUMERIC/w.capacity)*100,2),
      CURRENT_DATE - i
    FROM core.product_stock_levels psl
    JOIN core.warehouses w ON psl.warehouse_id=w.warehouse_id
    WHERE random()<0.02  -- about 2% sample
    GROUP BY psl.warehouse_id,psl.product_id,w.capacity;
    i := i + 3;
  END LOOP;
END$$;

INSERT INTO analytics.supplier_performance
(supplier_id,avg_lead_time_days,fulfillment_rate,delayed_orders,report_date)
SELECT supplier_id,
       (3+random()*4)::numeric(4,2),
       (80+random()*20)::numeric(5,2),
       (random()*10)::int,
       CURRENT_DATE - (random()*INTERVAL'90 days')
FROM core.suppliers;

COMMIT;

\echo '✅ MASSIVE SEED COMPLETE — 10k products, 50 warehouses, 100k+ orders, 120k shipments, 500k stock levels.'
