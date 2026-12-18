# Sincronización, control de riesgos y límites de uso (RA4 · P1–P3)

Guía práctica sobre cifrado de la configuración de **Rclone**, copias verificadas (`copy` / `check`), sincronización segura (`sync --dry-run`, `--backup-dir`), sincronización bidireccional (`bisync`) y control de ancho de banda y paralelismo (`--bwlimit`, `--transfers`).

> [!NOTE]
> Todas las pruebas se ejecutan sobre el remoto **`gdrive:`** (`rclone v1.60.1-DEV`, Ubuntu 26.04) utilizando carpetas dedicadas (`ASIR-RA4`, `ASIR-RA4-copia`, `papelera-ra4`) para aislar la práctica. Todas las contraseñas y tokens se censuran con `***`.

---

## 1. Protección de `rclone.conf` y verificación de remotos (P1)

Para evitar que los tokens OAuth 2.0 queden expuestos en texto claro en `~/.config/rclone/rclone.conf`, activamos el cifrado de configuración en `rclone config` → **`s` (*Set configuration password*)** → **`a` (*Add Password*)**:

![Protección de rclone.conf con contraseña](../img/14_cifrar_rclone_conf.png)

Al inspeccionar el archivo de configuración comprobamos que aparece cifrado bajo la cabecera `RCLONE_ENCRYPT_V0`:

```bash
cat "$(rclone config file | tail -n 1)"
```

![Verificación del fichero rclone.conf cifrado](../img/15_rclone_conf_cifrado.png)

Comprobamos versión, remotos configurados, directorios raíz y cuota disponible en `gdrive:`:

```bash
rclone version
rclone listremotes
rclone lsd gdrive:
rclone about gdrive:
```

![Versión de Rclone y listado de remotos](../img/16_version_y_listremotes.png)

![Listado de directorios y cuota en Google Drive](../img/17_lsd_y_about_gdrive.png)

---

## 2. Copiar, comparar y sincronizar (P2)

### 2.1 Conjunto de pruebas en `gdrive:ASIR-RA4/`

Se generan **21 ficheros variados** en `gdrive:ASIR-RA4/`: 8 textos (`docs/nota_1..8.txt`), 6 logs (`logs/servicio_1..6.log`), 5 CSV (`datos/tabla_1..5.csv`), 1 binario de **60 MiB** (`grande_60MB.bin`) y 1 documento nativo de Google Docs (`Informe RA4`):

```bash
mkdir -p /tmp/asir-ra4/docs /tmp/asir-ra4/logs /tmp/asir-ra4/datos
for i in $(seq 1 8); do echo "Documento de prueba $i - ASIR RA4" > "/tmp/asir-ra4/docs/nota_$i.txt"; done
for i in $(seq 1 6); do echo "$(date) INFO evento_$i ok" > "/tmp/asir-ra4/logs/servicio_$i.log"; done
for i in $(seq 1 5); do printf "id,valor\n%d,%d\n" "$i" "$((i*100))" > "/tmp/asir-ra4/datos/tabla_$i.csv"; done
dd if=/dev/urandom of=/tmp/asir-ra4/grande_60MB.bin bs=1M count=60 status=progress
rclone copy /tmp/asir-ra4 gdrive:ASIR-RA4 -P
rclone ls gdrive:ASIR-RA4
```

![Generación y subida del conjunto de pruebas a Drive](../img/18_generacion_y_subida_asir_ra4.png)

![Verificación de los 21 ficheros en gdrive:ASIR-RA4](../img/19_ls_gdrive_asir_ra4.png)

![Carpeta ASIR-RA4 en Google Drive](../img/20_drive_web_asir_ra4.png)

> [!IMPORTANT]
> `Informe RA4.docx` aparece con tamaño **`-1`** porque los documentos nativos de Google Workspace no tienen un tamaño fijo en bytes hasta que Drive los exporta dinámicamente.

### 2.2 Copia (`copy`) y comprobación de integridad (`check`)

```bash
rclone copy gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -P
rclone check gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia
```

![Copia entre carpetas en Drive y verificación de integridad](../img/21_copy_y_check.png)

- `rclone copy` transfiere los 21 ficheros (`60.001 MiB`) en `17.8s` a `5.000 MiB/s` (copia *server-side*).
- `rclone check` confirma `0 differences found` y `21 matching files`, señalando `1 hashes could not be checked` (el documento nativo `Informe RA4.docx`, que carece de hash MD5 en origen).

### 2.3 Sincronización (`sync --dry-run -v`, `sync` real y `--backup-dir`)

Tras borrar `nota_1.txt`, `nota_2.txt`, `nota_4.txt` y modificar `nota_3.txt` en `gdrive:ASIR-RA4`, sincronizamos protegiendo el destino con `--backup-dir gdrive:papelera-ra4`:

```bash
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --backup-dir gdrive:papelera-ra4 -v
```

![Sincronización con --backup-dir gdrive:papelera-ra4](../img/22_sync_backup_dir.png)

A continuación verificamos `gdrive:papelera-ra4`, borramos `nota_5.txt`, modificamos `nota_6.txt` y ejecutamos la simulación **`--dry-run -v`** antes del `sync` real:

```bash
rclone ls gdrive:papelera-ra4
rclone deletefile gdrive:ASIR-RA4/docs/nota_5.txt -v
echo "Cambio para probar dry-run" | rclone rcat gdrive:ASIR-RA4/docs/nota_6.txt -v
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --dry-run -v
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -v
```

![Verificación de papelera, simulación --dry-run y sync real](../img/23_papelera_dry_run_y_sync.png)

**Explicación línea a línea de `--dry-run -v`:**
- `docs/nota_6.txt: Skipped copy as --dry-run is set (size 27)` → detecta cambio de tamaño (27 B vs 33 B) y simula la sobrescritura sin modificar el destino.
- `docs/nota_5.txt: Skipped delete as --dry-run is set (size 33)` → detecta que falta en origen y avisa del borrado en destino sin destruirlo todavía.
- `Checks: 18 / 18, 100%` | `Deleted: 1` | `Transferred: 1 / 1` → confirma el impacto exacto que aplicará el `sync` real.

### 2.4 Sincronización bidireccional (`bisync`)

Inicializamos los listados base con `--resync`, creamos un fichero distinto en cada carpeta (`solo_origen.txt` y `solo_destino.txt`) y lanzamos `bisync` sin `--resync`:

```bash
rclone bisync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --resync -v
echo "Creado en origen" | rclone rcat gdrive:ASIR-RA4/solo_origen.txt -v
echo "Creado en destino" | rclone rcat gdrive:ASIR-RA4-copia/solo_destino.txt -v
rclone bisync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -v
```

![Inicialización de sincronización bidireccional (--resync)](../img/24_bisync_resync.png)

![Sincronización bidireccional (bisync sin --resync)](../img/25_bisync_bidireccional.png)

Ambos ficheros acaban presentes en las dos carpetas y `bisync` resuelve el conflicto de tamaño `-1` del documento nativo `Informe RA4.docx` conservando ambas copias (`..path1` y `..path2`).

---

## 3. Limitar el uso: `--bwlimit` y `--transfers` (P3)

### 3.1 Límite de ancho de banda y horario de centro

```bash
rclone copy gdrive:ASIR-RA4/grande_60MB.bin /tmp/p3-2M/ --bwlimit 2M --stats-one-line -v
rclone copy gdrive:ASIR-RA4/grande_60MB.bin /tmp/p3-512k/ --bwlimit 512k --stats-one-line -v
rclone copy gdrive:ASIR-RA4/docs /tmp/p3-horario/ --bwlimit "08:00,512k 14:30,2M 21:30,off" --dry-run -v
```

| Prueba | Límite | Velocidad real | Tiempo (60 MiB) |
| :--- | :---: | :---: | :---: |
| `--bwlimit 2M` | `2 MiB/s` | **`1.975 MiB/s`** | **~30,4 s** |
| `--bwlimit 512k` | `512 KiB/s` | **`491.840 KiB/s`** | **~122 s (2m 2s)** |

**Justificación del horario `--bwlimit "08:00,512k 14:30,2M 21:30,off"`:**
- **08:00–14:30 (`512 KiB/s`):** horario lectivo de mañana con máxima concurrencia de aulas; evita saturar el enlace docente.
- **14:30–21:30 (`2 MiB/s`):** turno de tarde con menor carga; permite avanzar copias medianas sin penalizar las clases.
- **21:30–08:00 (`off`):** ventana nocturna sin actividad docente; utiliza todo el ancho de banda disponible.

![Control de ancho de banda (--bwlimit 2M, 512k y horario)](../img/26_bwlimit.png)

### 3.2 Paralelismo: `--transfers 1` frente a `--transfers 8`

```bash
rclone copy /tmp/p3-small gdrive:ASIR-RA4-t1 --transfers 1 -v
rclone copy /tmp/p3-small gdrive:ASIR-RA4-t8 --transfers 8 -v
```

| Parámetro | Ficheros pequeños | Tiempo total | Mejora |
| :--- | :---: | :---: | :---: |
| `--transfers 1` | 19 ficheros | **`5m 11.2s`** | Base (secuencial) |
| `--transfers 8` | 19 ficheros | **`1m 4.1s`** | **4,85× más rápido** |

Con archivos pequeños el cuello de botella es la latencia HTTP/API por fichero, por lo que paralelizar 8 transferencias simultáneas reduce casi cinco veces el tiempo total.

![Comparativa de paralelismo: --transfers 1 vs --transfers 8](../img/27_transfers_comparativa.png)

---

## 4. Tabla de riesgos y problemas resueltos

| Operación | ¿Borra en origen? | ¿Borra en destino? | Riesgo | Mitigación recomendada |
| :--- | :---: | :---: | :---: | :--- |
| **`copy`** | No | No | **Bajo** | Ideal para copias incrementales y tareas programadas. |
| **`sync`** | No | **Sí** | **Alto** | Probar antes con `--dry-run -v` y añadir `--backup-dir`. |
| **`move`** | **Sí** | Sobrescribe | **Medio-Alto** | Validar con `--dry-run` antes de eliminar origen. |
| **`bisync`** | **Sí** | **Sí** | **Muy Alto** | Usar `--resync` inicial, `--dry-run` y `--drive-skip-gdocs`. |

**Problemas encontrados y soluciones:**
1. **Token OAuth caducado (`invalid_grant`):** renovado sin recrear el remoto mediante `rclone config reconnect gdrive:` (y publicando la app OAuth en producción para evitar caducidad cada 7 días).
2. **Contraseña de `rclone.conf` en tuberías/automatización:** resuelto con `read -s RCLONE_CONFIG_PASS && export RCLONE_CONFIG_PASS` en sesión y `EnvironmentFile` (`chmod 600`) en `systemd`.
3. **Límite de peticiones de Google Drive API (*rate limiting*):** tras la ráfaga de `--transfers 8`, Google Drive aplicó pausas *pacer backoff*; se mitiga con cliente OAuth propio y `--tpslimit 2`.
4. **Google Docs nativos (`size = -1`):** no tienen hash MD5 en `check` y generan conflicto `..path1`/`..path2` en `bisync`; se evita con `--drive-skip-gdocs` cuando se requiere sincronización bidireccional estricta.

---

[← Anterior: Dropbox](dropbox.md) | [Volver al README principal](../README.md) | [Siguiente: Cifrado, publicación y automatización →](cifrado-publicacion-automatizacion.md)
