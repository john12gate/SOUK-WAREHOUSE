import express from "express";
import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import { query } from "../config/db.js";

const router = express.Router();

/**
 * @route   GET /api/v1/products
 * @desc    Get all products with supplier data
 */
router.get(
  "/",
  asyncHandler(async (req, res) => {
    const sql = `
      SELECT p.product_id, p.sku, p.name, p.description,
             p.unit_cost, p.unit_price, p.currency,
             s.name AS supplier_name, p.reorder_threshold,
             p.created_at, p.updated_at
      FROM core.products p
      LEFT JOIN core.suppliers s ON p.default_supplier_id = s.supplier_id
      ORDER BY p.name;
    `;
    const { rows } = await query(sql);
    return successResponse(res, rows, "Products fetched successfully");
  })
);

/**
 * @route   GET /api/v1/products/:id
 * @desc    Get one product by ID
 */
router.get(
  "/:id",
  asyncHandler(async (req, res) => {
    const { id } = req.params;
    const sql = `
      SELECT p.*, s.name AS supplier_name
      FROM core.products p
      LEFT JOIN core.suppliers s ON p.default_supplier_id = s.supplier_id
      WHERE p.product_id = $1;
    `;
    const { rows } = await query(sql, [id]);
    if (!rows.length) return errorResponse(res, "Product not found", 404);
    return successResponse(res, rows[0], "Product retrieved successfully");
  })
);

/**
 * @route   POST /api/v1/products
 * @desc    Add a new product
 */
router.post(
  "/",
  asyncHandler(async (req, res) => {
    const { sku, name, description, unit_cost, unit_price, supplier_id, reorder_threshold } =
      req.body;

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

    return successResponse(res, rows[0], "Product created successfully", 201);
  })
);

export default router;
