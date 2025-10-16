import { query, getClient } from "../config/db.js";
import logger from "../config/logger.js";

export const getAllPurchaseOrdersService = async () => {
  const sql = `
    SELECT po.order_id, s.name AS supplier_name, w.name AS warehouse_name,
           po.status, po.total_amount, po.expected_arrival_date, po.created_at
    FROM core.purchase_orders po
    JOIN core.suppliers s ON po.supplier_id = s.supplier_id
    JOIN core.warehouses w ON po.warehouse_id = w.warehouse_id
    ORDER BY po.created_at DESC;
  `;
  const { rows } = await query(sql);
  return rows;
};

export const createPurchaseOrderService = async (supplierId, warehouseId, totalAmount) => {
  const sql = `
    INSERT INTO core.purchase_orders (supplier_id, warehouse_id, expected_arrival_date, total_amount)
    VALUES ($1, $2, NOW() + INTERVAL '3 days', $3)
    RETURNING *;
  `;
  const { rows } = await query(sql, [supplierId, warehouseId, totalAmount]);
  logger.info(`Purchase order created for warehouse ${warehouseId}`);
  return rows[0];
};

export const markOrderReceivedService = async (orderId) => {
  const client = await getClient();
  try {
    await client.query("BEGIN");

    const updateSql = `
      UPDATE core.purchase_orders
      SET status = 'received', updated_at = NOW()
      WHERE order_id = $1
      RETURNING *;
    `;
    const { rows } = await client.query(updateSql, [orderId]);
    if (!rows.length) {
      await client.query("ROLLBACK");
      return null;
    }

    const order = rows[0];
    const stockSql = `
      UPDATE core.product_stock_levels
      SET quantity_in_stock = quantity_in_stock + (
        SELECT SUM(oi.quantity)
        FROM core.order_items oi
        WHERE oi.order_id = $1
      ),
      last_restocked_at = NOW()
      WHERE warehouse_id = $2
      RETURNING *;
    `;
    await client.query(stockSql, [orderId, order.warehouse_id]);

    await client.query("COMMIT");
    logger.info(`Order ${orderId} marked as received.`);
    return order;
  } catch (err) {
    await client.query("ROLLBACK");
    logger.error("Failed to mark order received: ", err);
    throw err;
  } finally {
    client.release();
  }
};

export const cancelPurchaseOrderService = async (orderId) => {
  const sql = `
    UPDATE core.purchase_orders
    SET status = 'cancelled', updated_at = NOW()
    WHERE order_id = $1
    RETURNING *;
  `;
  const { rows } = await query(sql, [orderId]);
  if (!rows.length) return null;
  logger.warn(`Purchase order ${orderId} cancelled`);
  return rows[0];
};
