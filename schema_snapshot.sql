pg_dump: warning: there are circular foreign-key constraints on this table:
pg_dump: detail: hypertable
pg_dump: hint: You might not be able to restore the dump without using --disable-triggers or temporarily dropping the constraints.
pg_dump: hint: Consider using a full dump instead of a --data-only dump to avoid this problem.
pg_dump: warning: there are circular foreign-key constraints on this table:
pg_dump: detail: chunk
pg_dump: hint: You might not be able to restore the dump without using --disable-triggers or temporarily dropping the constraints.
pg_dump: hint: Consider using a full dump instead of a --data-only dump to avoid this problem.
pg_dump: warning: there are circular foreign-key constraints on this table:
pg_dump: detail: continuous_agg
pg_dump: hint: You might not be able to restore the dump without using --disable-triggers or temporarily dropping the constraints.
pg_dump: hint: Consider using a full dump instead of a --data-only dump to avoid this problem.
--
-- PostgreSQL database dump
--

\restrict 0tjJxYSgy6Ga8q58y9cQbEYtHp56vxpwQXFKfU2m4dNU8adzcc7zevIELSUKUlR

-- Dumped from database version 15.14 (Ubuntu 15.14-1.pgdg22.04+1)
-- Dumped by pg_dump version 15.14 (Ubuntu 15.14-1.pgdg22.04+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: timescaledb; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS timescaledb WITH SCHEMA public;


--
-- Name: EXTENSION timescaledb; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION timescaledb IS 'Enables scalable inserts and complex queries for time-series data (Community Edition)';


--
-- Name: analytics; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA analytics;


ALTER SCHEMA analytics OWNER TO postgres;

--
-- Name: core; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA core;


ALTER SCHEMA core OWNER TO postgres;

--
-- Name: ops; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA ops;


ALTER SCHEMA ops OWNER TO postgres;

--
-- Name: citext; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS citext WITH SCHEMA public;


--
-- Name: EXTENSION citext; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION citext IS 'data type for case-insensitive character strings';


--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: postgis; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA public;


--
-- Name: EXTENSION postgis; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION postgis IS 'PostGIS geometry and geography spatial types and functions';


--
-- Name: uuid-ossp; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA public;


--
-- Name: EXTENSION "uuid-ossp"; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION "uuid-ossp" IS 'generate universally unique identifiers (UUIDs)';


--
-- Name: movement_type; Type: TYPE; Schema: core; Owner: postgres
--

CREATE TYPE core.movement_type AS ENUM (
    'sale',
    'restock',
    'transfer_in',
    'transfer_out',
    'adjustment'
);


ALTER TYPE core.movement_type OWNER TO postgres;

--
-- Name: order_status; Type: TYPE; Schema: core; Owner: postgres
--

CREATE TYPE core.order_status AS ENUM (
    'pending',
    'in_transit',
    'received',
    'cancelled'
);


ALTER TYPE core.order_status OWNER TO postgres;

--
-- Name: shipment_status; Type: TYPE; Schema: core; Owner: postgres
--

CREATE TYPE core.shipment_status AS ENUM (
    'pending',
    'in_transit',
    'arrived',
    'delayed',
    'cancelled'
);


ALTER TYPE core.shipment_status OWNER TO postgres;

--
-- Name: capture_daily_inventory_snapshot(); Type: FUNCTION; Schema: analytics; Owner: postgres
--

CREATE FUNCTION analytics.capture_daily_inventory_snapshot() RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  INSERT INTO analytics.daily_inventory_snapshot (warehouse_id, product_id, stock_quantity, utilization_percent)
  SELECT w.warehouse_id, psl.product_id, psl.quantity_in_stock,
         ROUND((SUM(psl.quantity_in_stock)::NUMERIC / w.capacity) * 100, 2)
  FROM core.product_stock_levels psl
  JOIN core.warehouses w ON psl.warehouse_id = w.warehouse_id
  GROUP BY w.warehouse_id, psl.product_id, w.capacity;
END;
$$;


ALTER FUNCTION analytics.capture_daily_inventory_snapshot() OWNER TO postgres;

--
-- Name: auto_reorder(); Type: FUNCTION; Schema: core; Owner: postgres
--

CREATE FUNCTION core.auto_reorder() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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
$$;


ALTER FUNCTION core.auto_reorder() OWNER TO postgres;

--
-- Name: track_shipment_location(); Type: FUNCTION; Schema: core; Owner: postgres
--

CREATE FUNCTION core.track_shipment_location() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE core.goods_shipments
  SET updated_at = now(),
      status = 'in_transit'
  WHERE shipment_id = NEW.shipment_id;
  RETURN NEW;
END;
$$;


ALTER FUNCTION core.track_shipment_location() OWNER TO postgres;

--
-- Name: log_change(); Type: FUNCTION; Schema: ops; Owner: postgres
--

CREATE FUNCTION ops.log_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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
$$;


ALTER FUNCTION ops.log_change() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: goods_shipments; Type: TABLE; Schema: core; Owner: postgres
--

CREATE TABLE core.goods_shipments (
    shipment_id uuid DEFAULT gen_random_uuid() NOT NULL,
    origin_warehouse_id uuid,
    destination_warehouse_id uuid,
    carrier_name character varying(100),
    tracking_number character varying(100),
    dispatched_at timestamp with time zone DEFAULT now(),
    expected_arrival timestamp with time zone,
    actual_arrival timestamp with time zone,
    status core.shipment_status DEFAULT 'pending'::core.shipment_status,
    total_weight_kg numeric(10,2),
    vehicle_gps_id text,
    metadata jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


ALTER TABLE core.goods_shipments OWNER TO postgres;

--
-- Name: roles; Type: TABLE; Schema: core; Owner: postgres
--

CREATE TABLE core.roles (
    role_id uuid DEFAULT gen_random_uuid() NOT NULL,
    name character varying(100) NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT now()
);


ALTER TABLE core.roles OWNER TO postgres;

--
-- Name: shipment_tracking_points; Type: TABLE; Schema: core; Owner: postgres
--

CREATE TABLE core.shipment_tracking_points (
    tracking_id bigint NOT NULL,
    shipment_id uuid,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    "position" public.geography(Point,4326) NOT NULL,
    speed_kph numeric(6,2),
    heading_deg numeric(5,2),
    temperature numeric(5,2),
    status_text text
);


ALTER TABLE core.shipment_tracking_points OWNER TO postgres;

--
-- Name: shipment_tracking_points_tracking_id_seq; Type: SEQUENCE; Schema: core; Owner: postgres
--

CREATE SEQUENCE core.shipment_tracking_points_tracking_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER TABLE core.shipment_tracking_points_tracking_id_seq OWNER TO postgres;

--
-- Name: shipment_tracking_points_tracking_id_seq; Type: SEQUENCE OWNED BY; Schema: core; Owner: postgres
--

ALTER SEQUENCE core.shipment_tracking_points_tracking_id_seq OWNED BY core.shipment_tracking_points.tracking_id;


--
-- Name: users; Type: TABLE; Schema: core; Owner: postgres
--

CREATE TABLE core.users (
    user_id uuid DEFAULT gen_random_uuid() NOT NULL,
    full_name character varying(120) NOT NULL,
    email public.citext NOT NULL,
    role character varying(50) DEFAULT 'operator'::character varying,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


ALTER TABLE core.users OWNER TO postgres;

--
-- Name: warehouses; Type: TABLE; Schema: core; Owner: postgres
--

CREATE TABLE core.warehouses (
    warehouse_id uuid DEFAULT gen_random_uuid() NOT NULL,
    name character varying(120) NOT NULL,
    location character varying(255),
    country_code character(2) DEFAULT 'NG'::bpchar,
    capacity bigint,
    current_utilization bigint DEFAULT 0,
    is_active boolean DEFAULT true,
    address_line text,
    city text,
    postal_code text,
    timezone text DEFAULT 'Africa/Lagos'::text,
    service_radius_km numeric(6,2) DEFAULT 50,
    geom public.geography(Point,4326),
    metadata jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    CONSTRAINT warehouses_capacity_check CHECK ((capacity > 0))
);


ALTER TABLE core.warehouses OWNER TO postgres;

--
-- Name: alerts; Type: TABLE; Schema: ops; Owner: postgres
--

CREATE TABLE ops.alerts (
    alert_id uuid DEFAULT gen_random_uuid() NOT NULL,
    type character varying(50),
    severity character varying(20),
    message text,
    entity_ref uuid,
    resolved boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT alerts_severity_check CHECK (((severity)::text = ANY ((ARRAY['info'::character varying, 'warning'::character varying, 'critical'::character varying])::text[])))
);


ALTER TABLE ops.alerts OWNER TO postgres;

--
-- Name: integration_logs; Type: TABLE; Schema: ops; Owner: postgres
--

CREATE TABLE ops.integration_logs (
    log_id bigint NOT NULL,
    service_name character varying(100),
    request_payload jsonb,
    response_payload jsonb,
    success boolean,
    error_message text,
    created_at timestamp with time zone DEFAULT now()
);


ALTER TABLE ops.integration_logs OWNER TO postgres;

--
-- Name: integration_logs_log_id_seq; Type: SEQUENCE; Schema: ops; Owner: postgres
--

CREATE SEQUENCE ops.integration_logs_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER TABLE ops.integration_logs_log_id_seq OWNER TO postgres;

--
-- Name: integration_logs_log_id_seq; Type: SEQUENCE OWNED BY; Schema: ops; Owner: postgres
--

ALTER SEQUENCE ops.integration_logs_log_id_seq OWNED BY ops.integration_logs.log_id;


--
-- Name: jobs; Type: TABLE; Schema: ops; Owner: postgres
--

CREATE TABLE ops.jobs (
    job_id uuid DEFAULT gen_random_uuid() NOT NULL,
    job_name character varying(100),
    schedule_cron character varying(50),
    last_run_at timestamp with time zone,
    next_run_at timestamp with time zone,
    status character varying(20) DEFAULT 'idle'::character varying,
    last_error text,
    created_at timestamp with time zone DEFAULT now()
);


ALTER TABLE ops.jobs OWNER TO postgres;

--
-- Name: system_settings; Type: TABLE; Schema: ops; Owner: postgres
--

CREATE TABLE ops.system_settings (
    key text NOT NULL,
    value jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now()
);


ALTER TABLE ops.system_settings OWNER TO postgres;

--
-- Name: shipment_tracking_points tracking_id; Type: DEFAULT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.shipment_tracking_points ALTER COLUMN tracking_id SET DEFAULT nextval('core.shipment_tracking_points_tracking_id_seq'::regclass);


--
-- Name: integration_logs log_id; Type: DEFAULT; Schema: ops; Owner: postgres
--

ALTER TABLE ONLY ops.integration_logs ALTER COLUMN log_id SET DEFAULT nextval('ops.integration_logs_log_id_seq'::regclass);


--
-- Name: goods_shipments goods_shipments_pkey; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.goods_shipments
    ADD CONSTRAINT goods_shipments_pkey PRIMARY KEY (shipment_id);


--
-- Name: goods_shipments goods_shipments_tracking_number_key; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.goods_shipments
    ADD CONSTRAINT goods_shipments_tracking_number_key UNIQUE (tracking_number);


--
-- Name: roles roles_name_key; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.roles
    ADD CONSTRAINT roles_name_key UNIQUE (name);


--
-- Name: roles roles_pkey; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.roles
    ADD CONSTRAINT roles_pkey PRIMARY KEY (role_id);


--
-- Name: shipment_tracking_points shipment_tracking_points_pkey; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.shipment_tracking_points
    ADD CONSTRAINT shipment_tracking_points_pkey PRIMARY KEY (tracking_id, recorded_at);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: warehouses warehouses_pkey; Type: CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.warehouses
    ADD CONSTRAINT warehouses_pkey PRIMARY KEY (warehouse_id);


--
-- Name: alerts alerts_pkey; Type: CONSTRAINT; Schema: ops; Owner: postgres
--

ALTER TABLE ONLY ops.alerts
    ADD CONSTRAINT alerts_pkey PRIMARY KEY (alert_id);


--
-- Name: integration_logs integration_logs_pkey; Type: CONSTRAINT; Schema: ops; Owner: postgres
--

ALTER TABLE ONLY ops.integration_logs
    ADD CONSTRAINT integration_logs_pkey PRIMARY KEY (log_id);


--
-- Name: jobs jobs_pkey; Type: CONSTRAINT; Schema: ops; Owner: postgres
--

ALTER TABLE ONLY ops.jobs
    ADD CONSTRAINT jobs_pkey PRIMARY KEY (job_id);


--
-- Name: system_settings system_settings_pkey; Type: CONSTRAINT; Schema: ops; Owner: postgres
--

ALTER TABLE ONLY ops.system_settings
    ADD CONSTRAINT system_settings_pkey PRIMARY KEY (key);


--
-- Name: idx_tracking_geom; Type: INDEX; Schema: core; Owner: postgres
--

CREATE INDEX idx_tracking_geom ON core.shipment_tracking_points USING gist ("position");


--
-- Name: idx_warehouse_geom; Type: INDEX; Schema: core; Owner: postgres
--

CREATE INDEX idx_warehouse_geom ON core.warehouses USING gist (geom);


--
-- Name: shipment_tracking_points_recorded_at_idx; Type: INDEX; Schema: core; Owner: postgres
--

CREATE INDEX shipment_tracking_points_recorded_at_idx ON core.shipment_tracking_points USING btree (recorded_at DESC);


--
-- Name: shipment_tracking_points ts_insert_blocker; Type: TRIGGER; Schema: core; Owner: postgres
--

CREATE TRIGGER ts_insert_blocker BEFORE INSERT ON core.shipment_tracking_points FOR EACH ROW EXECUTE FUNCTION _timescaledb_functions.insert_blocker();


--
-- Name: goods_shipments goods_shipments_destination_warehouse_id_fkey; Type: FK CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.goods_shipments
    ADD CONSTRAINT goods_shipments_destination_warehouse_id_fkey FOREIGN KEY (destination_warehouse_id) REFERENCES core.warehouses(warehouse_id);


--
-- Name: goods_shipments goods_shipments_origin_warehouse_id_fkey; Type: FK CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.goods_shipments
    ADD CONSTRAINT goods_shipments_origin_warehouse_id_fkey FOREIGN KEY (origin_warehouse_id) REFERENCES core.warehouses(warehouse_id);


--
-- Name: shipment_tracking_points shipment_tracking_points_shipment_id_fkey; Type: FK CONSTRAINT; Schema: core; Owner: postgres
--

ALTER TABLE ONLY core.shipment_tracking_points
    ADD CONSTRAINT shipment_tracking_points_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES core.goods_shipments(shipment_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict 0tjJxYSgy6Ga8q58y9cQbEYtHp56vxpwQXFKfU2m4dNU8adzcc7zevIELSUKUlR

