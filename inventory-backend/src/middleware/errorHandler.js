import logger from "../config/logger.js";
import { errorResponse } from "../utils/response.js";

/**
 * ---------------------------------------------------------------------
 * 🧱 errorHandler
 * ---------------------------------------------------------------------
 * Global Express error-handling middleware with:
 * - Safe production responses
 * - Detailed developer output in non-production
 * - Error classification (DB, validation, business, etc.)
 */
export default function errorHandler(err, req, res, next) {
  const isProd = process.env.NODE_ENV === "production";

  const statusCode = err.statusCode || 500;
  const errorType = err.name || "InternalServerError";

  const errorPayload = {
    code: statusCode,
    type: errorType,
    message:
      isProd && statusCode === 500
        ? "An unexpected error occurred."
        : err.message,
    stack: isProd ? undefined : err.stack,
    path: req.originalUrl,
    method: req.method,
  };

  // Log structured error event
  logger.error("💥 Application Error", {
    ...errorPayload,
    stack: isProd ? undefined : err.stack,
  });

  return res
    .status(statusCode)
    .json(errorResponse(errorPayload.message, errorPayload, statusCode));
}
