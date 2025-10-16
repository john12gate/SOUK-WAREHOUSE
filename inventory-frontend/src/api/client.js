// src/api/client.js
import axios from "axios";

// Prefer one env var; fall back gracefully
const BASE_URL =
  import.meta.env.VITE_API_BASE_URL ||
  import.meta.env.VITE_API_URL ||
  "http://localhost:8000/api/v1";

export const apiClient = axios.create({
  baseURL: BASE_URL,
  timeout: 10000,
  headers: { "Content-Type": "application/json" },
});

// Centralized error shaping
apiClient.interceptors.response.use(
  (res) => res,
  (err) => {
    const status = err?.response?.status;
    const serverMsg =
      err?.response?.data?.message ||
      err?.response?.data?.error ||
      err?.message;
    const msg = status ? `HTTP ${status}: ${serverMsg}` : `Network error: ${serverMsg}`;
    return Promise.reject(new Error(msg));
  }
);

const data = (p) => p.then((r) => r.data);

export const api = {
  // PRODUCTS
  listProducts: () => data(apiClient.get("/products")),

  // STOCK
  listStock: () => data(apiClient.get("/stock")),
  adjustStock: ({ product_id, warehouse_id, quantity_change }) =>
    data(
      apiClient.patch(`/stock/${product_id}/${warehouse_id}`, {
        quantity_change,
      })
    ),

  // PURCHASE ORDERS
  listPurchaseOrders: (status) =>
    data(
      apiClient.get("/purchase-orders", {
        params: status ? { status } : undefined,
      })
    ),
  markOrderReceived: (orderId) =>
    data(apiClient.patch(`/purchase-orders/${orderId}/receive`)),

  // WAREHOUSES
  listWarehouses: () => data(apiClient.get("/warehouses")),
};
