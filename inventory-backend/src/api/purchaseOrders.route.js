import express from "express";
import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import { query } from "../config/db.js";

const router = express.Router();

/**
 * @route   GET /api/v1/purchase-orders
 * @desc    Get all purchase orders
 */
router.get(
  "/",
  asyncHandler(async (req, res) => {
    const sql = `
      SELECT po.order_id, s.name AS supplier_name, w.name AS warehouse_name,
             po.status, po.total_amount, po.expected_arrival_date, po.created_at
      FROM core.purchase_orders po
      JOIN core.suppliers s ON po.supplier_id = s.supplier_id
      JOIN core.warehouses w ON po.warehouse_id = w.warehouse_id
      ORDER BY po.created_at DESC;
    `;
    const { rows } = await query(sql);
    return successResponse(res, rows, "Purchase orders fetched successfully");
  })
);

/**
 * @route   POST /api/v1/purchase-orders
 * @desc    Create new purchase order
 */
router.post(
  "/",
  asyncHandler(async (req, res) => {
    const { supplier_id, warehouse_id, total_amount } = req.body;
    const sql = `
      INSERT INTO core.purchase_orders
        (supplier_id, warehouse_id, expected_arrival_date, total_amount)
      VALUES ($1, $2, NOW() + INTERVAL '3 days', $3)
      RETURNING *;
    `;
    const { rows } = await query(sql, [supplier_id, warehouse_id, total_amount]);
    return successResponse(res, rows[0], "Purchase order created successfully", 201);
  })
);

/**
 * @route   PATCH /api/v1/purchase-orders/:id/receive
 * @desc    Mark purchase order as received
 */
router.patch(
  "/:id/receive",
  asyncHandler(async (req, res) => {
    const { id } = req.params;
    const sql = `
      UPDATE core.purchase_orders
      SET status = 'received', updated_at = NOW()
      WHERE order_id = $1
      RETURNING *;
    `;
    const { rows } = await query(sql, [id]);
    if (!rows.length) return errorResponse(res, "Order not found", 404);
    return successResponse(res, rows[0], "Purchase order marked as received");
  })
);

export default router;
