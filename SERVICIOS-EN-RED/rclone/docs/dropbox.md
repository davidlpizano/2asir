# Configuración y funcionamiento de Rclone con Dropbox

Guía paso a paso para añadir un segundo proveedor en la nube (**Dropbox**) en el mismo archivo de configuración `rclone.conf`, montarlo en paralelo junto a Google Drive y verificar la sincronización bidireccional.

---

## 1. Creación del remoto `dropbox` en `rclone config`

Ejecutamos `rclone config`, donde ya aparece listado el remoto previo de Google Drive (`david-rclone`), y elegimos **`n` (*New remote*)** asignándole el nombre `dropbox`:

![Creación del nuevo remoto dropbox en rclone config](../img/09_dropbox_nuevo_remoto.png)

---

## 2. Selección de tipo de almacenamiento y autenticación OAuth 2.0

1. En **`Storage>`** seleccionamos **`13` (`dropbox`)**.
2. Dejamos `client_id` y `client_secret` en blanco (usando la app integrada de Rclone para Dropbox).
3. En `Edit advanced config?` respondemos `n` y en `Use auto config?` respondemos `y`.

![Selección de Storage 13 y generación de token OAuth 2.0 de Dropbox](../img/10_dropbox_config_token.png)

4. Rclone abre el navegador en la página de consentimiento oficial de **Dropbox**, donde se detallan los permisos de lectura/escritura y gestión de archivos compartidos. Pulsamos **Permitir**:

![Autorización de permisos OAuth 2.0 en Dropbox](../img/07_dropbox_oauth_permisos.png)

5. Tras autorizar, Dropbox redirige a `http://localhost:53682` entregando el código de autorización y mostrando `Success!`:

![Confirmación de callback OAuth 2.0 de Dropbox en el navegador](../img/08_dropbox_oauth_success.png)

6. Volvemos a la terminal y confirmamos **`y` (*Yes this is OK*)** para guardar el remoto `dropbox` con su `access_token`.

---

## 3. Montaje FUSE y verificación de sincronización

### 3.1. Montar la carpeta remota en segundo plano
Creamos el directorio local y montamos `dropbox:rclone` usando caché de escrituras en modo demonio:

```bash
mkdir -p ~/Escritorio/rclone-dropbox
rclone mount dropbox:rclone ~/Escritorio/rclone-dropbox --vfs-cache-mode writes --daemon
```

![Montaje FUSE de Dropbox en segundo plano](../img/11_dropbox_mount_comando.png)

### 3.2. Prueba de subida desde el gestor de archivos
En el gestor de archivos conviven ahora ambas unidades remotas (`rclone` de Google Drive y `rclone-dropbox` de Dropbox). Copiamos un documento de prueba (`Práctica08.-Monitorización Mysql.pdf`, 896,0 kB) dentro de `rclone-dropbox`:

![Unidad rclone-dropbox montada con el archivo de prueba](../img/12_dropbox_gestor_archivos.png)

### 3.3. Verificación en la web de Dropbox
Al abrir `https://www.dropbox.com/home/rclone` en el navegador, comprobamos que el PDF aparece sincronizado automáticamente en la nube:

![Verificación del archivo sincronizado en dropbox.com/home/rclone](../img/13_dropbox_web_verificacion.png)

Para desmontar la unidad cuando no se necesite:
```bash
fusermount -u ~/Escritorio/rclone-dropbox
```

---

[← Anterior: Google Drive](google-drive.md) | [Volver al README principal](../README.md) | [Siguiente: Sincronización y límites →](sincronizacion-y-limites.md)
