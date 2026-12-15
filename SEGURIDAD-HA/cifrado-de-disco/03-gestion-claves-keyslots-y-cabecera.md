# 3. Gestión de claves: *keyslots*, *keyfile*, cabecera y revocación

[← Anterior: 2. Capas dm-crypt y LVM](02-capas-dmcrypt-lvm-y-verificacion.md) · [Índice](README.md) · [Siguiente: 4. Arranque y baja segura →](04-arranque-crypttab-fstab-y-baja-segura.md)

## 3.1 Jerarquía criptográfica de dos niveles

LUKS **nunca cifra los datos directamente con tu contraseña**. En su lugar emplea una arquitectura de dos niveles:

```mermaid
flowchart LR
    PA["Passphrase A<br/>(Admin)"] -->|Argon2id| S0["Keyslot 0"]
    PB["Passphrase B<br/>(Técnico guardia)"] -->|Argon2id| S1["Keyslot 1"]
    KF["Keyfile<br/>(64 B /dev/urandom)"] -->|Argon2id| S2["Keyslot 2"]
    S0 --> MK["CLAVE MAESTRA<br/>(512 bits)"]
    S1 --> MK
    S2 --> MK
    MK -->|AES-256-XTS| DATA["Sectores de datos cifrados<br/>(/dev/sdb1 a partir de 16 MiB)"]
```

De este diseño se derivan cuatro consecuencias fundamentales:

1. **Añadir o cambiar credenciales es instantáneo:** solo se cifra o sobrescribe un *keyslot* pequeño; los gigabytes o terabytes de datos no se tocan.
2. **Múltiples credenciales independientes:** cada administrador o mecanismo automático tiene su propio *keyslot* revocable por separado.
3. **Sin cabecera no hay datos:** aunque conozcas la *passphrase A*, si los *keyslots* se corrompen o borran, la clave maestra desaparece y el volumen es irrecuperable.
4. **Revocar un *keyslot* NO cambia la clave maestra:** si alguien conserva una copia anterior de la cabecera, esa credencial revocada seguirá pudiendo descifrar la clave maestra.

---

## 3.2 Alta de credenciales (*Passphrase B* y *Keyfile*) y copia de cabecera

Añadimos la **Passphrase B** (técnico de guardia, *slot 1*) y un **Keyfile aleatorio de 64 bytes** con permisos estrictos `400` en `/etc/cryptsetup-keys.d/` (*slot 2*), comprobamos cada credencial sin abrir el volumen (`--test-passphrase -v`) y guardamos una copia de la cabecera de 16 MiB:

```bash
# Passphrase B (slot 1)
sudo cryptsetup luksAddKey /dev/sdb1

# Keyfile para desbloqueo automático (slot 2)
sudo install -d -m 700 /etc/cryptsetup-keys.d
sudo dd if=/dev/urandom of=/etc/cryptsetup-keys.d/datos_cifrados.key bs=64 count=1
sudo chmod 400 /etc/cryptsetup-keys.d/datos_cifrados.key
sudo cryptsetup luksAddKey /dev/sdb1 /etc/cryptsetup-keys.d/datos_cifrados.key

# Comprobar qué keyslot desbloquea cada credencial
sudo cryptsetup open --test-passphrase -v /dev/sdb1
sudo cryptsetup open --test-passphrase -v /dev/sdb1 --key-file /etc/cryptsetup-keys.d/datos_cifrados.key

# Copia de seguridad de la cabecera completa (16 MiB)
sudo cryptsetup luksHeaderBackup /dev/sdb1 --header-backup-file /root/sdb1-cabecera.img
sudo ls -lh /root/sdb1-cabecera.img
```

[![Alta de keyslots 1 y 2, pruebas con --test-passphrase y copia de cabecera](img/05-keyslots-add-test-backup.png)](img/05-keyslots-add-test-backup.png)
*Figura 3.1 — Verificación de los tres slots activos (`Key slot 0`, `1` y `2 unlocked`) y creación de `/root/sdb1-cabecera.img` (16 MiB, permisos `0400`).*

---

## 3.3 Revocación, simulación de desastre y el efecto secundario

### Paso 1: Revocar la credencial del técnico de guardia (slot 1)

```bash
sudo cryptsetup luksKillSlot /dev/sdb1 1
sudo cryptsetup open --test-passphrase -v /dev/sdb1   # Con B: falla (código -2)
```

La revocación es instantánea (**C5**) porque únicamente sobrescribe y libera el *keyslot 1* (con sus 4000 *AF stripes*), sin recifrar los 2 GiB de datos.

### Paso 2: Destrucción de la cabecera y recuperación desde backup

Cerramos la pila de arriba abajo, destruimos los 16 MiB iniciales con `dd if=/dev/zero`, verificamos que el volumen queda inutilizable (`is not a valid LUKS device`) y restauramos la cabecera:

```bash
# Cierre ordenado de la pila
sudo umount /srv/proyectos
sudo vgchange -an vg_seguro
sudo cryptsetup close datos_cifrados

# Simulación de desastre: borrado de los primeros 16 MiB
sudo dd if=/dev/zero of=/dev/sdb1 bs=1M count=16
sudo cryptsetup open /dev/sdb1 datos_cifrados   # Falla: no es un dispositivo LUKS válido

# Restauración y comprobación de datos íntegros
sudo cryptsetup luksHeaderRestore /dev/sdb1 --header-backup-file /root/sdb1-cabecera.img
sudo cryptsetup open /dev/sdb1 datos_cifrados
sudo vgchange -ay vg_seguro
sudo mount /dev/vg_seguro/lv_proyectos /srv/proyectos
cat /srv/proyectos/nota.txt
```

### Paso 3: Comprobación del efecto secundario crítico

```bash
sudo cryptsetup open --test-passphrase -v /dev/sdb1   # Prueba con Passphrase B
# Resultado: Key slot 1 unlocked. Command successful.
```

[![Revocación de slot 1, destrucción de cabecera, restauración y efecto secundario](img/06-desastre-restauracion-efecto-secundario.png)](img/06-desastre-restauracion-efecto-secundario.png)
*Figura 3.2 — Simulación completa de pérdida de cabecera, recuperación de `nota.txt` y demostración del efecto secundario: al restaurar una copia anterior, la credencial revocada (slot 1) vuelve a abrir el volumen.*

> [!CAUTION]
> **¿Por qué ha vuelto a funcionar la Passphrase B? (C6 — peso especial en evaluación)**
> Porque `luksKillSlot` **solo borró el slot 1**, manteniendo intacta la misma **clave maestra** que cifra los sectores de datos. Como `/root/sdb1-cabecera.img` se generó antes de revocar el slot 1, aún contenía la copia cifrada de esa misma clave maestra para la Passphrase B.
>
> Para **revocar de verdad** una credencial comprometida (o si un antiguo empleado pudo copiar la cabecera) es obligatorio **rotar la clave maestra y recifrar el volumen** con `sudo cryptsetup reencrypt /dev/sdb1`, destruir todas las copias antiguas de la cabecera y generar un nuevo *backup*.

---

## 3.4 Dejar el volumen en estado limpio (Entregable #1)

Volvemos a eliminar el *slot 1*, borramos el *backup* obsoleto y generamos una copia nueva y limpia. Comprobamos con `luksDump` que **únicamente los slots `0` y `2` están ocupados y el `1` queda libre**:

```bash
sudo cryptsetup luksKillSlot /dev/sdb1 1
sudo rm /root/sdb1-cabecera.img
sudo cryptsetup luksHeaderBackup /dev/sdb1 --header-backup-file /root/sdb1-cabecera-limpia.img
sudo cryptsetup luksDump /dev/sdb1
```

[![Salida final de luksDump con slots 0 y 2 ocupados y slot 1 libre](img/07-luksdump-final-slots-0-y-2.png)](img/07-luksdump-final-slots-0-y-2.png)
*Figura 3.3 — Estado final exigido tras la parte 3 (Entregable #1): `Keyslots: 0 2` activos (`Passphrase A` y `Keyfile`) y `slot 1` libre.*

---

[← Anterior: 2. Capas dm-crypt y LVM](02-capas-dmcrypt-lvm-y-verificacion.md) · [Índice](README.md) · [Siguiente: 4. Arranque y baja segura →](04-arranque-crypttab-fstab-y-baja-segura.md)
