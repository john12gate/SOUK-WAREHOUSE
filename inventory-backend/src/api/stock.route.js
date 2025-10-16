import express from "express";
import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import { query } from "../config/db.js";

const router = express.Router();

/**
 * @route   GET /api/v1/stock
 * @desc    View all product stock across warehouses
 */
router.get(
  "/",
  asyncHandler(async (req, res) => {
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
    return successResponse(res, rows, "Stock levels retrieved successfully");
  })
);

/**
 * @route   PATCH /api/v1/stock/:productId/:warehouseId
 * @desc    Adjust stock level for product in warehouse
 */
router.patch(
  "/:productId/:warehouseId",
  asyncHandler(async (req, res) => {
    const { productId, warehouseId } = req.params;
    const { quantity_change } = req.body;

    const sql = `
      UPDATE core.product_stock_levels
      SET quantity_in_stock = quantity_in_stock + $3, updated_at = NOW()
      WHERE product_id = $1 AND warehouse_id = $2
      RETURNING *;
    `;
    const { rows } = await query(sql, [productId, warehouseId, quantity_change]);

    if (!rows.length) return errorResponse(res, "Stock record not found", 404);
    return successResponse(res, rows[0], "Stock adjusted successfully");
  })
);

export default router;
