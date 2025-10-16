import ProductsTable from "./components/ProductsTable.jsx";
import PurchaseOrdersTable from "./components/PurchaseOrdersTable.jsx";
import "./styles.css";

export default function App() {
  return (
    <div className="container">
      <header className="h" style={{ marginBottom: 16 }}>
        <h2>Inventory Console</h2>
        <div style={{ color: "var(--muted)" }}>
          API: {import.meta.env.VITE_API_BASE_URL || "http://localhost:8000/api/v1"}
        </div>
      </header>

      <div className="row">
        <div style={{ flex: 1 }}>
          <ProductsTable />
        </div>
      </div>

      <div style={{ height: 16 }} />

      <PurchaseOrdersTable />
    </div>
  );
}
