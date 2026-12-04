#!/usr/bin/env bash
set -euo pipefail

# Despliegue limpio y mínimo de M1 (web-apache + ca) en Debian 13 (trixie)
# Uso: sudo BASIC_PASS='TuPassword' bash setup-m1-web-apache.sh

if [[ ${EUID} -ne 0 ]]; then
  echo "Error: ejecuta este script como root (sudo)." >&2
  exit 1
fi

BASIC_USER="${BASIC_USER:-admin}"
BASIC_PASS="${BASIC_PASS:-Asir2026!}"
PKI_DIR="/opt/asir-pki"
SSL_DIR="/etc/ssl/asir"

echo "[1/7] Configurando red persistente asir-lan0 y sysctl..."
cat > /etc/systemd/network/10-asir-lan0.netdev <<'EOF'
[NetDev]
Name=asir-lan0
Kind=dummy
EOF

cat > /etc/systemd/network/10-asir-lan0.network <<'EOF'
[Match]
Name=asir-lan0

[Network]
Address=192.168.10.20/32
Address=192.168.10.30/32
EOF

cat > /etc/sysctl.d/99-asir-nonlocal.conf <<'EOF'
net.ipv4.ip_nonlocal_bind = 1
EOF
sysctl -q -p /etc/sysctl.d/99-asir-nonlocal.conf
systemctl enable --now systemd-networkd
networkctl reload || true

if ! grep -qE '^\s*PermitTunnel\s+yes' /etc/ssh/sshd_config; then
  echo "PermitTunnel yes" >> /etc/ssh/sshd_config
  systemctl reload ssh || systemctl reload sshd || true
fi

echo "[2/7] Instalando paquetes estrictamente necesarios..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq apache2 php8.4-fpm varnish fail2ban openssl apache2-utils curl

echo "[3/7] Generando PKI interna (ca.asir.lan) y certificados SAN..."
mkdir -p "${PKI_DIR}"/{root,issuing,certs} "${SSL_DIR}"
chmod 700 "${PKI_DIR}"

if [[ ! -f "${PKI_DIR}/root/rootCA.key" ]]; then
  openssl genrsa -out "${PKI_DIR}/root/rootCA.key" 4096
  openssl req -x509 -new -nodes -key "${PKI_DIR}/root/rootCA.key" -sha256 -days 3650 \
    -subj "/C=ES/O=ASIR Lab/CN=ASIR Root CA" \
    -out "${PKI_DIR}/root/rootCA.crt"
fi

if [[ ! -f "${PKI_DIR}/issuing/issuingCA.key" ]]; then
  openssl genrsa -out "${PKI_DIR}/issuing/issuingCA.key" 4096
  openssl req -new -key "${PKI_DIR}/issuing/issuingCA.key" \
    -subj "/C=ES/O=ASIR Lab/CN=ASIR Issuing CA" \
    -out "${PKI_DIR}/issuing/issuingCA.csr"
  cat > "${PKI_DIR}/issuing/ext.cnf" <<'EOF'
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,digitalSignature,cRLSign,keyCertSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always,issuer
EOF
  openssl x509 -req -in "${PKI_DIR}/issuing/issuingCA.csr" \
    -CA "${PKI_DIR}/root/rootCA.crt" -CAkey "${PKI_DIR}/root/rootCA.key" -CAcreateserial \
    -out "${PKI_DIR}/issuing/issuingCA.crt" -days 1825 -sha256 -extfile "${PKI_DIR}/issuing/ext.cnf"
fi

issue_cert() {
  local cn="$1"
  local san="$2"
  if [[ -f "${SSL_DIR}/${cn}.crt" ]]; then return; fi
  openssl genrsa -out "${SSL_DIR}/${cn}.key" 2048
  openssl req -new -key "${SSL_DIR}/${cn}.key" -subj "/C=ES/O=ASIR Lab/CN=${cn}" -out "${PKI_DIR}/certs/${cn}.csr"
  cat > "${PKI_DIR}/certs/${cn}.ext" <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=${san}
EOF
  openssl x509 -req -in "${PKI_DIR}/certs/${cn}.csr" \
    -CA "${PKI_DIR}/issuing/issuingCA.crt" -CAkey "${PKI_DIR}/issuing/issuingCA.key" -CAcreateserial \
    -out "${SSL_DIR}/${cn}.crt" -days 397 -sha256 -extfile "${PKI_DIR}/certs/${cn}.ext"
  cat "${SSL_DIR}/${cn}.crt" "${PKI_DIR}/issuing/issuingCA.crt" > "${SSL_DIR}/${cn}.fullchain.crt"
  chmod 600 "${SSL_DIR}/${cn}.key"
}

issue_cert "web1.asir.lan" "DNS:web1.asir.lan,IP:192.168.10.20"
issue_cert "web2.asir.lan" "DNS:web2.asir.lan,IP:192.168.10.30"
issue_cert "www.asir.lan" "DNS:www.asir.lan,IP:192.168.10.25"
issue_cert "intranet.asir.lan" "DNS:intranet.asir.lan,IP:192.168.10.21"
cp -f "${PKI_DIR}/root/rootCA.crt" "${SSL_DIR}/ca-root.crt"

echo "[4/7] Creando contenidos mínimos de sitios web y control de acceso..."
mkdir -p /var/www/{neutra,web1/privado,web2,panel}
echo "<!doctype html><html><head><title>Sitio Neutro</title></head><body><h1>000-neutra</h1></body></html>" > /var/www/neutra/index.html
echo "<!doctype html><html><head><title>web-apache.asir.lan</title></head><body><h1>web1.asir.lan (M1)</h1></body></html>" > /var/www/web1/index.html
echo "OK" > /var/www/web1/salud
echo "<?php echo json_encode(['host'=>gethostname(),'ip'=>\$_SERVER['REMOTE_ADDR'] ?? '']); ?>" > /var/www/web1/info.php
echo "<h1>Zona Privada</h1>" > /var/www/web1/privado/index.html
echo "<h1>web2.asir.lan (M1)</h1>" > /var/www/web2/index.html
echo "OK" > /var/www/web2/salud
echo "<h1>Panel Interno :8080</h1>" > /var/www/panel/index.html
echo "<h1>403 Acceso Denegado</h1>" > /var/www/web1/403.html
echo "<h1>404 No Encontrado</h1>" > /var/www/web1/404.html

htpasswd -bc /etc/apache2/.htpasswd-asir "${BASIC_USER}" "${BASIC_PASS}" >/dev/null
chown -R www-data:www-data /var/www

echo "[5/7] Configurando Apache (MPM event, PHP-FPM 8.4, remoteip y VirtualHosts)..."
a2dismod -q mpm_prefork php8.4 2>/dev/null || true
a2enmod -q mpm_event proxy proxy_fcgi setenvif ssl headers rewrite remoteip
a2enconf -q php8.4-fpm

cat > /etc/apache2/conf-available/hardening-asir.conf <<'EOF'
ServerTokens Prod
ServerSignature Off
TraceEnable Off
EOF

cat > /etc/apache2/conf-available/remoteip-asir.conf <<'EOF'
RemoteIPHeader X-Forwarded-For
RemoteIPInternalProxy 192.168.10.21 192.168.10.25 127.0.0.1
EOF
a2enconf -q hardening-asir remoteip-asir

cat > /etc/apache2/ports.conf <<'EOF'
Listen 80
Listen 443
Listen 192.168.10.20:8080
EOF

cat > /etc/apache2/sites-available/000-neutra.conf <<'EOF'
<VirtualHost *:80>
    DocumentRoot /var/www/neutra
</VirtualHost>
EOF

cat > /etc/apache2/sites-available/010-web-apache.conf <<'EOF'
<VirtualHost 192.168.10.20:80>
    ServerName web1.asir.lan
    ServerAlias www.asir.lan
    DocumentRoot /var/www/web1
    ErrorDocument 403 /403.html
    ErrorDocument 404 /404.html
    <Directory /var/www/web1/privado>
        AuthType Basic
        AuthName "Acceso Restringido ASIR"
        AuthUserFile /etc/apache2/.htpasswd-asir
        Require valid-user
    </Directory>
</VirtualHost>
EOF

cat > /etc/apache2/sites-available/011-web1-ssl.conf <<'EOF'
<VirtualHost 192.168.10.20:443>
    ServerName web1.asir.lan
    DocumentRoot /var/www/web1
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web1.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/web1.asir.lan.key
    Header always set Strict-Transport-Security "max-age=31536000"
</VirtualHost>
EOF

cat > /etc/apache2/sites-available/012-web2-ssl.conf <<'EOF'
<VirtualHost 192.168.10.30:443>
    ServerName web2.asir.lan
    DocumentRoot /var/www/web2
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web2.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/web2.asir.lan.key
</VirtualHost>
EOF

cat > /etc/apache2/sites-available/020-panel.conf <<'EOF'
<VirtualHost 192.168.10.20:8080>
    DocumentRoot /var/www/panel
    <Location />
        Require ip 192.168.10.0/24 127.0.0.1
    </Location>
</VirtualHost>
EOF

a2dissite -q 000-default 2>/dev/null || true
a2ensite -q 000-neutra 010-web-apache 011-web1-ssl 012-web2-ssl 020-panel
apache2ctl -t
systemctl enable --now php8.4-fpm
systemctl restart apache2

echo "[6/7] Configurando Varnish 7.7.0 en 192.168.10.20:6081..."
mkdir -p /etc/systemd/system/varnish.service.d
cat > /etc/systemd/system/varnish.service.d/override.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/sbin/varnishd -j unix,user=vcache -F -a 192.168.10.20:6081 -a 127.0.0.1:6081 -T 127.0.0.1:6082 -f /etc/varnish/default.vcl -s malloc,128m
EOF

cat > /etc/varnish/default.vcl <<'EOF'
vcl 4.1;
backend default {
    .host = "192.168.10.20";
    .port = "80";
}
sub vcl_deliver {
    if (obj.hits > 0) {
        set resp.http.X-Cache = "HIT";
    } else {
        set resp.http.X-Cache = "MISS";
    }
}
EOF
systemctl daemon-reload
systemctl enable --now varnish
systemctl restart varnish

echo "[7/7] Configurando Fail2ban y check-web.timer..."
cat > /etc/fail2ban/filter.d/web-scan-asir.conf <<'EOF'
[Definition]
failregex = ^<HOST> - \S+ \[[^\]]*\](?:\s+\[[^\]]*\])? "(GET|POST|HEAD) /(wp-login\.php|wp-admin|phpmyadmin|\.env|\.git)[^"]*" (403|404)
ignoreregex =
EOF

cat > /etc/fail2ban/jail.d/web-scan-asir.local <<'EOF'
[web-scan-asir]
enabled = true
port = http,https
filter = web-scan-asir
logpath = /var/log/apache2/access.log
maxretry = 5
findtime = 60
bantime = 300
banaction = nftables-multiport
EOF
systemctl enable --now fail2ban
systemctl restart fail2ban

cat > /usr/local/sbin/check-web.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
curl -fsS -H "Host: web1.asir.lan" http://192.168.10.20/salud >/dev/null
curl -fsS -k -H "Host: web1.asir.lan" https://192.168.10.20/salud >/dev/null
curl -fsS -H "Host: web1.asir.lan" http://192.168.10.20:6081/salud >/dev/null
EOF
chmod +x /usr/local/sbin/check-web.sh

cat > /etc/systemd/system/check-web.service <<'EOF'
[Unit]
Description=Verificacion HTTP/HTTPS/Varnish en M1
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/check-web.sh
EOF

cat > /etc/systemd/system/check-web.timer <<'EOF'
[Unit]
Description=Timer cada 2 minutos para check-web
[Timer]
OnBootSec=1min
OnUnitActiveSec=2min
[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now check-web.timer
echo "M1 (web-apache + ca) desplegada correctamente."
