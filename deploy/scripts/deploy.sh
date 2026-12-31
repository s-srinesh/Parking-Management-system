#!/usr/bin/env bash
set -euo pipefail

# Deploy Parking Management System using Docker Compose
# Usage: ./deploy/scripts/deploy.sh [path-to-env-file]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
COMPOSE_FILE="${PROJECT_ROOT}/deploy/docker/docker-compose.yml"
ENV_FILE="${1:-${PROJECT_ROOT}/.env}"

if [[ ! -f "${ENV_FILE}" ]]; then
    echo "ERROR: Environment file not found at ${ENV_FILE}" >&2
    echo "Copy deploy/env/.env.example to .env and configure real secrets first." >&2
    exit 1
fi

# Guard against CRLF line endings copied from Windows
sed -i 's/\r$//' "${ENV_FILE}" "${COMPOSE_FILE}" "${PROJECT_ROOT}/deploy/docker/nginx/nginx.conf"

# Ensure required secrets are present and not placeholders
set -a
# shellcheck disable=SC1090
source "${ENV_FILE}"
set +a

: "${MONGO_USERNAME:?MONGO_USERNAME must be set in ${ENV_FILE}}"
: "${MONGO_PASSWORD:?MONGO_PASSWORD must be set in ${ENV_FILE}}"
: "${CLOUDFLARE_TUNNEL_TOKEN:?CLOUDFLARE_TUNNEL_TOKEN must be set in ${ENV_FILE}}"

if [[ "${CLOUDFLARE_TUNNEL_TOKEN}" == "CHANGE_ME_"* ]]; then
    echo "ERROR: CLOUDFLARE_TUNNEL_TOKEN is still a placeholder value." >&2
    exit 1
fi

if [[ "${MONGO_PASSWORD}" == "262005" ]]; then
    echo "WARNING: MONGO_PASSWORD is still set to the initial default (262005)." >&2
    echo "WARNING: Change it to a strong password before exposing this app to production users!" >&2
fi

echo "==> Validating Docker Compose configuration..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" config --quiet

echo "==> Building and starting containers..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" up -d --build --remove-orphans

echo "==> Cleaning up dangling images older than 12h..."
docker image prune -af --filter "until=12h" >/dev/null 2>&1 || true

echo "==> Waiting for services to initialize..."
sleep 10

echo "==> Container status:"
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" ps

echo "==> Checking Nginx -> Frontend..."
curl -fsS -o /dev/null "http://127.0.0.1:${NGINX_LOCAL_PORT:-80}/"
echo "Frontend check OK."

echo "==> Checking Nginx -> Backend (/api/health)..."
for i in $(seq 1 10); do
    if curl -fsS "http://127.0.0.1:${NGINX_LOCAL_PORT:-80}/api/health"; then
        echo ""
        echo "Deployment successful!"
        exit 0
    fi
    echo "Waiting for backend health (${i}/10)..."
    sleep 3
done

echo "ERROR: End-to-end /api/health check failed." >&2
exit 1
