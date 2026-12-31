pipeline {
    agent any

    environment {
        TARGET_HOST           = '192.168.1.130'
        TARGET_USER           = 'srinesh'
        TARGET_SSH_PORT       = '22'
        TARGET_APP_DIR        = '/home/srinesh/parking-management-system'
        GIT_BRANCH            = 'main'
        VM_SSH_CRED_ID        = 'parking-ssh-key'
        ENV_FILE_CRED_ID      = 'parking-env'
        CF_TOKEN_CRED_ID      = 'parking-cloudflare-tunnel-token'
        GIT_URL               = 'https://github.com/s-srinesh/Parking-Management-system.git'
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
        stage('Verify Server SSH Connection') {
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY')]) {
                    sh '''
                        set -e
                        ssh -p "$TARGET_SSH_PORT" -i "$SSH_KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
                            "${TARGET_USER}@${TARGET_HOST}" 'echo "Server SSH OK - $(hostname)"'
                    '''
                }
            }
        }

        stage('Ensure Docker on Server') {
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY')]) {
                    sh '''
                        set -e
                        ssh -p "$TARGET_SSH_PORT" -i "$SSH_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=20 \
                            "${TARGET_USER}@${TARGET_HOST}" 'bash -s' << 'REMOTE_SCRIPT'
set -e
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    echo "Docker & Docker Compose already installed and running."
    docker --version
    docker compose version
    exit 0
fi

if ! sudo -n true 2>/dev/null; then
    echo "ERROR: Docker is not ready and '$(whoami)' requires a sudo password." >&2
    echo "Run these commands once on the server, then re-run Jenkins:" >&2
    echo "  curl -fsSL https://get.docker.com | sudo sh" >&2
    echo "  sudo systemctl enable --now docker" >&2
    echo "  sudo usermod -aG docker $(whoami)" >&2
    exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "Installing Docker..."
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    rm -f get-docker.sh
fi
sudo systemctl enable --now docker
if ! sudo docker compose version >/dev/null 2>&1; then
    echo "Installing Docker Compose plugin..."
    sudo apt-get update -y
    sudo apt-get install -y docker-compose-plugin
fi
if ! id -nG "$(whoami)" | grep -qw docker; then
    sudo usermod -aG docker "$(whoami)"
fi
sudo docker --version
sudo docker compose version
REMOTE_SCRIPT
                    '''
                }
            }
        }

        stage('Checkout Code') {
            steps {
                git branch: "${GIT_BRANCH}", url: "${GIT_URL}"
            }
        }

        stage('Copy Code & Configs to Server') {
            steps {
                withCredentials([
                    sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY'),
                    file(credentialsId: "${ENV_FILE_CRED_ID}", variable: 'SECRET_ENV_FILE'),
                    string(credentialsId: "${CF_TOKEN_CRED_ID}", variable: 'CF_TUNNEL_TOKEN')
                ]) {
                    sh '''
                        set -e
                        SSH_OPTS="-p ${TARGET_SSH_PORT} -i ${SSH_KEY} -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20"
                        REMOTE="${TARGET_USER}@${TARGET_HOST}"

                        ssh $SSH_OPTS "$REMOTE" "mkdir -p '${TARGET_APP_DIR}'"
                        tar --exclude=.git --exclude=node_modules --exclude=.env --exclude=backups -czf - . | \
                            ssh $SSH_OPTS "$REMOTE" "tar -xzf - -C '${TARGET_APP_DIR}'"
                        scp -P "$TARGET_SSH_PORT" -i "$SSH_KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
                            "$SECRET_ENV_FILE" "${REMOTE}:${TARGET_APP_DIR}/.env"

                        RAW_CF=$(printf '%s' "$CF_TUNNEL_TOKEN" | tr -d '\r\n' | sed -E 's/.*--token[=[:space:]]+//')
                        CF_TUNNEL_TOKEN_CLEAN=$(printf '%s' "$RAW_CF" | awk '{print $1}' | tr -d '[:space:]')
                        case "$CF_TUNNEL_TOKEN_CLEAN" in
                            eyJ*) echo "Cloudflare token format OK (length=${#CF_TUNNEL_TOKEN_CLEAN})" ;;
                            *)    echo "ERROR: '${CF_TOKEN_CRED_ID}' credential must be the raw eyJ... token." >&2; exit 1 ;;
                        esac

                        ssh $SSH_OPTS "$REMOTE" "TARGET_APP_DIR='${TARGET_APP_DIR}' CF_TUNNEL_TOKEN_CLEAN='${CF_TUNNEL_TOKEN_CLEAN}' bash -s" << 'REMOTE_ENV'
set -e
ENV_FILE="${TARGET_APP_DIR}/.env"
sed -i 's/\r$//' "$ENV_FILE" "${TARGET_APP_DIR}/deploy/compose/docker-compose.yml" "${TARGET_APP_DIR}/deploy/nginx/nginx.conf" "${TARGET_APP_DIR}/deploy/nginx/frontend.conf"

if grep -qE '^CLOUDFLARE_TUNNEL_TOKEN=' "$ENV_FILE"; then
    sed -i "s|^CLOUDFLARE_TUNNEL_TOKEN=.*|CLOUDFLARE_TUNNEL_TOKEN=${CF_TUNNEL_TOKEN_CLEAN}|" "$ENV_FILE"
else
    printf '\nCLOUDFLARE_TUNNEL_TOKEN=%s\n' "$CF_TUNNEL_TOKEN_CLEAN" >> "$ENV_FILE"
fi
chmod 600 "$ENV_FILE"
REMOTE_ENV
                    '''
                }
            }
        }

        stage('Build & Deploy on Server') {
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY')]) {
                    sh '''
                        set -e
                        ssh -p "$TARGET_SSH_PORT" -i "$SSH_KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
                            "${TARGET_USER}@${TARGET_HOST}" \
                            "TARGET_APP_DIR='${TARGET_APP_DIR}' CONTAINERS='${DB_CONTAINER} ${BACKEND_CONTAINER} ${FRONTEND_CONTAINER} ${NGINX_CONTAINER} ${CLOUDFLARED_CONTAINER}' bash -s" << 'REMOTE_DEPLOY'
set -e
cd "${TARGET_APP_DIR}/deploy/compose"
docker compose -f docker-compose.yml --env-file "${TARGET_APP_DIR}/.env" config --quiet
if ! docker compose -f docker-compose.yml --env-file "${TARGET_APP_DIR}/.env" up -d --build --force-recreate --remove-orphans; then
    for C in $CONTAINERS; do docker logs --tail 100 "$C" 2>&1 || true; done
    exit 1
fi
docker image prune -af --filter "until=12h" || true
REMOTE_DEPLOY
                        sleep 15
                    '''
                }
            }
        }

        stage('Post-Deploy Smoke Test') {
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: "${VM_SSH_CRED_ID}", keyFileVariable: 'SSH_KEY')]) {
                    sh '''
                        set -e
                        ssh -p "$TARGET_SSH_PORT" -i "$SSH_KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
                            "${TARGET_USER}@${TARGET_HOST}" \
                            "CONTAINERS='${DB_CONTAINER} ${BACKEND_CONTAINER} ${FRONTEND_CONTAINER} ${NGINX_CONTAINER} ${CLOUDFLARED_CONTAINER}' PRIVATE_CONTAINERS='${BACKEND_CONTAINER} ${DB_CONTAINER}' bash -s" << 'REMOTE_CHECK'
set -e
for NAME in $CONTAINERS; do
    STATUS=$(docker inspect --format='{{.State.Status}}' "$NAME" 2>/dev/null || echo 'missing')
    HEALTH=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$NAME" 2>/dev/null || echo 'none')
    echo "$NAME: Status=$STATUS | Health=$HEALTH"
    if [ "$STATUS" != 'running' ] || [ "$HEALTH" = 'unhealthy' ]; then
        docker logs --tail 50 "$NAME" 2>&1 || true
        exit 1
    fi
done

for C in $PRIVATE_CONTAINERS; do
    PORTS=$(docker port "$C" 2>/dev/null || true)
    if [ -n "$PORTS" ]; then
        echo "ERROR: $C exposes host ports: $PORTS" >&2
        exit 1
    fi
    echo "OK: $C has no published host ports."
done

curl -fsS -o /dev/null http://127.0.0.1/
for i in $(seq 1 10); do
    if curl -fsS http://127.0.0.1/api/health; then
        echo ""
        exit 0
    fi
    sleep 3
done
echo "ERROR: /api/health check failed after 30s." >&2
exit 1
REMOTE_CHECK
                    '''
                }
            }
        }
    }

    post {
        always {
            cleanWs()
        }
        success {
            echo "Deployment SUCCEEDED | Build #${BUILD_NUMBER} | Branch: ${GIT_BRANCH}"
        }
        failure {
            echo "Deployment FAILED | Build #${BUILD_NUMBER}"
        }
    }
}
