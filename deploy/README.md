# Production Deployment Guide — Parking Management System

## Architecture

```text
Internet (HTTPS)
   │
   ▼
Cloudflare Edge (DNS, SSL/TLS, WAF)
   │
   ▼  (encrypted outbound tunnel — no inbound ports required)
cloudflared (edge-net)
   │
   ▼
Nginx Reverse Proxy (edge-net, app-net)  [loopback 127.0.0.1:80 only]
   ├── /      ──▶ Frontend (React SPA, app-net)
   └── /api/  ──▶ Backend (Express API, app-net, db-net)
                      │
                      ▼
                  MongoDB 7.0 (db-net [internal: true], volume: mongo-data)
```

### Network Isolation

| Network | Services | Purpose |
| --- | --- | --- |
| `edge-net` | `cloudflared`, `nginx` | Only Cloudflare Tunnel can reach Nginx. |
| `app-net` | `nginx`, `frontend`, `backend` | Nginx routes `/` to Frontend and `/api/` to Backend. |
| `db-net` (`internal: true`) | `backend`, `mongo` | Strictly private — no outbound access, unreachable by Nginx, Frontend, or Cloudflare. |

---

## 1. Prerequisites on a Fresh Ubuntu Server

- Fresh Ubuntu 22.04+ server (no old VM configs or keys reused)
- SSH user with `sudo` access and a **new** SSH key pair
- A domain managed by Cloudflare
- Cloudflare Tunnel created in **Zero Trust → Networks → Tunnels** routing `https://<your-domain>` → `http://nginx:80` (see [cloudflare/README.md](docker/cloudflare/README.md))

---

## 2. Configure Environment Secrets

```bash
cp deploy/env/.env.example .env
chmod 600 .env
```

Edit `.env` and replace:
- `MONGO_PASSWORD`: **Mandatory!** The template has the initial default `262005`. Change it to a strong random password before going live:
  ```bash
  openssl rand -base64 24
  ```
- `CLOUDFLARE_TUNNEL_TOKEN`: Paste the raw token starting with `eyJ...`.
- `APP_DOMAIN`: Your real domain name.

> **Never commit `.env`, private keys, or Cloudflare tokens to Git.**

---

## 3. Configure Jenkins Credentials & Pipeline

Create these **new** credentials in Jenkins (**Manage Jenkins → Credentials**):

| Credential ID | Kind | Value |
| --- | --- | --- |
| `parking-ssh-key` | SSH Username with private key | New server SSH user & private key |
| `parking-env` | Secret file | Your production `.env` file |
| `parking-cloudflare-tunnel-token` | Secret text | Raw Cloudflare Tunnel token (`eyJ...`) |

Then run the pipeline from [Jenkinsfile](../Jenkinsfile) with parameters:
- `TARGET_HOST`: New server IP or hostname
- `TARGET_USER`: SSH username
- `TARGET_SSH_PORT`: SSH port (default `22`)
- `TARGET_APP_DIR`: e.g. `/opt/parking-management-system`
- `GIT_BRANCH`: `main`

---

## 4. Manual Deployment (Optional)

```bash
chmod +x deploy/scripts/deploy.sh deploy/scripts/backup.sh
./deploy/scripts/deploy.sh
```

---

## 5. Database Backup & Restore

**Backup:**
```bash
./deploy/scripts/backup.sh
```
Creates a compressed archive in `./backups/parking_YYYYMMDD_HHMMSS.archive.gz` (ignored by Git).

**Restore:**
```bash
source .env
docker exec -i parking-mongodb mongorestore \
  --username="${MONGO_USERNAME}" \
  --password="${MONGO_PASSWORD}" \
  --authenticationDatabase=admin \
  --archive --gzip --drop < ./backups/parking_YYYYMMDD_HHMMSS.archive.gz
```

---

## 6. Verification & Security Checklist

Run these commands after deployment:

```bash
# 1. Verify frontend is reachable through your configured domain
curl -fsSI https://<your-domain>

# 2. Verify Cloudflare -> Nginx -> Backend API routing
curl -fsS https://<your-domain>/api/health

# 3. Verify local Nginx routing on the server (loopback only)
curl -fsS -o /dev/null -w "Frontend HTTP %{http_code}\n" http://127.0.0.1/
curl -fsS http://127.0.0.1/api/health

# 4. Verify backend and database have NO published host ports
docker port parking-backend   # Expected: empty output
docker port parking-mongodb   # Expected: empty output
docker port parking-frontend  # Expected: empty output

# 5. Verify Nginx is bound ONLY to 127.0.0.1 (not 0.0.0.0)
docker port parking-nginx     # Expected: 80/tcp -> 127.0.0.1:80

# 6. Verify all containers are running and healthy
docker compose -f deploy/docker/docker-compose.yml --env-file .env ps

# 7. Verify backend can connect to MongoDB (check startup logs)
docker logs --tail 30 parking-backend

# 8. Verify MongoDB volume persistence across restarts
docker compose -f deploy/docker/docker-compose.yml --env-file .env restart mongo
docker volume ls | grep mongo-data

# 9. Verify cloudflared tunnel is connected
docker logs --tail 30 parking-cloudflared

# 10. Verify no secrets are tracked by Git
git status --ignored
git ls-files | grep -E '\.env$|\.pem$|\.key$|credentials\.json' || echo "OK: no secret files tracked"
```

---

## 7. Legacy Files Note

Previous deployment files remain untouched in the repository so nothing is deleted unexpectedly:
- `docker-compose.yml` (root)
- `.env.example` (root)
- `backend/Dockerfile`
- `frontend/Dockerfile`
- `frontend/nginx.conf`
- `.github/workflows/deploy.yml`

Once you verify the new `deploy/` stack and `Jenkinsfile` on your new server, you can safely remove those old files if you no longer need them.
