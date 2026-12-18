# SRI · RA4 — Tarea 1: Rclone con almacenamiento en la nube

- **Módulo:** Servicios en Red e Internet (2.º ASIR)
- **Resultado de aprendizaje:** RA4 — Servicios de transferencia de archivos (Criterios **e, g, h, i**)
- **Alumno:** David López Pizano
- **Fecha:** 2026-12-18
- **Entorno:** Ubuntu 26.04 (64 bit, kernel `7.0.0-48-generic`), `rclone v1.60.1-DEV`

> [!NOTE]
> La configuración inicial OAuth 2.0 de **Google Drive** y **Dropbox** ya se encuentra documentada en [docs/google-drive.md](docs/google-drive.md) y [docs/dropbox.md](docs/dropbox.md). En esta memoria de **RA4 · Tarea 1 (P1–P6)** se ejecutan todas las operaciones sobre el remoto **`gdrive:`** (utilizando carpetas independientes `ASIR-RA4`, `ASIR-RA4-copia`, `papelera-ra4`, `cifrado` y `ASIR-RA4-diario` para evitar cualquier pérdida de datos en producción). Todas las contraseñas, tokens y claves han sido censurados con `***`.

---

## P1. Configurar los remotos (Criterio g)

### 1.1 Instalación, versión y protección de `rclone.conf`

Se instala `rclone` en el cliente Linux y se protege el archivo de configuración `~/.config/rclone/rclone.conf` con contraseña mediante `rclone config` → opción **`s` (*Set configuration password*)** → **`a` (*Add Password*)**:

![Protección de rclone.conf con contraseña](img-ra4/p1_01_cifrar_rclone_conf.png)

Al inspeccionar el archivo de configuración tras activar la contraseña, comprobamos que los tokens OAuth 2.0 y secretos ya no aparecen en texto claro, sino cifrados bajo la cabecera `RCLONE_ENCRYPT_V0`:

```bash
cat "$(rclone config file | tail -n 1)"
```

![Verificación del fichero rclone.conf cifrado](img-ra4/p1_02_rclone_conf_cifrado.png)

### 1.2 Versión y evidencias de los remotos

```bash
rclone version
rclone listremotes
rclone lsd gdrive:
rclone about gdrive:
```

- **Versión instalada:** `rclone v1.60.1-DEV` (`go1.26.0`, `linux/amd64`).
- **Remoto activo:** `gdrive:` (tipo `drive`, alcance `drive`).
- **Cuota de `gdrive:`:** Total `5 TiB` | Usado `9.677 GiB` | Libre `4.975 TiB`.

![Versión de Rclone y listado de remotos](img-ra4/p1_03_version_y_listremotes.png)

![Listado de directorios y cuota en Google Drive](img-ra4/p1_04_lsd_y_about_gdrive.png)

---

## P2. Copiar, comparar y sincronizar (Criterio g)

### 2.1 Conjunto de pruebas en `gdrive:ASIR-RA4/`

Se crea un conjunto de **21 ficheros variados** en `gdrive:ASIR-RA4/`:
- **8 ficheros de texto** (`docs/nota_1.txt` … `nota_8.txt`).
- **6 ficheros de registro** (`logs/servicio_1.log` … `servicio_6.log`).
- **5 ficheros CSV** (`datos/tabla_1.csv` … `tabla_5.csv`).
- **1 fichero binario > 50 MB:** `grande_60MB.bin` (`60 MiB` / `62914560` bytes generados con `dd if=/dev/urandom`).
- **1 documento nativo de Google Docs:** `Informe RA4` creado desde la web de Google Drive.

```bash
mkdir -p /tmp/asir-ra4/docs /tmp/asir-ra4/logs /tmp/asir-ra4/datos
for i in $(seq 1 8); do echo "Documento de prueba $i - ASIR RA4" > "/tmp/asir-ra4/docs/nota_$i.txt"; done
for i in $(seq 1 6); do echo "$(date) INFO evento_$i ok" > "/tmp/asir-ra4/logs/servicio_$i.log"; done
for i in $(seq 1 5); do printf "id,valor\n%d,%d\n" "$i" "$((i*100))" > "/tmp/asir-ra4/datos/tabla_$i.csv"; done
dd if=/dev/urandom of=/tmp/asir-ra4/grande_60MB.bin bs=1M count=60 status=progress
rclone copy /tmp/asir-ra4 gdrive:ASIR-RA4 -P
rclone ls gdrive:ASIR-RA4
```

![Generación y subida del conjunto de pruebas a Drive](img-ra4/p2_01_generacion_y_subida_asir_ra4.png)

![Verificación de los 21 ficheros en gdrive:ASIR-RA4](img-ra4/p2_02_ls_gdrive_asir_ra4.png)

![Carpeta ASIR-RA4 en Google Drive](img-ra4/p2_03_drive_web_asir_ra4.png)

> [!IMPORTANT]
> Obsérvese que `Informe RA4.docx` figura con tamaño **`-1`** en `rclone ls`: los documentos nativos de Google Workspace no tienen un tamaño fijo en bytes en el servidor hasta que la API de Drive los exporta dinámicamente (por defecto a `.docx`).

### 2.2 Copia (`copy`) y verificación de integridad (`check`)

```bash
rclone copy gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -P
rclone check gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia
```

![Copia entre carpetas en Drive y verificación de integridad](img-ra4/p2_04_copy_y_check.png)

- `rclone copy` transfiere los **21 ficheros** (`60.001 MiB`) en `17.8s` a `5.000 MiB/s` (aprovechando copia *server-side* en Drive).
- `rclone check` confirma **`0 differences found`** y **`21 matching files`**, avisando de **`1 hashes could not be checked`** (precisamente `Informe RA4.docx`, ya que los Google Docs nativos carecen de hash MD5 en origen).

### 2.3 Sincronización (`sync --dry-run -v`, `sync` real y `--backup-dir`)

Primero se prueba la sincronización con `--backup-dir gdrive:papelera-ra4` tras eliminar `nota_1.txt`, `nota_2.txt`, `nota_4.txt` y modificar `nota_3.txt`:

```bash
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --backup-dir gdrive:papelera-ra4 -v
```

![Sincronización con --backup-dir gdrive:papelera-ra4](img-ra4/p2_05_sync_backup_dir.png)

En lugar de destruir permanentemente los ficheros eliminados o sobrescritos en destino, `--backup-dir` los mueve del lado del servidor (`Moved into backup dir`) a `gdrive:papelera-ra4`.

A continuación se comprueba `gdrive:papelera-ra4`, se borra `nota_5.txt`, se modifica `nota_6.txt` y se ejecuta la simulación segura **`--dry-run -v`** antes de lanzar el `sync` real:

```bash
rclone ls gdrive:papelera-ra4
rclone deletefile gdrive:ASIR-RA4/docs/nota_5.txt -v
echo "Cambio para probar dry-run" | rclone rcat gdrive:ASIR-RA4/docs/nota_6.txt -v
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --dry-run -v
rclone sync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -v
```

![Verificación de papelera, simulación --dry-run y sync real](img-ra4/p2_06_papelera_dry_run_y_sync.png)

**Explicación línea a línea de la salida `--dry-run -v`:**
1. `<5>NOTICE: docs/nota_6.txt: Skipped copy as --dry-run is set (size 27)` → Detecta que `nota_6.txt` cambió en origen (ahora mide 27 B frente a 33 B en destino) y anuncia que lo sobrescribiría, pero lo omite por estar en modo simulación.
2. `<5>NOTICE: docs/nota_5.txt: Skipped delete as --dry-run is set (size 33)` → Detecta que `nota_5.txt` ya no existe en origen y anuncia que lo **borraría** del destino, sin ejecutar el borrado todavía.
3. `Checks: 18 / 18, 100%` → Comparó los 18 ficheros comunes sin diferencias.
4. `Deleted: 1 (files)` / `Transferred: 1 / 1` → Resumen exacto del impacto previsto antes de lanzar el `sync` real, que tras validar la simulación aplica exactamente esas dos operaciones (`Copied (server-side copy)` y `Deleted`).

### 2.4 Sincronización bidireccional (`bisync`)

1. **Inicialización (`--resync`)** para generar los listados base `.lst` de ambos lados:
   ```bash
   rclone bisync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia --resync -v
   ```

![Inicialización de sincronización bidireccional (--resync)](img-ra4/p2_07_bisync_resync.png)

2. **Creación de un fichero distinto en cada lado y ejecución de `bisync` sin `--resync`**:
   ```bash
   echo "Creado en origen" | rclone rcat gdrive:ASIR-RA4/solo_origen.txt -v
   echo "Creado en destino" | rclone rcat gdrive:ASIR-RA4-copia/solo_destino.txt -v
   rclone bisync gdrive:ASIR-RA4 gdrive:ASIR-RA4-copia -v
   rclone ls gdrive:ASIR-RA4 | grep solo_
   rclone ls gdrive:ASIR-RA4-copia | grep solo_
   ```

![Sincronización bidireccional (bisync sin --resync)](img-ra4/p2_08_bisync_bidireccional.png)

- Ambos ficheros nuevos (`solo_origen.txt` y `solo_destino.txt`) se propagan en direcciones opuestas y acaban presentes en las dos carpetas.
- Además, `bisync` detecta el conflicto de metadatos del documento nativo `Informe RA4.docx` (tamaño `-1` en el listado `.lst`) y lo resuelve de forma segura sin pérdida de datos conservando ambas copias renombradas (`..path1` y `..path2`).

---

## P3. Limitar el uso (Criterio e)

### 3.1 Comparativa `--bwlimit 512k` frente a `--bwlimit 2M`

Se descarga el fichero de `60 MiB` (`grande_60MB.bin`) desde `gdrive:ASIR-RA4` aplicando dos topes de ancho de banda distintos:

```bash
rclone copy gdrive:ASIR-RA4/grande_60MB.bin /tmp/p3-2M/ --bwlimit 2M --stats-one-line -v
rclone copy gdrive:ASIR-RA4/grande_60MB.bin /tmp/p3-512k/ --bwlimit 512k --stats-one-line -v
```

| Prueba | Límite configurado | Velocidad media real | Tiempo aprox. (60 MiB) | Observación |
| :--- | :---: | :---: | :---: | :--- |
| `--bwlimit 2M` | `2 MiB/s` | **`1.975 MiB/s`** | **~30,4 s** | Tope respetado con gran precisión (~98,7 % del límite). |
| `--bwlimit 512k` | `512 KiB/s` | **`491.840 KiB/s`** | **~122 s (2m 2s)** | 4× más lento, evitando saturar enlaces compartidos. |

### 3.2 Horario de `--bwlimit` adaptado al centro educativo

Se define una tabla horaria coherente con la actividad de un instituto con turno de mañana y tarde:

```bash
--bwlimit "08:00,512k 14:30,2M 21:30,off"
```

| Franja horaria | Límite aplicado | Justificación |
| :--- | :---: | :--- |
| **08:00 – 14:30** | `512 KiB/s` | **Horario lectivo de mañana** (pico máximo de aulas, exámenes online y navegación simultánea): el backup queda relegado a un consumo mínimo para no degradar la red docente. |
| **14:30 – 21:30** | `2 MiB/s` | **Turno de tarde / menor concurrencia**: permite avanzar copias de tamaño medio manteniendo margen suficiente para clases vespertinas. |
| **21:30 – 08:00** | `off` (sin límite) | **Ventana nocturna**: centro sin actividad docente; se aprovecha todo el ancho de banda disponible para completar copias grandes antes del día siguiente. |

Al ejecutar la prueba a mediodía (`12:00`), Rclone aplica automáticamente el tramo correspondiente (`Starting bandwidth limiter at 512Ki Byte/s`):

![Control de ancho de banda (--bwlimit 2M, 512k y horario)](img-ra4/p3_01_bwlimit.png)

### 3.3 Paralelismo: `--transfers 1` frente a `--transfers 8`

Se suben los **19 ficheros pequeños** (`docs/`, `logs/`, `datos/`) a dos carpetas nuevas en Drive variando únicamente el número de transferencias simultáneas:

```bash
rclone copy /tmp/p3-small gdrive:ASIR-RA4-t1 --transfers 1 -v
rclone copy /tmp/p3-small gdrive:ASIR-RA4-t8 --transfers 8 -v
```

| Parámetro | Ficheros | Tiempo total | Mejora |
| :--- | :---: | :---: | :---: |
| `--transfers 1` | 19 ficheros pequeños | **`5m 11.2s`** (311,2 s) | Base (secuencial) |
| `--transfers 8` | 19 ficheros pequeños | **`1m 4.1s`** (64,1 s) | **4,85× más rápido** |

Con ficheros pequeños el cuello de botella no es el ancho de banda sino la **latencia HTTP/API por petición** (crear metadatos + subir contenido en Google Drive). Elevar `--transfers` a `8` solapa esas esperas y reduce el tiempo casi cinco veces.

![Comparativa de paralelismo: --transfers 1 vs --transfers 8](img-ra4/p3_02_transfers_comparativa.png)

---

## P4. Cifrado en la nube (Criterio g)

Se crea un remoto de tipo **`crypt`** llamado **`seguro`** sobre `gdrive:cifrado` con cifrado estándar de nombres de archivo y directorios (`filename_encryption=standard`, `directory_name_encryption=true`) y contraseñas aleatorias (censuradas con `***`):

```bash
rclone config create seguro crypt \
  remote="gdrive:cifrado" \
  filename_encryption=standard \
  directory_name_encryption=true \
  password="***" \
  password2="***"
```

Se copian 3 ficheros (`nota_1.txt`, `tabla_1.csv`, `servicio_1.log`) a `seguro:` y se compara la vista descifrada frente al almacenamiento real en la nube (`gdrive:cifrado`):

```bash
rclone copy /tmp/p3-small/docs/nota_1.txt seguro: -v
rclone copy /tmp/p3-small/datos/tabla_1.csv seguro: -v
rclone copy /tmp/p3-small/logs/servicio_1.log seguro: -v
rclone ls seguro:
rclone ls gdrive:cifrado
rclone cat gdrive:cifrado/ee97dcp85msq3pc3j3vie38s88 | head -c 48 | xxd
```

| Vista | Nombre del fichero | Tamaño | Contenido |
| :--- | :--- | :---: | :--- |
| **`rclone ls seguro:`** (cliente) | `servicio_1.log` / `tabla_1.csv` / `nota_1.txt` | `46 B` / `15 B` / `33 B` | Texto claro descifrado al vuelo |
| **`rclone ls gdrive:cifrado`** (nube) | `ee97dcp85msq3pc3j3vie38s88` / `pkg00anagto2fegpeud23kk5e8` / `qitsba1hes15hm3t71bi69i83s` | `94 B` / `63 B` / `81 B` | Cifrado **XSalsa20 + Poly1305** (cabecera `RCLONE\0\0` + nonce 24 B + MAC 16 B = **+48 B** exactos) |

![Cifrado en cliente (crypt): vista descifrada vs nube cifrada](img-ra4/p4_01_crypt_seguro.png)

---

## P5. El navegador como cliente (Criterio h)

### 5.1 Publicación HTTP en solo lectura (`rclone serve http`)

```bash
rclone serve http gdrive:ASIR-RA4 --addr 0.0.0.0:8080 --read-only --user asir --pass ***
```

- Sin credenciales devuelve **`HTTP 401 Unauthorized`**.
- Con credenciales (`asir` / `***`) devuelve **`HTTP 200 OK`** con el listado HTML navegable en modo solo lectura:

![Publicación HTTP en solo lectura (rclone serve http)](img-ra4/p5_01_serve_http_navegador.png)

### 5.2 Servicio WebDAV (`serve webdav`) e interfaz web (`rcd --rc-web-gui`)

1. **WebDAV** sobre `gdrive:ASIR-RA4-copia`:
   ```bash
   rclone serve webdav gdrive:ASIR-RA4-copia --addr 0.0.0.0:8081 --user asir --pass ***
   ```
   - Responde a `PROPFIND` (Depth 1) con **`HTTP/1.1 207 Multi-Status`** en XML DAV listando colecciones y ficheros.
   - Para montarlo en el gestor de archivos de Linux (Nautilus/Nemo/Dolphin) se introduce la URL `dav://127.0.0.1:8081/` (o `dav://<IP_cliente>:8081/`) con el usuario `asir`.
2. **Interfaz web y API RC (`rclone rcd --rc-web-gui`)**:
   ```bash
   rclone rcd --rc-addr 127.0.0.1:5572 --rc-user asir --rc-pass *** --rc-web-gui
   rclone rc --url http://127.0.0.1:5572 --user asir --pass *** config/listremotes
   rclone rc --url http://127.0.0.1:5572 --user asir --pass *** operations/list fs="gdrive:" remote="ASIR-RA4"
   ```

![Servicio WebDAV e interfaz RC / Web GUI](img-ra4/p5_02_webdav_y_rc_gui.png)

### 5.3 ¿Por qué el navegador ya no puede abrir `ftp://`?

Los principales navegadores modernos (**Google Chrome / Chromium** desde la versión **88**, y **Mozilla Firefox** desde las versiones **88–90**) eliminaron definitivamente el soporte nativo del protocolo `ftp://` por cuatro razones técnicas y de seguridad:
1. **Falta de cifrado:** FTP clásico transmite credenciales (`USER`/`PASS`) y datos íntegramente en texto claro, permitiendo interceptación (*sniffing*) y ataques *Man-in-the-Middle*.
2. **Complejidad de red y NAT:** Requiere dos conexiones TCP separadas (control y datos) y modos activo/pasivo problemáticos con cortafuegos y NAT modernos.
3. **Superficie de ataque heredada:** Mantener un parser FTP complejo en el motor del navegador generaba vulnerabilidades sin justificación frente a alternativas seguras.
4. **Adopción de HTTPS y uso residual:** Menos del 0,1 % del tráfico web usaba `ftp://`; actualmente la descarga en navegador se realiza mediante **HTTPS** (o **WebDAVS**) y las transferencias administrativas con clientes dedicados (**FTPES/SFTP**).

### 5.4 Extra (Excelente): Servir con HTTPS usando certificado de la CA del RA3

Se emite un certificado `rclone.crt` (`CN=rclone.asir.lan`, con SAN `DNS:rclone.asir.lan, DNS:localhost, IP:127.0.0.1`) firmado por la CA propia `ASIR-RA3-CA` y se levanta el servicio con `--cert` y `--key`:

```bash
rclone serve http gdrive:ASIR-RA4 --addr 0.0.0.0:8443 --read-only \
  --user asir --pass *** --cert ca/rclone.crt --key ca/rclone.key
curl -v --cacert ca/ca.crt -u asir:*** -I https://127.0.0.1:8443/
```

La verificación confirma negociación **TLSv1.3 (`TLS_AES_128_GCM_SHA256`)**, **HTTP/2 200** y cadena de confianza válida emitida por `CN=ASIR-RA3-CA`:

![Extra Excelente: rclone serve http con HTTPS (CA propia RA3)](img-ra4/p5_03_serve_https_ca_ra3.png)

---

## P6. Automatizar (Criterio i)

Se programa una copia diaria desatendida de `gdrive:ASIR-RA4/docs` hacia `gdrive:ASIR-RA4-diario/docs` mediante un **temporizador `systemd --user`** con registro en `~/.local/log/rclone-backup-ra4.log`. La clave de descifrado de `rclone.conf` se suministra mediante un archivo de entorno restringido (`chmod 600 ~/.config/rclone/rclone.env`, con `RCLONE_CONFIG_PASS=***`).

**Unidad de servicio (`~/.config/systemd/user/rclone-backup-ra4.service`):**
```ini
[Unit]
Description=Copia diaria automatizada de ASIR-RA4 con Rclone
After=network-online.target

[Service]
Type=oneshot
EnvironmentFile=%h/.config/rclone/rclone.env
ExecStart=/usr/bin/rclone copy gdrive:ASIR-RA4/docs gdrive:ASIR-RA4-diario/docs --log-file=%h/.local/log/rclone-backup-ra4.log --log-level INFO --stats-one-line
```

**Temporizador diario (`~/.config/systemd/user/rclone-backup-ra4.timer`):**
```ini
[Unit]
Description=Temporizador diario de copia Rclone (RA4)

[Timer]
OnCalendar=*-*-* 02:30:00
Persistent=true
RandomizedDelaySec=5m

[Install]
WantedBy=timers.target
```

Se habilita el temporizador (`systemctl --user enable --now rclone-backup-ra4.timer`), se fuerza una ejecución de prueba y se verifica tanto el estado (`status=0/SUCCESS`) como el contenido del registro `--log-file`:

![Automatización diaria con systemd timer y registro (--log-file)](img-ra4/p6_01_systemd_timer_y_log.png)

---

## Memoria técnica y análisis de riesgos (Criterio i)

### Tabla comparativa: `copy` / `sync` / `move` / `bisync`

| Operación | Qué hace | ¿Borra en origen? | ¿Borra en destino? | Nivel de riesgo | Mitigación recomendada |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **`rclone copy`** | Copia ficheros nuevos o modificados de origen a destino. | No | No | **Bajo** | Ideal para backups incrementales y automatizaciones seguras. |
| **`rclone sync`** | Hace que el destino sea un espejo exacto del origen. | No | **Sí** (elimina lo que falte en origen y sobrescribe) | **Alto** | Probar siempre antes con `--dry-run -v` y usar `--backup-dir` para conservar versiones antiguas/borradas. |
| **`rclone move`** | Copia de origen a destino y elimina el fichero original tras verificarlo. | **Sí** | Sobrescribe si existe | **Medio-Alto** | Validar con `--dry-run` y comprobar hashes/integridad antes de limpiar directorios (`--delete-empty-src-dirs`). |
| **`rclone bisync`** | Sincronización bidireccional (propaga cambios en ambos sentidos). | **Sí** (borrados se replican) | **Sí** (borrados se replican) | **Muy Alto** | Inicializar con `--resync`, activar `--dry-run`, vigilar conflictos (`..path1`/`..path2`) y excluir formatos sin tamaño fijo (`--drive-skip-gdocs`). |

### Problemas encontrados y soluciones aplicadas

1. **Caducidad de tokens OAuth 2.0 en Google Drive (`invalid_grant`):**
   - *Causa:* Las aplicaciones OAuth en Google Cloud en estado *Prueba* caducan el `refresh_token` cada 7 días (o al revocar permisos).
   - *Solución:* Renovar el token sin rehacer el remoto con `rclone config reconnect gdrive:` y publicar la aplicación OAuth en producción en Google Auth Platform.
2. **Bloqueo al pedir la contraseña de `rclone.conf` en comandos encadenados o desatendidos:**
   - *Causa:* Al cifrar `rclone.conf` (P1.3), cada invocación solicita `Enter configuration password:` por entrada estándar, lo que interfiere con tuberías (`echo ... | rclone rcat`) y servicios `systemd`.
   - *Solución:* En sesión interactiva se exporta en memoria con `read -s RCLONE_CONFIG_PASS && export RCLONE_CONFIG_PASS`; en `systemd` (P6) se carga mediante `EnvironmentFile=%h/.config/rclone/rclone.env` con permisos estrictos `chmod 600`.
3. **Límite de peticiones de Google Drive API (*rate limiting* / *pacer backoff*):**
   - *Causa:* Tras lanzar la ráfaga de pruebas de P3 (`--transfers 8` con 19 ficheros pequeños), las subidas inmediatas en P4 sufrieron pausas de regulación de la API de Google Drive (hasta `1m 44s` para un fichero de 81 B).
   - *Solución:* Utilizar cliente OAuth 2.0 propio (cuota dedicada) y, en entornos con muchos ficheros pequeños, limitar las transacciones por segundo con `--tpslimit 2` o `--tpslimit-burst 2`.
4. **Documentos nativos de Google Docs (`size = -1`) en `check` y `bisync`:**
   - *Causa:* `Informe RA4.docx` no tiene tamaño fijo ni hash MD5 en Google Drive. En `rclone check` aparece como `1 hashes could not be checked` y en `rclone bisync` la línea `-1` del listado `.lst` se ignora, provocando un falso conflicto que renombra el archivo a `..path1` y `..path2`.
   - *Solución:* Para sincronizaciones bidireccionales limpias con Google Drive se recomienda excluir documentos nativos con `--drive-skip-gdocs` o trabajar con formatos estándar (`.md`, `.pdf`, `.docx` subidos como archivo binario).
