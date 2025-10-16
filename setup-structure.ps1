# Create project root
$root = "inventory-backend"
New-Item -ItemType Directory -Force -Path $root | Out-Null

# Define folders
$folders = @(
    "$root/src/config",
    "$root/src/api",
    "$root/src/controllers",
    "$root/src/services",
    "$root/src/middleware",
    "$root/src/utils"
)

# Create folders
foreach ($folder in $folders) {
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
}

# Create files with optional sample comments
$files = @{
    "$root/src/config/db.js"                     = "# Database connection (pg pool)"
    "$root/src/config/env.js"                    = ""
    "$root/src/config/logger.js"                 = ""
    "$root/src/api/index.js"                     = "# Registers all routes"
    "$root/src/api/products.route.js"            = ""
    "$root/src/api/stock.route.js"               = ""
    "$root/src/api/purchaseOrders.route.js"      = ""
    "$root/src/api/warehouses.route.js"          = ""
    "$root/src/controllers/product.controller.js"         = ""
    "$root/src/controllers/stock.controller.js"           = ""
    "$root/src/controllers/purchaseOrder.controller.js"   = ""
    "$root/src/controllers/warehouse.controller.js"       = ""
    "$root/src/services/product.service.js"      = ""
    "$root/src/services/stock.service.js"        = ""
    "$root/src/services/purchaseOrder.service.js"= ""
    "$root/src/services/warehouse.service.js"    = ""
    "$root/src/middleware/errorHandler.js"       = ""
    "$root/src/middleware/asyncHandler.js"       = ""
    "$root/src/utils/response.js"                = ""
    "$root/src/utils/validation.js"              = ""
    "$root/src/app.js"                           = ""
    "$root/.env"                                 = ""
    "$root/package.json"                         = ""
    "$root/Dockerfile"                           = ""
    "$root/docker-compose.yml"                   = ""
    "$root/README.md"                            = ""
}

# Create files
foreach ($file in $files.Keys) {
    New-Item -ItemType File -Force -Path $file | Out-Null
    if ($files[$file]) { Set-Content -Path $file -Value $files[$file] }
}

Write-Host "✅ Folder and file structure created successfully at: $(Resolve-Path $root)"
