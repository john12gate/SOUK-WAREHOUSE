import { createLogger, format, transports } from "winston";
import DailyRotateFile from "winston-daily-rotate-file";
import env from "./env.js";

const { combine, timestamp, printf, colorize, errors, json } = format;

const logFormat = printf(({ level, message, timestamp, stack }) => {
  return `${timestamp} [${level}] ${stack || message}`;
});

const logger = createLogger({
  level: env.logLevel,
  format: combine(
    timestamp({ format: "YYYY-MM-DD HH:mm:ss" }),
    errors({ stack: true }),
    env.nodeEnv === "production" ? json() : colorize(),
    logFormat
  ),
  transports: [
    new transports.Console({
      handleExceptions: true,
      stderrLevels: ["error"],
    }),
    new DailyRotateFile({
      filename: "logs/%DATE%-combined.log",
      datePattern: "YYYY-MM-DD",
      zippedArchive: true,
      maxSize: "20m",
      maxFiles: "14d",
      level: "info",
    }),
  ],
  exitOnError: false,
});

export default logger;
