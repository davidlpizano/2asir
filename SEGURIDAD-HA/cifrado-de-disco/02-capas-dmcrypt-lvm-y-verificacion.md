# 2. Capas de almacenamiento: `dm-crypt`, LVM y verificación real

[← Anterior: 1. Fundamentos y LUKS2](01-fundamentos-y-contenedor-luks2.md) · [Índice](README.md) · [Siguiente: 3. Gestión de claves y cabecera →](03-gestion-claves-keyslots-y-cabecera.md)

## 2.1 La pila de almacenamiento (*LVM sobre LUKS*)

Cada capa de la pila Linux expone un dispositivo de bloques estándar a la capa superior, que desconoce completamente lo que ocurre debajo:

```mermaid
flowchart TD
    MP["/srv/proyectos<br/>(Punto de montaje)"] --> FS["ext4<br/>(Sistema de ficheros)"]
    FS --> LV["/dev/vg_seguro/lv_proyectos (1 GiB)<br/>/dev/vg_seguro/lv_backup (500 MiB)<br/>(Volúmenes lógicos LVM)"]
    LV --> DM["/dev/mapper/datos_cifrados<br/>(Dispositivo en claro — dm-crypt)"]
    DM -. "Frontera criptográfica: arriba en claro / abajo cifrado" .- PART["/dev/sdb1<br/>(Contenedor LUKS2: cabecera 16 MiB + datos cifrados)"]
    PART --> DISK["/dev/sdb<br/>(Disco físico / virtual 2 GiB)"]
```

### Decisión de diseño: orden de las capas

| Disposición | Ventajas | Inconvenientes |
| --- | --- | --- |
| **LVM sobre LUKS** *(elegida en esta práctica y por los instaladores)* | Un **único desbloqueo** abre todos los volúmenes lógicos (incluyendo *swap*). Los **metadatos de LVM quedan cifrados** y ocultos. | Todos los LVs comparten la misma clave maestra. Para añadir otro disco al VG hay que cifrarlo también. |
| **LUKS sobre LVM** | Permite claves independientes por volumen lógico y dejar volúmenes sin cifrar. | Exige un desbloqueo por cada LV. Los nombres, número y tamaños de los LVs son visibles sin clave. |
| **RAID (`md`)** | Siempre **debajo de LUKS**: los datos se cifran una sola vez (no una por disco) y la reconstrucción del RAID no depende de claves. | — |

---

## 2.2 Apertura del contenedor y tabla real del kernel (`dmsetup table`)

Abrimos `/dev/sdb1` mapeándolo como `/dev/mapper/datos_cifrados` e inspeccionamos la configuración cargada en el kernel:

```bash
sudo cryptsetup open /dev/sdb1 datos_cifrados
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT /dev/sdb
sudo cryptsetup status datos_cifrados
sudo dmsetup table datos_cifrados
```

La salida exacta de `dmsetup table datos_cifrados` es:

```text
0 4157440 crypt aes-xts-plain64 :64:logon:cryptsetup:9f3c7e1a-4b82-4d19-a6f0-2e5c8b71d403-d0 0 8:17 32768
```

### Desglose campo a campo

| Posición | Valor | Significado |
| --- | --- | --- |
| 1 | `0` | Sector inicial del dispositivo mapeado (`/dev/mapper/datos_cifrados`). |
| 2 | `4157440` | **Longitud útil en sectores de 512 B** (`4.157.440 × 512 = 2.128.609.280 B ≈ 1,982 GiB`). |
| 3 | `crypt` | Destino (*target*) del *device-mapper* (`dm-crypt`). |
| 4 | `aes-xts-plain64` | Algoritmo y modo de cifrado activos. |
| 5 | `:64:logon:cryptsetup:<uuid>-d0` | Referencia a la clave de 64 bytes (512 bits) almacenada en el **llavero del kernel** (*kernel keyring*), no visible en texto claro. |
| 6 | `0` | Desplazamiento del vector de inicialización (IV offset). |
| 7 | `8:17` | Dispositivo de bloques subyacente (*major:minor* de `/dev/sdb1`). |
| 8 | `32768` | **Desplazamiento inicial en sectores** donde empiezan los datos cifrados en `/dev/sdb1`. |

> [!IMPORTANT]
> **Relación matemática exacta (C3):**
> `32768 sectores × 512 bytes/sector = 16.777.216 bytes = 16 MiB`, que coincide al byte con el `offset: 16777216 [bytes]` de `luksDump`. Por eso `/dev/mapper/datos_cifrados` mide exactamente **16 MiB menos** que `/dev/sdb1`: la cabecera LUKS2 queda fuera del dispositivo mapeado en claro para impedir que el sistema de ficheros o LVM la sobrescriban.

---

## 2.3 Creación de LVM y sistema de ficheros `ext4`

Sobre el dispositivo descifrado `/dev/mapper/datos_cifrados` creamos el Volumen Físico (`PV`), el Grupo de Volúmenes (`vg_seguro`), dos Volúmenes Lógicos (`lv_proyectos` de `1 GiB` y `lv_backup` de `500 MiB`), formateamos `lv_proyectos` en `ext4` y lo montamos en `/srv/proyectos`:

```bash
sudo pvcreate /dev/mapper/datos_cifrados
sudo vgcreate vg_seguro /dev/mapper/datos_cifrados
sudo lvcreate -L 1G -n lv_proyectos vg_seguro
sudo lvcreate -L 500M -n lv_backup vg_seguro
sudo mkfs.ext4 /dev/vg_seguro/lv_proyectos
sudo mkdir -p /srv/proyectos
sudo mount /dev/vg_seguro/lv_proyectos /srv/proyectos
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT /dev/sdb
```

[![Apertura dm-crypt, dmsetup table, pila LVM completa y lsblk](img/03-dmsetup-lsblk-lvm.png)](img/03-dmsetup-lsblk-lvm.png)
*Figura 2.1 — Salida de `dmsetup table datos_cifrados`, creación de la pila LVM (`vg_seguro`, `lv_proyectos`, `lv_backup`) y árbol final de `lsblk /dev/sdb` (Entregable #2).*

---

## 2.4 Verificación experimental de que el cifrado es real

Escribimos una cadena identificable en `/srv/proyectos/nota.txt`, forzamos su volcado a disco con `sync` y buscamos tanto el contenido del fichero (`ASIR_SECRETO`) como los metadatos LVM (`vg_seguro`) **por encima** y **por debajo** de `dm-crypt`:

```bash
echo "ASIR_SECRETO_$(whoami)" | sudo tee /srv/proyectos/nota.txt
sync

sudo grep -a -c "ASIR_SECRETO" /dev/mapper/vg_seguro-lv_proyectos   # 1 o más (en claro)
sudo grep -a -c "ASIR_SECRETO" /dev/sdb1                            # 0 (cifrado)

sudo grep -a -c "vg_seguro" /dev/mapper/datos_cifrados              # 1 o más (metadatos en claro)
sudo grep -a -c "vg_seguro" /dev/sdb1                               # 0 (metadatos cifrados)
```

[![Verificación con los cuatro grep por encima y por debajo de dm-crypt](img/04-verificacion-grep-cifrado.png)](img/04-verificacion-grep-cifrado.png)
*Figura 2.2 — Los cuatro `grep` del apartado 2.4 (Entregable #3): tanto el contenido de `nota.txt` como la estructura de LVM aparecen en claro por encima de `dm-crypt` y desaparecen por completo (`0` coincidencias) en `/dev/sdb1`.*

> [!TIP]
> **Resumen C4:** Si la pila hubiera sido **LUKS sobre LVM**, un atacante que examinase `/dev/sdb1` sin clave vería en claro los **metadatos de LVM**: el nombre del grupo (`vg_seguro`), el número de volúmenes lógicos, sus nombres (`lv_proyectos`, `lv_backup`) y sus tamaños exactos (`1 GiB`, `500 MiB`), filtrando información sobre la estructura interna del servidor.

---

[← Anterior: 1. Fundamentos y LUKS2](01-fundamentos-y-contenedor-luks2.md) · [Índice](README.md) · [Siguiente: 3. Gestión de claves y cabecera →](03-gestion-claves-keyslots-y-cabecera.md)
