

import pkg from "pg";
import env from "./env.js";
import logger from "./logger.js";

const { Pool } = pkg;

/**
 * --------------------------------------------
 * 🌍 PostgreSQL Connection Pool Configuration
 * --------------------------------------------
 * - SSL in production (Cloud SQL / RDS)
 * - UTC timezone for all sessions
 * - Full telemetry logging
 */
const pool = new Pool({
  connectionString: env.dbUrl,
  max: env.pool.max || 20,
  min: env.pool.min || 4,
  idleTimeoutMillis: env.pool.idle || 10000,
  connectionTimeoutMillis: env.pool.timeout || 10000,
  // ssl:
  //   env.nodeEnv === "production"
  //     ? { rejectUnauthorized: false }
  //     : false,

  ssl: env.dbSSL ? { rejectUnauthorized: false } : false,
});

// On successful connect
pool.on("connect", async (client) => {
  await client.query("SET TIME ZONE 'UTC'");
  logger.info("✅ PostgreSQL client connected (UTC timezone enforced)");
});

// On client error
pool.on("error", (err) => {
  logger.error("❌ Unexpected PostgreSQL error", {
    message: err.message,
    stack: err.stack,
  });
});

/**
 * --------------------------------------------
 * 🔍 Health check / retry verification
 * --------------------------------------------
 */
export const verifyConnection = async (retries = 5, delay = 2000) => {
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      await pool.query("SELECT 1");
      logger.info("🟢 Database connection verified");
      return true;
    } catch (err) {
      logger.warn(
        `⚠️ DB connection attempt ${attempt}/${retries} failed: ${err.message}`
      );
      if (attempt === retries) {
        logger.error("🚨 Database unreachable after multiple attempts, exiting...");
        process.exit(1);
      }
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
};

/**
 * --------------------------------------------
 * ⚙️ Core query executor (with timing + metrics)
 * --------------------------------------------
 */
export const query = async (text, params = []) => {
  const start = process.hrtime.bigint();
  const client = await pool.connect();

  try {
    const res = await client.query(text, params);
    const duration = Number(process.hrtime.bigint() - start) / 1_000_000; // ms
    logger.debug(`⏱ [${duration.toFixed(2)}ms] ${text.split("\n")[0].trim()}`);
    return res;
  } catch (err) {
    logger.error("💥 Query failed", { query: text, params, error: err.message });
    throw err;
  } finally {
    client.release();
  }
};

/**
 * --------------------------------------------
 * 🔁 Transaction-safe client getter
 * --------------------------------------------
 */
export const getClient = async () => {
  const client = await pool.connect();
  const originalQuery = client.query.bind(client);
  const originalRelease = client.release.bind(client);

  // Track queries per transaction
  const queries = [];
  client.query = (...args) => {
    queries.push(args[0]);
    return originalQuery(...args);
  };

  // Override release to log executed queries
  client.release = () => {
    logger.debug(`🔒 Transaction completed: ${queries.length} queries executed`);
    originalRelease();
  };

  return client;
};

/**
 * --------------------------------------------
 * 🧹 Graceful shutdown
 * --------------------------------------------
 */
export const closePool = async () => {
  try {
    await pool.end();
    logger.info("🧽 PostgreSQL connection pool closed cleanly");
  } catch (err) {
    logger.error("Error closing PostgreSQL pool", err);
  }
};

// Handle app termination signals
process.on("SIGTERM", closePool);
process.on("SIGINT", closePool);

export default pool;
