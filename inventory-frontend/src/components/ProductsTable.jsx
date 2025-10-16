import { useEffect, useMemo, useState } from "react";
import AdjustStockModal from "./AdjustStockModal.jsx";
import { api } from "../api/client.js";

export default function ProductsTable() {
  const [products, setProducts] = useState([]);
  const [stock, setStock] = useState([]);
  const [warehouses, setWarehouses] = useState([]);
  const [loading, setLoading] = useState(true);
  const [adjusting, setAdjusting] = useState(null); // product object

  const load = async () => {
    setLoading(true);
    try {
      const [p, s, w] = await Promise.all([
        api.listProducts(),
        api.listStock(),
        api.listWarehouses()
      ]);
      setProducts(p.data || p);      // supports your response envelope or plain
      setStock(s.data || s);
      setWarehouses(w.data || w);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => { load(); }, []);

  // Map stock by productId -> sum
  const stockByProduct = useMemo(() => {
    const m = new Map();
    stock.forEach(row => {
      const pid = row.product_id || row.product?.product_id;
      const qty = Number(row.quantity_in_stock || row.quantity || 0);
      m.set(pid, (m.get(pid) || 0) + qty);
    });
    return m;
  }, [stock]);

  const handleAdjustSubmit = async ({ warehouse_id, quantity_change }) => {
    try {
      await api.adjustStock({
        product_id: adjusting.product_id,
        warehouse_id,
        quantity_change
      });
      setAdjusting(null);
      await load();
    } catch (e) {
      alert(`Adjust failed: ${e.message}`);
    }
  };

  if (loading) return <div className="card">Loading products…</div>;

  return (
    <div className="card">
      <div className="h">
        <h2>Products & Stock</h2>
        <button className="btn" onClick={load}>Refresh</button>
      </div>
      <table className="table">
        <thead>
          <tr>
            <th>SKU</th><th>Name</th><th>Reorder</th><th>Stock</th><th>Actions</th>
          </tr>
        </thead>
        <tbody>
          {(products || []).map(p => {
            const total = stockByProduct.get(p.product_id) || 0;
            const low = total < (p.reorder_threshold ?? 0);
            return (
              <tr key={p.product_id}>
                <td>{p.sku}</td>
                <td>{p.name}</td>
                <td>{p.reorder_threshold}</td>
                <td style={{ color: low ? "var(--warn)" : "var(--text)" }}>{total}</td>
                <td>
                  <button className="btn" onClick={() => setAdjusting(p)}>Adjust</button>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>

      <AdjustStockModal
        open={!!adjusting}
        onClose={() => setAdjusting(null)}
        onSubmit={handleAdjustSubmit}
        product={adjusting}
        warehouses={warehouses}
      />
    </div>
  );
}
