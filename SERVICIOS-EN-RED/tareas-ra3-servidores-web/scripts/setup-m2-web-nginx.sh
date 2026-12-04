#!/usr/bin/env bash
set -euo pipefail

# Despliegue limpio y mínimo de M2 (web-nginx + haproxy + tun1) en Debian 13 (trixie)
# Uso: sudo M1_VPC_IP=172.31.16.51 BASIC_PASS='TuPassword' bash setup-m2-web-nginx.sh

if [[ ${EUID} -ne 0 ]]; then
  echo "Error: ejecuta este script como root (sudo)." >&2
  exit 1
fi

M1_VPC_IP="${M1_VPC_IP:-172.31.16.51}"
BASIC_USER="${BASIC_USER:-admin}"
BASIC_PASS="${BASIC_PASS:-Asir2026!}"
SSL_DIR="/etc/ssl/asir"

echo "[1/6] Configurando red persistente asir-lan0 y sysctl..."
cat > /etc/systemd/network/10-asir-lan0.netdev <<'EOF'
[NetDev]
Name=asir-lan0
Kind=dummy
EOF

cat > /etc/systemd/network/10-asir-lan0.network <<'EOF'
[Match]
Name=asir-lan0

[Network]
Address=192.168.10.21/32
Address=192.168.10.25/32
EOF

cat > /etc/sysctl.d/99-asir-nonlocal.conf <<'EOF'
net.ipv4.ip_nonlocal_bind = 1
EOF
sysctl -q -p /etc/sysctl.d/99-asir-nonlocal.conf
systemctl enable --now systemd-networkd
networkctl reload || true

echo "[2/6] Configurando túnel L3 SSH persistente hacia M1 (${M1_VPC_IP})..."
cat > /usr/local/sbin/asir-tun-m2.sh <<EOF
#!/bin/bash
set -e
ip tunnel del tun1 2>/dev/null || true
ip link del tun1 2>/dev/null || true
ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes -w 1:1 -i /root/.ssh/id_tunnel root@${M1_VPC_IP} "
  ip addr replace 169.254.10.1/30 dev tun1
  ip link set tun1 up
  ip route replace 192.168.10.21/32 dev tun1
  ip route replace 192.168.10.25/32 dev tun1
  sleep infinity
" &
SSH_PID=\$!
for i in \$(seq 1 20); do
  if ip link show tun1 >/dev/null 2>&1; then break; fi
  sleep 0.3
done
ip addr replace 169.254.10.2/30 dev tun1
ip link set tun1 up
ip route replace 192.168.10.0/24 dev tun1
wait \$SSH_PID
EOF
chmod +x /usr/local/sbin/asir-tun-m2.sh

cat > /etc/systemd/system/asir-tun.service <<'EOF'
[Unit]
Description=Tunel L3 SSH asir.lan entre M2 y M1
After=network-online.target systemd-networkd.service
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/sbin/asir-tun-m2.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
if [[ -f /root/.ssh/id_tunnel ]]; then
  systemctl enable --now asir-tun.service
else
  systemctl enable asir-tun.service
  echo "Aviso: falta /root/.ssh/id_tunnel; copia la clave autorizada en M1 para iniciar asir-tun.service."
fi

echo "[3/6] Instalando paquetes estrictamente necesarios..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq nginx php8.4-fpm haproxy goaccess apache2-utils curl

echo "[4/6] Preparando web intranet.asir.lan y credenciales GoAccess..."
mkdir -p /var/www/intranet/stats "${SSL_DIR}" /etc/haproxy/certs
echo "<h1>intranet.asir.lan (M2)</h1>" > /var/www/intranet/index.html
echo "OK" > /var/www/intranet/salud
echo "<?php echo json_encode(['node'=>'M2-nginx']); ?>" > /var/www/intranet/info.php
chown -R www-data:www-data /var/www/intranet

htpasswd -bc /etc/nginx/.htpasswd-stats "${BASIC_USER}" "${BASIC_PASS}" >/dev/null
goaccess /var/log/nginx/access.log --log-format=COMBINED -o /var/www/intranet/stats/index.html 2>/dev/null || \
  echo "<h1>GoAccess pendiente de trafico</h1>" > /var/www/intranet/stats/index.html

echo "[5/6] Configurando Nginx 1.26.3..."
cat > /etc/nginx/conf.d/hardening.conf <<'EOF'
server_tokens off;
EOF

cat > /etc/nginx/sites-available/000-default-drop <<'EOF'
server {
    listen 192.168.10.21:80 default_server;
    listen 192.168.10.21:443 ssl default_server;
    ssl_certificate /etc/ssl/asir/intranet.asir.lan.fullchain.crt;
    ssl_certificate_key /etc/ssl/asir/intranet.asir.lan.key;
    return 444;
}
EOF

cat > /etc/nginx/sites-available/intranet.asir.lan <<'EOF'
server {
    listen 192.168.10.21:80;
    server_name intranet.asir.lan www.asir.lan;
    location /salud {
        root /var/www/intranet;
        try_files $uri =404;
    }
    location / {
        return 301 https://$host$request_uri;
    }
}

server {
    listen 192.168.10.21:443 ssl http2;
    server_name intranet.asir.lan;

    ssl_certificate /etc/ssl/asir/intranet.asir.lan.fullchain.crt;
    ssl_certificate_key /etc/ssl/asir/intranet.asir.lan.key;
    ssl_protocols TLSv1.2 TLSv1.3;

    root /var/www/intranet;
    index index.html index.php;

    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Content-Type-Options nosniff always;

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
    }

    location /legado/ {
        proxy_pass http://192.168.10.20:80/;
        proxy_set_header Host web1.asir.lan;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }

    location /lento/ {
        proxy_pass http://192.168.10.20:80/;
        proxy_read_timeout 5s;
        proxy_set_header Host web1.asir.lan;
    }

    location /stats/ {
        auth_basic "Panel GoAccess";
        auth_basic_user_file /etc/nginx/.htpasswd-stats;
        try_files $uri $uri/ =404;
    }
}
EOF

rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/000-default-drop /etc/nginx/sites-enabled/000-default-drop
ln -sf /etc/nginx/sites-available/intranet.asir.lan /etc/nginx/sites-enabled/intranet.asir.lan

if [[ -f "${SSL_DIR}/intranet.asir.lan.fullchain.crt" ]]; then
  nginx -t
  systemctl enable --now php8.4-fpm nginx
  systemctl restart nginx
else
  echo "Aviso: copia los certificados de ${SSL_DIR}/ desde M1 antes de arrancar nginx."
fi

echo "[6/6] Configurando HAProxy 3.0.11 en 192.168.10.25..."
if [[ -f "${SSL_DIR}/www.asir.lan.fullchain.crt" && -f "${SSL_DIR}/www.asir.lan.key" ]]; then
  cat "${SSL_DIR}/www.asir.lan.fullchain.crt" "${SSL_DIR}/www.asir.lan.key" > /etc/haproxy/certs/www.asir.lan.pem
  chmod 600 /etc/haproxy/certs/www.asir.lan.pem
fi

cat > /etc/haproxy/haproxy.cfg <<EOF
global
    log /dev/log local0
    log /dev/log local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin
    stats timeout 30s
    user haproxy
    group haproxy
    daemon
    ssl-default-bind-options ssl-min-ver TLSv1.2 no-tls-tickets

defaults
    log     global
    mode    http
    option  httplog
    option  dontlognull
    timeout connect 5s
    timeout client  30s
    timeout server  30s

frontend http_in
    bind 192.168.10.25:80
    redirect scheme https code 301

frontend https_in
    bind 192.168.10.25:443 ssl crt /etc/haproxy/certs/www.asir.lan.pem
    http-request set-header X-Forwarded-Proto https
    default_backend web_backends

backend web_backends
    balance roundrobin
    cookie SRV insert indirect nocache
    option forwardfor
    option httpchk
    http-check send meth GET uri /salud ver HTTP/1.1 hdr Host www.asir.lan
    http-check expect status 200
    server apache1 192.168.10.20:80 cookie apache1 check inter 3s fall 2 rise 2
    server nginx1  192.168.10.21:80 cookie nginx1 check inter 3s fall 2 rise 2

listen stats
    bind 192.168.10.25:8404
    stats enable
    stats uri /stats
    stats refresh 5s
    stats auth ${BASIC_USER}:${BASIC_PASS}
EOF

if [[ -f /etc/haproxy/certs/www.asir.lan.pem ]]; then
  haproxy -c -f /etc/haproxy/haproxy.cfg
  systemctl enable --now haproxy
  systemctl restart haproxy
else
  echo "Aviso: falta /etc/haproxy/certs/www.asir.lan.pem para arrancar haproxy."
fi

echo "M2 (web-nginx + haproxy) configurada correctamente."
