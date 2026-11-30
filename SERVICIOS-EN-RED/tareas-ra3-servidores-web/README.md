# RA3 - Tareas de servidores web

| Campo | Detalle |
| :--- | :--- |
| Alumno | David López Pizano |
| Curso | 2º CFGS ASIR |
| Módulo | Servicios de Red e Internet |
| Escenario | Red 192.168.10.0/24 (`asir.lan`) en Debian 13 |

Las pruebas se han desplegado sobre dos instancias Debian 13 (`trixie`) conectadas entre sí mediante túneles SSH L3 (`tun`) e interfaces `dummy` (`asir-lan0`) para formar la subred `192.168.10.0/24`, junto con el equipo local (`2asird@cliente`). Los ficheros de configuración sin secretos (sin claves privadas ni contraseñas) están guardados en [`config/`](config/) y las capturas en [`img/`](img/).

## Índice

1. [Escenario e inventario de nodos](#escenario-e-inventario-de-nodos)
2. [T1. Anatomía de HTTP (criterio a)](#t1-anatomia-de-http-criterio-a)
3. [T2. Apache y Nginx: instalación, sitios virtuales, módulos y URLs (criterios b, c, d)](#t2-apache-y-nginx-instalacion-sitios-virtuales-modulos-y-urls-criterios-b-c-d)
4. [T3. Autenticación y control de acceso (criterio e)](#t3-autenticacion-y-control-de-acceso-criterio-e)
5. [T4. CA propia y HTTPS endurecido (criterios f, g)](#t4-ca-propia-y-https-endurecido-criterios-f-g)
6. [T5. Proxy inverso, balanceo, monitorización y pruebas de rendimiento (criterios g, h)](#t5-proxy-inverso-balanceo-monitorizacion-y-pruebas-de-rendimiento-criterios-g-h)
7. [T6. Logs: estadísticas, GoAccess, incidencias y Fail2ban (criterio i)](#t6-logs-estadisticas-goaccess-incidencias-y-fail2ban-criterio-i)
8. [T7. Documento de servicio de la plataforma web asir.lan (criterio j)](#t7-documento-de-servicio-de-la-plataforma-web-asirlan-criterio-j)
9. [Anexo - Ficheros de configuración completos](#anexo-ficheros-de-configuracion-completos)

## Escenario e inventario de nodos

| Rol en `asir.lan` | Máquina física | IP en `192.168.10.0/24` | Nombres DNS (`/etc/hosts`) | Servicios activos |
| :--- | :--- | :--- | :--- | :--- |
| `web-apache` | Instancia AWS M1 | `192.168.10.20` | `web-apache.asir.lan`, `web1.asir.lan`, `web2.asir.lan` | Apache 2.4.71 (`event`), PHP-FPM 8.4, `fail2ban`, `check_web.timer` |
| `ca` | Instancia AWS M1 | `192.168.10.30` | `ca.asir.lan` | PKI interna (ASIR Root CA + ASIR Issuing CA) |
| `web-nginx` | Instancia AWS M2 | `192.168.10.21` | `web-nginx.asir.lan`, `intranet.asir.lan` | Nginx 1.26.3, PHP-FPM 8.4, GoAccess 1.9.3 |
| `lb` | Instancia AWS M2 | `192.168.10.25` | `lb.asir.lan`, `www.asir.lan` | HAProxy 3.0.11 (`:80`, `:443`, `:8404`), Varnish 7.7.0 (`:6081`) |
| `cliente` | Equipo local `2asird` | `192.168.10.50` (+ `10.99.0.50` externa) | `cliente.asir.lan` | `curl 8.18.0`, `ab 2.3`, `tshark`, Google Chrome, NSS + CA raíz |

## T1. Anatomía de HTTP (criterio a)

### T1.1. Análisis con curl (peticiones reales contra web-apache.asir.lan)

#### 1) Petición GET / completa (`curl -sv`)
```bash
2asird@cliente:~$ curl -sv http://web-apache.asir.lan/
```
```text
* Established connection to web-apache.asir.lan (192.168.10.20 port 80) from 192.168.10.50 port 40070
> GET / HTTP/1.1
> Host: web-apache.asir.lan
> User-Agent: curl/8.18.0
> Accept: */*
< HTTP/1.1 200 OK
< Date: Fri, 27 Nov 2026 10:11:23 GMT
< Server: Apache
< Last-Modified: Fri, 27 Nov 2026 10:10:15 GMT
< ETag: "fa-6613f44341bba"
< Accept-Ranges: bytes
< Content-Length: 250
< Content-Type: text/html
<!DOCTYPE html>...
```
Interpretación: El cliente abre conexión TCP al puerto 80, envía `GET /` con la cabecera `Host` y recibe un `200 OK` junto con las cabeceras de caché y los 250 bytes del HTML.

#### 2) Cabeceras sin cuerpo (`curl -I`) y recurso inexistente (404)
```bash
2asird@cliente:~$ curl -sI http://web-apache.asir.lan/
2asird@cliente:~$ curl -sv http://web-apache.asir.lan/noexiste
```
```text
HTTP/1.1 200 OK
Server: Apache
Last-Modified: Fri, 27 Nov 2026 10:10:15 GMT
ETag: "fa-6613f44341bba"
Content-Length: 250

< HTTP/1.1 404 Not Found
< Content-Length: 236
< Content-Type: text/html; charset=iso-8859-1
```
Interpretación: `HEAD` (`-I`) devuelve solo las cabeceras sin descargar el cuerpo, mientras que pedir `/noexiste` devuelve `404 Not Found` porque el fichero no está en el `DocumentRoot`.

![T1 peticiones curl básicas](img/t1-01-curl-basicos.png)

#### 3) Cabecera Host distinta por IP, validación condicional (304) y OPTIONS
```bash
2asird@cliente:~$ curl -sv -H "Host: otro.asir.lan" http://192.168.10.20/
2asird@cliente:~$ curl -sv http://web-apache.asir.lan/ -H 'If-Modified-Since: Fri, 27 Nov 2026 10:10:15 GMT'
2asird@cliente:~$ curl -s -X OPTIONS -i http://web-apache.asir.lan/
```
```text
> GET / HTTP/1.1
> Host: otro.asir.lan
< HTTP/1.1 200 OK
...
> If-Modified-Since: Fri, 27 Nov 2026 10:10:15 GMT
< HTTP/1.1 304 Not Modified
< ETag: "fa-6613f44341bba"
...
Allow: GET,POST,OPTIONS,HEAD
Content-Length: 0
```
Interpretación: Al pedir por IP con un `Host` sin VirtualHost propio, Apache responde con el primer VirtualHost definido; si `If-Modified-Since` coincide con `Last-Modified` devuelve `304 Not Modified` sin cuerpo; y `OPTIONS` muestra los métodos permitidos en `Allow`.

![T1 curl Host, 304 y OPTIONS](img/t1-02-curl-condicional-options.png)

### T1.2. Captura de tráfico HTTP con tcpdump y tshark

```bash
2asird@cliente:~$ tshark -r /tmp/t1_http.pcap -Y 'tcp.port == 80'
2asird@cliente:~$ tshark -r /tmp/t1_http.pcap -Y 'http' -T fields -e frame.number -e tcp.stream -e tcp.srcport -e http.request.method -e http.request.uri -e http.response.code -e http.connection
```
Interpretación: Las tramas 3 a 5 muestran el handshake TCP (`SYN`, `SYN,ACK`, `ACK`) desde el puerto `55534`, y las tramas 6 a 11 confirman que `GET /` y `GET /style.css` reutilizan el mismo flujo `tcp.stream=1` por `keep-alive` en HTTP/1.1 antes del cierre `FIN,ACK` (tramas 12 a 14).

![T1 captura tshark HTTP keep-alive](img/t1-03-tshark-http-keepalive.png)

### T1.3. Cuestiones razonadas de T1

1. Cabecera `Host` y hosting virtual: La cabecera `Host` (obligatoria en HTTP/1.1) indica el nombre del dominio dentro de la petición HTTP. Así el servidor puede distinguir varios sitios web distintos aunque compartan la misma IP y puerto (`192.168.10.20:80`).
2. Código con `If-Modified-Since` y ahorro: Devuelve `304 Not Modified` sin cuerpo de respuesta (`0` bytes de contenido), ahorrando ancho de banda y tiempo de transferencia cuando el cliente ya tiene la versión actualizada en caché.
3. Diferencias entre códigos HTTP:
   - `401 Unauthorized` vs `403 Forbidden`: `401` indica que faltan credenciales o son incorrectas y el servidor incluye `WWW-Authenticate` para pedir usuario y clave. `403` prohíbe el acceso directamente (por IP, permisos en disco o regla de acceso) aunque el usuario se autentique.
   - `502 Bad Gateway` vs `504 Gateway Timeout`: `502` aparece cuando un proxy recibe una respuesta inválida o el backend rechaza la conexión (`Connection refused`). `504` ocurre cuando el backend acepta la conexión pero tarda más que el timeout configurado (por ejemplo `proxy_read_timeout`).
   - `301 Moved Permanently` vs `302 Found`: `301` es una redirección permanente que los navegadores y buscadores guardan en caché; `302` es temporal y futuras peticiones siguen yendo primero a la URL original.
4. Necesidad de SNI en HTTPS y ventaja de HTTP/3 sobre HTTP/2:
   - En HTTPS el servidor tiene que elegir qué certificado enviar antes de descifrar la petición HTTP donde viene la cabecera `Host`. La extensión SNI (*Server Name Indication*) manda el nombre del servidor en claro dentro del mensaje `ClientHello` de TLS para poder seleccionar el certificado correcto.
   - HTTP/3 cambia TCP por QUIC sobre UDP y evita el bloqueo de cabecera de línea (*head-of-line blocking*) en transporte: en HTTP/2 sobre TCP, si se pierde un paquete, se paran todos los flujos de esa conexión, mientras que en QUIC cada flujo va por separado.
5. Comparativa Apache vs Nginx:

| Aspecto | Apache HTTP Server (2.4) | Nginx (1.26) |
| :--- | :--- | :--- |
| Modelo de concurrencia | Módulos MPM intercambiables (`prefork` por procesos, `worker`/`event` híbrido por hilos y eventos). | Arquitectura asíncrona orientada a eventos con pocos procesos worker sin bloqueo. |
| `.htaccess` | Soportado por directorio (`AllowOverride`), útil en hosting compartido pero con coste extra en disco (`stat()`). | No usa ficheros por directorio; toda la configuración es centralizada y se carga en memoria al recargar. |
| Contenido dinámico | Puede usar módulos internos (`mod_php`, `fcgid`) o delegar por `proxy_fcgi`. | Siempre delega a procesos externos por FastCGI (`php-fpm`), uWSGI o `proxy_pass`. |
| Uso habitual | Aplicaciones con `.htaccess`, compatibilidad clásica y servidor general. | Proxy inverso, terminación TLS, balanceo L7 y entrega rápida de ficheros estáticos con poca RAM. |

## T2. Apache y Nginx: instalación, sitios virtuales, módulos y URLs (criterios b, c, d)

### Parte A - Instalación y endurecimiento (criterio b)

#### 2.1. Versiones, MPM, módulos y puertos en escucha
```bash
admin@web-apache:~$ apache2 -v; apache2ctl -V | grep -E 'Server version|Server MPM|Server built'
admin@web-nginx:~$ nginx -v 2>&1; nginx -V 2>&1 | fold -s -w 95
```
Interpretación: Apache 2.4.71 trabaja con el MPM `event` y Nginx 1.26.3 viene compilado con soporte TLS SNI y HTTP/2 sobre OpenSSL 3.5.7, escuchando cada uno en su interfaz dentro de `192.168.10.0/24`.

![T2 instalación Apache y Nginx](img/t2-01-instalacion-apache-nginx.png)

#### 2.2. Ocultación de firma (ServerTokens Prod / server_tokens off)
Configuración aplicada en [`config/apache/security.conf`](config/apache/security.conf):
```apache
ServerTokens Prod
ServerSignature Off
TraceEnable Off
```
Y en [`config/nginx/nginx.conf`](config/nginx/nginx.conf) dentro de `http { ... }`:
```nginx
server_tokens off;
```
Interpretación: Con `ServerTokens Prod` y `server_tokens off`, la cabecera `Server` pasa de mostrar `Apache/2.4.71 (Debian)` y `nginx/1.26.3` a devolver solo `Apache` y `nginx`, evitando dar pistas sobre la versión exacta y el sistema operativo.

![T2 ServerTokens antes y después](img/t2-02-servertokens-antes-despues.png)

#### 2.3. Validación de sintaxis antes de recargar
```bash
admin@web-apache:~$ sudo apache2ctl -t
admin@web-nginx:~$ sudo nginx -t
```
Interpretación: `apache2ctl -t` y `nginx -t` avisan de errores de sintaxis con la línea exacta antes de tocar el servicio en marcha; además `reload` aplica los cambios sin cortar conexiones activas (`SIGHUP`), mientras que `restart` para y vuelve a arrancar todos los procesos.

![T2 validación de sintaxis](img/t2-03-validacion-sintaxis.png)

### Parte B - Sitios virtuales y selección de location (criterio d)

#### 2.4-2.6. VirtualHosts en Apache (web1, web2, :8080, 000-neutra) y Nginx (intranet, 444)
- Ficheros completos en [`config/apache/`](config/apache/) ([`000-neutra.conf`](config/apache/000-neutra.conf), [`011-web1.conf`](config/apache/011-web1.conf), [`012-web2-ssl.conf`](config/apache/012-web2-ssl.conf), [`013-panel-8080.conf`](config/apache/013-panel-8080.conf)) y [`config/nginx/`](config/nginx/) ([`01-default-444.conf`](config/nginx/01-default-444.conf), [`10-intranet.conf`](config/nginx/10-intranet.conf)).
- Por qué servía `web1` con un nombre desconocido: Cuando varios VirtualHost comparten `192.168.10.20:80`, Apache toma como sitio por defecto el primer fichero por orden alfabético (`011-web1.conf`). Al activar `000-neutra.conf`, cualquier petición por IP o con `Host` desconocido cae en la página neutra.
- Nginx `default_server` con `return 444`: Al pedir `Host: x.asir.lan` contra `192.168.10.21:80`, Nginx cierra directamente la conexión TCP sin devolver cabeceras (`Empty reply from server`), evitando servir el sitio real a escáneres por IP.

![T2 VirtualHosts Apache y Nginx](img/t2-04-vhosts-apache-nginx.png)

#### 2.7. Predicción y comprobación de selección de location en Nginx
```nginx
location / { return 200 "A\n"; }
location /docs/ { return 200 "B\n"; }
location ^~ /static/ { return 200 "C\n"; }
location ~* \.(png|css)$ { return 200 "D\n"; }
location ~ ^/docs/.*\.pdf$ { return 200 "E\n"; }
location = /docs/ { return 200 "F\n"; }
```
| Petición | Predicción | Resultado real | Motivo en Nginx |
| :--- | :---: | :---: | :--- |
| `/` | `A` | `A` | Único prefijo que coincide (`/`). |
| `/docs/` | `F` | `F` | Coincidencia exacta `=` gana siempre y para la búsqueda. |
| `/docs/guia.html` | `B` | `B` | Prefijo más largo `/docs/` sin ninguna regex que coincida. |
| `/docs/guia.pdf` | `E` | `E` | Encaja con `/docs/` (`B`), pero la regex `~ ^/docs/.*\.pdf$` tiene prioridad sobre prefijos normales. |
| `/docs/logo.PNG` | `D` | `D` | El modificador `~*` ignora mayúsculas/minúsculas y gana al prefijo `/docs/`. |
| `/static/logo.png` | `C` | `C` | El prefijo `^~ /static/` detiene la comprobación de expresiones regulares (`~*`). |
| `/img/logo.png` | `D` | `D` | Prefijo `/` superado por la regex `~* \.(png|css)$`. |

Interpretación: La coincidencia exacta (`=`) tiene prioridad máxima, después va el prefijo preferente (`^~`) que corta las regex, y si no hay `^~` gana la primera expresión regular (`~` o `~*`) que encaje frente a los prefijos simples.

![T2 selección de location Nginx](img/t2-05-nginx-locations-orden.png)

### Parte C - Módulos, mapeos de URL y cabeceras (criterio c)

#### 2.8. Módulos en Apache (apache2ctl -M)
```bash
admin@web-apache:~$ sudo a2enmod rewrite headers userdir status proxy_fcgi setenvif
admin@web-apache:~$ sudo a2dismod -f autoindex
```
Interpretación: Al comparar `apache2ctl -M` antes y después se comprueba que se cargan `rewrite_module`, `headers_module`, `userdir_module`, `status_module` y `proxy_fcgi_module` y desaparece `autoindex_module`.

![T2 módulos Apache antes y después](img/t2-08-modulos-apache.png)

#### 2.9-2.10. Alias, redirección 301, URL amigable /articulo/42, last vs break y herencia de add_header
- Apache (`011-web1-ssl.conf`): `Alias /docs /srv/documentacion`, `Redirect 301 /viejo /nuevo`, `RewriteRule ^/articulo/([0-9]+)$ /articulo.php?id=$1 [L,QSA]` y `Header always set` en [`headers-ra3.conf`](config/apache/headers-ra3.conf).
- Nginx (`10-intranet.conf`): `location /docs/ { alias /srv/documentacion/; }`, `location = /viejo { return 301 /nuevo; }`, `rewrite ^/articulo/([0-9]+)$ /articulo.php?id=$1 last;`.
- Diferencia entre `rewrite ... last` y `break`: Con `last`, Nginx vuelve a evaluar los bloques `location` con la nueva URI (`/destino/hola.txt` entra en `location /destino/`); con `break`, se queda en el `location` actual sin reevaluar y sirve directamente el archivo del directorio raíz.
- Herencia de `add_header` en Nginx: Si dentro de `/subcabecera/` se define `add_header X-Subcabecera "solo-este-location";`, Nginx anula todos los `add_header` heredados del bloque `server` (`X-Content-Type-Options` y `X-Frame-Options` dejan de enviarse en esa ruta).

![T2 Alias, 301 y reescritura interna](img/t2-06-alias-redirect-rewrite.png)

![T2 rewrite last vs break y herencia add_header](img/t2-07-last-break-headers.png)

## T3. Autenticación y control de acceso (criterio e)

### T3.1-T3.2. Apache: Basic, Digest, IP, RequireAll/RequireAny, grupos y .htaccess
- `/privado`: `AuthType Basic` con bcrypt (`htpasswd -B`). Sin credenciales devuelve `401` + `WWW-Authenticate: Basic realm="Zona Privada"`; con `ana` devuelve `200`; con clave incorrecta `401`.
- `/digest`: `AuthType Digest` (`realm="ZonaDigest"`). Al cambiar temporalmente `AuthName` en el VirtualHost a `"OtroRealm"`, el hash que calcula el cliente ya no coincide con el guardado en `.htdigest` y devuelve `401`.
- `/lan`: `Require ip 192.168.10.0/24` -> devuelve `200` desde `192.168.10.50` y `403` desde `10.99.0.50`.
- `/mixto`: con `<RequireAll>` pide IP de la LAN y usuario válido (`401` sin clave desde LAN, `200` con clave desde LAN, `403` desde `10.99.0.50` aunque tenga clave); con `<RequireAny>` basta cumplir una de las dos (`200` desde LAN sin clave, `401` desde `10.99.0.50` sin clave, `200` desde `10.99.0.50` con clave).
- `/grupo`: `AuthGroupFile /etc/apache2/grupos` (`profes: ana`) deja entrar a `ana` (`200`) y rechaza a `luis` (`401`).
- `.htaccess` en `/proyectos/`: con `AllowOverride None` Apache ignora el `.htaccess` (`200` abierto); con `AllowOverride AuthConfig` aplica la clave (`401` sin usuario, `200` con `ana`). Penalización de rendimiento: tener `AllowOverride` activo obliga a Apache a comprobar mediante llamadas `stat()` cada subdirectorio de la ruta en cada petición, exista o no el fichero `.htaccess`.

![T3 pruebas Apache Basic, Digest, IP y Mixto](img/t3-01-apache-auth-basic-digest-ip.png)

![T3 Digest realm erróneo, RequireAny y .htaccess](img/t3-02-apache-grupo-htaccess.png)

### T3.3. Nginx: matriz de satisfy all vs satisfy any en intranet.asir.lan/admin/

| Configuración | Origen cliente | Sin credenciales | Credenciales malas | Credenciales válidas (`ana`) |
| :--- | :--- | :---: | :---: | :---: |
| `satisfy all` | `192.168.10.50` (LAN) | `401` | `401` | `200` |
| `satisfy all` | `10.99.0.50` (Externa) | `403` | `403` | `403` |
| `satisfy any` | `192.168.10.50` (LAN) | `200` | `200` | `200` |
| `satisfy any` | `10.99.0.50` (Externa) | `401` | `401` | `200` |

Interpretación: Con `satisfy all` la IP externa recibe `403` directamente sin pedir contraseña, mientras que con `satisfy any` los equipos de la LAN entran sin clave y la IP externa puede pasar si introduce usuario y contraseña válidos.

![T3 matriz satisfy all vs any en Nginx](img/t3-03-nginx-satisfy-matriz.png)

### T3.4. Captura HTTP Basic en claro (tshark + base64 -d)
```bash
2asird@cliente:~$ tshark -r t3_basic.pcap -Y 'http.authorization' -T fields -e http.request.uri -e http.authorization
/privado/	Basic YW5hOkFzaXIyMDI2IQ==
2asird@cliente:~$ echo 'YW5hOkFzaXIyMDI2IQ==' | base64 -d; echo
```
Conclusión: HTTP Basic no cifra las credenciales, solo las codifica en Base64 y cualquiera en la red puede decodificarlas con `base64 -d`. Por eso nunca debe usarse en HTTP sin cifrar y siempre debe ir sobre HTTPS/TLS (T4).

![T3 captura tshark Authorization Basic decodificada](img/t3-04-tshark-basic-base64.png)

## T4. CA propia y HTTPS endurecido (criterios f, g)

### Parte A - PKI propia ASIR Root CA y confianza (criterio f)

1. Creación de la CA en `ca` (`192.168.10.30`): se genera la clave privada `ca.key` RSA 4096 bits (`chmod 600`) y el certificado raíz autofirmado `ca.crt` válido 10 años (3650 días).
2. Claves y CSR locales en cada servidor: `web1.asir.lan` y `web2.asir.lan` en M1; `intranet.asir.lan` y `www.asir.lan` en M2. A la CA solo se envían los `.csr` para firmarlos con `subjectAltName`, `extendedKeyUsage=serverAuth` y validez de 397 días (límite aceptado por navegadores). Las extensiones están en [`config/ca/extensions.ext.txt`](config/ca/extensions.ext.txt) y el certificado raíz en [`config/ca/asir-root-ca.crt`](config/ca/asir-root-ca.crt).
3. Verificación e instalación en cliente: `openssl verify -CAfile ca.crt web1.asir.lan.crt` devuelve `OK`. Después se copia `ca.crt` a `/usr/local/share/ca-certificates/asir-root-ca.crt` (`update-ca-certificates`) y se importa en la base NSS de Chrome (`certutil -d sql:$HOME/.pki/nssdb -A -t "C,," -n "ASIR Root CA"`).
4. Por qué no sirve Let's Encrypt real aquí: Let's Encrypt necesita validar un dominio público accesible en el DNS de Internet mediante retos `HTTP-01` (puerto 80 abierto desde fuera) o `DNS-01`. Como `asir.lan` es un dominio interno de laboratorio, en este escenario haría falta una CA ACME interna (como `step-ca`).

![T4 emisión y verificación de certificados CA](img/t4-01-ca-emision-verificacion.png)

### Parte B - HTTPS endurecido, SNI y testssl.sh (criterio g)

Los perfiles aplicados en [`config/apache/ssl-hardening-ra3.conf`](config/apache/ssl-hardening-ra3.conf), [`011-web1-ssl.conf`](config/apache/011-web1-ssl.conf) y [`config/nginx/10-intranet.conf`](config/nginx/10-intranet.conf) siguen las recomendaciones de Mozilla Intermediate y CCN-CERT BP/07:

| Medida aplicada | Directiva Apache / Nginx | Motivo (CCN-CERT BP/07 / Mozilla Intermediate) |
| :--- | :--- | :--- |
| Solo TLS 1.2 y TLS 1.3 | `SSLProtocol -all +TLSv1.2 +TLSv1.3` / `ssl_protocols TLSv1.2 TLSv1.3;` | Desactiva SSLv3, TLS 1.0 y TLS 1.1 por ser versiones vulnerables (POODLE, BEAST, cifrados débiles). |
| Cifrados AEAD ECDHE | `ECDHE-*-AES*-GCM-SHA*` y `CHACHA20-POLY1305` | Asegura cifrado autenticado y Forward Secrecy (PFS), quitando CBC y RSA estático. |
| Sin tickets de sesión | `SSLSessionTickets off` / `ssl_session_tickets off;` | Evita perder Forward Secrecy si no se rotan las claves de tickets periódicamente. |
| Redirección 301 + HSTS | `Redirect permanent / https://...` + `max-age=31536000; includeSubDomains` | Fuerza el uso de HTTPS y evita ataques SSL stripping en conexiones siguientes. |
| Cabeceras de seguridad | `nosniff`, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy` | Bloquea MIME sniffing, clickjacking y envío de rutas internas en `Referer`. |

Resultados comprobados con `openssl`, `curl` y `testssl.sh`:

- SNI en `192.168.10.20:443`: con `-servername web1.asir.lan` devuelve el certificado de `web1` y con `-servername web2.asir.lan` el de `web2`.
- Protocolos: `-tls1_1` se rechaza con `tlsv1 alert protocol version (SSL alert number 70)` (`Cipher: 0000`), mientras que `-tls1_3` conecta con `TLS_AES_256_GCM_SHA384` y `Verify return code: 0 (ok)`.
- `testssl.sh` antes vs después: antes aparecían `Obsoleted CBC ciphers: offered` y `Strict Transport Security: not offered`; tras endurecer, CBC pasa a `not offered`, solo queda `Forward Secrecy strong encryption (AEAD)` y HSTS muestra `365 days=31536000 s, includeSubDomains`.
- Navegador sin avisos: Chrome headless abre `https://web1.asir.lan/` directamente sin alertas de certificado.
- Captura HTTPS con `tshark`: `tshark -r t4_https.pcap -Y 'http.authorization'` da 0 resultados porque las credenciales viajan cifradas en `Application Data`, aunque `tls.handshake.extensions_server_name` sigue mostrando `web1.asir.lan` en claro en el `ClientHello` (trama 5).

![T4 pruebas SNI, TLS 1.1/1.3 y HSTS](img/t4-02-sni-tls-hsts.png)

![T4 comparativa testssl antes y después](img/t4-03-testssl-antes-despues.png)

![T4 captura tshark HTTPS cifrado y SNI](img/t4-04-tshark-https-sni.png)

![T4 carga confiable en navegador Chrome](img/t4-05-navegador-https-confiado.png)

## T5. Proxy inverso, balanceo, monitorización y pruebas de rendimiento (criterios g, h)

### Parte A - Proxy inverso /legado/, mod_remoteip y HAProxy (criterio g)

1. Proxy inverso y `mod_remoteip`: Nginx (`intranet.asir.lan/legado/`) reenvía hacia `http://192.168.10.20/legado/` pasando `Host`, `X-Real-IP`, `X-Forwarded-For` y `X-Forwarded-Proto`. En Apache ([`config/apache/remoteip.conf`](config/apache/remoteip.conf)), al estar tanto el proxy como los clientes dentro de `192.168.10.0/24`, hay que poner `RemoteIPInternalProxy` en vez de `RemoteIPTrustedProxy`, ya que con `TrustedProxy` Apache ignoraba cabeceras de redes privadas RFC 1918 y registraba `192.168.10.21`; tras cambiarlo a `RemoteIPInternalProxy`, en el log aparece la IP real del cliente (`192.168.10.50`).

![T5 proxy /legado/ y mod_remoteip antes/después](img/t5-01-proxy-legado-remoteip.png)

2. Balanceador HAProxy (`www.asir.lan` en `192.168.10.25`): configurado en [`config/haproxy/haproxy.cfg`](config/haproxy/haproxy.cfg) con redirección `301` de `:80` a `:443`, terminación TLS 1.2/1.3, algoritmo `roundrobin`, health check HTTP `GET /salud` cada 3 s, estadísticas en `:8404/stats` y persistencia por cookie `cookie SRV insert indirect nocache`.
3. Reparto, failover y relación con las sesiones (RA2): sin cookie, `https://www.asir.lan/nodo` alterna entre `Apache2` y `Nginx`; si se detiene `nginx`, HAProxy marca `nginx1 DOWN` y manda el 100 % de las peticiones a `apache1` sin fallo para el cliente. Con cookie (`-c/-b`), todas las peticiones van al mismo servidor (`SRV=apache1`), lo cual es necesario cuando la sesión o el carrito se guarda en local en cada nodo y no en un almacenamiento compartido (como Redis o base de datos).

![T5 HAProxy round-robin, failover y cookie SRV](img/t5-02-haproxy-rr-failover-cookie.png)

![T5 panel web de estadísticas HAProxy](img/t5-06-haproxy-stats-web.png)

### Parte B - Monitorización y rendimiento con ab (criterio h)

#### 5.5. server-status (Apache) y stub_status (Nginx) restringidos a 192.168.10.0/24
- Desde `192.168.10.50`, `/server-status?auto` muestra `ServerMPM: event`, `Load1: 0.35`, `Total Accesses: 9096`, `Total kBytes: 149278` y `CPULoad: .184551`; `/nginx_status` muestra `Active connections: 1`, `accepts=2798`, `handled=2798`, `requests=2797` y los contadores `Reading: 0 Writing: 1 Waiting: 0` (conexiones en `keep-alive` en espera).
- Desde `10.99.0.50` (fuera de la LAN), los dos endpoints devuelven `403`.

#### 5.6. Script check_web.sh y temporizador systemd (check-web.timer)
- El script completo está en [`config/scripts/check_web.sh`](config/scripts/check_web.sh) junto a [`check-web.service`](config/scripts/check-web.service) y [`check-web.timer`](config/scripts/check-web.timer) (se ejecuta cada 5 minutos y guarda en `/var/log/check_web.log`).
- Con las 5 URLs correctas termina con `exit=0`; si se añade `/noexiste` (`404`) muestra `FALLO` y sale con `exit=1`.

![T5 monitores server-status, stub_status y check_web.sh](img/t5-03-monitores-status-checkweb.png)

#### 5.7-5.8. Batería de pruebas con ab (-n 500 -c 25, 3 repeticiones) y Varnish (P6)

| Prueba | Destino y opciones | Rep 1 / 2 / 3 (RPS) | Media RPS | Latencia media (ms) | p95 media (ms) | Fallos |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| P1 | Apache HTTP (`bench.html`, 16,8 KB) | `69.40` / `72.29` / `72.15` | 71,28 | 350,86 | 415,3 | 0 |
| P2 | Nginx HTTP (`bench.html`, 16,8 KB) | `71.76` / `71.94` / `71.87` | 71,86 | 347,91 | 345,7 | 0 |
| P3 | P1 con Keep-Alive (`ab -k`) | `186.26` / `182.38` / `183.30` | 183,98 | 135,90 | 332,3 | 0 |
| P4 | Apache HTTPS (`https://web1.asir.lan/bench.html`) | `42.94` / `42.99` / `43.03` | 42,99 | 581,56 | 566,7 | 0 |
| P5 | `www.asir.lan` vía HAProxy HTTPS | `42.68` / `42.68` / `42.58` | 42,65 | 586,22 | 575,0 | 0 |
| P6 | Apache con Varnish delante (`:6081`, HTTP) | `72.07` / `72.27` / `72.18` | 72,17 | 346,39 | 342,0 | 0 |

En la comprobación de Varnish ([`config/varnish/default.vcl`](config/varnish/default.vcl)), `curl -sI http://192.168.10.25:6081/bench.html` devuelve `X-Cache: HIT`, `X-Cache-Hits: 1500`, `Age: 20` y `X-Varnish: 360724 32787`, lo que confirma que las 1500 peticiones de P6 salieron desde la RAM de Varnish sin llegar a Apache.

Conclusiones de las pruebas:

1. Estáticos (P1, P2 y P6): como el túnel tiene un RTT cercano a 110 ms y se lanza con `c=25` sin `-k`, el cuello de botella está en abrir la conexión TCP en cada petición (unos 330 ms). Por eso Apache (71,28 RPS), Nginx (71,86 RPS) y Varnish (72,17 RPS) dan valores muy parecidos cerca del límite de la red, aunque Nginx y Varnish tienen un `p95` más estable (345,7 ms y 342,0 ms frente a 415,3 ms en Apache).
2. Efecto de `keep-alive` (P3): reutilizar la conexión TCP ahorra el saludo de 3 pasos en cada petición y multiplica el rendimiento por 2,58 (183,98 RPS y 135,9 ms de latencia media).
3. Coste de TLS (P4 y P5): sin `-k`, cada petición hace también el handshake TLS por el túnel (unos 230 ms extra), bajando el rendimiento un 39,7 % (42,99 RPS en Apache y 42,65 RPS en HAProxy).
4. Limitaciones de `ab`: solo usa un hilo, habla HTTP/1.0, no descarga imágenes ni CSS/JS ni ejecuta JavaScript, y sin `-k` ni reanudación de sesión TLS penaliza mucho la latencia de red frente a un navegador actual con HTTP/2 o HTTP/3.

![T5 resumen ab y cabeceras Varnish](img/t5-04-ab-resumen-varnish.png)

![T5 gráfica comparativa ApacheBench P1-P6](img/t5-05-grafica-ab-comparativa.png)

## T6. Logs: estadísticas, GoAccess, incidencias y Fail2ban (criterio i)

### T6.1. Formatos de log con tiempos de respuesta
- Apache ([`config/apache/logformat-tiempos.conf`](config/apache/logformat-tiempos.conf)): añade `%D` (tiempo en microsegundos; `/lento.php` tarda `650564` us, unos 0,651 s).
- Nginx ([`config/nginx/logformat-tiempos.conf`](config/nginx/logformat-tiempos.conf)): guarda `rt=$request_time` y `urt=$upstream_response_time` en segundos (`/lento/` marca `rt=0.652 urt=0.652`).

![T6 logs con tiempos en Apache y Nginx](img/t6-01-logs-formato-tiempos.png)

### T6.2. Estadísticas de logs con awk, sort y uniq
Consultas sacadas de `/var/log/apache2/web-apache-access.log`:

- Top IPs: `192.168.10.50` (5691), `192.168.10.21` (3744), `192.168.10.20` (22), `10.99.0.50` (2).
- Códigos HTTP: `200` (9450), `404` (8), `403` (1).
- Top URLs: `/bench.html` (6388), `/salud` (2991), `/nodo` (29), `/` (29), `/noexiste` (6), `/lento.php` (6).
- Top 404: `/noexiste` (6), `/img/logo.png` (1), `/antiguo.html` (1).
- Peticiones > 0,5 s (`$NF > 500000`): 6 peticiones a `/lento.php` con tiempos entre 0,651 s y 0,653 s.

![T6 estadísticas awk sobre logs](img/t6-02-awk-estadisticas-logs.png)

### T6.3. Informe GoAccess protegido en https://intranet.asir.lan/stats/
Generado con `goaccess` leyendo `/var/log/nginx/access.log` e `intranet-tiempos.log`, y servido bajo autenticación Basic (`401` sin usuario y `200` con el usuario `ana`, 715 417 bytes).

![T6 acceso protegido a GoAccess](img/t6-03-goaccess-auth-test.png)

![T6 panel visual GoAccess en navegador](img/t6-04-goaccess-dashboard.png)

### T6.4. Resolución de las 6 incidencias controladas

| Caso | Síntoma (`curl` / `openssl`) | Línea exacta de log / error | Causa | Corrección y comprobación |
| :--- | :--- | :--- | :--- | :--- |
| 1. 403 permisos | `https://web2.asir.lan/` -> `403` | `[core:error] (13)Permission denied: AH00132: file permissions deny server access: /var/www/web2/index.html` | El fichero era de `root:root` con modo `0600` y `www-data` no podía leerlo. | `chown www-data: ... && chmod 644 ...` -> `200 OK`. |
| 2. `alias` Nginx | `/docs/manual.txt` -> `404` | `open() "/srv/documentacionmanual.txt" failed (2: No such file or directory)` | Faltaba la barra `/` al final en `alias /srv/documentacion;` y Nginx pegaba el nombre al directorio. | Poner `alias /srv/documentacion/;` y `reload` -> `200 OK`. |
| 3. 502 Bad Gateway | `/caido/` -> `502` | `connect() failed (111: Connection refused) while connecting to upstream, upstream: "http://192.168.10.20:8081/"` | El puerto `8081` del upstream no tenía ningún servicio escuchando. | Apuntar `proxy_pass` al puerto `:80` y cabecera `Host` -> `200 OK`. |
| 4. 504 Timeout | `/lento504/` -> `504` (1,34s) | `upstream timed out (110: Connection timed out) while reading response header` (`rt=1.001 urt=1.001`) | El backend tarda 3 s y supera `proxy_read_timeout 1s`. | Subir `proxy_read_timeout 10s;` -> `200 OK` (3,34s). |
| 5. Escaneo rutas | `/.env`, `/wp-login.php`, `/phpmyadmin/`, `/.git/config` -> `404` | `10.99.0.50 /.env 404`, `10.99.0.50 /wp-login.php 404`, etc. | Sondeo automático de rutas típicas desde la IP externa `10.99.0.50`. | Bloqueo automático con regla Fail2ban (T6.5). |
| 6. Cadena CA incompleta | `openssl s_client :8443` -> `Verify return code: 21` | `verify error:num=20:unable to get local issuer certificate` / `num=21` | `SSLCertificateFile` solo mandaba el certificado del servidor firmado por `ASIR Issuing CA`, sin el intermedio. | Usar `cadena.asir.lan.fullchain.crt` (servidor + intermedia) -> `Verify return code: 0 (ok)`. |

![T6 incidencias casos 1 a 3](img/t6-05-incidencias-1-a-3.png)

![T6 incidencias casos 4 a 6](img/t6-06-incidencias-4-a-6.png)

### T6.5. Protección automatizada contra escaneos con Fail2ban (web-scan-asir)
- Filtro [`config/fail2ban/filter.d-web-scan-asir.conf`](config/fail2ban/filter.d-web-scan-asir.conf) y jaula [`config/fail2ban/jail.d-web-scan-asir.conf`](config/fail2ban/jail.d-web-scan-asir.conf) (`maxretry = 3`, `findtime = 120`, `bantime = 600`, `banaction = nftables-multiport`, `ignoreip = 127.0.0.1/8 192.168.10.50`).
- Prueba real: `fail2ban-regex` encuentra 12 coincidencias. Tras lanzar 4 peticiones a rutas prohibidas con `--interface 10.99.0.50`, `fail2ban-client status web-scan-asir` muestra `Currently banned: 1` (`10.99.0.50`) y `curl --interface 10.99.0.50` ya no conecta (`HTTP=000`), mientras `192.168.10.50` sigue entrando (`200 OK`). Al terminar se libera la IP con `unbanip`.

![T6 Fail2ban detección y bloqueo de escaneo](img/t6-07-fail2ban-escaneo-bloqueo.png)

## T7. Documento de servicio de la plataforma web asir.lan (criterio j)

### 7.1. Objetivo y alcance
Dar servicio web corporativo e intranet al dominio `asir.lan` separando roles entre servidores: Apache (`web1`, `web2`, panel interno `:8080`), Nginx (`intranet.asir.lan`, proxy inverso y panel GoAccess), balanceador HAProxy + caché Varnish (`www.asir.lan`) y PKI interna (`ASIR Root CA`). Quedan fuera del alcance los puertos de servicio por defecto expuestos antes en las IPs públicas de AWS.

### 7.2. Arquitectura del servicio
![T7 arquitectura de la plataforma web asir.lan](img/t7-01-arquitectura-asir-lan.png)

### 7.3. Versiones exactas de software (Debian 13 trixie)
- Sistema operativo: Debian GNU/Linux 13 (`trixie`), kernel 6.12 (amd64).
- Servidores web y proxy: `apache2` `2.4.71-1~deb13u1` (MPM `event`), `nginx` `1.26.3-3+deb13u11`, `haproxy` `3.0.11-1+deb13u5`, `varnish` `7.7.0`.
- PHP y herramientas: `php8.4-fpm` `8.4.28-1~deb13u1`, `openssl` `3.5.7`, `goaccess` `1:1.9.3-1+deb13u1`, `fail2ban`, `testssl.sh` `3.2.1+dfsg-1`, `apache2-utils` (`ab 2.3`, `htpasswd`).

### 7.4. Instalación reproducible paso a paso

Paso 1. Red e interfaces (`192.168.10.0/24`): crear la interfaz `asir-lan0` (`type dummy`) en M1 (`.20`, `.30`) y M2 (`.21`, `.25`), levantar el túnel L3 entre ambos servidores y añadir los nombres `asir.lan` en `/etc/hosts` (o en el DNS del RA2).

Paso 2. Paquetes en `web-apache` (M1):

```bash
sudo apt-get update && sudo apt-get install -y apache2 php-fpm libapache2-mod-fcgid fail2ban testssl.sh curl
sudo a2enmod ssl rewrite headers userdir status remoteip auth_digest proxy_fcgi setenvif
sudo a2enconf php8.4-fpm && sudo a2dismod -f autoindex
```

Paso 3. Paquetes en `web-nginx` / `lb` (M2):

```bash
sudo apt-get update && sudo apt-get install -y nginx php-fpm haproxy varnish apache2-utils goaccess curl
```

Paso 4. PKI y certificados: crear `ca.key` (`chmod 600`) y `ca.crt` en `ca` (`/etc/pki/asir-ca`); generar clave privada y `.csr` en cada servidor sin mover las claves privadas; firmar en `ca` con SAN + `serverAuth` a 397 días y copiar los `.crt` a `/etc/ssl/asir/` (y el `.pem` unido en `/etc/haproxy/certs/www.asir.lan.pem`).

Paso 5. Despliegue de configuraciones: copiar los ficheros de [`config/apache/`](config/apache/), [`config/nginx/`](config/nginx/), [`config/haproxy/`](config/haproxy/), [`config/varnish/`](config/varnish/), [`config/fail2ban/`](config/fail2ban/) y [`config/scripts/`](config/scripts/), comprobar sintaxis con `apache2ctl -t`, `nginx -t` y `haproxy -c -f /etc/haproxy/haproxy.cfg` y arrancar con `systemctl enable --now`.

### 7.5. Decisiones de configuración justificadas
- Apache MPM `event` + PHP-FPM: separa las conexiones `keep-alive` de los procesos PHP, consumiendo menos memoria que `mod_php` con `prefork`.
- Nginx `default_server 444` y Apache `000-neutra`: evita mostrar los sitios principales cuando llegan peticiones directas por IP o con `Host` inventado.
- `RemoteIPInternalProxy` en lugar de `RemoteIPTrustedProxy`: obligatorio en redes privadas `192.168.10.0/24` para que Apache acepte `X-Forwarded-For` de Nginx y HAProxy y guarde la IP real del cliente.
- Varnish + HAProxy en puertos distintos (`:6081` y `:443`): permite hacer terminación TLS y balanceo en HAProxy y cachear contenido HTTP en RAM con Varnish.

### 7.6. Seguridad y gestión de secretos
- Sin secretos en Git: no se suben claves privadas (`.key`, `.pem`), ni `.htpasswd`/`.htdigest`, ni contraseñas reales de HAProxy (reemplazadas por `<REDACTED_STATS_PASSWORD>` y plantillas `.example`).
- Permisos y endurecimiento: claves privadas en `root:root` con `0600`; raíces web `0755`/`0644`; solo TLS 1.2/1.3 AEAD, HSTS y cabeceras `nosniff`/`SAMEORIGIN`; jaula `fail2ban` activa frente a escaneos 403/404.

### 7.7. Protocolo de pruebas de verificación
Mediante [`check_web.sh`](config/scripts/check_web.sh) y `check-web.timer` cada 5 minutos se comprueba:

- Que `web-apache`, `web-nginx`, `web1`, `intranet` y `www.asir.lan` devuelven `200`.
- Con `openssl s_client`: `-tls1_1` rechazado, `-tls1_3` y SNI correctos, `Verify return code: 0`.
- En `www.asir.lan/nodo`: reparto round-robin entre backends y failover automático al parar un nodo.

### 7.8. Operación y mantenimiento
- Renovación de certificados (validez máxima 397 días, renovar alrededor del día 300): volver a firmar el `.csr` desde `ca`, regenerar el `.pem` de HAProxy y hacer `systemctl reload apache2 nginx haproxy`. Revisar fecha con `openssl x509 -enddate -noout`.
- Rotación de logs: configurada en `/etc/logrotate.d/apache2` y `/etc/logrotate.d/nginx`, añadiendo regla para `/var/log/check_web.log` (`weekly`, `rotate 8`, `compress`, `missingok`). Actualizar el informe HTML de GoAccess antes de rotar si se quiere conservar estadísticas acumuladas.
- Copias de seguridad: guardar copia de `/etc/pki/asir-ca/` (con la clave privada cifrada fuera del servidor), `/etc/apache2/`, `/etc/nginx/`, `/etc/haproxy/`, `/etc/varnish/`, `/etc/fail2ban/`, `/var/www/` y `/srv/documentacion/`.

### 7.9. Guía rápida de resolución de incidencias
- 403 Forbidden: revisar dueño y permisos del archivo y directorios (`namei -l <ruta>`) o reglas `Require ip` / `allow` y `deny`.
- 404 en `alias` de Nginx: comprobar que `location /ruta/` y `alias /dir/destino/;` llevan la `/` final igual en ambos.
- 502 Bad Gateway: ver si el servicio backend está levantado y escuchando en el puerto esperado (`ss -tlnp`, `systemctl status apache2/php8.4-fpm`) y reglas de firewall (`nft list ruleset`).
- 504 Gateway Timeout: mirar `rt`/`urt` en `intranet-tiempos.log` y `%D` en Apache; ajustar `proxy_read_timeout` o revisar por qué tarda el script.
- Aviso de certificado / `verify error 21`: comprobar que `SSLCertificateFile` incluye el certificado intermedio (`.fullchain`) y que la CA raíz está instalada en el cliente.
- IP bloqueada por error: mirar `sudo fail2ban-client status web-scan-asir` y desbloquear con `unbanip <IP>`.

### 7.10. Recomendaciones para usuarios y administradores
- Usuarios: entrar siempre por los nombres FQDN (`https://web1.asir.lan/`, `https://intranet.asir.lan/`, `https://www.asir.lan/`), instalar una vez [`asir-root-ca.crt`](config/ca/asir-root-ca.crt) en el sistema/navegador y no aceptar excepciones de certificado ni usar contraseñas débiles en `/privado/` o `/admin/`.
- Administradores: pasar siempre `apache2ctl -t`, `nginx -t` o `haproxy -c -f ...` antes de recargar; mantener `ServerTokens Prod`, `server_tokens off` y `AllowOverride None` cuando no haga falta `.htaccess`; revisar `/var/log/check_web.log`, `/var/log/fail2ban.log` y GoAccess; no subir claves privadas ni contraseñas al repositorio.

### 7.11. Prueba de reproducibilidad en limpio (anotaciones y correcciones)
Al repetir la instalación desde cero aparecieron cuatro problemas reales que se dejaron corregidos:

1. Arranque de `nginx` y `haproxy` antes de crear `asir-lan0`: al reiniciar, si el servicio intenta hacer `bind()` a `192.168.10.x` antes de que exista la interfaz `dummy`, falla el arranque. Solución: crear la interfaz de forma persistente o habilitar `net.ipv4.ip_nonlocal_bind=1` en `sysctl.d`.
2. `mod_remoteip` ignorando IPs privadas: con `RemoteIPTrustedProxy`, Apache descartaba `X-Forwarded-For` enviado por Nginx (`192.168.10.21`) por ser una IP RFC 1918. Solución: cambiar a `RemoteIPInternalProxy` en [`remoteip.conf`](config/apache/remoteip.conf).
3. Filtro `fail2ban` con 0 coincidencias: `fail2ban` extrae la fecha de `[30/Nov/2026:...]` dejando `[]` vacíos y rompía la expresión `\[[^\]]+\]`. Solución: usar `(?:\s+\[[^\]]*\])?` en [`filter.d-web-scan-asir.conf`](config/fail2ban/filter.d-web-scan-asir.conf), detectando las 12 líneas y bloqueando `10.99.0.50`.
4. Herencia de `add_header` y barra final en `alias` de Nginx: definir un `add_header` en un sub-`location` pisa los del bloque `server`, y olvidar la `/` final en `alias /srv/documentacion;` genera un 404. Ambos avisos quedan anotados en T2.10 y T6.4.

## Anexo - Ficheros de configuración completos

### Apache (`web-apache`, `192.168.10.20`)

#### `/etc/apache2/ports.conf` ([`config/apache/ports.conf`](config/apache/ports.conf))
```apache
# If you just change the port or add more ports here, you will likely also
# have to change the VirtualHost statement in
# /etc/apache2/sites-enabled/000-default.conf

Listen 80

<IfModule ssl_module>
	Listen 443
</IfModule>

<IfModule mod_gnutls.c>
	Listen 443
</IfModule>
Listen 192.168.10.20:8080
Listen 192.168.10.20:8443
```

#### `/etc/apache2/conf-available/security.conf` ([`config/apache/security.conf`](config/apache/security.conf))
```apache
ServerTokens Prod
ServerSignature Off
TraceEnable Off
```

#### `/etc/apache2/conf-available/headers-ra3.conf` ([`config/apache/headers-ra3.conf`](config/apache/headers-ra3.conf))
```apache
Header always set X-Content-Type-Options "nosniff"
Header always set X-Frame-Options "SAMEORIGIN"
```

#### `/etc/apache2/conf-available/ssl-hardening-ra3.conf` ([`config/apache/ssl-hardening-ra3.conf`](config/apache/ssl-hardening-ra3.conf))
```apache
<IfModule mod_ssl.c>
    SSLProtocol -all +TLSv1.2 +TLSv1.3
    SSLCipherSuite ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305
    SSLHonorCipherOrder off
    SSLSessionTickets off
</IfModule>
```

#### `/etc/apache2/conf-available/remoteip.conf` ([`config/apache/remoteip.conf`](config/apache/remoteip.conf))
```apache
<IfModule mod_remoteip.c>
    RemoteIPHeader X-Forwarded-For
    RemoteIPInternalProxy 172.31.27.180 192.168.10.21 192.168.10.25
</IfModule>
```

#### `/etc/apache2/conf-available/logformat-tiempos.conf` ([`config/apache/logformat-tiempos.conf`](config/apache/logformat-tiempos.conf))
```apache
LogFormat "%a %l %u %t \"%r\" %>s %O \"%{Referer}i\" \"%{User-Agent}i\" %D" tiempos
```

#### `/etc/apache2/sites-available/000-neutra.conf` ([`config/apache/000-neutra.conf`](config/apache/000-neutra.conf))
```apache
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
```

#### `/etc/apache2/sites-available/010-web-apache.conf` ([`config/apache/010-web-apache.conf`](config/apache/010-web-apache.conf))
```apache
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
```

#### `/etc/apache2/sites-available/011-web1.conf` ([`config/apache/011-web1.conf`](config/apache/011-web1.conf))
```apache
<VirtualHost 192.168.10.20:80>
    ServerName web1.asir.lan
    Redirect permanent / https://web1.asir.lan/
    ErrorLog ${APACHE_LOG_DIR}/web1-error.log
    CustomLog ${APACHE_LOG_DIR}/web1-access.log combined
</VirtualHost>
```

#### `/etc/apache2/sites-available/011-web1-ssl.conf` ([`config/apache/011-web1-ssl.conf`](config/apache/011-web1-ssl.conf))
```apache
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
```

#### `/etc/apache2/sites-available/012-web2.conf` ([`config/apache/012-web2.conf`](config/apache/012-web2.conf))
```apache
<VirtualHost 192.168.10.20:80>
    ServerName web2.asir.lan
    Redirect permanent / https://web2.asir.lan/
    ErrorLog ${APACHE_LOG_DIR}/web2-error.log
    CustomLog ${APACHE_LOG_DIR}/web2-access.log combined
</VirtualHost>
```

#### `/etc/apache2/sites-available/012-web2-ssl.conf` ([`config/apache/012-web2-ssl.conf`](config/apache/012-web2-ssl.conf))
```apache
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
```

#### `/etc/apache2/sites-available/013-panel-8080.conf` ([`config/apache/013-panel-8080.conf`](config/apache/013-panel-8080.conf))
```apache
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
```

#### `/etc/apache2/sites-available/020-cadena.conf` ([`config/apache/020-cadena.conf`](config/apache/020-cadena.conf))
```apache
<VirtualHost 192.168.10.20:8443>
    ServerName cadena.asir.lan
    DocumentRoot /var/www/neutra
    SSLEngine on
    SSLCertificateFile /etc/ssl/asir/cadena.asir.lan.fullchain.crt
    SSLCertificateKeyFile /etc/ssl/asir/cadena.asir.lan.key
</VirtualHost>
```

#### `/var/www/web1/proyectos/.htaccess` ([`config/apache/proyectos.htaccess`](config/apache/proyectos.htaccess))
```apache
AuthType Basic
AuthName "Proyectos"
AuthUserFile /etc/apache2/.htpasswd
Require valid-user
```

#### `/etc/apache2/grupos (plantilla sin hashes)` ([`config/apache/grupos.example`](config/apache/grupos.example))
```text
profes: ana
```

### Nginx (`web-nginx`, `192.168.10.21`)

#### `/etc/nginx/conf.d/logformat-tiempos.conf` ([`config/nginx/logformat-tiempos.conf`](config/nginx/logformat-tiempos.conf))
```nginx
log_format tiempos '$remote_addr - $remote_user [$time_local] "$request" $status $body_bytes_sent '
                   '"$http_referer" "$http_user_agent" rt=$request_time urt=$upstream_response_time';
```

#### `/etc/nginx/sites-available/00-web-nginx.conf` ([`config/nginx/00-web-nginx.conf`](config/nginx/00-web-nginx.conf))
```nginx
server {
    listen 192.168.10.21:80;
    server_name web-nginx.asir.lan www.asir.lan;
    root /var/www/nginx-default;
    index index.html;

    location = /nginx_status {
        stub_status;
        allow 127.0.0.1;
        allow 192.168.10.0/24;
        deny all;
    }
}
```

#### `/etc/nginx/sites-available/01-default-444.conf` ([`config/nginx/01-default-444.conf`](config/nginx/01-default-444.conf))
```nginx
server {
    listen 192.168.10.21:80 default_server;
    server_name _;
    return 444;
}
```

#### `/etc/nginx/sites-available/10-intranet.conf` ([`config/nginx/10-intranet.conf`](config/nginx/10-intranet.conf))
```nginx
server {
    listen 192.168.10.21:80;
    server_name intranet.asir.lan;
    return 301 https://$host$request_uri;
}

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

    location /docs/ {
        alias /srv/documentacion/;
        autoindex off;
    }

    location = /viejo {
        return 301 /nuevo;
    }

    location /admin/ {
        satisfy all;
        allow 192.168.10.0/24;
        deny all;
        auth_basic "Administracion Intranet";
        auth_basic_user_file /etc/nginx/.htpasswd;
    }

    location /stats/ {
        auth_basic "Estadisticas GoAccess";
        auth_basic_user_file /etc/nginx/.htpasswd;
    }

    location /lento/ {
        proxy_pass http://192.168.10.20/lento.php;
        proxy_set_header Host web-apache.asir.lan;
        proxy_read_timeout 10s;
    }



    location /legado/ {
        proxy_pass http://192.168.10.20/legado/;
        proxy_set_header Host web-apache.asir.lan;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        rewrite ^/articulo/([0-9]+)$ /articulo.php?id=$1 last;
        try_files $uri $uri/ =404;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
    }
}
```

### PKI / CA Interna (`ca`, `192.168.10.30`)

#### `/etc/pki/asir-ca/csr/*.ext` ([`config/ca/extensions.ext.txt`](config/ca/extensions.ext.txt))
```ini
=== cadena.ext ===
basicConstraints=CA:FALSE
extendedKeyUsage=serverAuth
subjectAltName=DNS:cadena.asir.lan
=== inter.ext ===
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
=== intranet.asir.lan.ext ===
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:intranet.asir.lan
=== web1.asir.lan.ext ===
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:web1.asir.lan
=== web2.asir.lan.ext ===
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:web2.asir.lan
=== www.asir.lan.ext ===
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:www.asir.lan
```

### HAProxy y Varnish (`lb`, `192.168.10.25`)

#### `/etc/haproxy/haproxy.cfg` ([`config/haproxy/haproxy.cfg`](config/haproxy/haproxy.cfg))
```haproxy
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
    stats auth admin:<REDACTED_STATS_PASSWORD>
```

#### `/etc/varnish/default.vcl` ([`config/varnish/default.vcl`](config/varnish/default.vcl))
```vcl
vcl 4.1;

backend apache_m1 {
    .host = "172.31.16.51";
    .port = "80";
    .connect_timeout = 3s;
    .first_byte_timeout = 10s;
    .between_bytes_timeout = 5s;
    .probe = {
        .url = "/";
        .interval = 5s;
        .timeout = 2s;
        .window = 5;
        .threshold = 3;
    }
}

backend apache_asir {
    .host = "192.168.10.20";
    .port = "80";
    .connect_timeout = 3s;
    .first_byte_timeout = 10s;
    .between_bytes_timeout = 5s;
    .probe = {
        .request = "GET /salud HTTP/1.1" "Host: web-apache.asir.lan" "Connection: close";
        .interval = 5s;
        .timeout = 2s;
        .window = 5;
        .threshold = 3;
    }
}

acl purge_acl {
    "localhost";
    "127.0.0.1";
    "172.31.16.51";
    "192.168.10.50";
}

sub vcl_recv {
    if (local.ip == "192.168.10.25") {
        set req.backend_hint = apache_asir;
        set req.http.Host = "web-apache.asir.lan";
    } else {
        set req.backend_hint = apache_m1;
    }

    if (req.method == "PURGE") {
        if (!client.ip ~ purge_acl) {
            return (synth(405, "Method Not Allowed"));
        }
        return (purge);
    }

    if (req.http.Host ~ "^davidservicios\.ddns\.net(:[0-9]+)?$") {
        set req.http.Host = "172.31.16.51";
    }
}

sub vcl_backend_response {
    if (beresp.ttl <= 0s && beresp.http.Cache-Control !~ "no-cache|no-store|private") {
        set beresp.ttl = 120s;
    }
    set beresp.grace = 30s;
}

sub vcl_deliver {
    if (obj.hits > 0) {
        set resp.http.X-Cache = "HIT";
    } else {
        set resp.http.X-Cache = "MISS";
    }
    set resp.http.X-Cache-Hits = obj.hits;
}
```

#### `/etc/systemd/system/varnish.service.d/override.conf` ([`config/varnish/override.conf`](config/varnish/override.conf))
```ini
[Service]
ExecStart=
ExecStart=/usr/sbin/varnishd           -F           -a 172.31.27.180:80           -a 127.0.0.1:6081           -a 192.168.10.25:6081           -T localhost:6082           -f /etc/varnish/default.vcl           -S /etc/varnish/secret           -p feature=+http2           -s malloc,128m
```

### Monitorización y Fail2ban

#### `/usr/local/bin/check_web.sh` ([`config/scripts/check_web.sh`](config/scripts/check_web.sh))
```bash
#!/bin/bash
# check_web.sh - comprueba codigo HTTP y time_total de una lista de URLs
# Sale con codigo 1 si alguna URL no devuelve 2xx/3xx.
URLS=("$@")
[ ${#URLS[@]} -eq 0 ] && URLS=(
  "http://web-apache.asir.lan/salud"
  "http://web-nginx.asir.lan/salud"
  "https://web1.asir.lan/"
  "https://intranet.asir.lan/"
  "https://www.asir.lan/salud"
)
fallos=0
for u in "${URLS[@]}"; do
  r=$(curl -s -o /dev/null --max-time 5 --cacert /etc/ssl/asir/ca.crt -w '%{http_code} %{time_total}' "$u")
  code=${r%% *}; t=${r##* }
  if [[ "$code" =~ ^[23] ]]; then estado=OK; else estado=FALLO; fallos=$((fallos+1)); fi
  printf '%s %-34s %s %ss %s\n' "$(date '+%F %T')" "$u" "$code" "$t" "$estado"
done
exit $(( fallos > 0 ? 1 : 0 ))
```

#### `/etc/systemd/system/check-web.service` ([`config/scripts/check-web.service`](config/scripts/check-web.service))
```ini
[Unit]
Description=Comprobacion de URLs web asir.lan (check_web.sh)

[Service]
Type=oneshot
ExecStart=/bin/sh -c '/usr/local/bin/check_web.sh >> /var/log/check_web.log 2>&1'
```

#### `/etc/systemd/system/check-web.timer` ([`config/scripts/check-web.timer`](config/scripts/check-web.timer))
```ini
[Unit]
Description=Ejecuta check_web.sh cada 5 minutos

[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
Unit=check-web.service

[Install]
WantedBy=timers.target
```

#### `/etc/fail2ban/filter.d/web-scan-asir.conf` ([`config/fail2ban/filter.d-web-scan-asir.conf`](config/fail2ban/filter.d-web-scan-asir.conf))
```ini
# Detecta escaneos de rutas sensibles en logs de Apache (formato combined / tiempos)
[Definition]
failregex = ^<HOST> \S+ \S+(?:\s+\[[^\]]*\])?\s+"(?:GET|POST|HEAD) /(?:\.env|wp-login\.php|phpmyadmin|\.git|xmlrpc\.php|wp-admin)[^"]*" (?:403|404)
ignoreregex =
```

#### `/etc/fail2ban/jail.d/web-scan-asir.conf` ([`config/fail2ban/jail.d-web-scan-asir.conf`](config/fail2ban/jail.d-web-scan-asir.conf))
```ini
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
