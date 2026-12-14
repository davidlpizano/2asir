# Conceptos y funcionamiento interno de DNS con BIND 9

**Navegación:** [Inicio](../README.md) ·
[Siguiente: Arquitectura →](02-arquitectura-y-requisitos.md)

Esta guía explica **cómo funciona realmente el servicio DNS y el demonio `named`
de BIND 9** detrás de la configuración del laboratorio, más allá de los comandos
de instalación.

---

## 1. Espacio de nombres, dominios y zonas

El **DNS (*Domain Name System*)** es una base de datos jerárquica y distribuida
en forma de árbol invertido que parte de la raíz (`.`). Cada etiqueta separada
por un punto representa un nivel inferior del árbol.

- **Nombre absoluto (FQDN):** termina en punto (por ejemplo, `dns1.asir.lan.`),
  indicando la ruta completa hasta la raíz.
- **Nombre relativo:** no termina en punto (por ejemplo, `dns1`). BIND 9 lo
  completa automáticamente añadiendo el valor vigente de `$ORIGIN` (por defecto,
  el nombre de la zona). Olvidar el punto final en un destino `NS`, `PTR` o
  `CNAME` es uno de los errores más frecuentes porque BIND duplica el dominio
  (`dns1.asir.lan.asir.lan.`).
- **Dominio frente a zona:** un **dominio** es una rama completa del árbol
  (`asir.lan` y todo lo que cuelga de él). Una **zona** es la porción concreta
  de esa rama cuya autoridad recae en un conjunto de servidores y se guarda en
  un fichero de zona con su propio registro `SOA`. Un mismo dominio puede
  dividirse en varias zonas mediante delegación.

---

## 2. Cómo funciona una consulta DNS (recursión, iteración y caché)

Cuando un cliente (`cliente1`) ejecuta `dig www.es.asir.lan` o un navegador
necesita resolver un nombre, intervienen dos mecanismos distintos:

1. **Consulta recursiva (cliente → resolver):** el cliente envía una petición
   UDP/53 con el bit **`RD` (*Recursion Desired*)** activo pidiendo al servidor
   (`192.168.10.10`) que haga todo el trabajo y le devuelva la respuesta final
   (o un error). Si el servidor permite recursión a esa red (`allow-recursion`),
   responde con el bit **`RA` (*Recursion Available*)** activo.
2. **Consulta iterativa (resolver → servidores autoritativos):** si el servidor
   DNS no tiene la respuesta en memoria caché ni es autoritativo para ese
   nombre, pregunta paso a paso siguiendo las referencias `NS`. Cada servidor
   autoritativo consultado responde con el dato final o con una **referencia**
   al siguiente servidor responsable (sección `AUTHORITY` + `ADDITIONAL`).
3. **Caché y TTL:** cada registro incluye un **TTL (*Time To Live*)** en
   segundos (en este laboratorio, `3600` s). El resolver almacena la respuesta
   en RAM durante ese tiempo para responder sin volver a consultar a otros
   servidores, acelerando las peticiones repetidas y reduciendo tráfico.

### Cómo leer los indicadores (`flags`) de `dig`

| Indicador / campo | Significado técnico |
|---|---|
| `status: NOERROR` | La consulta se procesó correctamente (puede devolver registros o respuesta vacía `NODATA`). |
| `status: NXDOMAIN` | El nombre consultado no existe en la zona autoritativa. |
| `status: SERVFAIL` | El servidor no pudo completar la resolución (error de reenvío, fallo DNSSEC o zona mal cargada). |
| `qr` | *Query Response*: confirma que el paquete es una respuesta. |
| `aa` | *Authoritative Answer*: el servidor que responde posee la zona (maestro o esclavo) y no está respondiendo desde caché. |
| `rd` / `ra` | El cliente solicitó recursión (`rd`) y el servidor la tiene habilitada (`ra`). |

---

## 3. Arquitectura interna de BIND 9 (`named`)

En Debian 12, el paquete `bind9` ejecuta el demonio **`named`** (unidad
`named.service`, con `bind9.service` como alias) bajo el usuario sin privilegios
`bind`. Su configuración se organiza en capas:

- **`/etc/bind/named.conf`:** punto de entrada que incluye los módulos
  principales.
- **`/etc/bind/named.conf.options`:** comportamiento global del servidor:
  - `acl "lan_asir"`: agrupa las redes autorizadas (`192.168.10.0/24` y
    `localhost`).
  - `listen-on`: restringe las interfaces IPv4 donde `named` abre los sockets
    UDP/TCP 53 (`127.0.0.1` y la IP LAN del nodo).
  - `recursion yes` y `allow-recursion { lan_asir; }`: permite resolver nombres
    externos solo a clientes de la LAN, evitando convertirse en un *open
    resolver* vulnerable a ataques de amplificación DNS.
  - `forwarders { 1.1.1.1; 9.9.9.9; }`: cuando `named` debe resolver un dominio
    ajeno a sus zonas locales, reenvía la consulta a estos resolvers públicos en
    lugar de recorrer toda la jerarquía desde los *root servers*.
  - `dnssec-validation auto`: verifica firmas criptográficas DNSSEC en dominios
    públicos firmados usando las claves raíz instaladas por `dns-root-data`.
- **`/etc/bind/named.conf.local`:** declara las zonas locales (`type master` o
  `type slave`), las claves TSIG (`include "/etc/bind/keys/transfer.key"`) y las
  políticas de transferencia (`allow-transfer`, `also-notify`).
- **`/var/lib/bind/` frente a `/var/cache/bind/`:** en Debian (y por el perfil
  de AppArmor de `named`), `/etc/bind` es de solo lectura para el usuario
  `bind`. Las zonas maestras gestionadas por el administrador suelen situarse en
  `/var/lib/bind/`, mientras que las copias secundarias descargadas
  automáticamente por `dns2` se guardan en `/var/cache/bind/`.
- **`rndc` (*Remote Name Daemon Control*):** herramienta que se comunica por
  `127.0.0.1:953` con `named` usando `/etc/bind/rndc.key` para recargar zonas,
  vaciar caché o consultar su estado (`rndc zonestatus`) sin reiniciar el
  proceso ni perder la caché activa.

---

## 4. Anatomía de los ficheros de zona y registros

Cada fichero de zona comienza con un registro **`SOA` (*Start of Authority*)**
que define el servidor primario, el correo del responsable (con `.` en lugar de
`@`) y cinco temporizadores esenciales para la sincronización con esclavos:

| Campo del SOA | Valor en el lab | Función interna |
|---|---|---|
| **Serial** | `2026110401` | Número de versión (`AAAAMMDDNN`). El esclavo solo transfiere la zona si el `Serial` del maestro es **estrictamente mayor** que el suyo. |
| **Refresh** | `3600` (1 h) | Intervalo con el que `dns2` consulta el SOA de `dns1` para comprobar si hubo cambios (si no recibió antes un `NOTIFY`). |
| **Retry** | `900` (15 min) | Tiempo de espera entre reintentos si `dns1` no responde al refresco. |
| **Expire** | `1209600` (14 d) | Plazo máximo tras el cual `dns2` deja de servir la zona si no consigue contactar con `dns1`. |
| **Negative Cache TTL** | `3600` (1 h) | Tiempo que los resolvers guardan en caché respuestas negativas (`NXDOMAIN`). |

### Registros utilizados en el laboratorio

- **`NS`:** identifica los servidores de nombres autoritativos de la zona.
- **`A`:** traduce un nombre DNS a una dirección IPv4 de 32 bits.
- **`PTR`:** realiza la traducción inversa (IPv4 → nombre) dentro de la zona
  especial **`in-addr.arpa`**. Para la red `192.168.10.0/24`, los octetos de red
  se invierten dando `10.168.192.in-addr.arpa`; así, `192.168.10.50` se consulta
  como `50.10.168.192.in-addr.arpa.` y devuelve `impresora.asir.lan.`.

---

## 5. Subdominio lógico frente a delegación de zona

Una parte fundamental de esta práctica es distinguir dos formas de organizar
nombres por debajo de `asir.lan`:

### A) Subdominio lógico (`virtual.asir.lan`)

No existe ninguna zona independiente ni ningún registro `SOA` propio. Los
registros se escriben directamente dentro del fichero `db.asir.lan` en `dns1`
cambiando la base relativa con `$ORIGIN`:

```dns
$ORIGIN virtual.asir.lan.
www IN A 192.168.10.60
```

Internamente, `named` carga `www.virtual.asir.lan.` en el mismo árbol de memoria
que `asir.lan`. Cuando un cliente pregunta por `www.virtual.asir.lan`, `dns1`
responde directamente con el indicador **`aa`** (es autoritativo).

### B) Delegación con corte de zona (`es.asir.lan`)

Aquí `dns1` **cede la autoridad** de toda la rama `es.asir.lan` a otro servidor
(`dns2`, `192.168.10.11`), que mantiene su propio fichero `db.es.asir.lan` con
su propio `SOA`:

1. **Corte de zona en `dns1` (`db.asir.lan`):**
   ```dns
   $ORIGIN es.asir.lan.
   @     IN NS nssub.es.asir.lan.
   nssub IN A  192.168.10.11
   ```
   El registro `nssub IN A 192.168.10.11` es un **registro *glue* (pegamento)**:
   como el nombre del servidor delegado (`nssub.es.asir.lan`) pertenece a la
   propia zona delegada, sin su IP en el padre existiría un bucle imposible de
   resolver (para saber la IP de `nssub.es.asir.lan` habría que preguntarle al
   propio `nssub.es.asir.lan`).
2. **Por qué se añade `forwarders {};` en la zona `asir.lan` de `dns1`:**
   `dns1` tiene `forwarders { 1.1.1.1; 9.9.9.9; }` en `named.conf.options`. En
   BIND 9, una zona maestra **hereda** los *forwarders* globales para sus
   subzonas delegadas salvo que se anulen explícitamente con `forwarders {};`.
   Sin esa línea, una consulta recursiva a `dns1` por `www.es.asir.lan` se
   enviaría a `1.1.1.1` (que devolvería `NXDOMAIN`) en lugar de seguir el corte
   `NS` hacia `192.168.10.11`.
3. **Diferencia en la respuesta según el tipo de consulta:**
   - Consulta directa a `dns2` (`@192.168.10.11`): responde con **`aa`** porque
     `dns2` es autoritativo de `es.asir.lan`.
   - Consulta iterativa a `dns1` (`@192.168.10.10 +norecurse`): `dns1` **no**
     devuelve `www.es.asir.lan`, sino la referencia `NS` en `AUTHORITY` y el
     *glue* en `ADDITIONAL`, sin `aa`.
   - Consulta recursiva a `dns1` (`@192.168.10.10`): `dns1` consulta por su
     cuenta a `dns2` siguiendo la delegación y entrega `192.168.10.70` al
     cliente (sin `aa`, porque actuó como resolver intermediario).

---

## 6. Transferencias de zona (AXFR/IXFR) y autenticación TSIG

Para garantizar redundancia en la zona padre (`asir.lan` y
`10.168.192.in-addr.arpa`), `dns2` actúa como **servidor esclavo (`secondary`)**:

1. Cuando `dns1` arranca o se incrementa el `Serial` de una zona, envía un
   mensaje **`DNS NOTIFY`** a `192.168.10.11` (`also-notify`).
2. `dns2` comprueba el `Serial` y abre una conexión **TCP/53** contra `dns1`
   para solicitar una transferencia completa (**`AXFR`**) o incremental
   (**`IXFR`**).
3. **Cómo protege TSIG (*Transaction Signature*, RFC 8945) la transferencia:**
   en lugar de confiar únicamente en la IP origen (fácil de suplantar en una
   LAN), ambos servidores comparten una clave simétrica `transfer-key` con
   algoritmo **`hmac-sha256`**. Cada petición y respuesta de transferencia lleva
   un registro criptográfico `TSIG` que incluye un **sello de tiempo** (margen
   por defecto ±300 segundos). Por eso ambos nodos ejecutan **`chrony`** (NTP):
   si sus relojes se desincronizan más de 5 minutos, BIND rechaza las
   transferencias con `BADTIME`.

---

## 7. Integración opcional con DHCP dinámico (DDNS)

Si combinas este entorno con el [laboratorio DHCP con Kea](../../dhcp-kea/README.md),
puedes añadir una segunda clave TSIG (`ddns-key`) y una directiva `update-policy`
en las zonas de `dns1` para que el demonio `kea-dhcp-ddns-server` envíe
actualizaciones dinámicas (`RFC 2136`) de registros `A` y `PTR` cada vez que un
cliente obtiene o libera una concesión DHCP.
