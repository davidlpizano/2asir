# 1. Fundamentos de VPN y anatomía de un archivo `.ovpn`

## 1.1. ¿Qué es una VPN?

Una **Red Privada Virtual** (*Virtual Private Network*, VPN) crea un túnel
cifrado punto a punto entre un dispositivo cliente y un servidor o red remota a
través de una red pública no confiable (como Internet o una Wi-Fi compartida).

Sus casos de uso principales en administración de sistemas son:

- **Confidencialidad e integridad**: cifra todo el tráfico que atraviesa el
  túnel impidiendo la inspección o manipulación en tránsito (*MITM*).
- **Acceso remoto seguro**: permite conectar equipos de trabajo a redes
  corporativas internas sin exponer los servicios internos a Internet.
- **Ocultación de la IP de origen**: los destinos externos observan la IP
  pública del servidor VPN en lugar de la IP asignada por el ISP local.
- **Evasión de restricciones de red o geográficas**: facilita pruebas de
  conectividad desde otras ubicaciones o sobre redes con políticas restrictivas.

## 1.2. OpenVPN

**OpenVPN** es una solución VPN de código abierto que implementa túneles
seguros de **capa 3** (enrutamiento IP mediante `TUN`) o **capa 2** (puenteado
Ethernet mediante `TAP`) apoyándose en **SSL/TLS** (OpenSSL).

Características clave:

- **Cifrado robusto (AEAD)**: soporte moderno de TLS 1.3 para el canal de
  control y cifrado autenticado `AES-256-GCM` para el canal de datos.
- **Multiplataforma**: clientes oficiales en Linux, Windows, macOS, Android e iOS.
- **Transporte flexible**: opera sobre **UDP** (menor latencia y sobrecarga) o
  **TCP** (mayor compatibilidad atravesando cortafuegos y proxies restrictivos).
- **Autenticación versátil**: certificados X.509 (PKI), usuario/contraseña o
  combinación de ambos (*mTLS + credenciales*).

## 1.3. Objetivos del laboratorio

1. Comprender la estructura y directivas de un perfil de configuración `.ovpn`.
2. Establecer una conexión VPN real en Ubuntu utilizando `vpnbook-fr231-tcp80.ovpn`.
3. Analizar la interfaz virtual `tun3`, la tabla de rutas y la ruta de excepción.
4. Verificar la salida real por el túnel (IP pública, geolocalización, ICMP y DNS).
5. Diagnosticar fallos habituales y aplicar medidas de endurecimiento.

## 1.4. Anatomía de `vpnbook-fr231-tcp80.ovpn`

Un archivo `.ovpn` agrupa todas las directivas de red, seguridad y los
certificados necesarios para iniciar el cliente. La siguiente captura muestra
las directivas reales del perfil `vpnbook-fr231-tcp80.ovpn` utilizado en este
laboratorio (omitiendo el contenido sensible de la clave privada):

![Inspección de directivas de vpnbook-fr231-tcp80.ovpn](img/07-directivas-ovpn-fr231.png)

### Directivas básicas del cliente

| Directiva | Valor en `fr231` | Descripción |
| --- | --- | --- |
| `client` | `client` | Activa el modo cliente (equivale a `tls-client` + `pull`). |
| `dev` | `dev tun3` | Crea una interfaz virtual **TUN** de capa 3 (enrutamiento IP). La alternativa `tap` opera en capa 2 (*bridging*). |
| `proto` | `proto tcp` | Usa **TCP** como transporte (más fiable frente a cortafuegos). Alternativa: `udp` (más rápido, evita *TCP-over-TCP*). |
| `remote` | `remote 5.196.64.231 80` | IP o nombre DNS y puerto del servidor OpenVPN (servidor VPNBook FR231 en Francia, puerto TCP 80). |
| `resolv-retry` | `resolv-retry infinite` | Reintenta indefinidamente la resolución DNS del servidor si falla al arrancar. |
| `nobind` | `nobind` | No fija un puerto local de origen (el sistema asigna uno efímero; obligatorio en clientes). |

### Directivas de persistencia

| Directiva | Descripción |
| --- | --- |
| `persist-key` | Evita volver a leer las claves desde disco si la sesión se reinicia (imprescindible tras bajar privilegios con `user`/`group`). |
| `persist-tun` | Mantiene abierta la interfaz `tun` durante reconexiones automáticas sin destruirla y recrearla. |

### Directivas de seguridad

| Directiva | Estado / Recomendación | Descripción |
| --- | --- | --- |
| `cipher AES-256-GCM` | Moderno (AEAD) | Algoritmo de cifrado autenticado usado en `vpnbook-fr231-tcp80.ovpn`. En perfiles antiguos aparece `cipher AES-256-CBC` (deprecado en OpenVPN 2.6+). |
| `data-ciphers AES-256-GCM:AES-128-GCM` | Recomendado | Lista de cifrados negociables para el canal de datos en OpenVPN 2.5+. |
| `auth SHA256` | Recomendado | Algoritmo HMAC para autenticar paquetes de control (y datos si no se usa AEAD). |
| `comp-lzo` | **Desactivar** | Compresión LZO vulnerable a ataques de canal lateral (**VORACLE**) y fuente de errores si el servidor no la soporta. Sustituir por `compress migrate` y `allow-compression no`. |
| `auth-user-pass` | Activo | Solicita usuario y contraseña al conectar. Admite ruta a archivo protegido (`auth-user-pass /etc/openvpn/client/auth.txt`). |
| `auth-nocache` | **Recomendado** | Impide mantener las credenciales en memoria RAM tras autenticarse. |

### Certificados y claves embebidos (formato XML)

En lugar de referenciar ficheros externos (`ca`, `cert`, `key`), un perfil
`.ovpn` autocontenido incrusta los bloques PEM dentro de etiquetas XML:

```xml
<ca>
-----BEGIN CERTIFICATE-----
... certificado de la Autoridad Certificadora (CA) ...
-----END CERTIFICATE-----
</ca>

<cert>
-----BEGIN CERTIFICATE-----
... certificado público del cliente ...
-----END CERTIFICATE-----
</cert>

<key>
<!-- bloque PEM de la clave privada del cliente (NUNCA subir a repositorios) -->
</key>
```

### Directivas avanzadas

| Directiva | Descripción |
| --- | --- |
| `pull` | Permite que el cliente acepte directivas enviadas (*pushed*) por el servidor: IP del túnel, rutas y servidores DNS. |
| `redirect-gateway` / `redirect-gateway def1` | Redirige todo el tráfico hacia Internet por el túnel VPN. Con `def1`, añade `0.0.0.0/1` y `128.0.0.0/1` sin borrar la ruta `default` original. |
| `route-delay 2` | Espera 2 segundos tras levantar el túnel antes de aplicar las rutas para evitar condiciones de carrera. |
| `dhcp-option DNS IP` | Define el servidor DNS que usará el cliente mientras el túnel esté activo (en nuestra sesión: `1.1.1.1` y `8.8.8.8`). |
| `fast-io` | Optimiza operaciones de escritura no bloqueantes en el túnel (aplica principalmente sobre UDP). |
| `verb 3` | Nivel de detalle del registro (`0` = silencioso, `3` = estándar, `9` = depuración máxima). |
| `mute 20` | Silencia mensajes repetitivos en el log tras 20 ocurrencias consecutivas. |

---

Siguiente: [2. Instalación y conexión práctica a OpenVPN](02-instalacion-y-conexion-practica.md)
