import { query } from "../config/db.js";
import logger from "../config/logger.js";

export const getAllProductsService = async () => {
  const sql = `
    SELECT p.product_id, p.sku, p.name, p.description,
           p.unit_cost, p.unit_price, p.currency,
           s.name AS supplier_name, p.reorder_threshold,
           p.created_at, p.updated_at
    FROM core.products p
    LEFT JOIN core.suppliers s ON p.default_supplier_id = s.supplier_id
    WHERE p.is_active = TRUE
    ORDER BY p.name;
  `;
  const { rows } = await query(sql);
  return rows;
};

export const getProductByIdService = async (id) => {
  const sql = `
    SELECT p.*, s.name AS supplier_name
    FROM core.products p
    LEFT JOIN core.suppliers s ON p.default_supplier_id = s.supplier_id
    WHERE p.product_id = $1;
  `;
  const { rows } = await query(sql, [id]);
  return rows[0] || null;
};

export const createProductService = async (payload) => {
  const {
    sku,
    name,
    description,
    unit_cost,
    unit_price,
    supplier_id,
    reorder_threshold,
  } = payload;

  const sql = `
    INSERT INTO core.products 
      (sku, name, description, unit_cost, unit_price, default_supplier_id, reorder_threshold)
    VALUES ($1, $2, $3, $4, $5, $6, $7)
    RETURNING *;
  `;
  const { rows } = await query(sql, [
    sku,
    name,
    description,
    unit_cost,
    unit_price,
    supplier_id,
    reorder_threshold,
  ]);

  logger.info(`Product created: ${rows[0].name}`);
  return rows[0];
};

export const updateProductService = async (id, updates) => {
  const fields = [];
  const values = [];
  let i = 1;

  for (const [key, value] of Object.entries(updates)) {
    fields.push(`${key} = $${i++}`);
    values.push(value);
  }
  if (!fields.length) return null;

  const sql = `
    UPDATE core.products
    SET ${fields.join(", ")}, updated_at = NOW()
    WHERE product_id = $${i}
    RETURNING *;
  `;
  values.push(id);

  const { rows } = await query(sql, values);
  return rows[0] || null;
};
