# Stage 1: Build the React (Vite) production bundle
FROM node:20-alpine AS build

WORKDIR /app

# Copy package manifests first for layer caching
COPY package*.json ./
RUN npm ci

# Copy frontend source code and build
COPY . .
RUN npm run build

# Stage 2: Serve static SPA assets with Nginx (internal container only)
FROM nginx:1.27-alpine

# Remove default Nginx content and config
RUN rm -rf /usr/share/nginx/html/* /etc/nginx/conf.d/default.conf

# Copy custom SPA server config and built assets
COPY --from=build /app/dist /usr/share/nginx/html

# Note: frontend.conf is mounted or copied from deploy/docker/nginx/frontend.conf
# A safe default is embedded here so the image also runs standalone
RUN printf '%s\n' \
  'server {' \
  '    listen 80;' \
  '    server_name _;' \
  '    root /usr/share/nginx/html;' \
  '    index index.html;' \
  '    location / {' \
  '        try_files $uri $uri/ /index.html;' \
  '    }' \
  '    location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg|woff2?)$ {' \
  '        expires 30d;' \
  '        add_header Cache-Control "public, immutable";' \
  '    }' \
  '}' > /etc/nginx/conf.d/default.conf

EXPOSE 80

HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1/ >/dev/null 2>&1 || exit 1

CMD ["nginx", "-g", "daemon off;"]
