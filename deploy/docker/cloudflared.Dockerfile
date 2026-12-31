FROM cloudflare/cloudflared:latest

# Token is injected at runtime via CLOUDFLARE_TUNNEL_TOKEN env var
# Never bake tokens into the image
ENTRYPOINT ["cloudflared", "--no-autoupdate"]
