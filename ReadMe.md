Start the Stack

From the repo root:

docker compose up -d --build


What you’ll get:

DB on localhost:5436 (inside network it’s db:5432)

API on http://localhost:8000 (entrypoint: node src/app.js)

Frontend on http://localhost:5173 (Vite preview)

pgAdmin on http://localhost:8081


Open the Apps

Frontend: http://localhost:5173

(Calls API at http://localhost:8000/api/v1 via VITE_API_BASE_URL env.)

API health:

Try GET http://localhost:8000/api/v1/health (or /health if your code exposes that path)

pgAdmin: http://localhost:8081

Login: admin@local.com / admin

Add Server → Host: db, Port: 5432, User: postgres, Pass: postgres (unless changed)

6) Common Commands

See logs

docker compose logs -f db
docker compose logs -f app
docker compose logs -f web
docker compose logs -f pgadmin


Restart a service

docker compose restart app


Stop (keep data)

docker compose down


Reset everything (⚠️ deletes DB volume & re-runs init SQL)

docker compose down -v
docker compose up -d --build
