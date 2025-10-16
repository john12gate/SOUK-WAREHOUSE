import express from "express";
import productsRoutes from "./products.route.js";
import stockRoutes from "./stock.route.js";
import purchaseOrdersRoutes from "./purchaseOrders.route.js";
import warehousesRoutes from "./warehouses.route.js";

const router = express.Router();

// API health + version info
router.get("/health", (req, res) => {
  res.status(200).json({
    status: "ok",
    service: "Inventory Management API",
    version: "1.0.0",
    uptime: process.uptime(),
    timestamp: new Date().toISOString(),
  });
});

// Register all endpoints
router.use("/products", productsRoutes);
router.use("/stock", stockRoutes);
router.use("/purchase-orders", purchaseOrdersRoutes);
router.use("/warehouses", warehousesRoutes);

// Catch invalid routes at this level
// router.all(".*", (req, res) => {
//   res.status(404).json({
//     status: "error",
//     message: `Route ${req.originalUrl} not found`,
//   });
// });

export default router;
