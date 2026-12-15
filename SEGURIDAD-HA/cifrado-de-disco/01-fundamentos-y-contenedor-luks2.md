# 1. Fundamentos de cifrado en reposo y contenedor LUKS2

[← Volver al índice](README.md) · [Siguiente: 2. Capas dm-crypt, LVM y verificación →](02-capas-dmcrypt-lvm-y-verificacion.md)

## 1.1 Las tres piezas del cifrado en Linux

En Linux el cifrado de bloques no lo hace un único programa monolítico, sino tres componentes bien diferenciados:

| Pieza | Dónde vive | Qué hace |
| --- | --- | --- |
| **`dm-crypt`** | Kernel (*device-mapper*) | Cifra y descifra sectores al vuelo. No almacena metadatos en disco: necesita recibir la clave de volumen en cada apertura. |
| **LUKS** | Formato en disco | Cabecera estandarizada al principio del dispositivo que guarda los parámetros criptográficos y la **clave maestra** cifrada en uno o varios *keyslots*. |
| **`cryptsetup`** | Espacio de usuario | Herramienta CLI que lee/escribe la cabecera LUKS, deriva la clave desde la credencial del usuario y configura el mapeo en `dm-crypt`. |

> [!NOTE]
> `dm-crypt` puede funcionar sin LUKS (modo *plain*), pero al carecer de cabecera no admite múltiples credenciales, no permite cambiar la contraseña sin recifrar todo el disco y tampoco detecta si la clave introducida es errónea antes de montar.

## 1.2 Qué protege LUKS y qué NO protege

LUKS implementa **cifrado en reposo** (*encryption at rest*). Su objetivo es proteger la confidencialidad de los datos cuando el volumen está **cerrado**:

- Robo o extravío de un portátil, servidor o disco duro suelto.
- Sustracción de un equipo apagado.
- Retirada de discos averiados o envío a garantía / reciclaje sin borrado físico lento.

Por el contrario, **NO protege frente a**:

1. **Un atacante con acceso al sistema en marcha:** una vez abierto el volumen, `/dev/mapper/datos_cifrados` entrega los datos en claro al sistema de ficheros.
2. **Malware o un usuario `root` malicioso** ejecutándose dentro del sistema operativo activo.
3. **Manipulación maliciosa de datos (integridad):** `AES-XTS` proporciona confidencialidad, no integridad autenticada; si alguien altera un sector en disco, se descifra como ruido sin alerta criptográfica (para integridad habría que añadir `dm-integrity` o `AEAD`).
4. **Manipulación del arranque sin cifrar (*evil maid*):** el *firmware*, GRUB, el kernel y el `initramfs` en `/boot` arrancan sin cifrar y requieren **Secure Boot + arranque medido con TPM2**.

## 1.3 Comparativa LUKS1 frente a LUKS2

| Característica | LUKS1 | LUKS2 *(por defecto actual)* |
| --- | --- | --- |
| **Número de *keyslots*** | 8 | 32 |
| **Función de derivación (KDF)** | `PBKDF2` | **`Argon2id`** (resistente a ataques con GPU/ASIC por su alto coste en RAM) |
| **Cabecera en disco** | Binaria, 1 copia (~2 MiB) | Binaria + **JSON**, 2 copias redundantes (**16 MiB**) |
| **Tokens de desbloqueo** | No | Sí (`TPM2`, `FIDO2`, `Clevis`) |
| **Recifrado en línea** | No | Sí (`cryptsetup reencrypt`) |

---

## 1.4 Creación del contenedor LUKS2 e inspección de cabecera

### Requisitos previos de laboratorio

- VM Ubuntu Server 24.04 LTS / Debian 12–13 con **≥ 2 GiB de RAM** (necesaria para calibrar `Argon2id` sin degradar el tiempo de apertura).
- Segundo disco virtual vacío de **2 GiB** (`/dev/sdb`), verificado previamente con `lsblk`.
- Paquetes instalados: `sudo apt update && sudo apt install -y cryptsetup lvm2`.
- Instantánea previa de la VM antes de modificar `/etc/crypttab` y `/etc/fstab`.

### Paso 1: Particionado GPT y formateo LUKS2

Creamos una tabla GPT con una única partición que ocupa todo el disco (`1MiB` a `100%`) y la inicializamos como contenedor LUKS2:

```bash
sudo parted -s /dev/sdb mklabel gpt mkpart datos 1MiB 100%
sudo cryptsetup luksFormat --type luks2 /dev/sdb1
```

Al confirmar con `YES` en mayúsculas e introducir la **passphrase A** (administrador principal), `luksFormat` realiza exactamente tres acciones sin cifrar todavía los sectores de datos:

1. Genera aleatoriamente la **clave maestra** (*volume key*, 512 bits).
2. Deriva una clave temporal desde la *passphrase A* con `Argon2id` y cifra la clave maestra dentro del **keyslot 0**.
3. Escribe la cabecera LUKS2 (16 MiB) al inicio de `/dev/sdb1`.

### Paso 2: Inspección con `blkid` y `cryptsetup luksDump`

```bash
sudo blkid /dev/sdb1
sudo cryptsetup luksDump /dev/sdb1
```

[![Creación del contenedor LUKS2, blkid y luksDump inicial](img/01-luksformat-blkid-luksdump.png)](img/01-luksformat-blkid-luksdump.png)
*Figura 1.1 — Particionado de `/dev/sdb`, formateo con `luksFormat --type luks2`, identificación `crypto_LUKS` con `blkid` e inspección completa de la cabecera mediante `cryptsetup luksDump`.*

#### Interpretación de los campos clave de `luksDump`

| Campo | Valor observado | Significado técnico |
| --- | --- | --- |
| `Version` | `2` | Formato LUKS2 moderno. |
| `UUID` | `9f3c7e1a-4b82-4d19-a6f0-2e5c8b71d403` | Identificador único del contenedor LUKS (se usa en `/etc/crypttab`). |
| `Data segments → offset` | `16777216 [bytes]` | Los datos cifrados comienzan exactamente en el **byte 16 MiB** (`16 × 1024 × 1024`); todo lo anterior corresponde a la cabecera LUKS2. |
| `cipher` | `aes-xts-plain64` | Algoritmo AES en modo XTS; el vector de inicialización (*tweak*) de cada sector es su número de sector de 64 bits. |
| `Keyslots → 0 → Key` | `512 bits` | Tamaño de la clave maestra (en XTS se divide en dos subclaves de 256 bits: una para AES-256 y otra para el *tweak*). |
| `PBKDF` | `argon2id` | Función de derivación resistente a fuerza bruta en GPU (`Time cost: 6`, `Memory: 1048576 KiB`, `Threads: 4`), calibrada para tardar ~2 s por intento. |
| `AF stripes` | `4000` | Difusor antiforense (*Anti-Forensic Splitter*): reparte la clave del *slot* en 4000 bloques para que destruir un solo bloque haga irrecuperable el *keyslot*. |
| `Digests` | `pbkdf2 / sha256` | Huella de la clave maestra que permite comprobar al vuelo si la credencial introducida la ha descifrado correctamente. |

### Paso 3: Comprobación de que la cabecera está en claro

Los metadatos de la cabecera LUKS2 **no están cifrados** (necesitan ser legibles para saber cómo descifrar los *keyslots*):

```bash
sudo dd if=/dev/sdb1 bs=1M count=1 status=none | strings | head -c 1500
```

[![Lectura en claro de la firma LUKS y metadatos JSON de la cabecera](img/02-cabecera-strings-json.png)](img/02-cabecera-strings-json.png)
*Figura 1.2 — Firma binaria `LUKS`, UUID y bloque JSON en texto claro al principio de `/dev/sdb1`.*

> [!TIP]
> **Resumen C1 y C2** *(desarrollo completo en [05-cuestiones-resueltas-y-referencia.md](05-cuestiones-resueltas-y-referencia.md))*:
> - **C1:** La clave es de **512 bits** porque el modo **XTS** necesita **dos claves AES-256 independientes** (256 bits para el cifrado del bloque y 256 bits para el *tweak* del sector).
> - **C2:** Quien lee la cabecera obtiene el algoritmo, número de *keyslots* activos, *salts*, parámetros de `Argon2id` y UUID; **eso le permite montar un ataque offline por diccionario/fuerza bruta**, pero **no le basta por sí solo** si las *passphrases* tienen alta entropía gracias al coste en RAM y tiempo de `Argon2id`.

---

[← Volver al índice](README.md) · [Siguiente: 2. Capas dm-crypt, LVM y verificación →](02-capas-dmcrypt-lvm-y-verificacion.md)
