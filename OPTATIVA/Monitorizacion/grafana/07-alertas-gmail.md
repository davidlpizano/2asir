# 7. Alertas con Gmail

[← Anterior: 6. Consultas personalizadas y paneles](06-consultas-y-paneles.md) · [Índice](README.md) · [Siguiente: 8. Tarea MariaDB →](08-tarea-mariadb.md)

Grafana incluye su propio motor de alertas (*Grafana Alerting*) capaz de evaluar
consultas PromQL periódicamente y enviar notificaciones por correo electrónico
cuando se supera un umbral.

## 1. Preparar una contraseña de aplicación en Gmail

Las cuentas de Google con verificación en dos pasos no permiten usar la
contraseña habitual en clientes SMTP. Para que Grafana envíe correos:

1. Accede a tu cuenta de Google > **Seguridad** > **Verificación en dos pasos** (debe estar activa).
2. Entra en **Contraseñas de aplicaciones**, genera una nueva (por ejemplo, `Grafana`) y guarda el código de 16 caracteres sin espacios.

## 2. Configurar SMTP en `/etc/grafana/grafana.ini`

Edita el archivo de configuración de Grafana para habilitar el envío por SMTP:

```bash
sudo nano /etc/grafana/grafana.ini
```

Localiza la sección `[smtp]` y configúrala con tus datos (sustituyendo los
valores de ejemplo por tu dirección real y la contraseña de aplicación):

```ini
[smtp]
enabled = true
host = smtp.gmail.com:587
user = tu_correo@gmail.com
password = CONTRASENA_DE_APLICACION
skip_verify = false
from_address = tu_correo@gmail.com
from_name = Grafana
```

Reinicia Grafana y comprueba que el servicio arranca sin errores:

```bash
sudo systemctl restart grafana-server
sudo systemctl status grafana-server
```

![Inicio de la sección SMTP en grafana.ini](../img/grafana-smtp-inicio.png)

![Configuración completa de SMTP con Gmail en grafana.ini](../img/grafana-smtp-config.jpg)

![Reinicio y estado activo de grafana-server.service](../img/grafana-smtp-restart-status.png)

## 3. Crear el Contact Point en Grafana

1. Ve a **Alerting > Contact points > Add contact point**.
2. Asigna un nombre (por ejemplo, `gmail-admin` o `Alertas Gmail`).
3. En **Integration**, selecciona **Email** e introduce el correo destinatario en **Addresses**.
4. Pulsa **Test** para enviar un correo de prueba y confirmar que llega a la bandeja de entrada.
5. Pulsa **Save contact point**.

![Configuración del Contact Point gmail-admin en Grafana](../img/grafana-contact-point-gmail.png)

![Envío exitoso de notificación de prueba en Contact Point](../img/grafana-contact-point-test.png)

## 4. Crear una regla de alerta (*Alert rule*)

1. Ve a **Alerting > Alert rules > New alert rule**.
2. Define la consulta PromQL a vigilar. Por ejemplo, para vigilar la memoria disponible en MiB (`Alto uso de RAM`):
   ```promql
   node_memory_MemAvailable_bytes/1024^2
   ```
   *(También puedes crear alertas de CPU con `100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[1m])) * 100)`).*
3. Configura la expresión de umbral (por ejemplo, `Is below 400` MiB) y el tiempo de evaluación (por ejemplo, evaluar cada `1m`).
4. Crea o selecciona una carpeta (por ejemplo, `servidor`) y añade etiquetas si lo necesitas (por ejemplo, `type=memory`).
5. En **Notifications**, selecciona el *Contact point* `gmail-admin`.
6. Guarda la regla y provoca carga temporal con `stress-ng --vm 1 --vm-bytes 1200M --vm-hang 0 --timeout 120s` para verificar el disparo de la alerta (`Firing`) y la recepción del correo.

![Definición de la consulta y condición de la regla Alto uso de RAM](../img/grafana-alerta-ram-query.png)

![Creación de la carpeta servidor para organizar la regla](../img/grafana-alerta-carpeta-servidor.png)

![Asignación de la etiqueta type=memory en la regla de alerta](../img/grafana-alerta-etiqueta-memory.png)

## Evidencias y capturas

- Regla de alerta **Alto uso de RAM** en estado **Firing** sobre la instancia `172.26.2.53:9100` (con notificación configurada hacia `gmail-admin`) tras caer la memoria disponible por debajo del umbral de `400 MiB`:

![Regla de alerta Alto uso de RAM en estado Firing](../img/grafana-alerta-ram-firing.png)
