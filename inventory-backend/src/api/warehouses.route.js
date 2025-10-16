import express from "express";
import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import { query } from "../config/db.js";

const router = express.Router();

/**
 * @route   GET /api/v1/warehouses
 * @desc    Get all warehouses with capacity utilization
 */
router.get(
  "/",
  asyncHandler(async (req, res) => {
    const sql = `
      SELECT w.warehouse_id, w.name, w.location, w.capacity,
             w.current_utilization, w.city, w.country_code,
             ROUND((w.current_utilization::NUMERIC / w.capacity) * 100, 2) AS utilization_percent,
             ST_AsGeoJSON(w.geom) AS coordinates
      FROM core.warehouses w
      WHERE w.is_active = TRUE
      ORDER BY w.name;
    `;
    const { rows } = await query(sql);
    return successResponse(res, rows, "Warehouses retrieved successfully");
  })
);

/**
 * @route   GET /api/v1/warehouses/:id
 * @desc    Get single warehouse with geo & stats
 */
router.get(
  "/:id",
  asyncHandler(async (req, res) => {
    const { id } = req.params;
    const sql = `
      SELECT w.*, ST_AsGeoJSON(w.geom) AS coordinates
      FROM core.warehouses w
      WHERE w.warehouse_id = $1;
    `;
    const { rows } = await query(sql, [id]);
    if (!rows.length) return errorResponse(res, "Warehouse not found", 404);
    return successResponse(res, rows[0], "Warehouse details retrieved successfully");
  })
);

export default router;
