# Define project root
$root = "inventory-frontend"
New-Item -ItemType Directory -Force -Path $root | Out-Null

# Define folders
$folders = @(
    "$root/src",
    "$root/src/api",
    "$root/src/components"
)

# Create folders
foreach ($folder in $folders) {
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
}

# Define files and optional starter comments
$files = @{
    "$root/package.json"                          = ""
    "$root/vite.config.js"                        = ""
    "$root/.env.example"                          = "# Example: VITE_API_URL=http://localhost:5000"
    "$root/index.html"                            = "<!DOCTYPE html>`n<html>`n  <head><title>Inventory App</title></head>`n  <body>`n    <div id='root'></div>`n    <script type='module' src='/src/main.jsx'></script>`n  </body>`n</html>"
    "$root/src/main.jsx"                          = "import React from 'react';`nimport ReactDOM from 'react-dom/client';`nimport App from './App.jsx';`nimport './styles.css';`n`nReactDOM.createRoot(document.getElementById('root')).render(<App />);"
    "$root/src/App.jsx"                           = "export default function App() {`n  return (<div>Inventory Frontend</div>);`n}"
    "$root/src/api/client.js"                     = "import axios from 'axios';`n`nexport const apiClient = axios.create({`n  baseURL: import.meta.env.VITE_API_URL || 'http://localhost:5000/api',`n});"
    "$root/src/components/ProductsTable.jsx"      = "export default function ProductsTable() {`n  return (<div>Products Table</div>);`n}"
    "$root/src/components/PurchaseOrdersTable.jsx"= "export default function PurchaseOrdersTable() {`n  return (<div>Purchase Orders Table</div>);`n}"
    "$root/src/components/AdjustStockModal.jsx"   = "export default function AdjustStockModal() {`n  return (<div>Adjust Stock Modal</div>);`n}"
    "$root/src/styles.css"                        = "body { font-family: Arial, sans-serif; margin: 0; padding: 0; }"
}

# Create files
foreach ($file in $files.Keys) {
    New-Item -ItemType File -Force -Path $file | Out-Null
    if ($files[$file]) { Set-Content -Path $file -Value $files[$file] }
}

Write-Host "✅ Frontend folder and file structure created successfully at: $(Resolve-Path $root)"
