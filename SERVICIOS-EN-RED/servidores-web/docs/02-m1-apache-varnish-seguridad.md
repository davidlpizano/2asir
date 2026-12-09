# 02 · Despliegue manual en `M1` (`web-apache`): Apache, PHP-FPM, Varnish y seguridad

Guía paso a paso para configurar **`M1`** (`192.168.10.20` y `192.168.10.30`) con Apache 2.4 (`MPM event`), PHP-FPM 8.4, Varnish 7.7.0, Fail2ban y la monitorización automática `check-web.timer`.

---

## 1. Instalación de paquetes en `M1`

```bash
sudo apt-get update
sudo apt-get install -y apache2 php8.4-fpm varnish fail2ban apache2-utils curl
```

---

## 2. Contenidos web y credenciales de acceso

1. Crear los directorios y páginas mínimas de prueba:
```bash
sudo mkdir -p /var/www/{neutra,web1/privado,web2,panel}
echo "<!doctype html><html><head><title>Sitio Neutro</title></head><body><h1>000-neutra</h1></body></html>" | sudo tee /var/www/neutra/index.html
echo "<!doctype html><html><head><title>web-apache.asir.lan</title></head><body><h1>web1.asir.lan (M1)</h1></body></html>" | sudo tee /var/www/web1/index.html
echo "OK" | sudo tee /var/www/web1/salud
echo "<?php echo json_encode(['host'=>gethostname(),'ip'=>\$_SERVER['REMOTE_ADDR'] ?? '']); ?>" | sudo tee /var/www/web1/info.php
echo "<h1>Zona Privada</h1>" | sudo tee /var/www/web1/privado/index.html
echo "<h1>web2.asir.lan (M1)</h1>" | sudo tee /var/www/web2/index.html
echo "OK" | sudo tee /var/www/web2/salud
echo "<h1>Panel Interno :8080</h1>" | sudo tee /var/www/panel/index.html
echo "<h1>403 Acceso Denegado</h1>" | sudo tee /var/www/web1/403.html
echo "<h1>404 No Encontrado</h1>" | sudo tee /var/www/web1/404.html
sudo chown -R www-data:www-data /var/www
```

2. Crear el usuario para autenticación `Basic` en `/var/www/web1/privado`:
```bash
sudo htpasswd -bc /etc/apache2/.htpasswd-asir admin 'Asir2026!'
```

---

## 3. Endurecimiento, `MPM event`, `mod_remoteip` y VirtualHosts en Apache

1. Cambiar de `mpm_prefork` a `mpm_event` con `php8.4-fpm` y activar módulos necesarios:
```bash
sudo a2dismod mpm_prefork php8.4 2>/dev/null || true
sudo a2enmod mpm_event proxy proxy_fcgi setenvif ssl headers rewrite remoteip
sudo a2enconf php8.4-fpm
```

2. Crear la configuración de endurecimiento y de IP real detrás de proxy/balanceador (`RemoteIPInternalProxy` para aceptar cabeceras `X-Forwarded-For` desde `192.168.10.21` y `192.168.10.25`):
```bash
sudo tee /etc/apache2/conf-available/hardening-asir.conf >/dev/null <<'EOF'
ServerTokens Prod
ServerSignature Off
TraceEnable Off
EOF

sudo tee /etc/apache2/conf-available/remoteip-asir.conf >/dev/null <<'EOF'
RemoteIPHeader X-Forwarded-For
RemoteIPInternalProxy 192.168.10.21 192.168.10.25 127.0.0.1
EOF

sudo a2enconf hardening-asir remoteip-asir
```

3. Ajustar `/etc/apache2/ports.conf`:
```bash
sudo tee /etc/apache2/ports.conf >/dev/null <<'EOF'
Listen 80
Listen 443
Listen 192.168.10.20:8080
EOF
```

4. Crear los VirtualHosts (`000-neutra`, `010-web-apache`, `011-web1-ssl`, `012-web2-ssl` y `020-panel`):
```bash
sudo tee /etc/apache2/sites-available/000-neutra.conf >/dev/null <<'EOF'
<VirtualHost *:80>
    DocumentRoot /var/www/neutra
</VirtualHost>
EOF

sudo tee /etc/apache2/sites-available/010-web-apache.conf >/dev/null <<'EOF'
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

sudo tee /etc/apache2/sites-available/011-web1-ssl.conf >/dev/null <<'EOF'
<VirtualHost 192.168.10.20:443>
    ServerName web1.asir.lan
    DocumentRoot /var/www/web1
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web1.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/web1.asir.lan.key
    Header always set Strict-Transport-Security "max-age=31536000"
</VirtualHost>
EOF

sudo tee /etc/apache2/sites-available/012-web2-ssl.conf >/dev/null <<'EOF'
<VirtualHost 192.168.10.30:443>
    ServerName web2.asir.lan
    DocumentRoot /var/www/web2
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web2.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/web2.asir.lan.key
</VirtualHost>
EOF

sudo tee /etc/apache2/sites-available/020-panel.conf >/dev/null <<'EOF'
<VirtualHost 192.168.10.20:8080>
    DocumentRoot /var/www/panel
    <Location />
        Require ip 192.168.10.0/24 127.0.0.1
    </Location>
</VirtualHost>
EOF
```

5. Activar sitios, validar sintaxis y reiniciar servicios:
```bash
sudo a2dissite 000-default 2>/dev/null || true
sudo a2ensite 000-neutra 010-web-apache 011-web1-ssl 012-web2-ssl 020-panel
sudo apache2ctl -t
sudo systemctl enable --now php8.4-fpm
sudo systemctl restart apache2
```

| Endurecimiento | VirtualHosts | Módulos y cabeceras | Control de acceso |
| :---: | :---: | :---: | :---: |
| ![Endurecimiento](../img/t2-01-instalacion-endurecimiento.png) | ![VHosts](../img/t2-02-vhosts-locations.png) | ![Módulos](../img/t2-03-modulos-urls-headers.png) | ![Control acceso](../img/t3-01-control-acceso.png) |

---

## 4. Caché Varnish 7.7.0 en `192.168.10.20:6081`

1. Configurar el puerto de escucha en el *override* de `systemd`:
```bash
sudo mkdir -p /etc/systemd/system/varnish.service.d
sudo tee /etc/systemd/system/varnish.service.d/override.conf >/dev/null <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/sbin/varnishd -j unix,user=vcache -F -a 192.168.10.20:6081 -a 127.0.0.1:6081 -T 127.0.0.1:6082 -f /etc/varnish/default.vcl -s malloc,128m
EOF
```

2. Apuntar el backend de Varnish a Apache (`192.168.10.20:80`) y añadir la cabecera `X-Cache` (`HIT`/`MISS`) en `/etc/varnish/default.vcl`:
```bash
sudo tee /etc/varnish/default.vcl >/dev/null <<'EOF'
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

sudo systemctl daemon-reload
sudo systemctl enable --now varnish
sudo systemctl restart varnish
```

---

## 5. Fail2ban (`nftables-multiport`) y monitorización `check-web.timer`

1. Crear el filtro y la jaula `web-scan-asir` (bloqueo de 300 s tras 5 peticiones `403`/`404` a rutas sensibles en 60 s):
```bash
sudo tee /etc/fail2ban/filter.d/web-scan-asir.conf >/dev/null <<'EOF'
[Definition]
failregex = ^<HOST> - \S+ \[[^\]]*\](?:\s+\[[^\]]*\])? "(GET|POST|HEAD) /(wp-login\.php|wp-admin|phpmyadmin|\.env|\.git)[^"]*" (403|404)
ignoreregex =
EOF

sudo tee /etc/fail2ban/jail.d/web-scan-asir.local >/dev/null <<'EOF'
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

sudo systemctl enable --now fail2ban
sudo systemctl restart fail2ban
```

2. Crear el script `/usr/local/sbin/check-web.sh` y su temporizador `systemd`:
```bash
sudo tee /usr/local/sbin/check-web.sh >/dev/null <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
curl -fsS -H "Host: web1.asir.lan" http://192.168.10.20/salud >/dev/null
curl -fsS -k -H "Host: web1.asir.lan" https://192.168.10.20/salud >/dev/null
curl -fsS -H "Host: web1.asir.lan" http://192.168.10.20:6081/salud >/dev/null
EOF
sudo chmod +x /usr/local/sbin/check-web.sh

sudo tee /etc/systemd/system/check-web.service >/dev/null <<'EOF'
[Unit]
Description=Verificacion HTTP/HTTPS/Varnish en M1
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/check-web.sh
EOF

sudo tee /etc/systemd/system/check-web.timer >/dev/null <<'EOF'
[Unit]
Description=Timer cada 2 minutos para check-web
[Timer]
OnBootSec=1min
OnUnitActiveSec=2min
[Install]
WantedBy=timers.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now check-web.timer
```

| Monitores y `check-web` | Bloqueo Fail2ban |
| :---: | :---: |
| ![check-web](../img/t5-02-monitores-checkweb.png) | ![Fail2ban](../img/t6-03-incidencias-fail2ban.png) |
