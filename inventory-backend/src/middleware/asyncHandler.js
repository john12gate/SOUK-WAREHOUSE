/**
 * ---------------------------------------------------------------------
 * 🧩 asyncHandler
 * ---------------------------------------------------------------------
 * Wraps async controller functions to automatically forward errors
 * to Express' central error handler.
 */
export default function asyncHandler(fn) {
  return function (req, res, next) {
    Promise.resolve(fn(req, res, next)).catch(next);
  };
}
