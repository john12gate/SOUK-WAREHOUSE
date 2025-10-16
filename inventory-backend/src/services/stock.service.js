import { query, getClient } from "../config/db.js";
import logger from "../config/logger.js";

export const getAllStockService = async () => {
  const sql = `
    SELECT ps.stock_id, p.name AS product_name, w.name AS warehouse_name,
           ps.quantity_in_stock, ps.reserved_stock, ps.reorder_threshold,
           CASE WHEN ps.quantity_in_stock < ps.reorder_threshold THEN TRUE ELSE FALSE END AS needs_reorder
    FROM core.product_stock_levels ps
    JOIN core.products p ON ps.product_id = p.product_id
    JOIN core.warehouses w ON ps.warehouse_id = w.warehouse_id
    ORDER BY p.name;
  `;
  const { rows } = await query(sql);
  return rows;
};

export const getLowStockProductsService = async () => {
  const sql = `
    SELECT p.name, w.name AS warehouse_name, ps.quantity_in_stock, ps.reorder_threshold
    FROM core.product_stock_levels ps
    JOIN core.products p ON ps.product_id = p.product_id
    JOIN core.warehouses w ON ps.warehouse_id = w.warehouse_id
    WHERE ps.quantity_in_stock < ps.reorder_threshold;
  `;
  const { rows } = await query(sql);
  return rows;
};

export const updateStockService = async (productId, warehouseId, quantityChange) => {
  const client = await getClient();
  try {
    await client.query("BEGIN");

    const selectSql = `
      SELECT quantity_in_stock, reorder_threshold
      FROM core.product_stock_levels
      WHERE product_id = $1 AND warehouse_id = $2
      FOR UPDATE;
    `;
    const { rows: stockRows } = await client.query(selectSql, [productId, warehouseId]);
    if (!stockRows.length) {
      await client.query("ROLLBACK");
      return null;
    }

    const newQuantity = stockRows[0].quantity_in_stock + Number(quantityChange);

    const updateSql = `
      UPDATE core.product_stock_levels
      SET quantity_in_stock = $3, updated_at = NOW()
      WHERE product_id = $1 AND warehouse_id = $2
      RETURNING *;
    `;
    const { rows: updatedRows } = await client.query(updateSql, [
      productId,
      warehouseId,
      newQuantity,
    ]);

    await client.query("COMMIT");

    logger.info(
      `Stock updated product=${productId}, warehouse=${warehouseId}, quantity=${newQuantity}`
    );
    return updatedRows[0];
  } catch (error) {
    await client.query("ROLLBACK");
    logger.error("Error updating stock: ", error);
    throw error;
  } finally {
    client.release();
  }
};
