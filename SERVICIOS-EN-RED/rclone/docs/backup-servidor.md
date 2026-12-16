# Extra · Copias de seguridad diarias en servidor NAS (Rclone + Restic)

Documentación de un caso real en producción sobre un servidor NAS Linux (`NAS-DAVID`, UGOS) donde **Rclone** actúa como capa de transporte hacia **Google Drive** para copias de seguridad cifradas y deduplicadas con **Restic**, incluyendo el diagnóstico y resolución de una caducidad real de token OAuth 2.0 en un entorno sin interfaz gráfica (*headless*).

---

## 1. Arquitectura del sistema de backups

En lugar de subir archivos sueltos sin cifrar a Google Drive, combinamos dos herramientas:
- **Restic**: realiza snapshots incrementales, deduplicación por bloques, compresión y **cifrado extremo a extremo** (AES-256) antes de que los datos salgan del servidor.
- **Rclone**: proporciona el backend de almacenamiento en Google Drive mediante `rclone serve restic --stdio`, aprovechando el cliente OAuth 2.0 propio configurado en `/root/.config/rclone/rclone.conf`.

```mermaid
flowchart LR
    A["Cron diario (08:00)"] --> B["backup-volume2.sh"]
    B --> C["Restic (cifrado + deduplicación)"]
    C -->|"rclone serve restic --stdio"| D["Rclone (remoto gdrive:)"]
    D -->|"Google Drive API (OAuth 2.0)"| E["Google Drive: Backups/NAS-volume2"]
```

---

## 2. Script de backup diario y tarea programada

La tarea se ejecuta cada día a las **08:00** desde el `crontab` de `root`:

```cron
0 8 * * * /usr/local/bin/backup-volume2.sh >> /var/log/backup-volume2.log 2>&1
```

Contenido de `/usr/local/bin/backup-volume2.sh`:

```bash
#!/bin/bash
export RESTIC_REPOSITORY="rclone:gdrive:Backups/NAS-volume2"
export RESTIC_PASSWORD_FILE="/etc/restic/password"
export RESTIC_PROGRESS_FPS=0.1

echo "=== Inicio backup $(date) ==="

restic backup /volume2/docker /volume2/@docker/volumes \
  --pack-size 64 \
  --option rclone.args="serve restic --stdio --drive-chunk-size 64M --tpslimit 4" \
  --exclude="/volume2/docker/#recycle/**" \
  --exclude="**/cache/**" \
  --exclude="**/Cache/**" \
  --exclude="**/transcodes/**" \
  --exclude="**/logs/**" \
  --exclude="*.log"

restic forget --keep-daily 7 --keep-weekly 4 --prune

echo "=== Fin backup $(date) ==="
```

### Parámetros clave de optimización
- `--pack-size 64` y `--drive-chunk-size 64M`: agrupan datos en bloques de 64 MiB para reducir el número de llamadas a la API de Google Drive y acelerar la subida.
- `--tpslimit 4`: limita las peticiones a 4 transacciones por segundo para evitar errores `403/429 rateLimitExceeded`.
- `--exclude=...`: descarta cachés, transcodificaciones, papelera y logs volátiles.
- `restic forget --keep-daily 7 --keep-weekly 4 --prune`: mantiene los últimos **7 backups diarios** y **4 semanales**, purgando automáticamente los bloques obsoletos.

> [!CAUTION]
> Sin una copia segura del archivo `/etc/restic/password` guardada **fuera del servidor**, el repositorio cifrado en Google Drive sería irrecuperable en caso de fallo total del NAS.

---

## 3. Incidencia real: caducidad del token OAuth (`invalid_grant`)

Al revisar `/var/log/backup-volume2.log`, detectamos que las copias diarias llevaban casi un mes fallando con el siguiente error:

```text
Failed to create file system for "gdrive:Backups/NAS-volume2":
couldn't fetch token - maybe it has expired? - refresh with "rclone config reconnect gdrive:":
oauth2: cannot fetch token: 400 Bad Request
Response: {
  "error": "invalid_grant",
  "error_description": "Bad Request"
}
```

### ¿Por qué ocurre `invalid_grant` en Google Drive?
1. **Aplicación en estado *Prueba* (*Testing*)**: si el cliente OAuth en Google Cloud se queda en modo *Testing*, Google invalida automáticamente el `refresh_token` cada **7 días**.
2. **Revocación o caducidad puntual**: incluso con la app en estado **En producción**, Google puede revocar un `refresh_token` si se cambia la contraseña de la cuenta, se revoca el permiso desde la seguridad de la cuenta de Google, se supera el límite de tokens activos o pasa 6 meses sin utilizarse.

---

## 4. Cómo lo recuperamos en un servidor sin navegador (*headless*)

### Paso 1 · Verificar estado de publicación en Google Cloud
Comprobamos en **Google Cloud Console → Google Auth Platform → Público** que el **Estado de publicación** figurase en **En producción** (para garantizar que el nuevo `refresh_token` no caduque a los 7 días).

### Paso 2 · Reconectar Rclone mediante túnel SSH sobre el puerto `53682`
Como el servidor NAS no tiene entorno gráfico ni navegador, abrimos un **túnel SSH local** desde nuestro PC hacia el puerto `53682` donde escucha `rclone` temporalmente:

```bash
ssh -L 53682:127.0.0.1:53682 usuario@servidor -t "sudo rclone config reconnect gdrive:"
```

Flujo interactivo:
1. `Already have a token - refresh?` → `y`
2. `Use web browser to automatically authenticate rclone with remote?` → `y`
3. Abrir en el navegador del PC local el enlace `http://127.0.0.1:53682/auth?state=...`
4. Iniciar sesión con la cuenta de Google (si aparece el aviso de app no verificada: **Configuración avanzada → Ir a la app (no seguro)**) y aceptar permisos.
5. Al recibir `Success!`, responder `n` en `Configure this as a Shared Drive?`.

El callback viaja cifrado por el túnel SSH directamente hasta el proceso `rclone` del NAS y actualiza el `refresh_token` en `/root/.config/rclone/rclone.conf` sin copiar secretos a mano.

---

## 5. Verificación de efectividad real del backup

Para confirmar que el backup no solo termina sin errores sino que es **efectivamente restaurable**, ejecutamos cuatro comprobaciones:

1. **Comprobar acceso con Rclone**:
   ```bash
   sudo rclone lsd gdrive:Backups
   ```
2. **Lanzar copia y verificar snapshot nuevo**:
   ```bash
   sudo /usr/local/bin/backup-volume2.sh
   sudo env RESTIC_REPOSITORY="rclone:gdrive:Backups/NAS-volume2" \
     RESTIC_PASSWORD_FILE="/etc/restic/password" \
     restic snapshots --latest 3
   ```
   Resultado real obtenido: `55.790` archivos (`8,465 GiB`) respaldados con `0 errors` en ~2 min 36 s, dejando **7 snapshots** (`7,216 GiB` tras deduplicación y `prune`).
3. **Verificación de integridad estructural del repositorio**:
   ```bash
   sudo env RESTIC_REPOSITORY="rclone:gdrive:Backups/NAS-volume2" \
     RESTIC_PASSWORD_FILE="/etc/restic/password" \
     restic check
   ```
   Resultado: `7 / 7 snapshots` verificados → `no errors were found`.
4. **Prueba real de descarga, descifrado y comparación SHA-256**:
   ```bash
   REMOTE_SHA=$(sudo env RESTIC_REPOSITORY="rclone:gdrive:Backups/NAS-volume2" \
     RESTIC_PASSWORD_FILE="/etc/restic/password" \
     restic dump latest /volume2/docker/dlplab-web/nginx.conf | sha256sum | awk '{print $1}')
   LOCAL_SHA=$(sha256sum /volume2/docker/dlplab-web/nginx.conf | awk '{print $1}')
   [ "$REMOTE_SHA" = "$LOCAL_SHA" ] && echo "RESTORE_MATCH=OK"
   ```
   El hash SHA-256 del archivo descargado y descifrado desde Google Drive coincidió bit a bit con el archivo original en disco (`RESTORE_MATCH=OK`).

---

[← Anterior: Dropbox](dropbox.md) | [Volver al README principal](../README.md)
