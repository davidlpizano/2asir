# Tarea RA3 — Despliegue de Servidores Web (`asir.lan`)

Repositorio técnico con la documentación práctica, evidencias en captura (`img/`) y scripts depurados de aprovisionamiento (`scripts/`) para la arquitectura web de **RA3 (Servicios de Red e Internet — 2.º CFGS ASIR)** sobre dos instancias **Debian 13 (`trixie`)** en AWS conectadas mediante túnel L3 sobre SSH.

---

## 1. Arquitectura de red y nodos

![Arquitectura de red asir.lan](img/t7-01-arquitectura-asir-lan.png)

| Nodo | Rol principal | IPs de laboratorio (`asir-lan0`) | Servicios clave |
| :--- | :--- | :--- | :--- |
| **`M1` (`web-apache`)** | Servidor Apache + PKI interna + Caché | `192.168.10.20`, `192.168.10.30` | Apache `2.4.71` (MPM `event`), PHP-FPM `8.4`, Varnish `7.7.0` (`:6081`), `ca.asir.lan`, `fail2ban`, `check-web.timer` |
| **`M2` (`web-nginx`)** | Servidor Nginx + Balanceador HAProxy | `192.168.10.21`, `192.168.10.25` | Nginx `1.26.3`, PHP-FPM `8.4`, GoAccess `1.9.3` (`/stats/`), HAProxy `3.0.11` (`:80/:443/:8404`), `asir-tun.service` |
| **`cliente`** | Equipo de pruebas local | `192.168.10.50` | `curl`, Firefox/Chrome, Wireshark |

### Cómo se comunican `M1` y `M2`
1. Ambas máquinas crean la interfaz `dummy` **`asir-lan0`** mediante `systemd-networkd` (`/etc/systemd/network/10-asir-lan0.*`).
2. `M2` mantiene un túnel **SSH L3 (`tun1`, `-w 1:1`)** persistente contra la IP privada VPC de `M1` (`asir-tun.service` -> `/usr/local/sbin/asir-tun-m2.sh`), asignando `169.254.10.1/30` en `M1` y `169.254.10.2/30` en `M2` con ruta `192.168.10.0/24 dev tun1`.

---

## 2. Estructura del repositorio

```text
Tarea RA3/
├── README.md
├── .gitignore
├── img/
│   ├── t1-01-curl-http.png
│   ├── t1-02-wireshark-http.png
│   ├── t2-01-instalacion-endurecimiento.png
│   ├── t2-02-vhosts-locations.png
│   ├── t2-03-modulos-urls-headers.png
│   ├── t3-01-control-acceso.png
│   ├── t3-02-wireshark-basic.png
│   ├── t4-01-pki-tls-testssl.png
│   ├── t4-02-navegador-https.png
│   ├── t4-03-wireshark-https-sni.png
│   ├── t5-01-proxy-haproxy.png
│   ├── t5-02-monitores-checkweb.png
│   ├── t6-01-logs-awk.png
│   ├── t6-02-goaccess.png
│   ├── t6-03-incidencias-fail2ban.png
│   └── t7-01-arquitectura-asir-lan.png
├── docs/
│   ├── 01-red-tunel-y-pki.md
│   ├── 02-m1-apache-varnish-seguridad.md
│   ├── 03-m2-nginx-haproxy-goaccess.md
│   └── 04-pruebas-y-verificacion.md
└── scripts/
    ├── setup-m1-web-apache.sh
    └── setup-m2-web-nginx.sh
```

### Índice de documentación manual paso a paso (`docs/`)
- [01 · Red de laboratorio, túnel L3 y PKI interna (`M1` y `M2`)](docs/01-red-tunel-y-pki.md)
- [02 · Despliegue manual en `M1` (`web-apache`, Varnish, Fail2ban y `check-web`)](docs/02-m1-apache-varnish-seguridad.md)
- [03 · Despliegue manual en `M2` (`web-nginx`, GoAccess y HAProxy)](docs/03-m2-nginx-haproxy-goaccess.md)
- [04 · Pruebas y verificación desde `cliente` (`T1`–`T6`)](docs/04-pruebas-y-verificacion.md)

---

## 3. Despliegue automatizado con `scripts/`

Los dos scripts están depurados (`set -euo pipefail`, validados con `bash -n`) y crean **únicamente lo estrictamente necesario** para que cada nodo funcione.

### Paso 1 — Ejecutar en `M1` (`web-apache`)
```bash
sudo BASIC_PASS='Asir2026!' bash scripts/setup-m1-web-apache.sh
```
Qué configura:
- Interfaz persistente `asir-lan0` (`192.168.10.20` y `192.168.10.30`), `ip_nonlocal_bind=1` y `PermitTunnel yes` en `sshd`.
- PKI interna (`ASIR Root CA` + `ASIR Issuing CA`) y certificados SAN en `/etc/ssl/asir/`.
- Apache (`MPM event`, `PHP-FPM 8.4`, `remoteip`, `hardening`, VirtualHosts `000-neutra`, `010-web-apache`, `011-web1-ssl`, `012-web2-ssl` y `020-panel`).
- Varnish `7.7.0` en `192.168.10.20:6081` con cabecera `X-Cache: HIT/MISS`.
- `fail2ban` (`web-scan-asir` con `nftables-multiport`) y `check-web.timer`.

### Paso 2 — Copiar clave de túnel y certificados a `M2`
Antes de ejecutar el script de `M2`, copia desde `M1` los certificados de `/etc/ssl/asir/` y autoriza `/root/.ssh/id_tunnel` de `M2` en `/root/.ssh/authorized_keys` de `M1`.

### Paso 3 — Ejecutar en `M2` (`web-nginx` + `haproxy`)
```bash
sudo M1_VPC_IP=172.31.16.51 BASIC_PASS='Asir2026!' bash scripts/setup-m2-web-nginx.sh
```
Qué configura:
- Interfaz persistente `asir-lan0` (`192.168.10.21` y `192.168.10.25`) y servicio `asir-tun.service` hacia `M1`.
- Nginx `1.26.3` (`000-default-drop` con `return 444`, `intranet.asir.lan` TLS 1.2/1.3, proxy `/legado/` y `/lento/`, PHP-FPM `8.4` y `/stats/` con GoAccess + Basic Auth).
- HAProxy `3.0.11` en `192.168.10.25` (`:80` -> `:443`, `roundrobin`, `cookie SRV`, `http-check GET /salud` entre `192.168.10.20:80` y `192.168.10.21:80`, y panel `:8404/stats`).

---

## 4. Guía práctica y evidencias (`img/`)

### T1 · Protocolo HTTP y análisis de cabeceras
Verificación de códigos de estado (`200`, `301`, `404`), métodos y cabeceras HTTP en texto claro con `curl` y Wireshark.

| `curl` sobre HTTP | Captura Wireshark HTTP |
| :---: | :---: |
| ![curl HTTP](img/t1-01-curl-http.png) | ![Wireshark HTTP](img/t1-02-wireshark-http.png) |

### T2 · Endurecimiento y VirtualHosts en Apache y Nginx
Instalación limpia, ocultación de versiones (`ServerTokens Prod`, `server_tokens off`), MPM `event`, PHP-FPM y separación por VirtualHosts / `location`.

| Endurecimiento inicial | VirtualHosts y `location` | Módulos y cabeceras |
| :---: | :---: | :---: |
| ![Endurecimiento](img/t2-01-instalacion-endurecimiento.png) | ![VHosts](img/t2-02-vhosts-locations.png) | ![Módulos](img/t2-03-modulos-urls-headers.png) |

### T3 · Control de acceso y autenticación
Restricción por IP en el panel `:8080`, autenticación `Basic` sobre HTTPS y comprobación de que las credenciales no viajan en claro dentro del túnel cifrado.

| Control de acceso | Wireshark Auth |
| :---: | :---: |
| ![Control acceso](img/t3-01-control-acceso.png) | ![Wireshark Basic](img/t3-02-wireshark-basic.png) |

### T4 · PKI interna (`ca.asir.lan`) y HTTPS
Emisión de certificados con SAN desde `ASIR Issuing CA`, validación TLS 1.2/1.3 con `testssl`, candado verde en navegador y verificación de SNI en Wireshark.

| Validación TLS | Navegador HTTPS | Wireshark SNI |
| :---: | :---: | :---: |
| ![PKI testssl](img/t4-01-pki-tls-testssl.png) | ![Navegador HTTPS](img/t4-02-navegador-https.png) | ![Wireshark SNI](img/t4-03-wireshark-https-sni.png) |

### T5 · Proxy inverso, balanceo HAProxy y caché Varnish
Balanceo *round-robin* en `www.asir.lan` (`192.168.10.25`) entre `apache1` (`.20`) y `nginx1` (`.21`), caché Varnish (`:6081`) y chequeos automáticos `check-web.timer`.

| Proxy y HAProxy | Monitores y `check-web` |
| :---: | :---: |
| ![HAProxy](img/t5-01-proxy-haproxy.png) | ![check-web](img/t5-02-monitores-checkweb.png) |

### T6 · Logs, GoAccess y Fail2ban
Análisis de logs con `awk` e IP real propagada mediante `mod_remoteip`, panel GoAccess en `/stats/` y bloqueo automático de escaneos con `fail2ban` + `nftables`.

| Análisis `awk` | Panel GoAccess | Bloqueo Fail2ban |
| :---: | :---: | :---: |
| ![Logs awk](img/t6-01-logs-awk.png) | ![GoAccess](img/t6-02-goaccess.png) | ![Fail2ban](img/t6-03-incidencias-fail2ban.png) |
