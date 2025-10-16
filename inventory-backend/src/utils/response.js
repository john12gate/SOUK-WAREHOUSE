/**
 * ---------------------------------------------------------------------
 * 📦 response.js
 * ---------------------------------------------------------------------
 * Standardizes API responses across controllers.
 */

export const successResponse = (message, data = {}, statusCode = 200) => ({
  success: true,
  message,
  statusCode,
  timestamp: new Date().toISOString(),
  data,
});

export const errorResponse = (message, error = {}, statusCode = 500) => ({
  success: false,
  message,
  statusCode,
  timestamp: new Date().toISOString(),
  error,
});
