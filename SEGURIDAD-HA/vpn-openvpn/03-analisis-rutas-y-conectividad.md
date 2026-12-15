# 3. Análisis de rutas, interfaz TUN y conectividad (Antes vs. Después)

Para demostrar de forma rigurosa que el túnel OpenVPN funciona y encapsula
correctamente el tráfico, es imprescindible contrastar el estado de red
**antes** de conectar la VPN y **después** de activar `vpnbook-fr231-tcp80.ovpn`
en cuatro planos: **interfaces**, **tabla de rutas**, **IP pública** y
**conectividad/DNS**.

## 3.1. Línea base: estado ANTES de conectar la VPN

Antes de iniciar OpenVPN comprobamos las interfaces activas, la ruta por
defecto, la IP pública asignada por el ISP y la latencia directa hacia el
exterior (`8.8.8.8`):

```bash
ip -br a | grep -E 'eno1|wlp1s0|tun'
ip route | grep -E 'default|172\.26\.0\.0'
ip route get 8.8.8.8
curl -s ifconfig.me
curl -s ipinfo.io
ping -c 3 8.8.8.8
```

![Estado antes de conectar la VPN](img/02-antes-vpn-ip-rutas-ping.png)

**Observaciones de partida (sin VPN):**

- **Interfaces (`ip -br a`)**: únicamente existen las interfaces físicas
  `eno1` (`172.26.19.183/16`) y `wlp1s0` (`172.26.24.7/16`). **No existe
  ninguna interfaz `tun`**.
- **Enrutamiento (`ip route`)**: todo el tráfico hacia Internet (`8.8.8.8`)
  sale directamente por `eno1` a través del router local `172.26.0.1`
  (`metric 100`).
- **IP pública y geolocalización**: `80.31.44.195` (Coria del Río, Andalucía,
  **España** — `AS3352 TELEFONICA DE ESPANA S.A.U.`).
- **Latencia al exterior (`ping -c 3 8.8.8.8`)**: media de **`9,46 ms`**,
  `ttl=116` y `0 %` de pérdida de paquetes.

---

## 3.2. DESPUÉS de conectar: verificar la interfaz virtual `tun3` y la tabla de rutas

Tras activar `vpnbook-fr231-tcp80.ovpn`, repetimos la inspección de interfaces
y rutas:

```bash
ip a show tun3
ip route | grep -E 'default|tun3|5\.196\.64\.231|172\.26\.0\.0'
ip route get 8.8.8.8
ip route get 5.196.64.231
```

![Interfaz tun3 y tabla de rutas después de conectar la VPN](img/04-despues-vpn-tun3-y-rutas.png)

### Análisis de la interfaz virtual `tun3`

- `tun3`: interfaz virtual de capa 3 creada por la directiva `dev tun3`.
- `<POINTOPOINT,MULTICAST,NOARP,UP,LOWER_UP>`: enlace punto a punto (sin ARP
  ni difusión Ethernet, a diferencia de `tap`).
- `mtu 1500`: tamaño máximo de paquete IP dentro del túnel.
- `inet 10.102.65.170 peer 10.102.65.169/32`:
  - `10.102.65.170`: IP privada asignada al cliente dentro de la VPN.
  - `10.102.65.169`: extremo remoto (*peer*) del túnel.

### Análisis de la tabla de rutas (`ip route`)

| Ruta | Significado |
| --- | --- |
| `default via 10.102.65.169 dev tun3 metric 50` | Ruta por defecto con **métrica 50** (más prioritaria que `eno1` con métrica `100`): envía todo el tráfico externo por el túnel. |
| `5.196.64.231 via 172.26.0.1 dev eno1` | **Ruta de excepción (`/32`)**: el tráfico cifrado dirigido al propio servidor VPN (`5.196.64.231`) sale directamente por el router local `172.26.0.1` en `eno1`. Sin esta ruta se produciría un **bucle infinito** de encapsulación. |
| `10.102.64.1 via 10.102.65.169 dev tun3` | Alcanzabilidad de la pasarela interna de la red VPN (`10.102.64.1`). |
| `172.26.0.0/16 dev eno1` | Mantiene el acceso directo a la red local del aula/oficina sin pasar por el túnel. |

Con `ip route get` comprobamos la decisión exacta del kernel en tiempo real:

- `ip route get 8.8.8.8` -> sale por **`tun3`** (`src 10.102.65.170`), cuando
  antes salía por `eno1`.
- `ip route get 5.196.64.231` -> sale por **`eno1`** (`via 172.26.0.1`,
  `src 172.26.19.183`), confirmando la ruta de excepción anti-bucle.

### Nota técnica: modo CLI con `redirect-gateway def1` vs. NetworkManager

Cuando ejecutas `sudo openvpn --config ...` con `redirect-gateway def1`, en
lugar de añadir una segunda ruta `default` con menor métrica (como hace
NetworkManager), OpenVPN inserta **dos rutas `/1`**:

| Ruta | Rango cubierto | Por qué funciona |
| --- | --- | --- |
| `0.0.0.0/1 via <peer> dev tun3` | `0.0.0.0` – `127.255.255.255` | Al ser prefijo `/1`, es más específico que `default` (`/0`) y gana por *Longest Prefix Match*. |
| `128.0.0.0/1 via <peer> dev tun3` | `128.0.0.0` – `255.255.255.255` | Cubre la segunda mitad de IPv4 sin borrar la ruta `default` original. |

Al cerrar OpenVPN, basta con eliminar esas dos rutas `/1` para que el equipo
recupere automáticamente su puerta de enlace original sin perder conectividad.

---

## 3.3. DESPUÉS de conectar: verificar la IP pública y geolocalización

Consultamos de nuevo nuestra IP de salida visible desde Internet:

```bash
curl -s ifconfig.me
curl -s ipinfo.io
```

![IP pública y geolocalización después de la VPN](img/05-despues-vpn-ip-publica.png)

La IP pública ha cambiado de **`80.31.44.195`** (España, Telefónica) a
**`5.196.64.231`** (**Gravelines, Hauts-de-France, Francia** — `AS16276 OVH SAS`),
demostrando que la navegación sale efectivamente por el servidor VPNBook FR231.

---

## 3.4. DESPUÉS de conectar: ping al exterior, resolución DNS y `resolvectl`

Repetimos las pruebas de conectividad hacia el exterior y comprobamos el estado
de `systemd-resolved`:

```bash
ping -c 3 8.8.8.8
dig +short @8.8.8.8 google.com
resolvectl status tun3
```

![Ping al exterior, DNS y resolvectl después de la VPN](img/06-despues-vpn-ping-dns-resolvectl.png)

**Observaciones técnicas clave:**

- **Incremento de latencia y salto de TTL**: el `ping` a `8.8.8.8` pasa de
  **`9,46 ms` (`ttl=116`)** antes de la VPN a **`58,3–87,3 ms` (`ttl=111`)**
  con la VPN activa. El aumento de ~63 ms y la reducción de 5 saltos en el TTL
  son la prueba física de que los paquetes viajan cifrados hasta Francia (OVH)
  antes de salir hacia Google DNS.
- **Resolución DNS sin fugas**: `dig +short @8.8.8.8 google.com` resuelve los
  registros `A` correctamente y `resolvectl status tun3` confirma que los
  servidores DNS `1.1.1.1` y `8.8.8.8` están vinculados a `tun3` con
  `+DefaultRoute`.
- *(Nota operativa)*: en servidores gratuitos como VPNBook es habitual que el
  *peer* interno (`10.102.65.169`) no responda a ICMP por filtrado del servidor
  y que aparezca alguna pérdida puntual bajo carga.

---

## 3.5. Tabla comparativa final: ANTES vs. DESPUÉS

| Prueba / Comando | ANTES de la VPN | DESPUÉS de la VPN (`vpnbook-fr231-tcp80`) | Conclusión |
| --- | --- | --- | --- |
| `ip -br a` / `ip a show tun3` | Sin interfaz `tun` | `tun3` UP (`10.102.65.170` peer `10.102.65.169/32`) | Túnel virtual de capa 3 operativo. |
| `ip route get 8.8.8.8` | `via 172.26.0.1 dev eno1` | `via 10.102.65.169 dev tun3` | El tráfico externo entra por la VPN. |
| `ip route get 5.196.64.231` | Por `default` en `eno1` | `via 172.26.0.1 dev eno1` (ruta `/32`) | Excepción anti-bucle correcta. |
| `curl -s ifconfig.me` | `80.31.44.195` | `5.196.64.231` | IP real ocultada tras el nodo VPN. |
| `curl -s ipinfo.io` | Coria del Río, **ES** (`AS3352`) | Gravelines, **FR** (`AS16276 OVH`) | Salida geolocalizada en Francia. |
| `ping -c 3 8.8.8.8` | `9,46 ms` media (`ttl=116`) | `72,82 ms` media (`ttl=111`) | Mayor RTT y menor TTL por el túnel. |
| `resolvectl status` | `eno1` (`8.8.8.8` / `1.1.1.1`) | `tun3` (`1.1.1.1` / `8.8.8.8`, `+DefaultRoute`) | DNS encaminado por el túnel sin fugas. |

---

## 3.6. Captura de tráfico con `tcpdump` y *split-tunneling*

### Inspección del tráfico con `tcpdump`

Para comprobar la diferencia entre el tráfico interno del túnel y el tráfico
cifrado que abandona la tarjeta física:

```bash
# 1. Tráfico en claro (paquetes IP ya descifrados) dentro de la interfaz virtual tun3:
sudo tcpdump -i tun3 -n -c 10

# 2. Tráfico cifrado saliendo por la interfaz física eno1 hacia el servidor OpenVPN:
sudo tcpdump -i eno1 -n host 5.196.64.231 and port 80 -c 10
```

En `tun3` se observan paquetes ICMP/DNS/HTTP/TLS con IP origen `10.102.65.170`
hacia destinos reales (`8.8.8.8`, etc.), porque el tráfico se captura **antes
de cifrarse** (o tras descifrarse). En `eno1`, en cambio, todo el tráfico
aparece encapsulado en una única sesión **TCP puerto 80** contra `5.196.64.231`
con carga útil completamente cifrada (`AES-256-GCM`).

### Enrutamiento selectivo (*split-tunneling*)

Si solo deseas encaminar hacia la VPN una subred concreta (por ejemplo, una red
corporativa `10.20.0.0/16`) dejando el resto de Internet por tu conexión local:

```ini
# Ignorar la redirección total enviada por el servidor
route-nopull

# Enviar únicamente la subred deseada por el túnel VPN
route 10.20.0.0 255.255.0.0
```

En `vpnbook-fr231-tcp80.ovpn` habría que comentar además la directiva local
`redirect-gateway` para que no fuerce la salida total por `tun3`.

---

Anterior: [2. Instalación y conexión práctica a OpenVPN](02-instalacion-y-conexion-practica.md) ·
Siguiente: [4. Resolución de problemas y endurecimiento](04-resolucion-problemas-y-seguridad.md)
