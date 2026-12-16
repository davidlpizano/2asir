# Configuración y funcionamiento de Rclone con Google Drive

Guía paso a paso para conectar **Rclone** con **Google Drive** usando credenciales OAuth 2.0 propias de Google Cloud, renovar tokens y montar una carpeta remota como unidad local en Linux.

---

## 1. Flujo de autenticación OAuth 2.0

Por defecto, si se dejan vacíos `client_id` y `client_secret`, Rclone utiliza una clave interna compartida entre todos sus usuarios, lo que provoca limitaciones de cuota y menor velocidad. Crear un cliente OAuth propio en Google Cloud otorga cuota dedicada y mayor estabilidad.

```mermaid
flowchart LR
    A["Terminal (rclone config)"] -->|"Abre navegador en :53682"| B["Google Auth Platform (OAuth 2.0)"]
    B -->|"Callback http://127.0.0.1:53682/?state=..."| A
    A -->|"Guarda access_token y refresh_token"| C["~/.config/rclone/rclone.conf"]
    C -->|"rclone mount (FUSE)"| D["~/Escritorio/rclone"]
```

---

## 2. Creación del cliente OAuth 2.0 en Google Cloud

En **Google Cloud Console** (*Google Auth Platform*):

1. Habilitar la **Google Drive API** en el proyecto.
2. Acceder a **Google Auth Platform → Clientes** y crear un cliente OAuth 2.0 (en esta práctica, `rclone-servicios`).
3. Si se crea como **Aplicación web**, registrar en **URIs de redireccionamiento autorizados**:
   ```text
   http://127.0.0.1:53682/
   ```
   *(Si se crea como **Aplicación de escritorio**, Google permite el callback a `127.0.0.1` automáticamente.)*
4. Copiar el **ID de cliente** (`client_id`) y el **Secreto del cliente** (`client_secret`).

![Paso 1: Cliente OAuth 2.0 en Google Cloud Console](../img/01_google_cloud_oauth_cliente.png)

> [!IMPORTANT]
> En **Google Auth Platform → Público**, conviene pulsar **Publicar aplicación** (*En producción*) para evitar que Google caduque automáticamente el `refresh_token` cada 7 días (comportamiento del estado *Prueba*).

---

## 3. Configuración del remoto en `rclone config`

Ejecutamos `rclone config` para crear o editar el remoto `david-rclone` (`type: drive`):

1. **`client_id`**: pegamos el ID de cliente propio de Google Cloud.
2. **`client_secret`**: pegamos el secreto asociado.
3. **`scope`**: elegimos **`1` (`drive`)** para acceso completo a los archivos (excluyendo *Application Data Folder*).

![Paso 2: Credenciales OAuth y scope en rclone config](../img/02_rclone_config_credenciales.png)

4. **`service_account_file`**: vacío (no usamos cuenta de servicio JSON).
5. **`Edit advanced config?`**: `n`.
6. **`Use auto config?`**: `y` (equipo con navegador gráfico).
7. Rclone levanta el listener temporal en `http://127.0.0.1:53682` y abre el navegador para autorizar la cuenta. Al confirmar, recibe el código (`Got code`).
8. **`Configure this as a Shared Drive (Team Drive)?`**: `n`.
9. Rclone muestra el resumen (`Configuration complete`) con el `token` JSON generado y guardamos el remoto.

![Paso 3: Auto config y generación de token OAuth 2.0](../img/03_rclone_config_oauth_token.png)

En el navegador, Google redirige al callback local mostrando la confirmación de éxito:

![Paso 4: Confirmación de callback OAuth 2.0 en el navegador](../img/04_navegador_oauth_success.png)

---

## 4. Reconexión de token y montaje FUSE en Linux

### 4.1. Renovar el token con `rclone config reconnect`
Si el token caduca o se cambian permisos, se puede refrescar sin recrear el remoto:

```bash
rclone config reconnect david-rclone:
```

### 4.2. Montaje de la carpeta remota en local
Creamos el punto de montaje y montamos `david-rclone:rclone` en segundo plano:

```bash
mkdir -p ~/Escritorio/rclone
rclone mount david-rclone:rclone ~/Escritorio/rclone --vfs-cache-mode writes --daemon
```

Aspectos clave reflejados en la captura:
- **Ruta del punto de montaje**: usar ruta absoluta o `~/Escritorio/rclone` (si se usa una ruta relativa desde otro directorio como `~/.config`, `fusermount` devolverá `No such file or directory`).
- **`--vfs-cache-mode writes`**: activa caché local de escrituras para operar con normalidad desde aplicaciones gráficas.
- **`--daemon`**: ejecuta el montaje en segundo plano (sin este flag, pulsar `Ctrl+C` desmonta la unidad inmediatamente).
- **Desmontar manualmente**: `fusermount -u ~/Escritorio/rclone`.

![Paso 5: Reconexión de token y montaje FUSE con --daemon](../img/05_rclone_reconnect_y_mount.png)

### 4.3. Verificación en el gestor de archivos
Una vez montado, el volumen `rclone` aparece integrado en la barra lateral del gestor de archivos con botón de expulsión:

![Paso 6: Unidad rclone montada en el gestor de archivos](../img/06_gestor_archivos_rclone_montado.png)

---

[← Volver al README principal](../README.md) | [Siguiente: Dropbox →](dropbox.md)
