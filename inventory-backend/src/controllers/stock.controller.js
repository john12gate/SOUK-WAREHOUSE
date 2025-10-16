import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import logger from "../config/logger.js";
import * as StockService from "../services/stock.service.js";

/**
 * @desc Get stock status across warehouses
 * @route GET /api/v1/stock
 */
export const getAllStock = asyncHandler(async (req, res) => {
  const stock = await StockService.getAllStockService();
  logger.info(`Stock data retrieved (${stock.length} records)`);
  return successResponse(res, stock, "Stock levels retrieved successfully");
});

/**
 * @desc Adjust stock quantity for a specific product and warehouse
 * @route PATCH /api/v1/stock/:productId/:warehouseId
 */
export const adjustStock = asyncHandler(async (req, res) => {
  const { productId, warehouseId } = req.params;
  const { quantity_change } = req.body;

  if (!quantity_change || isNaN(quantity_change))
    return errorResponse(res, "Invalid quantity_change provided", 400);

  const result = await StockService.updateStockService(productId, warehouseId, quantity_change);
  if (!result) return errorResponse(res, "Stock record not found", 404);

  logger.info(
    `Stock adjusted for product=${productId} in warehouse=${warehouseId}, change=${quantity_change}`
  );
  return successResponse(res, result, "Stock adjusted successfully");
});

/**
 * @desc Get low-stock products (below reorder threshold)
 * @route GET /api/v1/stock/low
 */
export const getLowStockProducts = asyncHandler(async (req, res) => {
  const data = await StockService.getLowStockProductsService();
  logger.warn(`Low stock alert for ${data.length} products`);
  return successResponse(res, data, "Low-stock products retrieved successfully");
});
