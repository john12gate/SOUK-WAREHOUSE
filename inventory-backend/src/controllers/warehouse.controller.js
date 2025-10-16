import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import logger from "../config/logger.js";
import * as WarehouseService from "../services/warehouse.service.js";

/**
 * @desc Get all warehouses with capacity metrics
 * @route GET /api/v1/warehouses
 */
export const getAllWarehouses = asyncHandler(async (req, res) => {
  const warehouses = await WarehouseService.getAllWarehousesService();
  logger.info(`Fetched ${warehouses.length} warehouses`);
  return successResponse(res, warehouses, "Warehouses retrieved successfully");
});

/**
 * @desc Get specific warehouse with geo + capacity
 * @route GET /api/v1/warehouses/:id
 */
export const getWarehouseById = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const warehouse = await WarehouseService.getWarehouseByIdService(id);
  if (!warehouse) return errorResponse(res, "Warehouse not found", 404);
  return successResponse(res, warehouse, "Warehouse retrieved successfully");
});

/**
 * @desc Get geospatial warehouse data (for map rendering)
 * @route GET /api/v1/warehouses/:id/geo
 */
export const getWarehouseGeo = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const geo = await WarehouseService.getWarehouseGeoService(id);
  if (!geo) return errorResponse(res, "Warehouse location not found", 404);
  return successResponse(res, geo, "Warehouse location retrieved");
});

/**
 * @desc Get warehouse utilization summary
 * @route GET /api/v1/warehouses/utilization
 */
export const getWarehouseUtilization = asyncHandler(async (req, res) => {
  const data = await WarehouseService.getWarehouseUtilizationService();
  logger.info("Warehouse utilization metrics retrieved");
  return successResponse(res, data, "Warehouse utilization summary retrieved");
});
