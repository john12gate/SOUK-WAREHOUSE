import { query } from "../config/db.js";
import logger from "../config/logger.js";

export const getAllWarehousesService = async () => {
  const sql = `
    SELECT w.warehouse_id, w.name, w.city, w.country_code, w.capacity,
           w.current_utilization,
           ROUND((w.current_utilization::NUMERIC / NULLIF(w.capacity, 0)) * 100, 2) AS utilization_percent,
           ST_AsGeoJSON(w.geom) AS coordinates
    FROM core.warehouses w
    WHERE w.is_active = TRUE
    ORDER BY w.name;
  `;
  const { rows } = await query(sql);
  return rows;
};

export const getWarehouseByIdService = async (id) => {
  const sql = `
    SELECT w.*, ST_AsGeoJSON(w.geom) AS coordinates
    FROM core.warehouses w
    WHERE w.warehouse_id = $1;
  `;
  const { rows } = await query(sql, [id]);
  return rows[0] || null;
};

export const getWarehouseGeoService = async (id) => {
  const sql = `
    SELECT ST_AsGeoJSON(geom) AS coordinates
    FROM core.warehouses
    WHERE warehouse_id = $1;
  `;
  const { rows } = await query(sql, [id]);
  return rows[0] || null;
};

export const getWarehouseUtilizationService = async () => {
  const sql = `
    SELECT w.name AS warehouse_name,
           ROUND((SUM(psl.quantity_in_stock)::NUMERIC / w.capacity) * 100, 2) AS utilization_percent,
           COUNT(DISTINCT psl.product_id) AS product_count
    FROM core.warehouses w
    JOIN core.product_stock_levels psl ON w.warehouse_id = psl.warehouse_id
    GROUP BY w.name, w.capacity
    ORDER BY utilization_percent DESC;
  `;
  const { rows } = await query(sql);
  logger.info(`Fetched utilization data for ${rows.length} warehouses`);
  return rows;
};
