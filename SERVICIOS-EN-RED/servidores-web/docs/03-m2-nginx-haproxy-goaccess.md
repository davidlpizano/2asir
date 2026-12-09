# 03 · Despliegue manual en `M2` (`web-nginx`): Nginx, GoAccess y HAProxy

Guía paso a paso para configurar **`M2`** (`192.168.10.21` para Nginx y `192.168.10.25` para HAProxy) con TLS 1.2/1.3, proxy inverso hacia `M1`, panel de estadísticas GoAccess y balanceo de carga con persistencia.

---

## 1. Instalación de paquetes en `M2`

```bash
sudo apt-get update
sudo apt-get install -y nginx php8.4-fpm haproxy goaccess apache2-utils curl
```

---

## 2. Contenido web de `intranet.asir.lan` y GoAccess

1. Crear la raíz web `/var/www/intranet` y las credenciales de `/stats/`:
```bash
sudo mkdir -p /var/www/intranet/stats /etc/ssl/asir /etc/haproxy/certs
echo "<h1>intranet.asir.lan (M2)</h1>" | sudo tee /var/www/intranet/index.html
echo "OK" | sudo tee /var/www/intranet/salud
echo "<?php echo json_encode(['node'=>'M2-nginx']); ?>" | sudo tee /var/www/intranet/info.php
sudo chown -R www-data:www-data /var/www/intranet

sudo htpasswd -bc /etc/nginx/.htpasswd-stats admin 'Asir2026!'
sudo goaccess /var/log/nginx/access.log --log-format=COMBINED -o /var/www/intranet/stats/index.html || \
  echo "<h1>GoAccess pendiente de trafico</h1>" | sudo tee /var/www/intranet/stats/index.html
```

---

## 3. Configuración de Nginx 1.26.3

1. Ocultar la versión del servidor en `/etc/nginx/conf.d/hardening.conf`:
```bash
echo "server_tokens off;" | sudo tee /etc/nginx/conf.d/hardening.conf
```

2. Crear el servidor por defecto que cierra conexiones sin `Host` válido (`return 444`):
```bash
sudo tee /etc/nginx/sites-available/000-default-drop >/dev/null <<'EOF'
server {
    listen 192.168.10.21:80 default_server;
    listen 192.168.10.21:443 ssl default_server;
    ssl_certificate /etc/ssl/asir/intranet.asir.lan.fullchain.crt;
    ssl_certificate_key /etc/ssl/asir/intranet.asir.lan.key;
    return 444;
}
EOF
```

3. Crear el VirtualHost `intranet.asir.lan` con redirección HTTP→HTTPS (excepto `/salud` para el *healthcheck* de HAProxy), PHP-FPM 8.4, proxy inverso (`/legado/` y `/lento/`) hacia `M1` (`192.168.10.20`) y panel `/stats/` protegido con Basic Auth:
```bash
sudo tee /etc/nginx/sites-available/intranet.asir.lan >/dev/null <<'EOF'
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
```

4. Activar los sitios, comprobar sintaxis y arrancar Nginx + PHP-FPM:
```bash
sudo rm -f /etc/nginx/sites-enabled/default
sudo ln -sf /etc/nginx/sites-available/000-default-drop /etc/nginx/sites-enabled/000-default-drop
sudo ln -sf /etc/nginx/sites-available/intranet.asir.lan /etc/nginx/sites-enabled/intranet.asir.lan
sudo nginx -t
sudo systemctl enable --now php8.4-fpm nginx
sudo systemctl restart nginx
```

![Panel GoAccess](../img/t6-02-goaccess.png)

---

## 4. Balanceador HAProxy 3.0.11 (`www.asir.lan` en `192.168.10.25`)

1. Unir la cadena completa y la clave privada en `/etc/haproxy/certs/www.asir.lan.pem`:
```bash
sudo bash -c 'cat /etc/ssl/asir/www.asir.lan.fullchain.crt /etc/ssl/asir/www.asir.lan.key > /etc/haproxy/certs/www.asir.lan.pem'
sudo chmod 600 /etc/haproxy/certs/www.asir.lan.pem
```

2. Configurar `/etc/haproxy/haproxy.cfg` con terminación TLS (`:80` → `:443`), balanceo `roundrobin`, persistencia por cookie `SRV`, *healthcheck* HTTP (`GET /salud`) entre `apache1` (`192.168.10.20:80`) y `nginx1` (`192.168.10.21:80`), y panel de estadísticas en `:8404/stats`:
```bash
sudo tee /etc/haproxy/haproxy.cfg >/dev/null <<'EOF'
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
    stats auth admin:Asir2026!
EOF
```

3. Validar configuración y arrancar HAProxy:
```bash
sudo haproxy -c -f /etc/haproxy/haproxy.cfg
sudo systemctl enable --now haproxy
sudo systemctl restart haproxy
```

![Proxy y HAProxy](../img/t5-01-proxy-haproxy.png)
