# Laboratorio de Redes: Configuración y Análisis de OpenVPN en Ubuntu

Documentación completa sobre despliegue, conexión, comparativa **antes y
después** de levantar el túnel, análisis de enrutamiento, verificación de
conectividad, resolución de problemas y endurecimiento de **OpenVPN** en Ubuntu
(22.04 y posteriores), utilizando como caso práctico real el perfil
**`vpnbook-fr231-tcp80.ovpn`** (`5.196.64.231:80`, servidor FR231 en Gravelines,
Francia).

## Arquitectura y evidencias visuales (`img/`)

![Arquitectura del laboratorio OpenVPN](img/01-arquitectura-openvpn.png)

| **ANTES** de la VPN (`ip a`, rutas, IP pública y `ping`) | Versión y proceso OpenVPN activo |
| :---: | :---: |
| ![Estado antes de la VPN](img/02-antes-vpn-ip-rutas-ping.png) | ![Versión y proceso OpenVPN](img/03-version-y-proceso-openvpn.png) |

| **DESPUÉS**: interfaz `tun3` y tabla de rutas | **DESPUÉS**: IP pública y geolocalización (Francia) |
| :---: | :---: |
| ![Interfaz tun3 y rutas](img/04-despues-vpn-tun3-y-rutas.png) | ![IP pública y geolocalización](img/05-despues-vpn-ip-publica.png) |

| **DESPUÉS**: `ping` al exterior, DNS y `resolvectl` | Directivas de `vpnbook-fr231-tcp80.ovpn` |
| :---: | :---: |
| ![Conectividad y DNS](img/06-despues-vpn-ping-dns-resolvectl.png) | ![Directivas del archivo ovpn](img/07-directivas-ovpn-fr231.png) |

## Resumen comparativo: antes vs. después de la VPN

| Indicador verificado | ANTES (conexión directa) | DESPUÉS (`vpnbook-fr231-tcp80.ovpn`) |
| --- | --- | --- |
| **Interfaz `tun3`** | No existe (`eno1` y `wlp1s0`) | Activa (`10.102.65.170` peer `10.102.65.169/32`) |
| **Ruta a `8.8.8.8`** | `via 172.26.0.1 dev eno1` | `via 10.102.65.169 dev tun3` |
| **Ruta de excepción VPN** | No aplica | `5.196.64.231 via 172.26.0.1 dev eno1` (evita bucle) |
| **IP pública (`ifconfig.me`)** | `80.31.44.195` | `5.196.64.231` |
| **Ubicación / ASN** | Coria del Río, ES (`AS3352 Telefónica`) | Gravelines, FR (`AS16276 OVH SAS`) |
| **`ping -c 3 8.8.8.8`** | `9,46 ms` media (`ttl=116`, `0%` pérdida) | `72,82 ms` media (`ttl=111`, cifrado vía Francia) |
| **DNS por defecto** | `eno1` (`8.8.8.8`, `1.1.1.1`) | `tun3` (`1.1.1.1`, `8.8.8.8`, `+DefaultRoute`) |

## Estructura del laboratorio

```text
vpn-openvpn/
├── README.md
├── 01-fundamentos-vpn-y-anatomia-ovpn.md
├── 02-instalacion-y-conexion-practica.md
├── 03-analisis-rutas-y-conectividad.md
├── 04-resolucion-problemas-y-seguridad.md
├── 05-ejercicios-y-referencia-rapida.md
├── ejemplos/
│   ├── vpnbook-fr231-tcp80.ovpn.example
│   └── openvpn-client-hardened.conf
└── img/
    ├── 01-arquitectura-openvpn.png
    ├── 02-antes-vpn-ip-rutas-ping.png
    ├── 03-version-y-proceso-openvpn.png
    ├── 04-despues-vpn-tun3-y-rutas.png
    ├── 05-despues-vpn-ip-publica.png
    ├── 06-despues-vpn-ping-dns-resolvectl.png
    └── 07-directivas-ovpn-fr231.png
```

## Contenidos

| Documento | Qué cubre |
| --- | --- |
| [1. Fundamentos de VPN y anatomía de un archivo `.ovpn`](01-fundamentos-vpn-y-anatomia-ovpn.md) | Concepto de VPN, características de OpenVPN, análisis línea a línea de `vpnbook-fr231-tcp80.ovpn`, directivas básicas, persistencia, seguridad, certificados embebidos y directivas avanzadas. |
| [2. Instalación y conexión práctica a OpenVPN](02-instalacion-y-conexion-practica.md) | Requisitos previos, instalación en Ubuntu, conexión interactiva por CLI, interpretación del log TLS/datos, conexión mediante NetworkManager, servicio `systemd` y credenciales en fichero externo. |
| [3. Análisis de rutas, interfaz TUN y conectividad](03-analisis-rutas-y-conectividad.md) | Evidencia real **antes vs. después** (`ip a`, `ip route`, `ping 8.8.8.8`, IP pública y DNS), análisis de `tun3`, `redirect-gateway def1` vs métrica de NetworkManager, ruta de excepción anti-bucle, `tcpdump` y *split-tunneling*. |
| [4. Resolución de problemas y endurecimiento](04-resolucion-problemas-y-seguridad.md) | Diagnóstico de bloqueos UDP, ausencia de interfaz `tun`, fallos de DNS, errores reales de compresión LZO (`Bad LZO decompression header byte` / VORACLE) y mitigación de *warnings* de seguridad. |
| [5. Ejercicios resueltos y referencia rápida](05-ejercicios-y-referencia-rapida.md) | Respuestas a las preguntas teóricas, resolución paso a paso de los ejercicios prácticos, investigación avanzada (servidor OpenVPN en Ubuntu 22.04, comparativa con WireGuard y análisis de logs) y chuleta de comandos. |

## Plantillas de ejemplo

- [Perfil cliente sanitizado basado en `vpnbook-fr231-tcp80.ovpn`](ejemplos/vpnbook-fr231-tcp80.ovpn.example)
- [Plantilla endurecida para `systemd` con credenciales externas y *split-tunneling*](ejemplos/openvpn-client-hardened.conf)

## Recorrido recomendado

1. Empieza por [fundamentos de VPN y anatomía `.ovpn`](01-fundamentos-vpn-y-anatomia-ovpn.md)
   para comprender el cifrado SSL/TLS y cada directiva del perfil `vpnbook-fr231-tcp80.ovpn`.
2. Sigue la [instalación y conexión práctica](02-instalacion-y-conexion-practica.md)
   para levantar el túnel tanto en modo interactivo como como servicio persistente.
3. Revisa la comparativa **antes y después** en
   [análisis de rutas y conectividad](03-analisis-rutas-y-conectividad.md).
4. Consulta [resolución de problemas y seguridad](04-resolucion-problemas-y-seguridad.md)
   ante bloqueos de puertos, problemas de DNS o advertencias de OpenVPN.
5. Repasa los [ejercicios resueltos y la referencia rápida](05-ejercicios-y-referencia-rapida.md)
   para afianzar la teoría, el despliegue de servidor propio y la comparativa con WireGuard.

> [!NOTE]
> Por seguridad y para evitar la exposición de secretos en Git, las plantillas
> de [`ejemplos/`](ejemplos/) omiten los bloques reales de certificados/claves
> privadas y las contraseñas en texto plano.
