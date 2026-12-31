pipeline {
    agent any

    parameters {
        string(name: 'TARGET_HOST', defaultValue: '', description: 'New production server IP or hostname (do NOT leave blank)')
        string(name: 'TARGET_USER', defaultValue: '', description: 'SSH username on the new production server')
        string(name: 'TARGET_SSH_PORT', defaultValue: '22', description: 'SSH port on the new production server')
        string(name: 'TARGET_APP_DIR', defaultValue: '', description: 'Absolute app directory on the server (e.g. /opt/parking-management-system)')
        string(name: 'GIT_BRANCH', defaultValue: 'main', description: 'Git branch to deploy')
    }

    environment {
        // ── Jenkins Credential IDs (create these in Jenkins before running) ─
        VM_SSH_CRED_ID   = 'parking-ssh-key'                  // SSH Username with private key
        ENV_FILE_CRED_ID = 'parking-env'                      // Secret file (.env based on deploy/env/.env.example)
        CF_TOKEN_CRED_ID = 'parking-cloudflare-tunnel-token'  // Secret text (raw Cloudflare Tunnel token: eyJ...)

        // ── Git Repository ──────────────────────────────────────────────────
        GIT_URL = 'https://github.com/s-srinesh/Parking-Management-system.git'

        // ── Container Names (must match deploy/docker/docker-compose.yml) ───
        DB_CONTAINER          = 'parking-mongodb'
        BACKEND_CONTAINER     = 'parking-backend'
        FRONTEND_CONTAINER    = 'parking-frontend'
        NGINX_CONTAINER       = 'parking-nginx'
        CLOUDFLARED_CONTAINER = 'parking-cloudflared'
    }

    options {
        timestamps()
        timeout(time: 30, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '10'))
        disableConcurrentBuilds()
    }

    stages {
        // ── 0. Validate Target Server Parameters ────────────────────────────
        stage('Validate Deployment Parameters') {
            steps {
                script {
                    if (!params.TARGET_HOST?.trim() || !params.TARGET_USER?.trim() || !params.TARGET_APP_DIR?.trim()) {
                        error('Missing required parameters: TARGET_HOST, TARGET_USER, and TARGET_APP_DIR must be provided for the new production server.')
                    }
                }
                echo "Target configured: ${params.TARGET_USER}@${params.TARGET_HOST}:${params.TARGET_SSH_PORT} -> ${params.TARGET_APP_DIR}"
            }
        }

        // ── 1. Verify SSH to Target Server ──────────────────────────────────
        stage('Verify Server SSH Connection') {
            steps {
                echo "Testing SSH connection to ${params.TARGET_USER}@${params.TARGET_HOST}:${params.TARGET_SSH_PORT}..."
                withCredentials([sshUserPrivateKey(
                    credentialsId: "${VM_SSH_CRED_ID}",
                    keyFileVariable: 'SSH_KEY'
                )]) {
                    sh '''
                        set -e
                        SSH_CFG=$(mktemp)
                        trap 'rm -f "$SSH_CFG"' EXIT
                        cat > "$SSH_CFG" << EOF
Host server
    HostName ${TARGET_HOST}
    Port ${TARGET_SSH_PORT}
    User ${TARGET_USER}
    IdentityFile ${SSH_KEY}
    StrictHostKeyChecking accept-new
    ConnectTimeout 20
EOF
                        ssh -F "$SSH_CFG" server 'echo "Server SSH OK - $(hostname)"'
                    '''
                }
                echo 'SSH connection verified.'
            }
        }

        // ── 2. Ensure Docker & Docker Compose on Server ─────────────────────
        stage('Ensure Docker on Server') {
            steps {
                echo 'Checking Docker and Docker Compose on target server...'
                withCredentials([sshUserPrivateKey(
                    credentialsId: "${VM_SSH_CRED_ID}",
                    keyFileVariable: 'SSH_KEY'
                )]) {
                    sh '''
                        set -e
                        SSH_CFG=$(mktemp)
                        trap 'rm -f "$SSH_CFG"' EXIT
                        cat > "$SSH_CFG" << EOF
Host server
    HostName ${TARGET_HOST}
    Port ${TARGET_SSH_PORT}
    User ${TARGET_USER}
    IdentityFile ${SSH_KEY}
    StrictHostKeyChecking accept-new
    ConnectTimeout 20
EOF
                        ssh -F "$SSH_CFG" server 'bash -s' << 'REMOTE_SCRIPT'
set -e
if ! command -v docker >/dev/null 2>&1; then
    echo 'Docker not found. Installing via get.docker.com...'
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    rm -f get-docker.sh
    sudo systemctl enable --now docker
fi
if ! docker compose version >/dev/null 2>&1; then
    sudo apt-get update -y
    sudo apt-get install -y docker-compose-plugin
fi
TARGET_USER=$(whoami)
if ! id -nG "$TARGET_USER" | grep -qw docker; then
    sudo usermod -aG docker "$TARGET_USER"
fi
sudo docker --version
sudo docker compose version
REMOTE_SCRIPT
                    '''
                }
                echo 'Docker and Docker Compose are ready.'
            }
        }

        // ── 3. Checkout Source Code ─────────────────────────────────────────
        stage('Checkout Code') {
            steps {
                echo "Fetching branch '${params.GIT_BRANCH}' from ${GIT_URL}..."
                git branch: "${params.GIT_BRANCH}",
                    url: "${GIT_URL}"
            }
        }

        // ── 4. Sync Code, Configs & Secrets (.env) to Server ────────────────
        stage('Copy Code & Configs to Server') {
            steps {
                echo "Syncing repository and .env to ${params.TARGET_HOST}:${params.TARGET_APP_DIR}..."
                withCredentials([
                    sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY'),
                    file(credentialsId: "${ENV_FILE_CRED_ID}", variable: 'SECRET_ENV_FILE'),
                    string(credentialsId: "${CF_TOKEN_CRED_ID}", variable: 'CF_TUNNEL_TOKEN')
                ]) {
                    sh '''
                        set -e
                        SSH_CFG=$(mktemp)
                        trap 'rm -f "$SSH_CFG"' EXIT
                        cat > "$SSH_CFG" << EOF
Host server
    HostName ${TARGET_HOST}
    Port ${TARGET_SSH_PORT}
    User ${TARGET_USER}
    IdentityFile ${SSH_KEY}
    StrictHostKeyChecking accept-new
    ConnectTimeout 20
EOF

                        ssh -F "$SSH_CFG" server "mkdir -p '${TARGET_APP_DIR}'"
                        tar --exclude=.git --exclude=node_modules --exclude=.env --exclude=backups -czf - . | \
                            ssh -F "$SSH_CFG" server "tar -xzf - -C '${TARGET_APP_DIR}'"
                        scp -F "$SSH_CFG" "$SECRET_ENV_FILE" "server:${TARGET_APP_DIR}/.env"

                        # Sanitize Cloudflare Tunnel token without printing secret value
                        RAW_CF=$(printf '%s' "$CF_TUNNEL_TOKEN" | tr -d '\r\n' | sed -E 's/.*--token[=[:space:]]+//')
                        CF_TUNNEL_TOKEN_CLEAN=$(printf '%s' "$RAW_CF" | awk '{print $1}' | tr -d '[:space:]')
                        echo "Cloudflare token length: ${#CF_TUNNEL_TOKEN_CLEAN}"
                        case "$CF_TUNNEL_TOKEN_CLEAN" in
                            eyJ*) echo "Cloudflare token format OK (eyJ...)" ;;
                            *)    echo "ERROR: '${CF_TOKEN_CRED_ID}' credential is invalid. Provide only the raw eyJ... token." >&2; exit 1 ;;
                        esac

                        ssh -F "$SSH_CFG" server "TARGET_APP_DIR='${TARGET_APP_DIR}' CF_TUNNEL_TOKEN_CLEAN='${CF_TUNNEL_TOKEN_CLEAN}' bash -s" << 'REMOTE_ENV'
set -e
ENV_FILE="${TARGET_APP_DIR}/.env"
sed -i 's/\r$//' \
    "$ENV_FILE" \
    "${TARGET_APP_DIR}/deploy/docker/docker-compose.yml" \
    "${TARGET_APP_DIR}/deploy/docker/nginx/nginx.conf" \
    "${TARGET_APP_DIR}/deploy/scripts/deploy.sh" \
    "${TARGET_APP_DIR}/deploy/scripts/backup.sh"

chmod +x "${TARGET_APP_DIR}/deploy/scripts/deploy.sh" "${TARGET_APP_DIR}/deploy/scripts/backup.sh"

upsert_env() {
    local KEY="$1"
    local VAL="$2"
    if grep -qE "^${KEY}=" "$ENV_FILE"; then
        sed -i "s|^${KEY}=.*|${KEY}=${VAL}|" "$ENV_FILE"
    else
        printf '\n%s=%s\n' "$KEY" "$VAL" >> "$ENV_FILE"
    fi
}

upsert_env "CLOUDFLARE_TUNNEL_TOKEN" "${CF_TUNNEL_TOKEN_CLEAN}"
chmod 600 "$ENV_FILE"
REMOTE_ENV
                    '''
                }
                echo 'Code, configs, and .env synced securely.'
            }
        }

        // ── 5. Build & Deploy Containers on Server ──────────────────────────
        stage('Build & Deploy on Server') {
            steps {
                echo "Building and deploying containers on ${params.TARGET_HOST}..."
                withCredentials([sshUserPrivateKey(
                    credentialsId: "${VM_SSH_CRED_ID}",
                    keyFileVariable: 'SSH_KEY'
                )]) {
                    sh '''
                        set -e
                        SSH_CFG=$(mktemp)
                        trap 'rm -f "$SSH_CFG"' EXIT
                        cat > "$SSH_CFG" << EOF
Host server
    HostName ${TARGET_HOST}
    Port ${TARGET_SSH_PORT}
    User ${TARGET_USER}
    IdentityFile ${SSH_KEY}
    StrictHostKeyChecking accept-new
    ConnectTimeout 20
EOF

                        ssh -F "$SSH_CFG" server \
                            "TARGET_APP_DIR='${TARGET_APP_DIR}' DB_CONTAINER='${DB_CONTAINER}' BACKEND_CONTAINER='${BACKEND_CONTAINER}' FRONTEND_CONTAINER='${FRONTEND_CONTAINER}' NGINX_CONTAINER='${NGINX_CONTAINER}' CLOUDFLARED_CONTAINER='${CLOUDFLARED_CONTAINER}' bash -s" << 'REMOTE_DEPLOY'
set -e
cd "${TARGET_APP_DIR}/deploy/docker"
docker compose -f docker-compose.yml --env-file "${TARGET_APP_DIR}/.env" config --quiet
if ! docker compose -f docker-compose.yml --env-file "${TARGET_APP_DIR}/.env" up -d --build --force-recreate --remove-orphans; then
    docker logs --tail 100 "${DB_CONTAINER}" 2>&1 || true
    docker logs --tail 100 "${BACKEND_CONTAINER}" 2>&1 || true
    docker logs --tail 100 "${FRONTEND_CONTAINER}" 2>&1 || true
    docker logs --tail 100 "${NGINX_CONTAINER}" 2>&1 || true
    docker logs --tail 100 "${CLOUDFLARED_CONTAINER}" 2>&1 || true
    exit 1
fi
docker image prune -af --filter "until=12h" || true
REMOTE_DEPLOY

                        echo 'Waiting 15 seconds for services to initialize...'
                        sleep 15
                    '''
                }
                echo 'Deployment completed on server.'
            }
        }

        // ── 6. Post-Deploy Smoke Test & Security Verification ───────────────
        stage('Post-Deploy Smoke Test') {
            steps {
                echo "Running smoke tests and security checks on ${params.TARGET_HOST}..."
                withCredentials([sshUserPrivateKey(
                    credentialsId: "${VM_SSH_CRED_ID}",
                    keyFileVariable: 'SSH_KEY'
                )]) {
                    sh '''
                        set -e
                        SSH_CFG=$(mktemp)
                        trap 'rm -f "$SSH_CFG"' EXIT
                        cat > "$SSH_CFG" << EOF
Host server
    HostName ${TARGET_HOST}
    Port ${TARGET_SSH_PORT}
    User ${TARGET_USER}
    IdentityFile ${SSH_KEY}
    StrictHostKeyChecking accept-new
    ConnectTimeout 20
EOF

                        check_remote_container() {
                            local CNAME="$1"
                            local LABEL="$2"
                            ssh -F "$SSH_CFG" server bash -s "$CNAME" "$LABEL" << 'EOF'
NAME="$1"
LABEL="$2"
STATUS=$(docker inspect --format='{{.State.Status}}' "$NAME" 2>/dev/null || echo 'missing')
HEALTH=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$NAME" 2>/dev/null || echo 'none')
echo "$LABEL ($NAME): Status=$STATUS | Health=$HEALTH"
if [ "$STATUS" != 'running' ] || [ "$HEALTH" = 'unhealthy' ]; then
    docker logs --tail 50 "$NAME" 2>&1 || true
    exit 1
fi
EOF
                        }

                        check_remote_container "$DB_CONTAINER"          "MongoDB"
                        check_remote_container "$BACKEND_CONTAINER"     "Backend"
                        check_remote_container "$FRONTEND_CONTAINER"    "Frontend"
                        check_remote_container "$NGINX_CONTAINER"       "Nginx Proxy"
                        check_remote_container "$CLOUDFLARED_CONTAINER" "Cloudflare Tunnel"

                        echo "Verifying backend and database have NO published host ports..."
                        ssh -F "$SSH_CFG" server bash -s "$BACKEND_CONTAINER" "$DB_CONTAINER" << 'EOF'
for C in "$1" "$2"; do
    PORTS=$(docker port "$C" 2>/dev/null || true)
    if [ -n "$PORTS" ]; then
        echo "ERROR: Container $C exposes host ports: $PORTS" >&2
        exit 1
    fi
    echo "OK: $C has no published host ports."
done
EOF

                        echo "Verifying end-to-end health (Nginx -> Frontend / Backend)..."
                        ssh -F "$SSH_CFG" server 'bash -s' << 'EOF'
curl -fsS -o /dev/null http://127.0.0.1/
for i in $(seq 1 10); do
    if curl -fsS http://127.0.0.1/api/health; then
        echo ""
        exit 0
    fi
    echo "Waiting for backend health ($i/10)..."
    sleep 3
done
echo "ERROR: End-to-end /api/health check failed after 30s." >&2
exit 1
EOF
                    '''
                }
                echo 'Smoke test and security verification passed.'
            }
        }
    }

    post {
        always {
            echo 'Cleaning up Jenkins workspace...'
            cleanWs()
        }
        success {
            echo "Deployment SUCCEEDED | Build #${BUILD_NUMBER} | Branch: ${params.GIT_BRANCH}"
        }
        failure {
            echo "Deployment FAILED | Build #${BUILD_NUMBER} | Check stage logs above."
        }
    }
}
