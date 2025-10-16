// import dotenv from "dotenv";
// import Joi from "joi";
// import path from "path";

// // Load .env from project root
// dotenv.config({ path: path.resolve(process.cwd(), ".env") });

// const envSchema = Joi.object({
//   NODE_ENV: Joi.string()
//     .valid("development", "production", "staging", "test")
//     .default("development"),
//   PORT: Joi.number().default(8000),
//   DATABASE_URL: Joi.string().uri().required().messages({
//     "string.empty": `"DATABASE_URL" is required`,
//   }),
//   LOG_LEVEL: Joi.string().valid("info", "warn", "error", "debug").default("info"),
//   POOL_MAX: Joi.number().default(30),
//   POOL_MIN: Joi.number().default(2),
//   POOL_IDLE: Joi.number().default(10000),
//   POOL_TIMEOUT: Joi.number().default(5000),
// }).unknown();

// const { error, value: env } = envSchema.validate(process.env, { abortEarly: false });
// if (error) {
//   console.error("❌ Invalid environment configuration:");
//   error.details.forEach((d) => console.error(`   - ${d.message}`));
//   process.exit(1);
// }

// export default Object.freeze({
//   nodeEnv: env.NODE_ENV,
//   port: env.PORT,
//   dbUrl: env.DATABASE_URL,
//   logLevel: env.LOG_LEVEL,
//   pool: {
//     max: env.POOL_MAX,
//     min: env.POOL_MIN,
//     idle: env.POOL_IDLE,
//     timeout: env.POOL_TIMEOUT,
//   },
// });





import dotenv from "dotenv";
import Joi from "joi";
import path from "path";

// Load .env from project root
dotenv.config({ path: path.resolve(process.cwd(), ".env") });

const envSchema = Joi.object({
  NODE_ENV: Joi.string().valid("development", "production", "staging", "test").default("development"),
  PORT: Joi.number().default(8000),

  // DB
  DATABASE_URL: Joi.string().uri().required().messages({
    "string.empty": `"DATABASE_URL" is required`,
  }),
  DB_SSL: Joi.string().valid("true", "false").default("false"),  // <— add this

  // PG pool
  POOL_MAX: Joi.number().default(30),
  POOL_MIN: Joi.number().default(2),
  POOL_IDLE: Joi.number().default(10000),
  POOL_TIMEOUT: Joi.number().default(5000),

  // Logging
  LOG_LEVEL: Joi.string().valid("info", "warn", "error", "debug").default("info"),
}).unknown();

const { error, value: env } = envSchema.validate(process.env, { abortEarly: false });
if (error) {
  console.error("❌ Invalid environment configuration:");
  error.details.forEach((d) => console.error(`   - ${d.message}`));
  process.exit(1);
}

export default Object.freeze({
  nodeEnv: env.NODE_ENV,
  port: env.PORT,
  dbUrl: env.DATABASE_URL,
  dbSSL: /^true$/i.test(env.DB_SSL),  // <— normalized boolean
  DB_SSL:false,
  logLevel: env.LOG_LEVEL,
  pool: {
    max: env.POOL_MAX,
    min: env.POOL_MIN,
    idle: env.POOL_IDLE,
    timeout: env.POOL_TIMEOUT,
  },
});
