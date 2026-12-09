# 04 · Pruebas y verificación desde `cliente` (`T1`–`T6`)

Comandos de comprobación manual para validar todo el laboratorio desde el equipo cliente (`192.168.10.50`) una vez conectada la red `192.168.10.0/24` y resueltos los nombres en `/etc/hosts`.

---

## 1. Resolución de nombres en `/etc/hosts` (`cliente`)

```text
192.168.10.20  web-apache.asir.lan web1.asir.lan
192.168.10.21  web-nginx.asir.lan intranet.asir.lan
192.168.10.25  www.asir.lan
192.168.10.30  web2.asir.lan ca.asir.lan
```

---

## 2. Protocolo HTTP y análisis de cabeceras (`T1`)

Comprobación de códigos `200`, `404` y métodos permitidos en Apache sin ocultar todavía o ya endurecido:
```bash
curl -i http://web1.asir.lan/
curl -i http://web1.asir.lan/noexiste
curl -s -X OPTIONS -i http://web1.asir.lan/
```

| `curl` sobre HTTP | Captura Wireshark HTTP |
| :---: | :---: |
| ![curl HTTP](../img/t1-01-curl-http.png) | ![Wireshark HTTP](../img/t1-02-wireshark-http.png) |

---

## 3. Control de acceso y autenticación `Basic` (`T3`)

1. Acceso restringido al panel `:8080` (permitido desde `192.168.10.0/24`) y zona `/privado/` con `htpasswd`:
```bash
curl -i http://web1.asir.lan:8080/
curl -i http://web1.asir.lan/privado/
curl -i -u admin:Asir2026! http://web1.asir.lan/privado/
```

2. Verificación en Wireshark de que en HTTP la cabecera `Authorization: Basic` viaja en Base64 (texto claro), mientras que en HTTPS/TLS va cifrada:

![Wireshark Basic Auth](../img/t3-02-wireshark-basic.png)

---

## 4. Caché Varnish, Proxy inverso y Balanceo HAProxy (`T5`)

1. Comprobar `X-Cache: MISS` en la primera petición y `X-Cache: HIT` en la segunda contra Varnish (`:6081`):
```bash
curl -sI -H "Host: web1.asir.lan" http://192.168.10.20:6081/ | grep -i x-cache
curl -sI -H "Host: web1.asir.lan" http://192.168.10.20:6081/ | grep -i x-cache
```

2. Comprobar el reparto *round-robin* y la cookie `SRV` en HAProxy (`www.asir.lan`):
```bash
for i in 1 2 3 4; do
  curl -sk https://www.asir.lan/
done
curl -skI https://www.asir.lan/ | grep -i set-cookie
```

3. Comprobar el proxy inverso `/legado/` en Nginx (`intranet.asir.lan`):
```bash
curl -sk https://intranet.asir.lan/legado/
```

---

## 5. Logs con `awk`, GoAccess y prueba de `fail2ban` (`T6`)

1. Análisis rápido de logs en `M1` (`/var/log/apache2/access.log`) comprobando que `mod_remoteip` registra la IP real del cliente (`192.168.10.50`) y no solo la del proxy (`192.168.10.21`):
```bash
awk '{print $1, $9}' /var/log/apache2/access.log | sort | uniq -c | sort -nr | head
```

2. Simular un escaneo de rutas sensibles para comprobar el baneo automático en `fail2ban` (`web-scan-asir`):
```bash
for p in /wp-login.php /wp-admin /.env /.git/config /phpmyadmin; do
  curl -s -o /dev/null -w "%{http_code}\n" "http://web1.asir.lan${p}"
done
sudo fail2ban-client status web-scan-asir
```

![Análisis de logs con awk](../img/t6-01-logs-awk.png)
