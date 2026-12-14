# Conceptos y funcionamiento interno de DHCP Kea, HA, VRRP y NAT

**Navegación:** [Inicio](../README.md) ·
[Siguiente: Arquitectura →](02-arquitectura-y-requisitos.md)

Esta guía explica **cómo funcionan internamente cada uno de los servicios** que
componen el laboratorio (**ISC Kea DHCPv4**, su hook de **alta disponibilidad**,
**Keepalived/VRRP** y **nftables SNAT**) y cómo colaboran entre sí para evitar
puntos únicos de fallo.

---

## 1. Funcionamiento interno de DHCPv4 (proceso DORA y ciclo de vida)

El protocolo **DHCPv4 (*Dynamic Host Configuration Protocol*, RFC 2131)** opera
sobre **UDP** utilizando el puerto **67** en el servidor y el puerto **68** en
el cliente. Como el cliente todavía no tiene dirección IPv4 al arrancar, el
intercambio inicial usa direcciones de difusión y trama L2:

1. **`DHCPDISCOVER` (cliente → broadcast):** el cliente envía un datagrama desde
   `0.0.0.0:68` hacia `255.255.255.255:67` (MAC destino `ff:ff:ff:ff:ff:ff`)
   incluyendo su dirección MAC y un identificador de transacción (`xid`).
2. **`DHCPOFFER` (servidor → cliente):** el servidor Kea activo comprueba si la
   MAC tiene una **reserva estática** (`reservations`); si no, elige una IP
   libre del **pool dinámico** (`192.168.10.100–192.168.10.200`) y responde con
   la IP ofrecida más las **opciones DHCP** (`routers: 192.168.10.1`,
   `domain-name-servers: 1.1.1.1, 9.9.9.9`, `domain-name: asir.lan`).
3. **`DHCPREQUEST` (cliente → broadcast):** el cliente acepta formalmente la
   oferta de un servidor concreto (identificado por la opción *Server
   Identifier*, p. ej. `192.168.10.2`). Se envía en broadcast para que otros
   posibles servidores liberen las ofertas que el cliente no eligió.
4. **`DHCPACK` (servidor → cliente):** el servidor confirma la asignación,
   escribe la concesión (*lease*) en su base de datos y **antes de enviar el
   `DHCPACK`**, la replica al nodo secundario (en modo HA).

### Ciclo de vida y temporizadores de una concesión (*lease*)

| Parámetro en Kea | Valor en el lab | Qué ocurre cuando vence |
|---|---|---|
| **`valid-lifetime`** | `3600` s (1 h) | Duración total máxima de la concesión. Si expira sin renovarse, el cliente debe dejar de usar la IP y reiniciar DORA. |
| **`renew-timer` (T1)** | `1800` s (50 %) | El cliente envía un `DHCPREQUEST` **unicast** directamente al servidor que le concedió la IP para ampliar el tiempo sin cortar conexiones. |
| **`rebind-timer` (T2)** | `3150` s (87,5 %) | Si el servidor original no respondió en T1, el cliente envía `DHCPREQUEST` en **broadcast** para que cualquier servidor DHCP disponible (p. ej. `kea2` tras un failover) renueve su concesión. |

---

## 2. Arquitectura modular de ISC Kea

A diferencia del antiguo `isc-dhcp-server` (un único proceso monolítico con
sintaxis propietaria), **ISC Kea** se compone de demonios independientes
configurados en **JSON** y extensibles mediante **librerías *hook*** (`.so`):

- **`kea-dhcp4` (`kea-dhcp4-server.service`):** motor principal DHCPv4 que se
  ejecuta bajo el usuario sin privilegios `_kea` (por ello `/etc/kea/kea-dhcp4.conf`
  debe ser legible por el grupo `_kea`, `0640 root:_kea`). Por defecto abre un
  **socket `raw` de capa 2** sobre la interfaz LAN (`eth2`) para poder leer y
  responder a clientes que aún no poseen dirección IP.
- **Base de datos `memfile` (`/var/lib/kea/kea-leases4.csv`):** almacena las
  concesiones activas en RAM para máxima velocidad y las persiste de forma
  inmediata en un fichero CSV en modo *append-only*. Cada `lfc-interval`
  (`3600` s), el proceso auxiliar `kea-lfc` (*Lease File Cleanup*) compacta el
  fichero eliminando entradas caducadas.
- **`kea-ctrl-agent` y socket de control:** `kea-dhcp4` expone un socket UNIX
  local (`/run/kea/kea4-ctrl-socket`). El servicio `kea-ctrl-agent` escucha en
  `127.0.0.1:8000` y traduce peticiones HTTP/JSON administrativas hacia ese
  socket.
- **Hooks cargados dinámicamente:**
  - `libdhcp_lease_cmds.so`: añade comandos internos para consultar, añadir y
    actualizar concesiones dinámicamente (requisito obligatorio para que el
    hook HA pueda sincronizar *leases* entre nodos).
  - `libdhcp_ha.so`: implementa la máquina de estados de alta disponibilidad y
    la replicación entre pares.

---

## 3. Cómo funciona internamente Kea HA (`hot-standby`)

El modo **`hot-standby`** coordina un servidor **`primary`** (`kea1`,
`192.168.10.2`) y un servidor **`standby`** (`kea2`, `192.168.10.3`) mediante un
canal HTTP dedicado en el puerto **TCP `8001`** (requiere activar
`"multi-threading": { "enable-multi-threading": true }` en la raíz de `Dhcp4`
para habilitar `http-dedicated-listener` directamente en `kea-dhcp4`).

### Funcionamiento en estado normal

1. Ambos nodos intercambian latidos (**`heartbeat-delay: 10000` ms**, cada 10 s)
   para comprobar que el compañero sigue vivo y conocer su estado.
2. Solo **`kea1` (`primary`)** responde a las peticiones DORA de los clientes.
3. Antes de enviar cada `DHCPACK`, `kea1` envía una actualización HTTP al puerto
   `8001` de `kea2` para que ambos ficheros `/var/lib/kea/kea-leases4.csv`
   contengan exactamente las mismas concesiones.
4. `kea2` permanece en espera activa (**`hot-standby`**): recibe todas las
   actualizaciones de concesiones, pero **no** responde a clientes mientras
   `kea1` esté operativo.

### Máquina de estados y conmutación por fallo (*failover*)

```text
WAITING ──▶ SYNCING ──▶ READY ──▶ HOT-STANDBY ──(caída del par)──▶ PARTNER-DOWN
```

- **`WAITING`:** estado inicial al arrancar; el servicio DHCP local está
  deshabilitado mientras contacta con el par.
- **`SYNCING`:** el nodo solicita las concesiones existentes al compañero por
  HTTP (`lease4-get-page`) para igualar su base de datos.
- **`READY` → `HOT-STANDBY`:** ambos nodos están sincronizados y operativos.
- **`PARTNER-DOWN` (failover automático):** si `kea1` deja de responder a los
  latidos durante **`max-response-delay` (`30000` ms)**, `kea2` entra en
  `COMMUNICATION-INTERRUPTED` y, al estar configurado **`max-unacked-clients: 0`**
  (ideal en un laboratorio con un único cliente; en producción suele usarse un
  umbral mayor para evitar falsos positivos), transita inmediatamente a
  **`PARTNER-DOWN`** y habilita su servicio DHCP local (`HA_LOCAL_DHCP_ENABLE`)
  conociendo todas las concesiones previas para no asignar IPs duplicadas.
- **Recuperación:** cuando `kea1` vuelve a arrancar, entra en `SYNCING`, descarga
  de `kea2` cualquier concesión nueva otorgada durante la caída y ambos vuelven
  a `HOT-STANDBY` sin pérdida de datos.

---

## 4. Redundancia de puerta de enlace con Keepalived (VRRP)

La alta disponibilidad de DHCP no sirve si los clientes pierden su puerta de
enlace (`192.168.10.1`) cuando cae `kea1`. **Keepalived** resuelve este punto
único de fallo implementando **VRRP (*Virtual Router Redundancy Protocol*, RFC
5798)**:

- **Anuncios VRRP:** el nodo **`MASTER`** (`kea1`, prioridad `100`) envía cada
  `advert_int 1` segundo un paquete multicast a **`224.0.0.18`** (protocolo IP
  `112`) autenticado con `auth_pass` para anunciar que sigue activo.
- **Elección y promoción:** el nodo **`BACKUP`** (`kea2`, prioridad `90`)
  escucha esos anuncios. Si deja de recibirlos durante ~3 segundos (3 ×
  `advert_int` + *skew time*), se promociona automáticamente a **`MASTER`**,
  asigna las direcciones virtuales (VIP) a sus interfaces y emite tramas
  **Gratuitous ARP** para que los switches y clientes actualicen su tabla ARP
  al instante y envíen el tráfico hacia `kea2`.
- **Sincronización LAN + WAN (`vrrp_sync_group VG_KEA`):** en este laboratorio
  existen dos instancias VRRP:
  - `VI_LAN` (`virtual_router_id 51`): gestiona la VIP **`192.168.10.1/24`**.
  - `VI_WAN` (`virtual_router_id 52`): gestiona la VIP **`172.26.32.250/16`**.
  Al agruparlas en `VG_KEA` junto con `track_interface { eth2 eth1 }`, si falla
  cualquiera de las dos interfaces en `kea1`, **ambas VIPs conmutan juntas** a
  `kea2`, evitando un enrutamiento asimétrico (tráfico entrando por un router y
  saliendo por otro).

---

## 5. Enrutamiento y traducción de direcciones (SNAT con `nftables`)

Para que `cliente1` (`192.168.10.100`, dirección privada RFC 1918) pueda salir a
la red externa `172.26.0.0/16` e Internet a través del router activo, actúan
tres piezas del kernel Linux:

1. **Reenvío IP (`net.ipv4.ip_forward=1`):** habilita al kernel de `kea1`/`kea2`
   para reenviar paquetes recibidos en la interfaz LAN (`eth2`) hacia la
   interfaz WAN (`eth1`) según su tabla de rutas.
2. **Ruta predeterminada hacia WAN (`kea-fix-routes.sh` y `kea-routes.service`):**
   Vagrant crea por defecto una interfaz de gestión NAT (`eth0`, `10.0.2.15`) con
   ruta por defecto `10.0.2.2`. El script `kea-fix-routes.sh` asigna una métrica
   más alta a `eth0` y establece **`172.26.0.1` por `eth1`** como ruta
   predeterminada principal.
3. **SNAT en `nftables` (`hook postrouting priority srcnat`):** cuando un
   paquete procedente de `192.168.10.0/24` sale por la interfaz WAN (`eth1`),
   `nftables` reescribe su IP origen por la VIP WAN **`172.26.32.250`**
   (`snat to 172.26.32.250`) y registra el flujo en la tabla **`conntrack`** del
   kernel. Al regresar la respuesta desde Internet hacia `172.26.32.250`,
   `conntrack` traduce automáticamente el destino de vuelta a `192.168.10.100`.
   Se usa `snat` a la VIP en lugar de `masquerade` para que la IP de salida sea
   siempre la misma (`172.26.32.250`) independientemente de si el router activo
   es `kea1` o `kea2`.

---

## 6. Integración opcional con DNS dinámico (DDNS)

En entornos combinados con servidores BIND 9 (véase el
[laboratorio DNS](../../dns/README.md)), Kea puede incluir el servicio adicional
`kea-dhcp-ddns-server` para registrar automáticamente los nombres de los clientes
en las zonas DNS directa e inversa mediante claves TSIG. En este laboratorio
autónomo esa integración está desacoplada para centrarse en DHCPv4, HA, VRRP y
NAT.
