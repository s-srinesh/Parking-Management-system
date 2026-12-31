#!/usr/bin/env bash
set -euo pipefail

# Backup MongoDB database from the running Docker container
# Usage: ./deploy/scripts/backup.sh [backup-dir] [path-to-env-file]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BACKUP_DIR="${1:-${PROJECT_ROOT}/backups}"
ENV_FILE="${2:-${PROJECT_ROOT}/.env}"
MONGO_CONTAINER="${MONGO_CONTAINER:-parking-mongodb}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

if [[ ! -f "${ENV_FILE}" ]]; then
    echo "ERROR: Environment file not found at ${ENV_FILE}" >&2
    exit 1
fi

set -a
# shellcheck disable=SC1090
source "${ENV_FILE}"
set +a

: "${MONGO_USERNAME:?MONGO_USERNAME must be set in ${ENV_FILE}}"
: "${MONGO_PASSWORD:?MONGO_PASSWORD must be set in ${ENV_FILE}}"
MONGO_DATABASE="${MONGO_DATABASE:-parking}"

mkdir -p "${BACKUP_DIR}"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_FILE="${BACKUP_DIR}/${MONGO_DATABASE}_${TIMESTAMP}.archive.gz"

echo "==> Backing up MongoDB database '${MONGO_DATABASE}' from '${MONGO_CONTAINER}'..."
docker exec -i "${MONGO_CONTAINER}" \
    mongodump \
    --username="${MONGO_USERNAME}" \
    --password="${MONGO_PASSWORD}" \
    --authenticationDatabase=admin \
    --db="${MONGO_DATABASE}" \
    --archive \
    --gzip > "${BACKUP_FILE}"

chmod 600 "${BACKUP_FILE}"
echo "==> Backup created: ${BACKUP_FILE} ($(du -h "${BACKUP_FILE}" | cut -f1))"

echo "==> Removing backups older than ${RETENTION_DAYS} days..."
find "${BACKUP_DIR}" -type f -name "*.archive.gz" -mtime +"${RETENTION_DAYS}" -delete

echo "==> Backup complete."
