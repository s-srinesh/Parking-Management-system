#!/usr/bin/env bash
set -euo pipefail

# Deploy Parking Management System using Docker Compose
# Usage: ./deploy.sh [path-to-env-file]

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="${PROJECT_ROOT}/deploy/compose/docker-compose.yml"
ENV_FILE="${1:-${PROJECT_ROOT}/.env}"

if [[ ! -f "${ENV_FILE}" ]]; then
    echo "ERROR: Environment file not found at ${ENV_FILE}" >&2
    echo "Copy .env.example to .env and configure real secrets first." >&2
    exit 1
fi

sed -i 's/\r$//' "${ENV_FILE}" "${COMPOSE_FILE}" "${PROJECT_ROOT}/deploy/nginx/nginx.conf" "${PROJECT_ROOT}/deploy/nginx/frontend.conf"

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
    echo "WARNING: MONGO_PASSWORD is still set to the initial default (262005). Change it before production!" >&2
fi

docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" config --quiet
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" up -d --build --remove-orphans
docker image prune -af --filter "until=12h" >/dev/null 2>&1 || true

sleep 10
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" ps

curl -fsS -o /dev/null "http://127.0.0.1:${NGINX_LOCAL_PORT:-80}/"
for i in $(seq 1 10); do
    if curl -fsS "http://127.0.0.1:${NGINX_LOCAL_PORT:-80}/api/health"; then
        echo ""
        echo "Deployment successful!"
        exit 0
    fi
    sleep 3
done

echo "ERROR: End-to-end /api/health check failed." >&2
exit 1
