# 4. Arranque automático (`crypttab`/`fstab`), baja segura y ampliaciones

[← Anterior: 3. Gestión de claves y cabecera](03-gestion-claves-keyslots-y-cabecera.md) · [Índice](README.md) · [Siguiente: 5. Cuestiones C1–C10 y referencia →](05-cuestiones-resueltas-y-referencia.md)

## 4.1 Cadena de arranque y riesgo *evil maid*

```mermaid
flowchart TD
    FW["Firmware (UEFI / BIOS)"] --> GRUB["GRUB (ESP y /boot SIN cifrar)"]
    GRUB --> INIT["Kernel + initramfs<br/>(Abre volúmenes críticos: raíz / y swap)"]
    INIT --> SYSD["systemd (en raíz real)"]
    SYSD --> GEN["systemd-cryptsetup-generator<br/>(Lee /etc/crypttab)"]
    GEN --> UNIT["systemd-cryptsetup@datos_cifrados.service<br/>(Abre /dev/sdb1 → /dev/mapper/datos_cifrados)"]
    UNIT --> LVM["LVM activa vg_seguro"]
    LVM --> FSTAB["/etc/fstab monta /srv/proyectos"]
```

Dos principios críticos del arranque cifrado:

1. **Siempre existe una base sin cifrar:** el kernel y el `initramfs` contienen el código que solicita la clave. Un atacante con acceso físico podría sustituirlos para capturar la *passphrase* (**ataque *evil maid***). La defensa no es cifrar más, sino activar **Secure Boot** y **arranque medido con TPM2**.
2. **El momento de apertura importa:** modificar `/etc/crypttab` para la partición raíz exige regenerar el `initramfs` (`sudo update-initramfs -u` en Debian/Ubuntu o `dracut -f` en RHEL). En cambio, los volúmenes de datos secundarios (como `/srv/proyectos`) los abre `systemd` tras montar la raíz y **no requieren regenerar `initramfs`**.

---

## 4.2 Configuración de `/etc/crypttab` y `/etc/fstab`

### Estructura de `/etc/crypttab`

| Campo | Ejemplo | Significado |
| --- | --- | --- |
| `nombre` | `datos_cifrados` | Nombre del dispositivo en `/dev/mapper/`. |
| `dispositivo` | `UUID=9f3c7e1a-4b82-4d19-a6f0-2e5c8b71d403` | Contenedor LUKS identificado **siempre por `UUID=`** (`cryptsetup luksUUID /dev/sdb1`), nunca por `/dev/sdb1`. |
| `clave` | `none` o `/etc/cryptsetup-keys.d/datos_cifrados.key` | `none` pregunta interactivamente en consola; una ruta abre automáticamente con *keyfile*. |
| `opciones` | `luks,nofail` | `nofail` evita que el sistema caiga en modo emergencia si el disco no está presente. Otras útiles: `discard` (TRIM en SSD, filtra bloques libres), `noauto`, `tries=`, `timeout=`, `tpm2-device=auto`, `_netdev`. |

Plantillas sanitizadas listas para consultar en [`ejemplos/crypttab.example`](ejemplos/crypttab.example) y [`ejemplos/fstab.example`](ejemplos/fstab.example).

### Paso 1: Prueba en caliente antes de reiniciar (modo `none`)

```bash
sudo cryptsetup luksUUID /dev/sdb1
# Añadir a /etc/crypttab:
# datos_cifrados  UUID=9f3c7e1a-4b82-4d19-a6f0-2e5c8b71d403  none  luks,nofail
# Añadir a /etc/fstab:
# /dev/mapper/vg_seguro-lv_proyectos  /srv/proyectos  ext4  defaults,nofail  0  2

# Cerrar manualmente y probar la unidad generada por systemd
sudo umount /srv/proyectos && sudo vgchange -an vg_seguro && sudo cryptsetup close datos_cifrados
sudo systemctl daemon-reload
systemctl cat systemd-cryptsetup@datos_cifrados.service
sudo systemctl start systemd-cryptsetup@datos_cifrados.service
sudo mount -a
findmnt /srv/proyectos
```

> [!TIP]
> Con `nofail`, el arranque continúa sin bloquearse: si la petición de contraseña queda tapada por el *login* gráfico o TTY, basta con iniciar sesión y ejecutar `sudo systemd-tty-ask-password-agent --query` seguido de `sudo mount -a`.

### Paso 2: Desbloqueo automático con *keyfile* y verificación tras reinicio (Entregable #4)

Sustituimos `none` por `/etc/cryptsetup-keys.d/datos_cifrados.key` en `/etc/crypttab`, reiniciamos la VM y comprobamos el montaje automático y los registros de `systemd-cryptsetup`:

```bash
cat /etc/crypttab
grep vg_seguro /etc/fstab
findmnt /srv/proyectos
journalctl -b -u systemd-cryptsetup@datos_cifrados.service --no-pager
```

[![Verificación de crypttab, fstab, findmnt y journalctl tras reinicio automático](img/08-crypttab-fstab-systemd-journalctl.png)](img/08-crypttab-fstab-systemd-journalctl.png)
*Figura 4.1 — Contenido de `/etc/crypttab`, `/etc/fstab`, montaje activo con `findmnt /srv/proyectos` y log de `systemd-cryptsetup@datos_cifrados.service` tras reiniciar (Entregable #4).*

---

## 4.3 Desbloqueo desatendido en servidores de producción

Cuando un servidor tiene la **raíz cifrada** (condición imprescindible para que un *keyfile* en `/etc/cryptsetup-keys.d/` esté realmente protegido, **C9**), alguien o algo debe abrir la partición raíz al reiniciar:

| Mecanismo | Funcionamiento | Protege frente a | Punto débil |
| --- | --- | --- | --- |
| **Passphrase por consola / IPMI / KVM** | Introducción manual de contraseña. | Robo de disco o de servidor completo. | Requiere intervención humana en cada reinicio. |
| **`dropbear-initramfs`** | Servidor SSH mínimo en `initramfs` para teclear la clave en remoto. | Robo de disco o de servidor completo. | Sigue siendo manual; las claves de host SSH del `initramfs` residen en `/boot` sin cifrar. |
| **Keyfile en USB** | El `initramfs` lee la clave desde un pendrive. | Robo del disco suelto. | El USB suele quedarse permanentemente enchufado al servidor. |
| **TPM2 (`systemd-cryptenroll`)** | Sella la clave en el chip TPM2 y solo la libera si las mediciones de arranque (`PCR 7`, Secure Boot) no han sido alteradas. | Robo del disco suelto y manipulación del arranque (*evil maid*). | Si roban la máquina entera, arranca y descifra sola (se mitiga añadiendo PIN). |
| **Clevis + Tang (NBDE)** | *Network-Bound Disk Encryption*: reconstruye la clave cooperando con un servidor **Tang** en la red interna del CPD. | Robo del disco o del servidor entero (fuera de la red del CPD no arranca). | Dependencia de disponibilidad de Tang; no protege contra un atacante dentro de la misma red interna. |

---

## 4.4 Baja segura del disco (borrado criptográfico)

Para retirar un disco cifrado (especialmente **SSD/NVMe**, donde la sobrescritura con `dd` no garantiza borrar bloques remapeados por *wear-leveling*), el método estándar es el **borrado criptográfico** (`cryptsetup erase`), que destruye todos los *keyslots* en menos de un segundo:

```bash
sudo sed -i '/datos_cifrados/d' /etc/crypttab
sudo sed -i '/vg_seguro-lv_proyectos/d' /etc/fstab
sudo umount /srv/proyectos
sudo vgchange -an vg_seguro
sudo cryptsetup close datos_cifrados
sudo systemctl daemon-reload

# Destrucción instantánea de todos los keyslots
sudo cryptsetup erase /dev/sdb1
sudo cryptsetup luksDump /dev/sdb1
sudo cryptsetup open /dev/sdb1 datos_cifrados   # Falla: No usable keyslot is available.

# Imprescindible: destruir también todas las copias de cabecera y el keyfile
sudo shred -u /root/sdb1-cabecera-limpia.img /etc/cryptsetup-keys.d/datos_cifrados.key
```

[![Baja segura del volumen mediante cryptsetup erase y destrucción de copias](img/09-baja-segura-cryptsetup-erase.png)](img/09-baja-segura-cryptsetup-erase.png)
*Figura 4.2 — Retirada limpia de `/etc/crypttab` y `/etc/fstab`, cierre ordenado, borrado criptográfico con `cryptsetup erase /dev/sdb1` y destrucción de copias de cabecera.*

> [!WARNING]
> El borrado criptográfico **solo es efectivo si se destruyen también todas las copias de respaldo de la cabecera** (`sdb1-cabecera*.img`). Si sobrevive una sola copia, el volumen sigue siendo completamente recuperable con `luksHeaderRestore`.

---

## 4.5 Ampliaciones avanzadas (nivel sobresaliente)

### 1. Comparativa de rendimiento (`cryptsetup benchmark`)

```bash
cryptsetup benchmark
```

[![Benchmark de algoritmos de cifrado y funciones KDF con cryptsetup benchmark](img/10-cryptsetup-benchmark.png)](img/10-cryptsetup-benchmark.png)
*Figura 4.3 — Rendimiento comparado de `PBKDF2`, `Argon2id` (~1 GiB RAM, 4 hilos) y cifrados de bloque: `aes-xts 512b` aprovecha la aceleración por hardware **AES-NI** alcanzando ~2,5 GiB/s con mínimo impacto en CPU.*

### 2. Revocación real mediante recifrado en línea (`cryptsetup reencrypt`)

```bash
# Genera una nueva clave maestra aleatoria y recifra los sectores de datos
# Las copias antiguas de la cabecera dejan de servir permanentemente
sudo cryptsetup reencrypt /dev/sdb1
```

### 3. Desbloqueo vinculado a hardware con TPM2 (`systemd-cryptenroll`)

```bash
# Tras habilitar TPM 2.0 en VirtualBox 7 (Configuración → Sistema)
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/sdb1
# En /etc/crypttab: añadir opción tpm2-device=auto
# Verificar el nuevo keyslot y el objeto "Tokens: 0: systemd-tpm2" en luksDump
sudo cryptsetup luksDump /dev/sdb1
```

### 4. Desbloqueo vinculado a red con Clevis + Tang (NBDE)

```bash
# En el servidor Tang (red interna del CPD):
sudo apt install -y tang && sudo systemctl enable --now tangd.socket

# En el servidor cliente con LUKS2:
sudo apt install -y clevis clevis-luks clevis-systemd
sudo clevis luks bind -d /dev/sdb1 tang '{"url":"http://10.0.10.50"}'
# Si el servidor Tang se apaga o el disco sale de la red del CPD, el volumen no se abre
```

---

[← Anterior: 3. Gestión de claves y cabecera](03-gestion-claves-keyslots-y-cabecera.md) · [Índice](README.md) · [Siguiente: 5. Cuestiones C1–C10 y referencia →](05-cuestiones-resueltas-y-referencia.md)
