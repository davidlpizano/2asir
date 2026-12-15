# 5. Ejercicios de evaluación y referencia rápida

## 5.1. Preguntas teóricas resueltas

### 1. ¿Cuál es la diferencia principal entre una interfaz TUN y una interfaz TAP?

- **TUN** (*network tunnel*) opera en **capa 3 (Red / IP)**: transporta
  únicamente paquetes IP, tiene menor sobrecarga, no propaga tráfico *broadcast*
  y es el modo estándar para VPNs de acceso remoto e Internet.
- **TAP** (*network tap*) opera en **capa 2 (Enlace / Ethernet)**: emula una
  tarjeta de red Ethernet completa transportando tramas completas (ARP,
  *broadcast*, protocolos no IP). Solo se usa cuando se necesita puenteo
  (*bridging*) de capa 2.

### 2. ¿Por qué OpenVPN crea dos rutas (`0.0.0.0/1` y `128.0.0.0/1`) en lugar de modificar directamente la ruta `default`?

Mediante `redirect-gateway def1`, OpenVPN evita borrar la ruta por defecto
original (`0.0.0.0/0`). Como `/1` es un prefijo más específico que `/0`
(*Longest Prefix Match*), las dos rutas `0.0.0.0/1` (rango `0.0.0.0`–`127.255.255.255`)
y `128.0.0.0/1` (rango `128.0.0.0`–`255.255.255.255`) cubren el 100 % del
espacio IPv4 con mayor prioridad que `default`. Si OpenVPN cae o se cierra, al
retirarse esas dos rutas el equipo recupera su ruta original sin quedarse sin
red.

### 3. ¿Por qué la IP del servidor VPN (`5.196.64.231`) tiene una ruta específica hacia la red local?

Si todo el tráfico (incluido el dirigido al servidor OpenVPN) se encaminara por
`tun3`, los paquetes cifrados volverían a entrar en el propio túnel en un
**bucle infinito** y la conexión moriría al instante. La ruta de excepción
`5.196.64.231 via 172.26.0.1 dev eno1` fuerza a que el transporte encapsulado
salga directamente por la interfaz física hacia Internet.

### 4. ¿Qué ventajas y desventajas tiene TCP sobre UDP para VPN?

- **Ventajas de TCP**: atraviesa con facilidad cortafuegos restrictivos y
  proxies (especialmente en puertos `80` y `443`), garantizando entrega ordenada.
- **Desventajas de TCP**: sufre el problema de **TCP-over-TCP** (cuando hay
  pérdida de paquetes, tanto el TCP interno como el externo retransmiten y
  reducen su ventana de congestión), generando mayor latencia y menor
  rendimiento que UDP.

### 5. ¿Por qué la compresión LZO es considerada un riesgo de seguridad?

Comprimir datos antes de cifrarlos permite inferir contenido secreto observando
cambios en el tamaño de los paquetes cifrados (ataques de canal lateral como
**VORACLE**). Por ello se desaconseja `comp-lzo` y se recomienda
`compress migrate` con `allow-compression no`.

---

## 5.2. Resumen de ejercicios prácticos resueltos

| Ejercicio | Implementación documentada |
| --- | --- |
| **Servicio `systemd` al arranque** | Copiar perfil a `/etc/openvpn/client/vpnbook-fr231.conf` y habilitar `sudo systemctl enable --now openvpn-client@vpnbook-fr231` (ver [sección 2.5](02-instalacion-y-conexion-practica.md#25-automatización-como-servicio-systemd-con-credenciales-externas)). |
| **Credenciales en archivo externo** | Guardar usuario/contraseña en `/etc/openvpn/client/vpnbook-auth.txt` con `chmod 600` y apuntar `auth-user-pass /etc/openvpn/client/vpnbook-auth.txt`. |
| **Captura con `tcpdump`** | Comparar `sudo tcpdump -i tun3 -n` (paquetes IP en claro dentro del túnel) frente a `sudo tcpdump -i eno1 -n host 5.196.64.231 and port 80` (flujo cifrado TCP/80). |
| **Endurecimiento del `.ovpn`** | Añadir `auth-nocache`, `compress migrate`, `allow-compression no` y `data-ciphers AES-256-GCM:AES-128-GCM` (ver [`ejemplos/openvpn-client-hardened.conf`](ejemplos/openvpn-client-hardened.conf)). |
| **Rutas selectivas (*split-tunneling*)** | Comentar `redirect-gateway`, añadir `route-nopull` y declarar únicamente `route <red> <máscara>`. |

---

## 5.3. Investigación avanzada

### A. Cómo desplegar un servidor OpenVPN propio en Ubuntu 22.04

1. **Instalar paquetes**:
   ```bash
   sudo apt update && sudo apt install openvpn easy-rsa -y
   ```
2. **Construir la PKI con Easy-RSA** (`/etc/openvpn/easy-rsa`):
   - `easyrsa init-pki` y `easyrsa build-ca` (Autoridad Certificadora).
   - `easyrsa build-server-full server nopass` (certificado del servidor).
   - `easyrsa build-client-full cliente1 nopass` (certificado de cliente).
   - `openvpn --genkey secret ta.key` (clave `tls-crypt` contra DoS y escaneo).
3. **Configurar `/etc/openvpn/server/server.conf`**:
   - `port 1194`, `proto udp`, `dev tun`, `topology subnet`, `server 10.8.0.0 255.255.255.0`.
   - `data-ciphers AES-256-GCM:AES-128-GCM`, `tls-crypt ta.key`, `user nobody`, `group nogroup`.
   - `push "redirect-gateway def1 bypass-dhcp"` y `push "dhcp-option DNS 1.1.1.1"`.
4. **Habilitar enrutamiento y NAT** en el servidor:
   - Activar `net.ipv4.ip_forward = 1` en `/etc/sysctl.d/99-openvpn.conf` (`sudo sysctl --system`).
   - Configurar `masquerade` en `nftables` (o `ufw`/`iptables`) para la red `10.8.0.0/24` saliendo por la interfaz WAN.
5. **Arrancar el servicio**:
   ```bash
   sudo systemctl enable --now openvpn-server@server
   ```

### B. Comparativa: OpenVPN vs WireGuard

| Criterio | OpenVPN | WireGuard |
| --- | --- | --- |
| **Arquitectura** | Espacio de usuario (con aceleración opcional DCO en kernel moderno). | Integrado directamente en el kernel Linux (~4 000 líneas de código). |
| **Rendimiento y latencia** | Bueno (mejora con UDP y DCO), mayor sobrecarga de cambio de contexto. | Muy superior en velocidad, latencia y consumo de batería. |
| **Criptografía** | Configurable vía OpenSSL (TLS 1.3, `AES-256-GCM`, RSA/ECDSA). | Criptografía moderna fija y opinada (`ChaCha20-Poly1305`, `Curve25519`, `BLAKE2s`). |
| **Transporte** | **UDP y TCP** (capaz de usar TCP/443 o TCP/80 para evadir firewalls). | **Solo UDP** (más fácil de bloquear en redes restrictivas). |
| **Configuración** | Requiere PKI/certificados y archivos `.ovpn` más extensos. | Muy simple: pares de claves públicas/privadas similares a SSH. |
| **Caso ideal** | Redes corporativas complejas, autenticación LDAP/RADIUS/usuario+contraseña, evasión de firewalls por TCP/443. | Enlaces *site-to-site*, servidores cloud, acceso personal rápido y entornos modernos. |

### C. Análisis de logs de un servidor OpenVPN

En un servidor OpenVPN propio (`status /var/log/openvpn/openvpn-status.log` y
`journalctl -u openvpn-server@server`):

- **Intentos de conexión y origen**: buscar `Peer Connection Initiated with [AF_INET]<IP>:<puerto>`.
- **Errores de autenticación o TLS**: filtrar `AUTH_FAILED`, `TLS Error`, `VERIFY ERROR` o `certificate revoked`.
- **Estadísticas de uso por cliente**: el fichero `openvpn-status.log` registra
  *Common Name*, IP real, IP asignada en el túnel, bytes recibidos/enviados y
  hora de conexión.

---

## 5.4. Anexo: Comandos de referencia rápida

### Gestión de OpenVPN

| Comando | Descripción |
| --- | --- |
| `sudo openvpn --config archivo.ovpn` | Conectar en modo interactivo por CLI. |
| `sudo killall openvpn` | Finalizar todas las instancias CLI de OpenVPN. |
| `ps aux \| grep '[o]penvpn'` | Verificar procesos OpenVPN en ejecución. |
| `nmcli connection show --active` | Listar conexiones activas en NetworkManager (incluyendo VPN). |
| `sudo systemctl start openvpn-client@nombre` | Iniciar túnel gestionado por `systemd`. |
| `sudo systemctl enable openvpn-client@nombre` | Habilitar arranque automático del túnel. |

### Verificación de red y diagnóstico

| Comando | Descripción |
| --- | --- |
| `ip a show tun3` | Comprobar interfaz virtual, IP del túnel y *peer*. |
| `ip route` | Revisar tabla de rutas y ruta de excepción al servidor VPN. |
| `ip route get 8.8.8.8` | Confirmar por qué interfaz y gateway sale el tráfico externo. |
| `curl -s ifconfig.me` | Consultar la IP pública de salida. |
| `curl -s ipinfo.io` | Comprobar geolocalización y ASN de la IP pública. |
| `ping -c 3 8.8.8.8` | Probar conectividad IP a través del túnel. |
| `dig +short @8.8.8.8 google.com` | Comprobar resolución DNS externa. |
| `resolvectl status tun3` | Ver servidores DNS activos asignados a la interfaz `tun3`. |
| `sudo tcpdump -i tun3 -n` | Capturar paquetes en tránsito dentro de la interfaz virtual. |

---

Anterior: [4. Resolución de problemas y endurecimiento](04-resolucion-problemas-y-seguridad.md) ·
Volver al [índice del laboratorio](README.md)
