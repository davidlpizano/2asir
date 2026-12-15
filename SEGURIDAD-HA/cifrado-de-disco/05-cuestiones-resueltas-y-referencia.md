# 5. Cuestiones resueltas (C1–C10) y referencia rápida

[← Anterior: 4. Arranque y baja segura](04-arranque-crypttab-fstab-y-baja-segura.md) · [Índice](README.md)

A continuación se responden las **10 cuestiones oficiales de la práctica P9**, con especial profundidad en **C6, C9 y C10** (las de mayor peso en la rúbrica de evaluación).

---

## Bloque 1 — Contenedor LUKS2 y cabecera

### C1. La clave es de 512 bits pero el cifrado es AES-256. ¿Por qué?

El estándar AES admite claves de 128, 192 o 256 bits, pero el modo de operación **XTS** (*XEX-based tweaked-codebook mode with ciphertext stealing*, diseñado específicamente para almacenamiento en bloques) requiere **dos claves AES independientes de la misma longitud**:

- **256 bits** para cifrar el contenido de cada bloque con AES-256 (`K1`).
- **256 bits** para cifrar el valor *tweak* derivado del número de sector de 64 bits (`plain64`) (`K2`), garantizando que dos sectores con el mismo texto plano produzcan textos cifrados completamente distintos.

Por eso la clave de volumen reportada por `luksDump` y `dmsetup table` es de **512 bits (64 bytes)** = `256 + 256`, mientras que la fortaleza criptográfica efectiva frente a ataque directo sigue siendo **AES-256**.

---

### C2. ¿Qué información obtiene quien se lleva el disco con solo leer la cabecera? ¿Le basta para atacar?

Al inspeccionar los primeros 16 MiB en claro (`dd | strings` o `luksDump`), un atacante obtiene:

- Confirmación de que el disco usa **LUKS2** (no existe negación plausible).
- El **UUID** del contenedor, el algoritmo (`aes-xts-plain64`), el tamaño de clave (`512 bits`) y el *offset* de datos (`16777216` bytes).
- Cuántos **keyslots** están ocupados, sus **salts**, sus parámetros de derivación (`Argon2id`: tiempo, memoria, hilos), el número de `AF stripes` (`4000`), el *digest* `pbkdf2/sha256` de verificación y el material cifrado de cada *keyslot*.

**¿Le basta para atacar?**
Sí le permite lanzar un **ataque *offline* por diccionario o fuerza bruta** contra los *keyslots* (ya que tiene el *salt*, el material del *slot* y el *digest* para validar aciertos sin necesidad de la máquina original). Sin embargo, **no le basta para romper el cifrado** si las *passphrases* tienen buena entropía: `Argon2id` exige ~1 GiB de RAM y varios segundos por intento, neutralizando el paralelismo masivo de GPUs y ASICs, y el *keyfile* aleatorio de 64 bytes (512 bits de entropía) es computacionalmente inviable de adivinar.

---

## Bloque 2 — Capas `dm-crypt` y LVM

### C3. Relaciona el último número de `dmsetup table` con el `offset` de `luksDump`. ¿Cuánto mide `/dev/mapper/datos_cifrados` respecto a `/dev/sdb1` y por qué?

- En `dmsetup table datos_cifrados`, el último número es **`32768`** (expresado en sectores de **512 bytes**).
- En `luksDump`, el campo `Data segments → offset` es **`16777216 [bytes]`**.
- **Relación exacta:** `32768 sectores × 512 bytes/sector = 16.777.216 bytes = 16 MiB`.

En consecuencia, `/dev/mapper/datos_cifrados` mide exactamente **16 MiB menos** que `/dev/sdb1` (`4.190.208 − 32.768 = 4.157.440` sectores ≈ `1,982 GiB`). La razón es proteger la **cabecera LUKS2**: `dm-crypt` empieza a mapear los datos útiles a partir del sector `32768` para que las capas superiores (LVM y `ext4`) nunca puedan ver ni sobrescribir los 16 MiB donde viven los *keyslots* y el JSON de configuración.

---

### C4. Si la disposición fuera LUKS sobre LVM, ¿qué vería un atacante al examinar el disco que aquí no ve?

Con **LVM sobre LUKS** (la disposición usada aquí), el cuarto `grep` (`sudo grep -a -c "vg_seguro" /dev/sdb1`) devuelve **`0`** porque los metadatos de LVM están dentro del contenedor cifrado.

Si la disposición hubiera sido **LUKS sobre LVM**, la capa LVM estaría debajo y sin cifrar; un atacante que analizase `/dev/sdb` sin clave podría leer en claro:

- El nombre del Grupo de Volúmenes (`vg_seguro`).
- El número total de Volúmenes Lógicos, sus nombres descriptivos (`lv_proyectos`, `lv_backup`, o en producción `lv_rrhh`, `lv_nominas`, `lv_bd`) y sus tamaños exactos (`1 GiB`, `500 MiB`).
- Qué volúmenes están cifrados con LUKS y cuáles han quedado sin cifrar (por ejemplo, una partición *swap* expuesta).

---

## Bloque 3 — Claves, cabecera y revocación

### C5. ¿Por qué la revocación ha sido instantánea, sin recifrar 2 GB?

Porque LUKS separa la **clave maestra** (que cifra los 2 GiB de datos) de las **credenciales de usuario** (que solo cifran una copia de la clave maestra en su *keyslot*). Al ejecutar `cryptsetup luksKillSlot /dev/sdb1 1`, `cryptsetup` únicamente sobrescribe con ceros/datos aleatorios el área de ~256 KiB correspondiente a los 4000 *AF stripes* del *slot 1* y lo elimina del JSON de la cabecera. Los sectores de datos del volumen ni se leen ni se modifican.

---

### C6. *(Peso especial)* Explica por qué ha ocurrido el efecto secundario. ¿Qué habría que hacer para revocar de verdad una credencial comprometida?

**Por qué ha ocurrido:**
La copia de seguridad `/root/sdb1-cabecera.img` se creó **antes** de ejecutar `luksKillSlot /dev/sdb1 1`, por lo que contenía el *keyslot 1* (la Passphrase B) cifrando la **misma clave maestra** que sigue cifrando todos los sectores de datos del disco. Al ejecutar `luksHeaderRestore` con esa copia antigua, se restauró el *keyslot 1* intacto y, como la clave maestra nunca había cambiado, la Passphrase B volvió a descifrarla con éxito.

De forma análoga, incluso sin restaurar la cabecera nosotros mismos, **si el técnico de guardia o un atacante copió los primeros 16 MiB del disco antes de ser revocado**, podrá usar su copia antigua de la cabecera (`cryptsetup open --header copia.img /dev/sdb1 ...`) para abrir el disco indefinidamente si llega a acceder al soporte físico.

**Cómo revocar de verdad una credencial comprometida:**
1. **Rotar la clave maestra y recifrar el volumen** con `sudo cryptsetup reencrypt /dev/sdb1` (en LUKS2 puede hacerse incluso en línea): genera una clave maestra completamente nueva y vuelve a cifrar todos los sectores de datos.
2. **Destruir de forma segura todas las copias antiguas de la cabecera** (`shred -u`) para evitar restauraciones accidentales.
3. **Generar una nueva copia de seguridad limpia de la cabecera** tras finalizar el recifrado y verificar con `luksDump` los *keyslots* autorizados.

---

### C7. Una copia de cabecera, ¿es un dato sensible? ¿Dónde debe guardarse?

**Sí, es un dato altamente sensible**, aunque no sea un texto plano directo de los datos:
- Contiene los *keyslots* cifrados con la clave maestra: si alguien combina la copia de cabecera con una contraseña filtrada (incluso ya revocada en el disco) o realiza un ataque *offline*, puede descifrar el volumen.
- Además, si se pierde la cabecera del disco y no existe copia, los datos se pierden de forma irreversible.

**Dónde debe guardarse:**
- **Nunca en el propio volumen cifrado** (no podrías leerla si se daña la cabecera) ni en el mismo disco físico.
- En un **soporte externo cifrado y fuera de línea** (*offline*), o en un **gestor de secretos / caja fuerte corporativa** con control de acceso estricto y registro de auditoría, separado físicamente del servidor (aplicando el principio de la regla 3-2-1) y **actualizado cada vez que se roten o revoquen credenciales**.

---

## Bloque 4 — Arranque y desbloqueo desatendido

### C8. ¿Por qué se usa `UUID=` y no `/dev/sdb1`? ¿Es el mismo UUID que el del sistema de ficheros `ext4`?

- **Por qué `UUID=` y no `/dev/sdb1`:** los nombres de dispositivo del kernel (`/dev/sda`, `/dev/sdb`, `/dev/sdc`) **no son deterministas**: pueden cambiar entre reinicios si se conecta un disco USB, falla una controladora o cambia el orden de detección SATA/SCSI/NVMe. Si `/etc/crypttab` apuntara a `/dev/sdb1`, un cambio de orden provocaría fallos de apertura o, peor aún, operaciones sobre el disco equivocado. El `UUID` de la cabecera LUKS es inmutable y único para ese contenedor.
- **¿Es el mismo UUID que el de `ext4`?** **No.** Son dos capas distintas con identificadores independientes:
  - El **UUID de LUKS** (`cryptsetup luksUUID /dev/sdb1`, aquí `9f3c7e1a-4b82-4d19-a6f0-2e5c8b71d403`) identifica el contenedor cifrado en `/etc/crypttab`.
  - El **UUID de `ext4`** (`blkid /dev/vg_seguro/lv_proyectos`, aquí `3a81c4d2-7f90-4e21-9b56-c1d8e04f2a17`) identifica el sistema de ficheros creado dentro del volumen lógico tras descifrar.

---

### C9. *(Peso especial)* En esta VM la raíz no está cifrada. Si alguien se lleva los dos discos, ¿qué protección ofrece ahora LUKS? ¿En qué condición sería correcto este esquema?

**Qué protección ofrece ahora si roban ambos discos:**
**Ninguna (protección efectiva nula).** Como la partición raíz `/` no está cifrada, el fichero `/etc/cryptsetup-keys.d/datos_cifrados.key` reside en claro en el primer disco (`sda`). Un atacante con ambos discos solo tiene que montar `sda` desde un *Live USB* (o arrancar la propia máquina), leer el *keyfile* como `root` y abrir `/dev/sdb1` sin conocer ninguna contraseña. El único escenario donde seguiría protegiendo es si **solo** se sustrae o se envía a garantía el segundo disco (`sdb`) por separado.

**En qué condición sería correcto este esquema:**
Es completamente válido y una práctica estándar en servidores Linux **cuando la partición raíz `/` está cifrada** (y la partición *swap* también). En ese diseño en cadena:
1. Primero se desbloquea `/` (con *passphrase*, TPM2 o Clevis+Tang).
2. Solo una vez descifrada `/` queda accesible `/etc/cryptsetup-keys.d/datos_cifrados.key` (con permisos `0400` y propietario `root:root`), que desbloquea automáticamente los discos de datos secundarios sin pedir múltiples contraseñas.

---

### C10. *(Peso especial)* Un servidor de ficheros en un CPD remoto debe reiniciarse sin intervención tras las actualizaciones. Elige mecanismo y justifica qué amenaza cubres y cuál asumes.

**Mecanismo elegido:** **Clevis + Tang (NBDE — *Network-Bound Disk Encryption*)**, idealmente complementado con **Secure Boot** en el firmware del servidor y un **segundo servidor Tang redundante** (esquema *Shamir Secret Sharing* `sss` `t=1` entre dos Tang para alta disponibilidad).

*(Alternativa válida si no hay infraestructura de red dedicada: **TPM2 con PCR 7 + Secure Boot**, asumiendo el robo físico del servidor completo como riesgo residual).*

**Justificación técnica:**
- **Cumple el requisito operativo:** el servidor se reinicia solo tras actualizaciones del kernel o cortes eléctricos sin intervención manual (`dropbear-initramfs` e IPMI quedan descartados porque exigen una persona en cada reinicio).
- **Amenazas que cubre:**
  - **Robo de discos sueltos** (averiados, enviados a RMA o retirados del rack).
  - **Robo del servidor físico completo** fuera del CPD: al arrancarlo fuera de la red corporativa no puede contactar con el servidor Tang y los volúmenes permanecen cerrados (ventaja decisiva frente a TPM2 sin PIN).
  - **Sustitución de `/boot` o arranque manipulado**, si se combina con Secure Boot.
- **Amenazas y riesgos que asume (riesgo residual):**
  - **Dependencia de red y disponibilidad de Tang:** si el servidor Tang (o la red interna) cae durante un reinicio del servidor de ficheros, el desbloqueo automático fallará y habrá que recurrir al *keyslot* de emergencia con *passphrase* vía IPMI/KVM (se mitiga desplegando al menos dos servidores Tang independientes).
  - **Atacante dentro de la misma red interna del CPD:** si un atacante roba el servidor pero logra conectarlo a la misma VLAN con acceso al puerto HTTP de Tang, podrá desbloquearlo (se mitiga aislando Tang en una VLAN de gestión restringida con ACLs/cortafuegos por IP y MAC).
  - **Compromiso del sistema en marcha:** como en cualquier solución de cifrado en reposo, no protege frente a ataques remotos mientras el servidor está arrancado y los volúmenes montados.

---

## Lista de verificación de entregables (P9)

| # | Requisito de entrega del enunciado | Evidencia en esta documentación |
| --- | --- | --- |
| 1 | Salida de `luksDump` tras la parte 3 (`slots 0 y 2` ocupados, `slot 1` libre) | [Figura 3.3](03-gestion-claves-keyslots-y-cabecera.md#34-dejar-el-volumen-en-estado-limpio-entregable-1) (`img/07-luksdump-final-slots-0-y-2.png`) |
| 2 | Salida de `lsblk /dev/sdb` con la pila completa montada y `dmsetup table datos_cifrados` | [Figura 2.1](02-capas-dmcrypt-lvm-y-verificacion.md#23-creación-de-lvm-y-sistema-de-ficheros-ext4) (`img/03-dmsetup-lsblk-lvm.png`) |
| 3 | Las cuatro salidas de `grep` del apartado 2.4 | [Figura 2.2](02-capas-dmcrypt-lvm-y-verificacion.md#24-verificación-experimental-de-que-el-cifrado-es-real) (`img/04-verificacion-grep-cifrado.png`) |
| 4 | Contenido de `/etc/crypttab`, `/etc/fstab` (4.4) y salida de `journalctl` tras reinicio | [Figura 4.1](04-arranque-crypttab-fstab-y-baja-segura.md#paso-2-desbloqueo-automático-con-keyfile-y-verificación-tras-reinicio-entregable-4) (`img/08-crypttab-fstab-systemd-journalctl.png`) |
| 5 | Respuestas razonadas a **C1–C10** (con foco en C6, C9 y C10) | Este documento ([C1–C10](#bloque-1--contenedor-luks2-y-cabecera)) |

---

## Chuleta rápida de comandos LUKS2

```bash
# Crear e inspeccionar
sudo cryptsetup luksFormat --type luks2 /dev/sdb1
sudo cryptsetup luksDump /dev/sdb1
sudo cryptsetup luksUUID /dev/sdb1

# Abrir, comprobar y cerrar
sudo cryptsetup open /dev/sdb1 datos_cifrados
sudo cryptsetup status datos_cifrados
sudo dmsetup table datos_cifrados
sudo cryptsetup close datos_cifrados

# Gestión de keyslots y cabecera
sudo cryptsetup luksAddKey /dev/sdb1 [ruta-keyfile]
sudo cryptsetup open --test-passphrase -v /dev/sdb1 [--key-file ruta]
sudo cryptsetup luksKillSlot /dev/sdb1 <num_slot>
sudo cryptsetup luksHeaderBackup /dev/sdb1 --header-backup-file /ruta/backup.img
sudo cryptsetup luksHeaderRestore /dev/sdb1 --header-backup-file /ruta/backup.img

# Recifrado real, borrado criptográfico y benchmark
sudo cryptsetup reencrypt /dev/sdb1
sudo cryptsetup erase /dev/sdb1
cryptsetup benchmark
```

---

[← Anterior: 4. Arranque y baja segura](04-arranque-crypttab-fstab-y-baja-segura.md) · [Índice](README.md)
