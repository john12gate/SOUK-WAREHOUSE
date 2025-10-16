import { useState } from "react";

export default function AdjustStockModal({ open, onClose, onSubmit, product, warehouses }) {
  const [warehouseId, setWarehouseId] = useState("");
  const [qty, setQty] = useState(0);

  if (!open) return null;

  const handleSubmit = (e) => {
    e.preventDefault();
    if (!warehouseId) return;
    onSubmit({ warehouse_id: warehouseId, quantity_change: Number(qty) });
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="card modal" onClick={(e) => e.stopPropagation()}>
        <div className="h">
          <h2>Adjust Stock — {product?.name}</h2>
          <button className="btn danger" onClick={onClose}>Close</button>
        </div>

        <form onSubmit={handleSubmit}>
          <div style={{ marginBottom: 12 }}>
            <label>Warehouse</label>
            <select className="select" value={warehouseId} onChange={(e) => setWarehouseId(e.target.value)}>
              <option value="">Select warehouse</option>
              {warehouses.map(w => (
                <option key={w.warehouse_id} value={w.warehouse_id}>{w.name}</option>
              ))}
            </select>
          </div>

          <div style={{ marginBottom: 12 }}>
            <label>Quantity change (negative for sales)</label>
            <input className="input" type="number" value={qty} onChange={(e)=>setQty(e.target.value)} />
          </div>

          <button className="btn primary" type="submit">Apply</button>
        </form>
      </div>
    </div>
  );
}
