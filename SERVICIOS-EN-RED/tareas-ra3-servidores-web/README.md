# RA3 - Tareas de servidores web (`asir.lan`)

| Alumno | Curso | Módulo | Escenario |
| :--- | :--- | :--- | :--- |
| David López Pizano | 2º CFGS ASIR | Servicios de Red e Internet | Red `192.168.10.0/24` (`asir.lan`), Debian 13 (`trixie`) |

Despliegue en dos nodos AWS Debian 13 conectados por túnel SSH L3 (`tun1`) con interfaces `dummy` (`asir-lan0`) para formar `192.168.10.0/24`, junto al equipo local `2asird@cliente`. Configuraciones limpias (sin secretos) en [`config/`](config/) y capturas en [`img/`](img/).

| Rol `asir.lan` | Máquina | IP LAN | Nombres (`asir.lan`) | Servicios principales |
| :--- | :--- | :--- | :--- | :--- |
| `web-apache` | AWS M1 | `192.168.10.20` | `web-apache`, `web1`, `web2` | Apache `2.4.71` (`event`), PHP-FPM `8.4`, **Varnish `7.7.0` (`:6081`)**, Fail2ban, `check_web` |
| `ca` | AWS M1 | `192.168.10.30` | `ca` | PKI interna (`ASIR Root CA` + `ASIR Issuing CA`) |
| `web-nginx` | AWS M2 | `192.168.10.21` | `web-nginx`, `intranet` | Nginx `1.26.3`, PHP-FPM `8.4`, GoAccess `1.9.3` |
| `lb` | AWS M2 | `192.168.10.25` | `lb`, `www` | HAProxy `3.0.11` (`:80`, `:443`, `:8404`) |
| `cliente` | Local `2asird` | `192.168.10.50` (+ `10.99.0.50`) | `cliente` | `curl`, `ab`, Chrome, `tcpdump`, Wireshark `4.6.4` |

## T1. Anatomía de HTTP (criterio a)

### T1.1. Pruebas HTTP con `curl`
1. `curl -v http://web-apache.asir.lan/`: abre TCP al puerto `80`, envía `GET /` con `Host: web-apache.asir.lan` y recibe `200 OK` más el HTML de 250 bytes.
2. `curl -I http://web-apache.asir.lan/`: usa `HEAD` para devolver solo las cabeceras (`200 OK`, `ETag`, `Last-Modified`, `Content-Length: 250`) sin descargar cuerpo.
3. `curl -v http://web-apache.asir.lan/noexiste`: al no existir el recurso en `DocumentRoot`, el servidor responde `404 Not Found`.
4. `curl -v -H "Host: otro.asir.lan" http://192.168.10.20/`: al no coincidir `otro.asir.lan` con ningún VirtualHost específico, Apache entrega el primer sitio por defecto (`200 OK`).
5. `curl -v http://web-apache.asir.lan/ -H 'If-Modified-Since: Fri, 27 Nov 2026 10:10:15 GMT'`: la fecha coincide con `Last-Modified` y responde `304 Not Modified` sin cuerpo.
6. `curl -X OPTIONS -i http://web-apache.asir.lan/`: devuelve `200 OK` y la cabecera `Allow: GET,POST,OPTIONS,HEAD` con los métodos soportados.

![T1 peticiones curl sobre HTTP](img/t1-01-curl-http.png)

### T1.2. Captura de tráfico HTTP en Wireshark (`tcpdump -w`)
Se captura la carga desde cliente (`sudo tcpdump -i tun0 -w /tmp/t1_http.pcap tcp port 80`) y se analiza en **Wireshark**:
- **Handshake TCP (tramas 3–5)**: `SYN`, `SYN,ACK`, `ACK` desde el puerto origen `55534` hacia `192.168.10.20:80`.
- **Petición y respuesta (tramas 6 y 8)**: `GET / HTTP/1.1` (`Host: web-apache.asir.lan`) y respuesta `HTTP/1.1 200 OK (text/html)`.
- **Conexión reutilizada (`keep-alive`, tramas 10–11)**: `GET /style.css HTTP/1.1` y su `200 OK` reutilizan el mismo puerto origen `55534` (`tcp.stream == 1`) sin abrir otro TCP, antes del cierre `FIN,ACK` (tramas 12–14).

![T1 captura en Wireshark HTTP keep-alive](img/t1-02-wireshark-http.png)

### T1.3. Cuestiones razonadas
- **Cabecera `Host` y hosting virtual**: es obligatoria en HTTP/1.1 e indica el nombre de dominio solicitado dentro de la petición HTTP, permitiendo alojar múltiples sitios en la misma IP y puerto (`192.168.10.20:80`).
- **`If-Modified-Since`**: devuelve `304 Not Modified` con cuerpo vacío (`0` bytes), ahorrando ancho de banda y tiempo de transferencia cuando el recurso no ha cambiado en servidor.
- **Diferencias entre códigos**: `401` pide autenticación (`WWW-Authenticate`), mientras que `403` prohíbe el acceso (por IP, permisos o regla) incluso autenticado; `502` indica respuesta inválida o conexión rechazada por el backend, mientras `504` indica agotamiento de timeout esperando al backend; `301` es redirección permanente cacheable por clientes/buscadores y `302` es temporal.
- **SNI en HTTPS y ventaja de HTTP/3**: en TLS el servidor elige certificado antes de descifrar la cabecera HTTP `Host`, por lo que la extensión **SNI** envía el nombre del dominio en claro dentro del `ClientHello`. **HTTP/3** usa **QUIC sobre UDP**, eliminando el bloqueo de cabecera de línea (*head-of-line blocking*) a nivel de transporte que sufría HTTP/2 sobre TCP cuando se perdía un paquete.
- **Apache vs Nginx**:

| Aspecto | Apache HTTP Server `2.4` | Nginx `1.26` |
| :--- | :--- | :--- |
| Modelo de procesos | MPM intercambiables (`prefork` por procesos, `worker`/`event` por hilos y eventos). | Asíncrono guiado por eventos con pocos procesos *worker* no bloqueantes. |
| `.htaccess` | Soportado por directorio (`AllowOverride`), con coste extra de llamadas `stat()` en disco. | No existe; configuración centralizada cargada en memoria al iniciar/recargar. |
| Contenido dinámico | Módulo interno (`mod_php`, `fcgid`) o externo vía `proxy_fcgi`. | Siempre externo (`fastcgi_pass` a PHP-FPM, `proxy_pass`, uWSGI). |
| Uso típico | Sitios con `.htaccess`, compatibilidad amplia y aplicaciones tradicionales. | Proxy inverso, terminación TLS, balanceo L7 y entrega masiva de estáticos con baja RAM. |

## T2. Apache y Nginx: instalación, módulos, URLs y sitios virtuales (criterios b, c, d)

### Parte A — Instalación, firma y validación (criterio b)
Apache `2.4.71` corre en `M1` con MPM `event` y Nginx `1.26.3` en `M2` compilado con OpenSSL `3.5.7`, TLS SNI y HTTP/2 (`systemctl status` activos y `ss -tlnp` en `:80`/`:443`/`:8080`). Tras aplicar `ServerTokens Prod` / `ServerSignature Off` en Apache y `server_tokens off;` en Nginx, la cabecera `Server` oculta versión y sistema operativo (`Apache` y `nginx`). Al introducir una directiva errónea, `apache2ctl -t` y `nginx -t` señalan archivo y línea antes de recargar, evitando tirar el servicio en producción; además `reload` recarga la configuración sin cortar conexiones activas (`graceful`), mientras `restart` detiene y relanza el demonio.

![T2 instalación, ocultación de firma y validación de sintaxis](img/t2-01-instalacion-endurecimiento.png)

### Parte B — Sitios virtuales y selección de `location` (criterio d)
- **Apache (`M1`)**: creados `web1.asir.lan`, `web2.asir.lan` (ambos con `Options -Indexes` y logs propios) y el panel interno por puerto `:8080` limitado a `192.168.10.0/24` (`403` desde `10.99.0.50`). Con `apache2ctl -S` antes de `000-neutra`, Apache servía `web1` al pedir `http://192.168.10.20/` porque era el primer VirtualHost alfabético en esa IP; al activar `000-neutra.conf`, las peticiones sin `Host` conocido reciben la página neutra.
- **Nginx (`M2`)**: creado `intranet.asir.lan` y `01-default-444.conf` (`default_server` con `return 444`). Al probar `curl -H "Host: x.asir.lan" http://192.168.10.21/`, Nginx cierra la conexión sin cabeceras (`Empty reply from server`).

![T2 VirtualHosts en Apache/Nginx y prueba de location](img/t2-02-vhosts-locations.png)

**Predicción y comprobación de `location` en `intranet`**:

| Petición | Predicción | Real | Regla aplicada en Nginx |
| :--- | :---: | :---: | :--- |
| `/` | `A` | `A` | Único prefijo coincidente (`location /`). |
| `/docs/` | `F` | `F` | Coincidencia exacta (`=`) gana de inmediato y detiene la búsqueda. |
| `/docs/guia.html` | `B` | `B` | Prefijo más largo `/docs/` y ninguna expresión regular coincide. |
| `/docs/guia.pdf` | `E` | `E` | El prefijo `/docs/` cede ante la regex sensible a mayúsculas `~ ^/docs/.*\.pdf$`. |
| `/docs/logo.PNG` | `D` | `D` | La regex insensible `~* \.(png|css)$` gana frente al prefijo `/docs/`. |
| `/static/logo.png` | `C` | `C` | El modificador `^~` detiene la evaluación de expresiones regulares. |
| `/img/logo.png` | `D` | `D` | Prefijo `/` superado por la regex `~* \.(png|css)$`. |

### Parte C — Módulos, mapeos de URL y cabeceras (criterio c)
En Apache se activan `rewrite`, `headers`, `userdir`, `status` (+ `proxy_fcgi`) y se desactiva `autoindex` comparando `apache2ctl -M` antes y después. Ambos servidores implementan `/docs` -> `/srv/documentacion` (`Alias`/`alias`), `/viejo` -> `/nuevo` (`301`) y `/articulo/42` -> `/articulo.php?id=42` manteniendo la URL original en el cliente. Sobre `rewrite ... last` vs `break` en Nginx: `last` reinicia la búsqueda de `location` con la URI reescrita (`/test-last/hola.txt` entra en `location /destino/`), mientras `break` continúa dentro del `location` actual sin reevaluar. Asimismo, definir `add_header` dentro de un `location` (`/subcabecera/`) anula los `add_header` heredados del bloque `server` (`X-Content-Type-Options` y `X-Frame-Options` desaparecen).

![T2 módulos Apache, mapeos URL, last/break y cabeceras](img/t2-03-modulos-urls-headers.png)

## T3. Autenticación y control de acceso (criterio e)

- **Apache (`web1.asir.lan`)**: `/privado` (Basic bcrypt `htpasswd -B`: `401` + `WWW-Authenticate` sin credenciales, `200` con `ana`, `401` con clave errónea); `/digest` (`htdigest`, al cambiar temporalmente `AuthName` a `"OtroRealm"` el hash calculado difiere y falla con `401`); `/lan` (`Require ip 192.168.10.0/24`: `200` desde `192.168.10.50`, `403` desde `10.99.0.50`); `/mixto` (`<RequireAll>` exige LAN **y** usuario, `<RequireAny>` permite LAN **o** usuario); `/grupo` (`AuthGroupFile`, entra `ana` y rechaza a `luis`); y `/proyectos/` con `.htaccess` (ignorado con `AllowOverride None` -> `200`, aplicado con `AllowOverride AuthConfig` -> `401`/`200`). *Coste de `.htaccess`*: obliga a Apache a comprobar con `stat()` cada directorio de la ruta en cada petición.
- **Nginx (`intranet.asir.lan/admin/`) — matriz `satisfy`**:

| Directiva | IP origen | Sin credenciales | Credenciales malas | Credenciales válidas (`ana`) |
| :--- | :--- | :---: | :---: | :---: |
| `satisfy all` | `192.168.10.50` (LAN) | `401` | `401` | `200` |
| `satisfy all` | `10.99.0.50` (Externa) | `403` | `403` | `403` |
| `satisfy any` | `192.168.10.50` (LAN) | `200` | `200` | `200` |
| `satisfy any` | `10.99.0.50` (Externa) | `401` | `401` | `200` |

![T3 control de acceso en Apache y Nginx](img/t3-01-control-acceso.png)

- **Captura de Basic Auth en Wireshark**: en tráfico HTTP sin cifrar, Wireshark muestra en claro la cabecera `Authorization: Basic YW5hOkFzaXIyMDI2IQ==` (trama 4), cuya decodificación inmediata con `echo 'YW5hOkFzaXIyMDI2IQ==' | base64 -d` expone `ana:Asir2026!`. Conclusión: Base64 es codificación, no cifrado; Basic Auth solo es aceptable bajo HTTPS/TLS (T4).

![T3 Wireshark HTTP Basic Authorization en claro](img/t3-02-wireshark-basic.png)

## T4. CA propia y HTTPS endurecido (criterios f, g)

### Parte A — PKI propia (`ca`, `192.168.10.30`) y confianza en cliente (criterio f)
Se crea `ASIR Root CA` (RSA 4096 bits, 10 años, clave `ca.key` con `chmod 600`). Cada servidor genera localmente su clave privada y su `.csr` (la clave privada nunca abandona su servidor) y `ca` firma los certificados de `web1`, `web2`, `intranet` y `www` con extensión `subjectAltName`, `extendedKeyUsage=serverAuth` y validez de `397` días. Se comprueba sujeto, emisor, fechas y SAN con `openssl x509 -noout`, `openssl verify` (`OK`) y, tras instalar `ca.crt` en el almacén del sistema (`/usr/local/share/ca-certificates/`) y NSS del navegador, `https://web1.asir.lan/` carga sin avisos de certificado. *(No sirve Let's Encrypt público en un entorno interno `asir.lan` sin DNS ni puerto 80 accesibles desde Internet).*

![T4 navegador confiando en la CA propia](img/t4-02-navegador-https.png)

### Parte B — HTTPS endurecido, SNI y verificación TLS (criterio g)
Configurado HTTPS en Apache (`web1`, `web2` compartiendo `192.168.10.20:443` mediante SNI) y Nginx (`intranet`), siguiendo Mozilla Intermediate / CCN-CERT BP/07:
- **Solo TLS 1.2 y TLS 1.3** (`SSLProtocol -all +TLSv1.2 +TLSv1.3` / `ssl_protocols TLSv1.2 TLSv1.3;`): descarta protocolos débiles.
- **Cifrados AEAD con Forward Secrecy (ECDHE)** y **`SSLSessionTickets off` / `ssl_session_tickets off;`**: protege el secreto perfecto hacia delante evitando claves de ticket sin rotación.
- **Redirección `301` HTTP -> HTTPS**, **HSTS** (`max-age=31536000; includeSubDomains`) y cabeceras `nosniff`, `SAMEORIGIN`, `Referrer-Policy`: impiden *SSL stripping*, *MIME sniffing* y *clickjacking*.

Las pruebas demuestran SNI correcto (`-servername web2.asir.lan` devuelve `web2`), rechazo de `-tls1_1` (`tlsv1 alert protocol version`), conexión `-tls1_3` con `Verify return code: 0 (ok)`, `301` + `HSTS`, y mejora en `testssl.sh` (desaparecen `Obsoleted CBC ciphers: offered` y aparece HSTS `365 days`).

![T4 verificación PKI, SNI, TLS 1.1/1.3, HSTS y testssl](img/t4-01-pki-tls-testssl.png)

- **Captura HTTPS en Wireshark**: al repetir la petición autenticada por HTTPS (`t4_https.pcap`), las cabeceras HTTP y `Authorization` viajan cifradas dentro de `TLSv1.3 Application Data` (sin rastro en claro), aunque el dominio de destino (`SNI=web1.asir.lan`) sigue visible en claro dentro del `Client Hello` (trama 5) para que el servidor pueda elegir certificado.

![T4 Wireshark HTTPS cifrado con SNI visible](img/t4-03-wireshark-https-sni.png)

## T5. Proxy inverso, balanceo y pruebas de rendimiento (criterios g, h)

### Parte A — Proxy inverso `/legado/`, `mod_remoteip` y HAProxy (criterio g)
1. Nginx publica `https://intranet.asir.lan/legado/` hacia `http://192.168.10.20/legado/` reenviando `Host`, `X-Real-IP`, `X-Forwarded-For` y `X-Forwarded-Proto`. En Apache se activa `mod_remoteip` con `RemoteIPInternalProxy 192.168.10.21 192.168.10.25` (necesario en redes privadas RFC 1918, ya que `RemoteIPTrustedProxy` ignora IPs internas), registrando la IP real `192.168.10.50` en `web-apache-access.log`.
2. HAProxy en `lb` (`192.168.10.25`, `www.asir.lan`) termina TLS en `:443`, redirige `:80` -> HTTPS (`301`), balancea `roundrobin` entre `apache1` y `nginx1` con health check `GET /salud`, publica `/stats` con autenticación en `:8404` (`401`/`200`) y usa `cookie SRV insert indirect nocache`. Al parar `nginx`, HAProxy conmuta al instante el 100 % a `apache1`; con cookie enviada (`-c/-b`), el cliente queda fijado a `SRV=apache1`, evitando perder la sesión o el carrito cuando cada backend guarda sesiones en local (como se vio en el RA2).

![T5 proxy inverso /legado/, mod_remoteip y HAProxy](img/t5-01-proxy-haproxy.png)

### Parte B — Monitorización, `check_web.sh` y pruebas con `ab` (criterio h)
- **`/server-status?auto` (Apache) y `/nginx_status` (Nginx)**: restringidos a `192.168.10.0/24` (`403` desde `10.99.0.50`). En Apache muestran `ServerMPM: event`, `Load1`, `Total Accesses`, `Total kBytes` y `CPULoad`; en Nginx muestran `Active connections`, totales `accepts/handled/requests` y estados `Reading`, `Writing` y `Waiting` (conexiones *keep-alive* inactivas).
- **`check_web.sh` y `check-web.timer`**: valida con `curl -w '%{http_code} %{time_total}'` cada 5 minutos escribiendo en `/var/log/check_web.log` (`exit=0` si todo es 2xx/3xx; `exit=1` si falla alguna URL).
- **Batería `ab -n 500 -c 25` (3 repeticiones cada prueba, con Varnish en `web-apache:6081` para P6)**:

| Prueba | Destino y opciones | Repeticiones (RPS) | Media RPS | Latencia media (ms) | p95 media (ms) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **P1** | Apache HTTP (`web-apache.asir.lan/bench.html`, 16,8 KB) | `69.40` / `72.29` / `72.15` | **71,28** | 350,86 | 415,3 |
| **P2** | Nginx HTTP (`web-nginx.asir.lan/bench.html`, 16,8 KB) | `71.76` / `71.94` / `71.87` | **71,86** | 347,91 | 345,7 |
| **P3** | P1 con Keep-Alive (`ab -k`) | `186.26` / `182.38` / `183.30` | **183,98** | 135,90 | 332,3 |
| **P4** | Apache HTTPS (`https://web1.asir.lan/bench.html`) | `42.94` / `42.99` / `43.03` | **42,99** | 581,56 | 566,7 |
| **P5** | `www.asir.lan` vía HAProxy HTTPS | `42.68` / `42.68` / `42.58` | **42,65** | 586,22 | 575,0 |
| **P6** | Apache con Varnish delante (`web-apache.asir.lan:6081`) | `67.19` / `70.28` / `70.21` | **69,23** | 361,28 | 425,0 |

- **Conclusiones**: con estáticos sin `-k` a través del túnel (RTT ~114 ms), la apertura TCP domina cada petición (~340 ms), igualando a Apache, Nginx y Varnish en ~70 RPS, aunque Nginx logra un `p95` más estable (345,7 ms frente a 415,3 ms). En P6, `curl -sI` confirma caché activa en `web-apache` (`X-Cache: MISS` + `Age: 0` -> `X-Cache: HIT` + `Age: 2` + `X-Varnish: 32770 3`), evitando cargar el backend PHP/Apache. Con `-k` (`keep-alive`, P3) desaparece el saludo TCP por petición y el rendimiento sube x2,58 (183,98 RPS). Sin `-k`, TLS (P4/P5) añade el handshake TLS (~230 ms extra), reduciendo el rendimiento un ~40 %. *Limitaciones de `ab`*: es monohilo, habla HTTP/1.0, no descarga subrecursos ni ejecuta JS y sin reanudación de sesión TLS sobrestima la penalización de HTTPS frente a navegadores modernos (HTTP/2).

![T5 monitores server-status/stub_status, check_web.sh y P6 Varnish en web-apache](img/t5-02-monitores-checkweb.png)

## T6. Logs: estadísticas e incidencias (criterio i)

1. **Formato `tiempos` y estadísticas `awk`/`sort`/`uniq`**: Apache registra `%D` en microsegundos (`/lento.php` = `650564` us) y Nginx registra `rt=$request_time urt=$upstream_response_time` (`/lento/` = `0.652s`). En `web-apache-access.log` se extraen Top IPs (`192.168.10.50`: 5691, `192.168.10.21`: 3744), códigos (`200`: 9450, `404`: 8, `403`: 1), Top URLs (`/bench.html`, `/salud`, `/nodo`...), Top 404 (`/noexiste`) y peticiones `> 0,5 s` (`$NF > 500000`, 6 llamadas a `/lento.php` de 0,651–0,653 s).

![T6 formatos de log con tiempos y estadísticas awk](img/t6-01-logs-awk.png)

2. **Informe GoAccess en `https://intranet.asir.lan/stats/`**: generado en HTML con `goaccess` y protegido con Basic Auth (`401` sin usuario, `200` con `ana`).

![T6 panel GoAccess protegido en intranet.asir.lan/stats/](img/t6-02-goaccess.png)

3. **Resolución de las 6 incidencias y medida automatizada (`fail2ban`)**:

| Caso | Síntoma | Evidencia exacta en log / salida | Causa | Corrección y verificación |
| :--- | :--- | :--- | :--- | :--- |
| **1. 403 permisos** | `https://web2.asir.lan/` -> `403` | `AH00132: file permissions deny server access: /var/www/web2/index.html` | Propietario `root:root` y modo `0600`. | `chown www-data: ... && chmod 644 ...` -> `200`. |
| **2. `alias` Nginx** | `/docs/manual.txt` -> `404` | `open() "/srv/documentacionmanual.txt" failed` | Falta `/` final en `alias /srv/documentacion;`. | Añadir `/` final en `alias` y `reload` -> `200`. |
| **3. 502 Bad Gateway** | `/caido/` -> `502` | `connect() failed (111: Connection refused) ... upstream: "http://192.168.10.20:8081/"` | Puerto `8081` sin servicio escuchando. | Corregir `proxy_pass` a `:80` y cabecera `Host` -> `200`. |
| **4. 504 Timeout** | `/lento504/` -> `504` | `upstream timed out ... rt=1.001 urt=1.001` | Script tarda `3 s` > `proxy_read_timeout 1s`. | Ajustar `proxy_read_timeout 10s;` -> `200` (3,34s). |
| **5. Escaneo rutas** | `/.env`, `/wp-login.php` -> `404` | `10.99.0.50 /.env 404` en `web-apache-access.log` | Sondeo automático desde `10.99.0.50`. | Bloqueo automático con jaula `fail2ban`. |
| **6. Sin intermedia** | `s_client :8443` -> err `21` | `verify error:num=20:unable to get local issuer certificate` | `SSLCertificateFile` sin `ASIR Issuing CA`. | Usar `.fullchain.crt` (hoja + intermedia) -> `Verify 0`. |

La jaula `web-scan-asir` (`maxretry=3`, `findtime=120`, `bantime=600`, `nftables-multiport`) detecta 12 líneas en `fail2ban-regex`, banea en vivo a `10.99.0.50` tras 4 sondas (`HTTP=000`) sin afectar a la LAN (`192.168.10.50` -> `200`) y se desbloquea con `unbanip`.

![T6 resolución de incidencias y bloqueo automático Fail2ban](img/t6-03-incidencias-fail2ban.png)

## T7. Documento de servicio y guía paso a paso por máquina (criterio j)

### 7.1–7.3. Objetivo, arquitectura y versiones exactas
Proveer la plataforma web corporativa e intranet de `asir.lan` separando roles: **M1** (`web-apache` + **Varnish** + `ca`), **M2** (`web-nginx` + `lb` HAProxy) y **cliente** (`192.168.10.50`). Todo corre sobre **Debian GNU/Linux 13 (`trixie`)**, kernel `6.12`: `apache2 2.4.71`, `nginx 1.26.3`, `haproxy 3.0.11`, `varnish 7.7.0`, `php8.4-fpm 8.4.28`, `openssl 3.5.7`, `goaccess 1.9.3`, `fail2ban 1.1.0`, `testssl.sh 3.2.1` y `wireshark 4.6.4`.

![T7 arquitectura de la plataforma web asir.lan](img/t7-01-arquitectura-asir-lan.png)

### 7.4. Guía paso a paso para montarlo todo en cada máquina

#### Fase 0 — Red `192.168.10.0/24` y `/etc/hosts` (en `M1`, `M2` y `cliente`)
1. Añadir la tabla de nombres en `/etc/hosts` de las tres máquinas y activar `ip_nonlocal_bind` + `ip_forward` en `M1` y `M2`:
```text
# /etc/hosts (bloque común en M1, M2 y cliente)
192.168.10.20 web-apache.asir.lan web-apache web1.asir.lan web2.asir.lan otro.asir.lan
192.168.10.21 web-nginx.asir.lan web-nginx intranet.asir.lan x.asir.lan
192.168.10.25 lb.asir.lan lb www.asir.lan
192.168.10.30 ca.asir.lan ca
192.168.10.50 cliente.asir.lan cliente
```
2. Crear la interfaz `dummy` persistente `asir-lan0` con `systemd-networkd` (`/etc/systemd/network/10-asir-lan0.netdev` con `[NetDev]\nName=asir-lan0\nKind=dummy` y `10-asir-lan0.network` con `Address=192.168.10.20/32` y `.30/32` en `M1`, o `.21/32` y `.25/32` en `M2`), reiniciar `systemd-networkd` y levantar el túnel SSH L3 (`PermitTunnel yes` en `/etc/ssh/sshd_config`):
```bash
# En M2 (unidad systemd asir-tun.service -> túnel tun1 hacia M1):
ssh -w 1:1 -i /root/.ssh/id_tunnel root@172.31.16.51 "ip addr replace 169.254.10.1/30 dev tun1 && ip link set tun1 up && ip route replace 192.168.10.21/32 dev tun1 && ip route replace 192.168.10.25/32 dev tun1 && sleep infinity" &
ip addr replace 169.254.10.2/30 dev tun1 && ip link set tun1 up && ip route replace 192.168.10.0/24 dev tun1
```

#### Máquina 1 (`M1`: `web-apache` `192.168.10.20` + Varnish `:6081` + `ca` `192.168.10.30`)
**Paso 1 — Paquetes y módulos**:
```bash
sudo apt-get update && sudo apt-get install -y apache2 apache2-utils php-fpm libapache2-mod-fcgid varnish fail2ban testssl.sh curl
sudo a2enmod ssl rewrite headers userdir status remoteip auth_digest proxy_fcgi setenvif
sudo a2enconf php8.4-fpm && sudo a2dismod -f autoindex
```
**Paso 2 — Crear PKI (`ca`) y emitir certificados (397 días, SAN + `serverAuth`)**:
```bash
sudo mkdir -p /etc/pki/asir-ca/{certs,csr,private} /etc/ssl/asir && sudo chmod 700 /etc/pki/asir-ca/private
sudo openssl genrsa -out /etc/pki/asir-ca/private/ca.key 4096 && sudo chmod 600 /etc/pki/asir-ca/private/ca.key
sudo openssl req -x509 -new -nodes -key /etc/pki/asir-ca/private/ca.key -sha256 -days 3650 -subj "/C=ES/ST=Andalucia/L=Sevilla/O=ASIR Lab/CN=ASIR Root CA" -out /etc/pki/asir-ca/ca.crt
# Repetir por cada dominio (web1, web2, intranet, www): generar clave+CSR en destino y firmar aquí con su .ext:
sudo openssl x509 -req -in /etc/pki/asir-ca/csr/web1.asir.lan.csr -CA /etc/pki/asir-ca/ca.crt -CAkey /etc/pki/asir-ca/private/ca.key -CAcreateserial -out /etc/pki/asir-ca/certs/web1.asir.lan.crt -days 397 -sha256 -extfile /etc/pki/asir-ca/csr/web1.asir.lan.ext
```
Fichero de extensiones [`config/ca/extensions.ext.txt`](config/ca/extensions.ext.txt):
```ini
# web1 / web2 / intranet / www (.ext):
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:web1.asir.lan   # (sustituir por web2 / intranet / www segun certificado)
# inter.ext (CA intermedia para caso de cadena): basicConstraints=critical,CA:TRUE,pathlen:0 | keyUsage=critical,keyCertSign,cRLSign
```
**Paso 3 — Raíces web, usuarios y `.htaccess`**: crear `/var/www/{neutra,apache-default,web1,web2,panel-interno}`, `/srv/documentacion/manual.txt`, usuarios `ana` y `luis` con `sudo htpasswd -cB /etc/apache2/.htpasswd ana` y `htdigest`, `/etc/apache2/grupos` (`profes: ana`) y `/var/www/web1/proyectos/.htaccess`:
```apache
AuthType Basic
AuthName "Proyectos"
AuthUserFile /etc/apache2/.htpasswd
Require valid-user
```
**Paso 4 — Configuración completa de Apache (`ports.conf` y `conf-available/`)**:
```apache
# --- /etc/apache2/ports.conf ---
Listen 80
<IfModule ssl_module>
	Listen 443
</IfModule>
<IfModule mod_gnutls.c>
	Listen 443
</IfModule>
Listen 192.168.10.20:8080
Listen 192.168.10.20:8443

# --- /etc/apache2/conf-available/security.conf ---
ServerTokens Prod
ServerSignature Off
TraceEnable Off

# --- /etc/apache2/conf-available/headers-ra3.conf ---
Header always set X-Content-Type-Options "nosniff"
Header always set X-Frame-Options "SAMEORIGIN"

# --- /etc/apache2/conf-available/ssl-hardening-ra3.conf ---
<IfModule mod_ssl.c>
    SSLProtocol -all +TLSv1.2 +TLSv1.3
    SSLCipherSuite ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305
    SSLHonorCipherOrder off
    SSLSessionTickets off
</IfModule>

# --- /etc/apache2/conf-available/remoteip.conf ---
<IfModule mod_remoteip.c>
    RemoteIPHeader X-Forwarded-For
    RemoteIPInternalProxy 172.31.27.180 192.168.10.21 192.168.10.25
</IfModule>

# --- /etc/apache2/conf-available/logformat-tiempos.conf ---
LogFormat "%a %l %u %t \"%r\" %>s %O \"%{Referer}i\" \"%{User-Agent}i\" %D" tiempos
```
**Paso 5 — VirtualHosts de Apache (`/etc/apache2/sites-available/`)**:
```apache
# --- 000-neutra.conf ---
<VirtualHost 192.168.10.20:80>
    ServerName neutra.asir.lan
    DocumentRoot /var/www/neutra
    <Directory /var/www/neutra>
        Options -Indexes
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/neutra-error.log
    CustomLog ${APACHE_LOG_DIR}/neutra-access.log combined
</VirtualHost>

# --- 010-web-apache.conf ---
<VirtualHost 192.168.10.20:80>
    ServerName web-apache.asir.lan
    ServerAlias www.asir.lan
    DocumentRoot /var/www/apache-default
    <Directory /var/www/apache-default>
        Options -Indexes
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/web-apache-error.log
    CustomLog ${APACHE_LOG_DIR}/web-apache-access.log tiempos
</VirtualHost>

# --- 011-web1.conf y 012-web2.conf (redirección HTTP -> HTTPS) ---
<VirtualHost 192.168.10.20:80>
    ServerName web1.asir.lan
    Redirect permanent / https://web1.asir.lan/
    ErrorLog ${APACHE_LOG_DIR}/web1-error.log
    CustomLog ${APACHE_LOG_DIR}/web1-access.log combined
</VirtualHost>
<VirtualHost 192.168.10.20:80>
    ServerName web2.asir.lan
    Redirect permanent / https://web2.asir.lan/
    ErrorLog ${APACHE_LOG_DIR}/web2-error.log
    CustomLog ${APACHE_LOG_DIR}/web2-access.log combined
</VirtualHost>

# --- 011-web1-ssl.conf ---
<IfModule mod_ssl.c>
<VirtualHost 192.168.10.20:443>
    ServerName web1.asir.lan
    DocumentRoot /var/www/web1
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web1.asir.lan.crt
    SSLCertificateKeyFile /etc/ssl/asir/web1.asir.lan.key
    Header always set Strict-Transport-Security "max-age=31536000; includeSubDomains"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"
    <Directory /var/www/web1>
        Options -Indexes +FollowSymLinks
        AllowOverride AuthConfig
        Require all granted
    </Directory>
    <Directory /var/www/web1/privado>
        AuthType Basic
        AuthName "Zona Privada"
        AuthUserFile /etc/apache2/.htpasswd
        Require valid-user
    </Directory>
    <Directory /var/www/web1/digest>
        AuthType Digest
        AuthName "ZonaDigest"
        AuthDigestDomain /digest/
        AuthUserFile /etc/apache2/.htdigest
        Require valid-user
    </Directory>
    <Directory /var/www/web1/lan>
        Require ip 192.168.10.0/24
    </Directory>
    <Directory /var/www/web1/mixto>
        AuthType Basic
        AuthName "Zona Mixta"
        AuthUserFile /etc/apache2/.htpasswd
        <RequireAny>
            Require ip 192.168.10.0/24
            Require valid-user
        </RequireAny>
    </Directory>
    <Directory /var/www/web1/grupo>
        AuthType Basic
        AuthName "Solo Profes"
        AuthUserFile /etc/apache2/.htpasswd
        AuthGroupFile /etc/apache2/grupos
        Require group profes
    </Directory>
    Alias /docs /srv/documentacion
    <Directory /srv/documentacion>
        Options -Indexes
        Require all granted
    </Directory>
    Redirect 301 /viejo /nuevo
    RewriteEngine On
    RewriteRule ^/articulo/([0-9]+)$ /articulo.php?id=$1 [L,QSA]
    ErrorLog ${APACHE_LOG_DIR}/web1-ssl-error.log
    CustomLog ${APACHE_LOG_DIR}/web1-ssl-access.log combined
</VirtualHost>
</IfModule>

# --- 012-web2-ssl.conf ---
<IfModule mod_ssl.c>
<VirtualHost 192.168.10.20:443>
    ServerName web2.asir.lan
    DocumentRoot /var/www/web2
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/web2.asir.lan.crt
    SSLCertificateKeyFile /etc/ssl/asir/web2.asir.lan.key
    Header always set Strict-Transport-Security "max-age=31536000; includeSubDomains"
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"
    <Directory /var/www/web2>
        Options -Indexes +FollowSymLinks
        AllowOverride None
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/web2-ssl-error.log
    CustomLog ${APACHE_LOG_DIR}/web2-ssl-access.log combined
</VirtualHost>
</IfModule>

# --- 013-panel-8080.conf y 020-cadena.conf ---
<VirtualHost 192.168.10.20:8080>
    ServerName panel.asir.lan
    DocumentRoot /var/www/panel-interno
    <Directory /var/www/panel-interno>
        Options -Indexes
        Require ip 192.168.10.0/24
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/panel-error.log
    CustomLog ${APACHE_LOG_DIR}/panel-access.log combined
</VirtualHost>
<VirtualHost 192.168.10.20:8443>
    ServerName cadena.asir.lan
    DocumentRoot /var/www/neutra
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/cadena.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/cadena.asir.lan.key
</VirtualHost>
```
**Paso 6 — Varnish en `web-apache` (`192.168.10.20:6081`), `check_web.sh` y Fail2ban**:
```vcl
# --- /etc/varnish/default.vcl ---
vcl 4.1;
backend default { .host = "192.168.10.20"; .port = "80"; .connect_timeout = 3s; .first_byte_timeout = 10s; .between_bytes_timeout = 5s; }
sub vcl_recv {
    if (req.http.Host ~ "^(web-apache\.asir\.lan|192\.168\.10\.20)(:[0-9]+)?$") { set req.http.Host = "web-apache.asir.lan"; }
}
sub vcl_backend_response {
    if (beresp.ttl <= 0s && beresp.http.Cache-Control !~ "no-cache|no-store|private") { set beresp.ttl = 120s; }
}
sub vcl_deliver {
    if (obj.hits > 0) { set resp.http.X-Cache = "HIT"; } else { set resp.http.X-Cache = "MISS"; }
}
```
```ini
# --- /etc/systemd/system/varnish.service.d/override.conf ---
[Service]
ExecStart=
ExecStart=/usr/sbin/varnishd -F -a 192.168.10.20:6081 -a 127.0.0.1:6081 -T localhost:6082 -f /etc/varnish/default.vcl -S /etc/varnish/secret -s malloc,128m

# --- /etc/fail2ban/filter.d/web-scan-asir.conf ---
[Definition]
failregex = ^<HOST> \S+ \S+(?:\s+\[[^\]]*\])?\s+"(?:GET|POST|HEAD) /(?:\.env|wp-login\.php|phpmyadmin|\.git|xmlrpc\.php|wp-admin)[^"]*" (?:403|404)
ignoreregex =

# --- /etc/fail2ban/jail.d/web-scan-asir.conf ---
[web-scan-asir]
enabled   = true
port      = http,https
filter    = web-scan-asir
logpath   = /var/log/apache2/web-apache-access.log
backend   = auto
maxretry  = 3
findtime  = 120
bantime   = 600
banaction = nftables-multiport
ignoreip  = 127.0.0.1/8 192.168.10.50
```
```bash
# --- /usr/local/bin/check_web.sh (lanzado por check-web.timer cada 5 min: OnBootSec=1min, OnUnitActiveSec=5min) ---
#!/bin/bash
URLS=("$@")
[ ${#URLS[@]} -eq 0 ] && URLS=("http://web-apache.asir.lan/salud" "http://web-nginx.asir.lan/salud" "https://web1.asir.lan/" "https://intranet.asir.lan/" "https://www.asir.lan/salud")
fallos=0
for u in "${URLS[@]}"; do
  r=$(curl -s -o /dev/null --max-time 5 --cacert /etc/ssl/asir/ca.crt -w '%{http_code} %{time_total}' "$u")
  code=${r%% *}; t=${r##* }
  if [[ "$code" =~ ^[23] ]]; then estado=OK; else estado=FALLO; fallos=$((fallos+1)); fi
  printf '%s %-34s %s %ss %s\n' "$(date '+%F %T')" "$u" "$code" "$t" "$estado"
done
exit $(( fallos > 0 ? 1 : 0 ))
```
Validar y activar todo en M1: `sudo apache2ctl -t && sudo systemctl enable --now apache2 varnish fail2ban check-web.timer && sudo systemctl reload apache2`.

#### Máquina 2 (`M2`: `web-nginx` `192.168.10.21` + `lb` HAProxy `192.168.10.25`)
**Paso 1 — Paquetes y certificados**:
```bash
sudo apt-get update && sudo apt-get install -y nginx php-fpm haproxy goaccess apache2-utils curl
# Copiar los .crt firmados por ca a /etc/ssl/asir/ y unir certificado + clave para HAProxy:
sudo mkdir -p /etc/haproxy/certs && sudo bash -c 'cat /etc/ssl/asir/www.asir.lan.crt /etc/ssl/asir/www.asir.lan.key > /etc/haproxy/certs/www.asir.lan.pem' && sudo chmod 600 /etc/haproxy/certs/www.asir.lan.pem
```
**Paso 2 — Raíces web, Basic Auth e informe GoAccess**: crear `/var/www/{nginx-default,intranet}`, `/srv/documentacion/manual.txt`, `sudo htpasswd -cB /etc/nginx/.htpasswd ana` y generar el panel HTML: `sudo goaccess /var/log/nginx/access.log /var/log/nginx/intranet-tiempos.log --log-format=COMBINED -o /var/www/intranet/stats/index.html`.
**Paso 3 — Configuración completa de Nginx y HAProxy** (en `/etc/nginx/nginx.conf` activar `server_tokens off;` dentro de `http { ... }`):
```nginx
# --- /etc/nginx/conf.d/logformat-tiempos.conf ---
log_format tiempos '$remote_addr - $remote_user [$time_local] "$request" $status $body_bytes_sent '
                   '"$http_referer" "$http_user_agent" rt=$request_time urt=$upstream_response_time';

# --- /etc/nginx/sites-available/00-web-nginx.conf y 01-default-444.conf ---
server {
    listen 192.168.10.21:80;
    server_name web-nginx.asir.lan www.asir.lan;
    root /var/www/nginx-default;
    index index.html;
    location = /nginx_status { stub_status; allow 127.0.0.1; allow 192.168.10.0/24; deny all; }
}
server { listen 192.168.10.21:80 default_server; server_name _; return 444; }

# --- /etc/nginx/sites-available/10-intranet.conf ---
server { listen 192.168.10.21:80; server_name intranet.asir.lan; return 301 https://$host$request_uri; }
server {
    listen 192.168.10.21:443 ssl;
    http2 on;
    server_name intranet.asir.lan;
    root /var/www/intranet;
    access_log /var/log/nginx/intranet-tiempos.log tiempos;
    error_log /var/log/nginx/intranet-error.log;
    index index.html index.php;
    ssl_certificate /etc/ssl/asir/intranet.asir.lan.crt;
    ssl_certificate_key /etc/ssl/asir/intranet.asir.lan.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305;
    ssl_prefer_server_ciphers off;
    ssl_session_tickets off;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    location /docs/ { alias /srv/documentacion/; autoindex off; }
    location = /viejo { return 301 /nuevo; }
    location /admin/ { satisfy all; allow 192.168.10.0/24; deny all; auth_basic "Administracion Intranet"; auth_basic_user_file /etc/nginx/.htpasswd; }
    location /stats/ { auth_basic "Estadisticas GoAccess"; auth_basic_user_file /etc/nginx/.htpasswd; }
    location /lento/ { proxy_pass http://192.168.10.20/lento.php; proxy_set_header Host web-apache.asir.lan; proxy_read_timeout 10s; }
    location /legado/ {
        proxy_pass http://192.168.10.20/legado/;
        proxy_set_header Host web-apache.asir.lan;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
    location / { rewrite ^/articulo/([0-9]+)$ /articulo.php?id=$1 last; try_files $uri $uri/ =404; }
    location ~ \.php$ { include snippets/fastcgi-php.conf; fastcgi_pass unix:/run/php/php8.4-fpm.sock; }
}
```
```haproxy
# --- /etc/haproxy/haproxy.cfg ---
global
    log /dev/log local0
    log /dev/log local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin
    stats timeout 30s
    user haproxy
    group haproxy
    daemon
    ssl-default-bind-ciphersuites TLS_AES_128_GCM_SHA256:TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256
    ssl-default-bind-options ssl-min-ver TLSv1.2 no-tls-tickets
defaults
    log global
    mode http
    option httplog
    option dontlognull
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
    stats auth admin:<REDACTED_STATS_PASSWORD>
```
Validar y activar en M2: `sudo nginx -t && sudo haproxy -c -f /etc/haproxy/haproxy.cfg && sudo systemctl enable --now nginx haproxy`.

#### Equipo Cliente (`cliente`: `192.168.10.50`)
Instalar utilidades (`curl`, `apache2-utils`, `wireshark`, `tcpdump`, `libnss3-tools`), copiar `ca.crt` a `/usr/local/share/ca-certificates/asir-root-ca.crt`, ejecutar `sudo update-ca-certificates`, importar en NSS (`certutil -d sql:$HOME/.pki/nssdb -A -t "C,," -n "ASIR Root CA" -i /usr/local/share/ca-certificates/asir-root-ca.crt`) y verificar con `curl -sI https://www.asir.lan/`.

### 7.5–7.9. Seguridad, operación, incidencias, recomendaciones y reproducibilidad
- **Seguridad y custodia**: sin secretos en Git (claves privadas `.key`/`.pem` en `/etc/pki/asir-ca/private/` y `/etc/ssl/asir/` con permisos `0600` solo `root`; contraseñas de `.htpasswd`/`.htdigest` y `haproxy.cfg` redactadas en documentación).
- **Operación**: renovar certificados alrededor del día 300 (`openssl x509 -enddate -noout`, firmar `.csr` en `ca` y recargar); rotación semanal en `/etc/logrotate.d/{apache2,nginx}` y `/var/log/check_web.log`; copias de `/etc/{apache2,nginx,haproxy,varnish,fail2ban,pki/asir-ca}` y `/var/www`.
- **Recomendaciones**: *usuarios* -> usar siempre nombres FQDN HTTPS, no aceptar excepciones de certificado ni reusar claves débiles; *administradores* -> validar siempre con `-t` / `-c -f` antes de `reload`, mantener `ServerTokens Prod` / `server_tokens off` y `AllowOverride None` salvo necesidad real, revisar `check_web.log` y `fail2ban`.
- **Prueba de reproducibilidad (30 min en VM limpia)**: al repetir el montaje se detectaron y documentaron 4 ajustes clave en la guía: (1) `net.ipv4.ip_nonlocal_bind=1` o `asir-lan0` persistente para que `nginx`/`haproxy` arranquen tras reiniciar; (2) `RemoteIPInternalProxy` en lugar de `RemoteIPTrustedProxy` para redes RFC 1918; (3) `(?:\s+\[[^\]]*\])?` en el filtro `fail2ban` porque la extracción de fecha deja `[]` vacíos; y (4) `/` final obligatorio en `alias` de Nginx y anulación de `add_header` heredados en sub-`location`.
