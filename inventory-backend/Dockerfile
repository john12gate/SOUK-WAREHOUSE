FROM node:20-alpine

WORKDIR /usr/src/app

# Install only prod deps; fallback to npm install if lockfile missing
COPY package*.json ./
RUN npm ci --only=production || npm install --only=production

# Copy code
COPY . .

ENV NODE_ENV=production
ENV PORT=8000

EXPOSE 8000

# If you have a build step (TypeScript/Babel), add it here and run dist:
# RUN npm run build
# CMD ["node", "dist/app.js"]

CMD ["node", "src/app.js"]
