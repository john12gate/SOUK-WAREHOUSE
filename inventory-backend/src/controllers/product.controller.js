import asyncHandler from "../middleware/asyncHandler.js";
import { successResponse, errorResponse } from "../utils/response.js";
import logger from "../config/logger.js";
import * as ProductService from "../services/product.service.js";

/**
 * @desc Fetch all products with supplier and pricing info
 * @route GET /api/v1/products
 */
export const getAllProducts = asyncHandler(async (req, res) => {
  const data = await ProductService.getAllProductsService();
  logger.info(`Fetched ${data.length} products`);
  return successResponse(res, data, "Products retrieved successfully");
});

/**
 * @desc Fetch one product by ID
 * @route GET /api/v1/products/:id
 */
export const getProductById = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const product = await ProductService.getProductByIdService(id);
  if (!product) return errorResponse(res, "Product not found", 404);
  return successResponse(res, product, "Product retrieved successfully");
});

/**
 * @desc Create new product
 * @route POST /api/v1/products
 */
export const createProduct = asyncHandler(async (req, res) => {
  const payload = req.body;
  const created = await ProductService.createProductService(payload);
  logger.info(`Product created: ${created.product_id} (${created.name})`);
  return successResponse(res, created, "Product created successfully", 201);
});

/**
 * @desc Update existing product
 * @route PATCH /api/v1/products/:id
 */
export const updateProduct = asyncHandler(async (req, res) => {
  const { id } = req.params;
  const updates = req.body;
  const updated = await ProductService.updateProductService(id, updates);
  if (!updated) return errorResponse(res, "Product not found or not updated", 404);
  logger.info(`Product updated: ${id}`);
  return successResponse(res, updated, "Product updated successfully");
});
