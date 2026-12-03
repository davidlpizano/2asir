# 8. Tarea: Monitorización de bases de datos MariaDB

[← Anterior: 7. Alertas con Gmail](07-alertas-gmail.md) · [Índice](README.md)

Para monitorizar un servidor **MariaDB** con Prometheus y Grafana se utiliza
**`prometheus-mysqld-exporter`**, que consulta las variables de estado internas
de la base de datos y las expone en formato Prometheus en el puerto `9104`.

## 1. Instalar MariaDB (si no está instalada) y `prometheus-mysqld-exporter`

En Debian o Ubuntu, instala el servidor MariaDB y el exportador oficial:

```bash
sudo apt update
sudo apt install -y mariadb-server prometheus-mysqld-exporter
sudo systemctl enable --now mariadb
```

## 2. Crear el usuario de monitorización en MariaDB

Accede a la consola de MariaDB como administrador y crea un usuario específico
con los permisos mínimos necesarios (`PROCESS`, `REPLICATION CLIENT` y `SELECT`
sobre `performance_schema`):

```bash
sudo mariadb
```

```sql
CREATE USER 'exporter'@'localhost' IDENTIFIED BY 'CAMBIA_ESTA_CLAVE'
  WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'localhost';
FLUSH PRIVILEGES;
EXIT;
```

## 3. Configurar las credenciales del exportador

Configura el archivo `/etc/.mysqld_exporter.cnf` (o la ruta que lea la unidad
`prometheus-mysqld-exporter` en tu distribución) para que el exportador se
autentique sin exponer la contraseña en la línea de comandos:

```bash
sudo tee /etc/.mysqld_exporter.cnf > /dev/null <<'EOF'
[client]
user=exporter
password=CAMBIA_ESTA_CLAVE
EOF
sudo chown root:prometheus /etc/.mysqld_exporter.cnf
sudo chmod 640 /etc/.mysqld_exporter.cnf
```

Comprueba en `/etc/default/prometheus-mysqld-exporter` que el parámetro apunta al
archivo de configuración (`ARGS="--config.my-cnf=/etc/.mysqld_exporter.cnf"`) y
reinicia el servicio:

```bash
sudo systemctl enable --now prometheus-mysqld-exporter
sudo systemctl restart prometheus-mysqld-exporter
systemctl status prometheus-mysqld-exporter
```

Verifica que expone métricas de MySQL/MariaDB en el puerto `9104`:

```bash
curl -s http://localhost:9104/metrics | head -n 20
```

## 4. Añadir el trabajo en Prometheus

En `/etc/prometheus/prometheus.yml`, añade un nuevo `job_name` bajo
`scrape_configs`:

```yaml
  - job_name: "mariadb"
    static_configs:
      - targets: ["localhost:9104"]
```

Valida el YAML y reinicia Prometheus:

```bash
sudo yamllint /etc/prometheus/prometheus.yml
sudo systemctl restart prometheus
```

Comprueba en `http://localhost:9090/targets` que el trabajo `mariadb` aparece en
estado **UP**.

## 5. Visualizar métricas de MariaDB en Grafana

1. En Grafana (**Dashboards > New > Import**), importa un panel específico para MySQL/MariaDB (por ejemplo el ID **`7362`** o **`14057`** de `grafana.com`) seleccionando la fuente de datos **prometheus**.
2. Comprueba métricas clave como conexiones activas (`mysql_global_status_threads_connected`), consultas por segundo (`rate(mysql_global_status_questions[1m])`), consultas lentas (`mysql_global_status_slow_queries`) y tiempo de actividad (`mysql_global_status_uptime`).

## Evidencias y capturas

> **Pendiente de adjuntar capturas del ejercicio realizado:**
> - Estado activo de `prometheus-mysqld-exporter` y salida de métricas en `:9104/metrics`.
> - Target `mariadb` en estado **UP** dentro de `http://localhost:9090/targets`.
> - Panel de Grafana mostrando las métricas en tiempo real de MariaDB.
