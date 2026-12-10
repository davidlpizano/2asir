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

![Paquetes instalados y módulo status_module activo en Apache2](../img/apache-instalar-paquetes.png)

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
exportador. El parámetro `-s` (*silent*) oculta la barra de progreso de `curl`,
y `?auto` indica a Apache que devuelva las estadísticas en **texto plano
`clave: valor`** (en lugar de HTML) para que `prometheus-apache-exporter` pueda
leerlas automáticamente:

```bash
curl -s http://localhost/server-status?auto
```

![Salida de curl -s http://localhost/server-status?auto en formato clave-valor](../img/apache-server-status-auto.png)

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

![Estado activo de apache2 y prometheus-apache-exporter, puertos 80 y 9117 en escucha y apache_up 1](../img/apache-exporter-status.png)

![Métricas del exportador de Apache accesibles en 172.26.2.53:9117/metrics](../img/apache-exporter-metrics-web.png)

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

![Target apache en estado UP dentro de Prometheus Targets](../img/apache-prometheus-targets-up.png)

![Gráfica PromQL rate(apache_accesses_total[1m]) en Prometheus mostrando los picos de tráfico](../img/apache-prometheus-graph.png)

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
ab -n 30000 -c 100 http://localhost/
```

![Resultados de ApacheBench con 30000 peticiones concurrentes y métricas actualizadas](../img/apache-ab-estres.png)

En el dashboard **Apache Full** (ID `3894`) de Grafana se observa el pico
inmediato durante la prueba de estrés: **Requests / Traffic** alcanza `912 req/s`
y `10.1 MB/s`, **Average Response Time** sube a `3.86 ms` y se monitorizan en
tiempo real los **Workers** (`74` *idle*, `1` *busy*) y las **Connections**:

![Dashboard Apache Full en Grafana mostrando métricas en tiempo real y pico de carga](../img/apache-grafana-dashboard.png)

![Vista de 15 minutos en Apache Full con picos en Workers y Connections tras las pruebas de carga](../img/apache-grafana-15m.png)
