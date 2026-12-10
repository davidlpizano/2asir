# 9. Monitorización de un servidor web (Apache2)

[← Anterior: 8. Monitorización de MariaDB](08-tarea-mariadb.md) · [Índice](README.md)

Para monitorizar un servidor web **Apache2** con Prometheus y Grafana se
utiliza **`prometheus-apache-exporter`**, que consulta el endpoint de estado
`mod_status` (`/server-status?auto`) y expone las métricas en formato
Prometheus en el puerto `9117`.

## 1. Instalar Apache2 y comprobar `mod_status`

Si todavía no tienes Apache2 instalado en el servidor Debian, instálalo y
habilita el servicio:

```bash
apt update
apt install -y apache2
systemctl enable --now apache2
```

Asegúrate de que el módulo `status` está activo (`mod_status` suele venir
habilitado por defecto en Debian):

```bash
a2enmod status
systemctl reload apache2
```

Revisa `/etc/apache2/mods-enabled/status.conf` para confirmar que `Location /server-status`
tiene `ExtendedStatus On` y permite el acceso desde `localhost` (o desde la IP
donde ejecute el exportador):

```apache
<IfModule mod_status.c>
    <Location /server-status>
        SetHandler server-status
        Require local
    </Location>
    ExtendedStatus On
</IfModule>
```

Verifica desde la terminal que `mod_status` responde en formato legible para el
exportador:

```bash
curl -s http://localhost/server-status?auto
```

## 2. Instalar y configurar `prometheus-apache-exporter`

Instala el paquete oficial del exportador desde los repositorios de Debian:

```bash
apt install -y prometheus-apache-exporter
```

Si necesitas ajustar la URI de consulta (por defecto
`http://localhost/server-status/?auto`), revisa
`/etc/default/prometheus-apache-exporter`:

```ini
ARGS="--scrape_uri=http://localhost/server-status?auto"
```

Habilita/reinicia el servicio y comprueba que está **`active (running)`**, que
escucha en el puerto **`9117`** y que devuelve `apache_up 1`:

```bash
systemctl enable --now prometheus-apache-exporter
systemctl status prometheus-apache-exporter
ss -lntp | grep 9117
curl -s localhost:9117/metrics | grep "^apache_up"
```

## 3. Añadir el target en Prometheus

En `/etc/prometheus/prometheus.yml`, añade un nuevo `job_name` bajo
`scrape_configs` (sustituyendo la IP si Apache2 está en otro nodo):

```yaml
  - job_name: apache
    static_configs:
      - targets: ['172.26.2.53:9117']
        labels:
          instance: 'apache'
```

Valida la sintaxis YAML, reinicia Prometheus y comprueba en
`http://172.26.2.53:9090/targets` que el target `apache` aparece en estado
**UP**:

```bash
yamllint /etc/prometheus/prometheus.yml
systemctl restart prometheus
```

## 4. Visualizar métricas de Apache2 en Grafana

1. En Grafana (**Dashboards > New > Import**), importa un dashboard específico
   para Apache (por ejemplo el ID **`3894`** de `grafana.com`) seleccionando la
   fuente de datos **prometheus**.
2. Comprueba métricas clave como disponibilidad (`apache_up`), peticiones totales
   (`rate(apache_accesses_total[1m])`), tráfico enviado
   (`rate(apache_sent_kilobytes_total[1m])`) y estado de los *workers*
   (`apache_workers`, `apache_scoreboard`).

## 5. Prueba de carga sobre Apache2 con `ab` (ApacheBench)

Para comprobar la respuesta de los paneles bajo carga, instala `apache2-utils` y
lanza una batería de peticiones concurrentes con `ab`:

```bash
apt install -y apache2-utils
ab -n 10000 -c 100 http://localhost/
```

Resultado verificado en `monitoring` (`172.26.2.53`):
- `Complete requests: 10000` (`Failed requests: 0`) en `4.079 seconds` (`2451.74 req/s`).
- En `http://localhost:9117/metrics`: `apache_up 1`, `apache_accesses_total 10003`, `apache_sent_kilobytes_total 107951` y `apache_workers{state="busy"} 1` / `apache_workers{state="idle"} 124`.

## Evidencias y capturas

> **Verificado por CLI/API en `172.26.2.53` (pendiente de adjuntar capturas del navegador):**
> - `apache2.service` (`Apache/2.4.72 (Debian)`) y `prometheus-apache-exporter.service` (`active (running)`) escuchando en los puertos `80` y `9117`.
> - Target `apache` (`http://172.26.2.53:9117/metrics`) en estado **`up`** en `http://172.26.2.53:9090/targets`.
> - Dashboard de Apache en Grafana (`http://172.26.2.53:3000`, por ejemplo ID `3894`) mostrando las métricas en tiempo real durante la prueba con `ab`.
