import { useEffect, useState } from "react";
import { api } from "../api/client.js";

export default function PurchaseOrdersTable() {
  const [pending, setPending] = useState([]);
  const [received, setReceived] = useState([]);
  const [loading, setLoading] = useState(true);

  const load = async () => {
    setLoading(true);
    try {
      const [p, r] = await Promise.all([
        api.listPurchaseOrders("pending"),
        api.listPurchaseOrders("received")
      ]);
      setPending(p.data || p);
      setReceived(r.data || r);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => { load(); }, []);

  const markReceived = async (id) => {
    try {
      await api.markOrderReceived(id);
      await load();
    } catch (e) {
      alert(`Receive failed: ${e.message}`);
    }
  };

  if (loading) return <div className="card">Loading purchase orders…</div>;

  const Row = ({ po, canReceive }) => (
    <tr key={po.order_id}>
      <td>{po.order_id}</td>
      <td>{po.supplier_name || po.supplier_id}</td>
      <td>{po.warehouse_name || po.warehouse_id}</td>
      <td>{po.total_amount} {po.currency || "USD"}</td>
      <td><span className={`badge ${po.status}`}>{po.status}</span></td>
      <td>{po.expected_arrival_date ? new Date(po.expected_arrival_date).toLocaleString() : "-"}</td>
      <td>
        {canReceive ? (
          <button className="btn primary" onClick={() => markReceived(po.order_id)}>Mark received</button>
        ) : null}
      </td>
    </tr>
  );

  return (
    <div className="row">
      <div className="card" style={{ flex: 1 }}>
        <div className="h"><h2>Pending Purchase Orders</h2><button className="btn" onClick={load}>Refresh</button></div>
        <table className="table">
          <thead>
            <tr><th>ID</th><th>Supplier</th><th>Warehouse</th><th>Total</th><th>Status</th><th>ETA</th><th>Action</th></tr>
          </thead>
          <tbody>
            {pending.length ? pending.map(po => <Row key={po.order_id} po={po} canReceive />) : (
              <tr><td colSpan="7">No pending orders</td></tr>
            )}
          </tbody>
        </table>
      </div>

      <div className="card" style={{ flex: 1 }}>
        <div className="h"><h2>Completed Purchase Orders</h2><button className="btn" onClick={load}>Refresh</button></div>
        <table className="table">
          <thead>
            <tr><th>ID</th><th>Supplier</th><th>Warehouse</th><th>Total</th><th>Status</th><th>Arrived</th><th/></tr>
          </thead>
          <tbody>
            {received.length ? received.map(po => <Row key={po.order_id} po={po} />) : (
              <tr><td colSpan="7">No completed orders</td></tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
