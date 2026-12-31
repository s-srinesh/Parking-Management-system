# Cloudflare Configuration Guide

This project uses **Cloudflare Tunnel (`cloudflared`)** as the recommended entry point:

```text
User (HTTPS) → Cloudflare Edge → cloudflared (Docker) → Nginx (Docker) → Frontend / Backend → MongoDB
```

Why Tunnel mode?
- **No inbound ports (80/443/5000/27017) need to be opened** on your server firewall/security group.
- Your origin server's IP address stays hidden behind Cloudflare.
- TLS is handled automatically at Cloudflare's edge.

## 1. Create a Cloudflare Tunnel (Token-Managed)

1. Log in to **Cloudflare Zero Trust Dashboard** → **Networks** → **Tunnels**.
2. Click **Create a tunnel** → choose **Cloudflared**.
3. Name it (e.g. `parking-prod-tunnel`) and save.
4. Copy **only** the raw tunnel token (`eyJ...`) from the Docker install command.
5. Store the token in:
   - **Jenkins**: Secret text credential (default ID: `parking-cloudflare-tunnel-token`)
   - **Server `.env`**: `CLOUDFLARE_TUNNEL_TOKEN=<token>` (never commit to Git!)

## 2. Configure Public Hostname Routing

Under **Public Hostnames** in the tunnel settings:

| Field | Value |
| --- | --- |
| Subdomain / Domain | Your chosen domain (e.g. `parking.yourdomain.com`) |
| Path | *(leave blank)* |
| Type | `HTTP` |
| URL | `nginx:80` |

> **Security:** Never add a route pointing to `backend:5000` or `mongo:27017`.

## 3. Recommended Cloudflare DNS & SSL/TLS Settings

- **DNS**: Cloudflare automatically creates a proxied `CNAME` (orange cloud) pointing to `<tunnel-id>.cfargotunnel.com`.
- **SSL/TLS Mode**:
  - Tunnel mode: `Full` (or `Full (strict)` if origin certs are configured).
  - Enable **Always Use HTTPS**.
  - Set **Minimum TLS Version** to `TLS 1.2`.
  - Enable **Automatic HTTPS Rewrites**.
- **Security**:
  - Enable **Bot Fight Mode** (optional).
  - Add a **WAF Rate Limiting Rule** for `/api/*` if exposed to public traffic.
  - Enable **Security Level: Medium**.

## Alternative: Cloudflare Proxy Mode (Without Tunnel)

If you prefer not to use Cloudflare Tunnel and want Cloudflare Proxy pointing to a public Nginx IP:
1. Create a proxied `A` record pointing to your server's public IP (orange cloud ON).
2. In `deploy/docker/docker-compose.yml`, change Nginx ports from `127.0.0.1:80:80` to `0.0.0.0:80:80` and `0.0.0.0:443:443`.
3. Generate a **Cloudflare Origin CA Certificate** (15-year cert) and configure Nginx `listen 443 ssl;`.
4. Set Cloudflare SSL/TLS mode to **Full (strict)**.
5. Restrict firewall inbound traffic on ports `80`/`443` exclusively to [Cloudflare IP ranges](https://www.cloudflare.com/ips/).
6. Disable/remove the `cloudflared` service from `docker-compose.yml`.
