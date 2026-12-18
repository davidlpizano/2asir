# Rclone — Gestión y sincronización de almacenamiento en la nube

Documentación técnica y práctica de **Rclone** en entornos Linux, cubriendo la configuración con **Google Drive** (mediante cliente OAuth 2.0 propio), **Dropbox**, montaje de unidades remotas con FUSE y un caso real de **copias de seguridad cifradas diarias** en un servidor NAS.

---

## ¿Qué es Rclone y para qué sirve?

**Rclone** (*"rsync for cloud storage"*) es una herramienta de línea de comandos de código abierto escrita en Go para gestionar, sincronizar, cifrar y montar archivos en más de **70 proveedores de almacenamiento en la nube** (Google Drive, Dropbox, OneDrive, S3, Backblaze B2, Nextcloud/WebDAV, SFTP, etc.).

### Casos de uso principales
- **Sincronización y copias de seguridad**: copiar o sincronizar carpetas locales con la nube o directamente entre dos nubes distintas sin pasar por disco local.
- **Montaje como disco local (`rclone mount`)**: montar carpetas de Google Drive, Dropbox u otros servicios como un directorio más en Linux mediante **FUSE**, accesible desde cualquier aplicación o gestor de archivos.
- **Cifrado en cliente (`crypt`)**: cifrar nombres de archivos y contenidos antes de subirlos a la nube (o actuar como transporte para herramientas como **Restic**).
- **Automatización en servidores (*headless*)**: integración sencilla con `cron`, `systemd` y scripts de backup sin necesidad de clientes gráficos pesados.

---

## Comandos principales de Rclone

| Comando | Descripción | Ejemplo de uso |
| :--- | :--- | :--- |
| `rclone config` | Asistente interactivo para crear, editar, borrar o cifrar remotos (`rclone.conf`). | `rclone config` |
| `rclone config reconnect` | Renueva el token OAuth 2.0 de un remoto existente sin reconfigurarlo entero. | `rclone config reconnect david-rclone:` |
| `rclone listremotes` | Lista todos los remotos configurados. | `rclone listremotes` |
| `rclone lsd` | Lista únicamente los directorios de un remoto. | `rclone lsd david-rclone:` |
| `rclone ls` / `rclone lsl` | Lista archivos recursivamente con tamaño (y fecha con `lsl`). | `rclone lsl dropbox:rclone` |
| `rclone copy` | Copia archivos nuevos o modificados de origen a destino **sin borrar** nada en destino. | `rclone copy ~/docs david-rclone:docs -P` |
| `rclone sync` | Sincroniza origen y destino haciéndolos idénticos (**borra** en destino lo que no exista en origen). | `rclone sync ~/docs dropbox:docs --dry-run` |
| `rclone move` | Mueve archivos de origen a destino (borra el origen tras verificar la copia). | `rclone move ~/tmp david-rclone:archivo` |
| `rclone check` | Verifica integridad comparando tamaños y hashes entre origen y destino. | `rclone check ~/docs david-rclone:docs` |
| `rclone mount` | Monta un remoto como sistema de archivos local mediante FUSE. | `rclone mount david-rclone:rclone ~/Escritorio/rclone --vfs-cache-mode writes --daemon` |
| `rclone serve` | Expone un remoto por protocolos estándar (WebDAV, SFTP, HTTP, Restic). | `rclone serve restic --stdio gdrive:Backups` |

### Flags más útiles
- `--dry-run`: simula la operación sin modificar ni borrar ningún archivo (imprescindible antes de `sync`).
- `-P` / `--progress`: muestra progreso en tiempo real (velocidad, porcentaje y ETA).
- `--vfs-cache-mode writes`: habilita caché local de escritura en `rclone mount` para garantizar compatibilidad con aplicaciones gráficas y escrituras aleatorias.
- `--daemon`: deja `rclone mount` ejecutándose en segundo plano.
- `--tpslimit N`: limita transacciones por segundo contra la API del proveedor para evitar bloqueos por cuota.

---

## Estructura de la documentación

```text
.
├── README.md
├── img/
│   ├── 01_google_cloud_oauth_cliente.png
│   ├── ...
│   └── 32_systemd_timer_y_log.png
└── docs/
    ├── google-drive.md                        # Cliente OAuth 2.0 propio, rclone config, reconnect y montaje FUSE
    ├── dropbox.md                             # Configuración de Dropbox, montaje FUSE y prueba de sincronización
    ├── sincronizacion-y-limites.md            # RA4 P1–P3: cifrado rclone.conf, copy/check/sync/bisync, bwlimit y transfers
    ├── cifrado-publicacion-automatizacion.md  # RA4 P4–P6: crypt seguro, serve HTTP/WebDAV/HTTPS, Web GUI y systemd timer
    └── backup-servidor.md                     # Extra: backups diarios (Restic + Rclone) en servidor NAS y recuperación OAuth
```

### Guías detalladas
1. **[Configuración y montaje con Google Drive](docs/google-drive.md)** — Creación de credenciales OAuth 2.0 propias en Google Cloud, configuración del remoto `david-rclone`, reconexión de tokens y montaje en Linux.
2. **[Configuración y montaje con Dropbox](docs/dropbox.md)** — Alta del remoto `dropbox`, flujo OAuth 2.0, montaje simultáneo en `~/Escritorio/rclone-dropbox` y verificación en la web.
3. **[Sincronización, control de riesgos y límites de uso (RA4 · P1–P3)](docs/sincronizacion-y-limites.md)** — Protección de `rclone.conf` con contraseña, `copy`, `check`, `sync --dry-run -v`, `--backup-dir`, `bisync`, límites `--bwlimit` (512k / 2M / horario docente) y comparativa `--transfers 1` vs `8`.
4. **[Cifrado en la nube, publicación web y automatización (RA4 · P4–P6)](docs/cifrado-publicacion-automatizacion.md)** — Remoto `crypt` (`seguro`), `serve http`, `serve webdav`, `rcd --rc-web-gui`, HTTPS TLS 1.3 con CA propia del RA3 y automatización diaria con `systemd timer` + `--log-file`.
5. **[Extra · Backups diarios en servidor NAS (Rclone + Restic)](docs/backup-servidor.md)** — Caso real en producción: automatización diaria con `cron`, diagnóstico del error de caducidad `invalid_grant`, recuperación vía túnel SSH en servidor *headless* y verificación de restauración con SHA-256.
