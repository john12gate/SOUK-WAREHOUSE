docker run -d \
  --name inventorydb \
  -e POSTGRES_PASSWORD=admin \
  -p 5432:5432 \
  timescale/timescaledb-ha:pg16 \
  -c shared_preload_libraries=timescaledb,postgis


psql -U postgres -d postgres -f /database/build_all.sql



⚡ Estimated Scale (after run)
Table	Approx Rows
core.suppliers	50
core.warehouses	50
core.products	10,000
core.product_stock_levels	~500,000
core.purchase_orders	100,000
core.order_items	250,000
core.stock_movements	200,000
core.goods_shipments	10,000
core.shipment_tracking_points	120,000
ops.alerts	5,000
analytics.daily_inventory_snapshot	50,000+


psql -U postgres -d inventorydb -f 05_seed_data_massive.sql


SET synchronous_commit TO OFF;
SET maintenance_work_mem TO '256MB';

For performance visualization, connect Metabase/Grafana after seeding.






/db
 ├── 01_core_schema.sql           -- Users, roles, suppliers, warehouses, products, stock
 ├── 02_ops_schema.sql            -- Alerts, audit log, notifications, system jobs
 ├── 03_analytics_schema.sql      -- Snapshots, materialized views, supplier KPIs
 ├── 04_functions_triggers.sql    -- All triggers, functions, and business logic
 ├── 05_seed_data_massive.sql     -- Massive data generator (for demo/test load)
 └── 06_business_logic.sql        -- 🚀 Enterprise automation: auto_reorder, capacity mgmt, utilization updates








psql -U postgres -d inventorydb -f 01_core_schema.sql
psql -U postgres -d inventorydb -f 02_ops_schema.sql
psql -U postgres -d inventorydb -f 03_analytics_schema.sql
psql -U postgres -d inventorydb -f 04_functions_triggers.sql
psql -U postgres -d inventorydb -f 06_business_logic.sql
psql -U postgres -d inventorydb -f 05_seed_data_massive.sql
