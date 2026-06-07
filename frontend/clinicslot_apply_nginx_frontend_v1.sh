#!/usr/bin/env bash
set -euo pipefail

cd /opt/clinicslot/frontend

npm run build

dnf install -y nginx

mkdir -p /usr/share/nginx/html/clinicslot
rm -rf /usr/share/nginx/html/clinicslot/*
cp -r dist/* /usr/share/nginx/html/clinicslot/

cat > /etc/nginx/conf.d/clinicslot.conf <<'EOF'
server {
    listen 80;
    server_name _;

    root /usr/share/nginx/html/clinicslot;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }

    location /api/ {
        proxy_pass http://127.0.0.1:8000/;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

nginx -t

systemctl disable --now clinicslot-frontend || true
systemctl enable --now nginx
systemctl restart nginx

firewall-cmd --permanent --add-service=http >/dev/null || true
firewall-cmd --reload >/dev/null || true

systemctl status nginx --no-pager

echo
echo "ClinicSlot frontend is now served by Nginx:"
echo "  http://192.168.77.10"
echo
echo "FastAPI Swagger remains available at:"
echo "  http://192.168.77.10:8000/docs"

