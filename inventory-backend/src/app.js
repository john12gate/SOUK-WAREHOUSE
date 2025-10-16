// src/app.js
import express from "express";
import helmet from "helmet";
import cors from "cors";
import compression from "compression";
import morgan from "morgan";
import { randomUUID } from "node:crypto";

import apiRoutes from "./api/index.js";
import { verifyConnection } from "./config/db.js";
import env from "./config/env.js";
import logger from "./config/logger.js";

const app = express();

// Behind reverse proxy / Docker networking
app.set("trust proxy", 1);

// Security headers
app.use(
  helmet({
    crossOriginResourcePolicy: false, // adjust if you serve static assets
  })
);

// ---- CORS (credentials with explicit allow-list + safe fallback) ----
const allowedOrigins = (env.corsOrigins || "")
  .split(",")
  .map(s => s.trim())
  .filter(Boolean);

const corsOptions = {
  origin: (origin, cb) => {
    // allow server-to-server/tools with no Origin (curl, Postman)
    if (!origin) return cb(null, true);
    if (allowedOrigins.includes(origin)) return cb(null, true);
    return cb(new Error(`CORS blocked: ${origin}`));
  },
  credentials: env.corsCredentials === "true",
};
app.use(cors(corsOptions));
app.options("*", cors(corsOptions)); // fast preflight

// Compression + parsers
app.use(compression());
app.use(express.json({ limit: "10mb" }));
app.use(express.urlencoded({ extended: true }));

// Request ID for traceability
app.use((req, res, next) => {
  req.id = req.headers["x-request-id"] || randomUUID();
  res.setHeader("X-Request-Id", req.id);
  next();
});

// Access logs -> your winston
app.use(
  morgan(env.nodeEnv === "production" ? "combined" : "dev", {
    stream: { write: (msg) => logger.info(msg.trim(), { reqId: undefined }) },
  })
);

// Health/ready (also under /api/v1 for container probes)
app.get("/health", (req, res) =>
  res.json({ ok: true, service: "api", env: env.nodeEnv })
);
app.get("/ready", (req, res) => res.json({ ok: true }));
app.get("/api/v1/health", (req, res) =>
  res.json({ ok: true, service: "api", env: env.nodeEnv })
);
app.get("/api/v1/ready", (req, res) => res.json({ ok: true }));

// Mount API
app.use("/api/v1", apiRoutes);

// 404 (must be AFTER all routes)
app.use((req, res) => {
  res.status(404).json({ status: "error", message: "Route not found" });
});

// Central error handler (LAST)
app.use((err, req, res, next) => {
  const status = Number(err.status || err.statusCode) || 500;
  const payload = {
    status: "error",
    message:
      env.nodeEnv === "production" && status === 500
        ? "Internal Server Error"
        : err.message,
  };
  logger.error(err.stack || err.message, { reqId: req.id, status });
  res.status(status).json(payload);
});

// Start server only after DB is reachable
const server = await (async () => {
  await verifyConnection(); // pings SELECT 1 with retry
  return app.listen(env.port, () => {
    logger.info(`🚀 Server running at http://localhost:${env.port} (${env.nodeEnv})`);
  });
})();

// Graceful shutdown
const shutdown = (signal) => async () => {
  try {
    logger.warn(`⚠️  Received ${signal}, shutting down...`);
    server.close((err) => {
      if (err) {
        logger.error("HTTP server close error:", { message: err.message });
        process.exit(1);
      }
      logger.info("HTTP server closed");
      process.exit(0);
    });
    // Optionally: close DB pool if exported
    // await pool.end();
  } catch (e) {
    logger.error("Shutdown error:", { message: e.message });
    process.exit(1);
  }
};
process.on("SIGTERM", shutdown("SIGTERM"));
process.on("SIGINT", shutdown("SIGINT"));

export default app;
