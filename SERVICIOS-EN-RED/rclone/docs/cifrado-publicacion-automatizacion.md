# Cifrado en la nube, publicación web y automatización (RA4 · P4–P6)

Guía práctica sobre cifrado en cliente (`crypt`), publicación de remotos para el navegador (`serve http`, `serve webdav`, `rcd --rc-web-gui`, **HTTPS TLS 1.3 con CA propia**) y automatización diaria con temporizadores **`systemd`** y registro `--log-file`.

---

## 1. Cifrado en cliente con `crypt` (P4)

Creamos el remoto **`seguro`** de tipo `crypt` apuntando a `gdrive:cifrado` con cifrado estándar de nombres de archivo y directorios (`filename_encryption=standard`, `directory_name_encryption=true`) y contraseñas aleatorias (censuradas con `***`):

```bash
rclone config create seguro crypt \
  remote="gdrive:cifrado" \
  filename_encryption=standard \
  directory_name_encryption=true \
  password="***" \
  password2="***"
```

Subimos 3 ficheros a `seguro:` y comparamos la vista descifrada (`rclone ls seguro:`) frente a lo almacenado realmente en la nube (`rclone ls gdrive:cifrado` + cabecera binaria con `xxd`):

```bash
rclone copy /tmp/p3-small/docs/nota_1.txt seguro: -v
rclone copy /tmp/p3-small/datos/tabla_1.csv seguro: -v
rclone copy /tmp/p3-small/logs/servicio_1.log seguro: -v
rclone ls seguro:
rclone ls gdrive:cifrado
rclone cat gdrive:cifrado/ee97dcp85msq3pc3j3vie38s88 | head -c 48 | xxd
```

| Vista | Nombres | Tamaños | Detalle técnico |
| :--- | :--- | :---: | :--- |
| **`rclone ls seguro:`** (descifrado) | `servicio_1.log`, `tabla_1.csv`, `nota_1.txt` | `46 B`, `15 B`, `33 B` | Descifrado transparente al vuelo en cliente. |
| **`rclone ls gdrive:cifrado`** (nube) | `ee97dcp85msq3pc3j3vie38s88`, `pkg00anagto2fegpeud23kk5e8`, `qitsba1hes15hm3t71bi69i83s` | `94 B`, `63 B`, `81 B` | Cifrado **XSalsa20 + Poly1305** (+48 B exactos: cabecera `RCLONE\0\0` 8 B + nonce 24 B + MAC 16 B). |

![Cifrado en cliente (crypt): vista descifrada vs nube cifrada](../img/28_crypt_seguro.png)

---

## 2. El navegador como cliente (P5)

### 2.1 Publicación HTTP en solo lectura (`rclone serve http`)

```bash
rclone serve http gdrive:ASIR-RA4 --addr 0.0.0.0:8080 --read-only --user asir --pass ***
```

- Sin credenciales devuelve **`HTTP 401 Unauthorized`**.
- Tras autenticarse (`asir` / `***`), sirve el directorio navegable en solo lectura (`HTTP 200 OK`):

![Publicación HTTP en solo lectura (rclone serve http)](../img/29_serve_http_navegador.png)

### 2.2 WebDAV (`serve webdav`) e interfaz web (`rcd --rc-web-gui`)

1. **WebDAV** sobre `gdrive:ASIR-RA4-copia` (montable desde el gestor de archivos en `dav://<IP>:8081/`):
   ```bash
   rclone serve webdav gdrive:ASIR-RA4-copia --addr 0.0.0.0:8081 --user asir --pass ***
   curl -sS -u asir:*** -X PROPFIND -H "Depth: 1" http://127.0.0.1:8081/
   ```
   Responde **`HTTP/1.1 207 Multi-Status`** con el listado XML DAV.
2. **Interfaz web y API RC (`rclone rcd --rc-web-gui`)**:
   ```bash
   rclone rcd --rc-addr 127.0.0.1:5572 --rc-user asir --rc-pass *** --rc-web-gui
   rclone rc --url http://127.0.0.1:5572 --user asir --pass *** config/listremotes
   rclone rc --url http://127.0.0.1:5572 --user asir --pass *** operations/list fs="gdrive:" remote="ASIR-RA4"
   ```

![Servicio WebDAV e interfaz RC / Web GUI](../img/30_webdav_y_rc_gui.png)

### 2.3 ¿Por qué el navegador ya no puede abrir `ftp://`?

Chrome/Chromium (desde v88) y Firefox (desde v88–90) retiraron el soporte de `ftp://` porque:
1. **Sin cifrado:** credenciales (`USER`/`PASS`) y archivos viajan en texto claro, expuestos a *sniffing* y MitM.
2. **Problemas con NAT y cortafuegos:** requiere doble conexión TCP (control y datos en modo activo/pasivo).
3. **Superficie de ataque heredada:** mantener un parser FTP antiguo suponía riesgo de seguridad sin beneficio práctico.
4. **Uso residual (< 0,1 %):** sustituido por **HTTPS/WebDAVS** en navegador y **FTPES/SFTP** en clientes dedicados.

### 2.4 Extra: Servir con HTTPS usando certificado de la CA del RA3

Se firma un certificado `rclone.crt` (`CN=rclone.asir.lan`, SAN `DNS:rclone.asir.lan, DNS:localhost, IP:127.0.0.1`) con la CA propia `ASIR-RA3-CA` y se publica con `--cert` y `--key`:

```bash
rclone serve http gdrive:ASIR-RA4 --addr 0.0.0.0:8443 --read-only \
  --user asir --pass *** --cert ca/rclone.crt --key ca/rclone.key
curl -v --cacert ca/ca.crt -u asir:*** -I https://127.0.0.1:8443/
```

Confirmamos negociación **TLSv1.3 (`TLS_AES_128_GCM_SHA256`)**, **HTTP/2 200** y emisor `CN=ASIR-RA3-CA`:

![Extra Excelente: rclone serve http con HTTPS (CA propia RA3)](../img/31_serve_https_ca_ra3.png)

---

## 3. Automatización diaria con `systemd timer` y `--log-file` (P6)

Se programan las unidades de usuario en `~/.config/systemd/user/` cargando `RCLONE_CONFIG_PASS=***` desde `~/.config/rclone/rclone.env` (`chmod 600`):

**`rclone-backup-ra4.service`:**
```ini
[Unit]
Description=Copia diaria automatizada de ASIR-RA4 con Rclone
After=network-online.target

[Service]
Type=oneshot
EnvironmentFile=%h/.config/rclone/rclone.env
ExecStart=/usr/bin/rclone copy gdrive:ASIR-RA4/docs gdrive:ASIR-RA4-diario/docs --log-file=%h/.local/log/rclone-backup-ra4.log --log-level INFO --stats-one-line
```

**`rclone-backup-ra4.timer`:**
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

Activación, prueba inmediata y comprobación del registro (`status=0/SUCCESS`):

```bash
systemctl --user daemon-reload
systemctl --user enable --now rclone-backup-ra4.timer
systemctl --user start rclone-backup-ra4.service
systemctl --user list-timers rclone-backup-ra4.timer --no-pager
cat ~/.local/log/rclone-backup-ra4.log
```

![Automatización diaria con systemd timer y registro (--log-file)](../img/32_systemd_timer_y_log.png)

---

[← Anterior: Sincronización y límites](sincronizacion-y-limites.md) | [Volver al README principal](../README.md) | [Siguiente: Extra · Backup en servidor →](backup-servidor.md)
