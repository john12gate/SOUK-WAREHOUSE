import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import logger from "../config/logger.js";
import * as POService from "../services/purchaseOrder.service.js";

/**
 * @desc Get all purchase orders
 * @route GET /api/v1/purchase-orders
 */
export const getAllPurchaseOrders = asyncHandler(async (req, res) => {
  const orders = await POService.getAllPurchaseOrdersService();
  logger.info(`Fetched ${orders.length} purchase orders`);
  return successResponse(res, orders, "Purchase orders retrieved successfully");
});

/**
 * @desc Create new purchase order
 * @route POST /api/v1/purchase-orders
 */
export const createPurchaseOrder = asyncHandler(async (req, res) => {
  const { supplier_id, warehouse_id, total_amount } = req.body;

  if (!supplier_id || !warehouse_id || !total_amount)
    return errorResponse(res, "Missing required fields", 400);

  const created = await POService.createPurchaseOrderService(
    supplier_id,
    warehouse_id,
    total_amount
  );
  logger.info(`Created purchase order ${created.order_id}`);
  return successResponse(res, created, "Purchase order created successfully", 201);
});

/**
 * @desc Mark purchase order as received
 * @route PATCH /api/v1/purchase-orders/:id/receive
 */
export const markAsReceived = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const updated = await POService.markOrderReceivedService(id);

  if (!updated) return errorResponse(res, "Order not found", 404);
  logger.info(`Purchase order ${id} marked as received`);
  return successResponse(res, updated, "Purchase order marked as received");
});

/**
 * @desc Cancel purchase order
 * @route PATCH /api/v1/purchase-orders/:id/cancel
 */
export const cancelPurchaseOrder = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const cancelled = await POService.cancelPurchaseOrderService(id);
  if (!cancelled) return errorResponse(res, "Order not found", 404);
  logger.warn(`Purchase order ${id} cancelled`);
  return successResponse(res, cancelled, "Purchase order cancelled successfully");
});
