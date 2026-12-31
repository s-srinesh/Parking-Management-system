# Stage 1: Install production-only dependencies
FROM node:20-alpine AS deps

WORKDIR /usr/src/app

COPY backend/package*.json ./
RUN npm ci --omit=dev || npm install --omit=dev

# Stage 2: Minimal production runtime running as non-root user
FROM node:20-alpine AS runtime

ENV NODE_ENV=production
WORKDIR /usr/src/app

COPY --from=deps /usr/src/app/node_modules ./node_modules
COPY backend/ ./

USER node

# Internal port only — NEVER publish to the host/public internet
EXPOSE 5000

HEALTHCHECK --interval=15s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 5000) + '/api/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["node", "index.js"]
