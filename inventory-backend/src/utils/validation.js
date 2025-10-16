import Joi from "joi";
import { errorResponse } from "./response.js";

/**
 * ---------------------------------------------------------------------
 * 🧩 validate(schema)
 * ---------------------------------------------------------------------
 * Validates request body/query/params based on the provided Joi schema.
 * Responds with 400 if validation fails.
 */
export const validate = (schema, property = "body") => {
  return (req, res, next) => {
    const { error, value } = schema.validate(req[property], {
      abortEarly: false,
      allowUnknown: false,
      stripUnknown: true,
    });

    if (error) {
      const details = error.details.map((d) => d.message);
      return res
        .status(400)
        .json(errorResponse("Validation failed", { errors: details }, 400));
    }

    req[property] = value; // sanitize input
    next();
  };
};

/**
 * ---------------------------------------------------------------------
 * 🧱 Example: Common Schemas
 * ---------------------------------------------------------------------
 */
export const schemas = {
  createProduct: Joi.object({
    sku: Joi.string().max(64).required(),
    name: Joi.string().max(150).required(),
    description: Joi.string().allow(""),
    unit_cost: Joi.number().min(0).required(),
    unit_price: Joi.number().min(0).required(),
    supplier_id: Joi.string().uuid().required(),
    reorder_threshold: Joi.number().min(1).default(10),
  }),

  updateStock: Joi.object({
    product_id: Joi.string().uuid().required(),
    warehouse_id: Joi.string().uuid().required(),
    quantity_change: Joi.number().required(),
  }),
};
