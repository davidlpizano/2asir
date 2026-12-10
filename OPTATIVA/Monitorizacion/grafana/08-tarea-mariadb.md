# 8. Tarea: Monitorización de bases de datos MariaDB

[← Anterior: 7. Alertas con Gmail](07-alertas-gmail.md) · [Índice](README.md)

Para monitorizar un servidor **MariaDB** con Prometheus y Grafana se utiliza
**`prometheus-mysqld-exporter`**, que consulta las variables de estado internas
de la base de datos y las expone en formato Prometheus en el puerto `9104`.

## 1. Instalar y asegurar MariaDB

En la máquina Debian (`monitoring`, `172.26.2.53`) donde ya están instalados
Prometheus y Grafana, instala el servidor MariaDB y ejecuta el asistente de
aseguramiento:

```bash
apt update
apt install -y mariadb-server
systemctl enable --now mariadb
mariadb-secure-installation
```

![Ejecución de mariadb-secure-installation en monitoring](../img/mariadb-secure-installation.jpg)

Accede a la consola de MariaDB (`mariadb`) y verifica los privilegios de `root`
y los usuarios iniciales en la base de datos `mysql`:

```sql
USE mysql;
SHOW GRANTS FOR 'root'@'localhost';
SELECT user, host FROM user;
```

![Comprobación de privilegios de root@localhost en MariaDB](../img/mariadb-root-grants.png)

![Listado de usuarios iniciales en MariaDB](../img/mariadb-usuarios-iniciales.png)

## 2. Crear y verificar el usuario de monitorización en MariaDB

Crea un usuario específico (`exporter`) con un máximo de `3` conexiones
simultáneas y los permisos mínimos necesarios (`PROCESS`, `REPLICATION CLIENT`,
`SELECT` y `SLAVE MONITOR`):

```sql
CREATE USER 'exporter'@'%' IDENTIFIED BY 'pass123' WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'%';
GRANT SLAVE MONITOR ON *.* TO 'exporter'@'%';
FLUSH PRIVILEGES;
```

![Creación del usuario exporter y asignación de privilegios en MariaDB](../img/mariadb-crear-usuario-exporter.png)

Comprueba que el usuario aparece en `mysql.user` y revisa sus privilegios:

```sql
SELECT user, host FROM user;
SHOW GRANTS FOR 'exporter'@'%';
```

![Verificación del usuario exporter y sus permisos en MariaDB](../img/mariadb-exporter-grants.jpg)

Prueba la conexión desde la terminal con el nuevo usuario para confirmar que
autentica correctamente:

```bash
mysql -u exporter -p
```

![Prueba de conexión exitosa con el usuario exporter en MariaDB](../img/mariadb-test-conexion-exporter.png)

## 3. Instalar `prometheus-mysqld-exporter` y comprobar el estado inicial

Instala el paquete oficial del exportador desde los repositorios de Debian:

```bash
apt install -y prometheus-mysqld-exporter
```

![Instalación del paquete prometheus-mysqld-exporter en Debian](../img/mariadb-instalar-mysqld-exporter.jpg)

Al consultar el estado justo tras la instalación, el servicio aparece en estado
**`failed`** (`Result: exit-code`) porque aún no tiene configurado el fichero de
credenciales para conectarse a MariaDB:

```bash
systemctl status prometheus-mysqld-exporter
```

![Servicio prometheus-mysqld-exporter en estado failed antes de configurar credenciales](../img/mariadb-exporter-status-failed.jpg)

Al listar los puertos en escucha con `ss -lntp`, se confirma que el puerto
`9104` del exportador todavía no está abierto (únicamente escuchan `22`,
`3306`, `9100`, `9090` y `3000`):

```bash
ss -lntp
```

![Salida de ss -lntp sin el puerto 9104 en escucha](../img/mariadb-ss-sin-9104.png)

## 4. Configurar las credenciales y arrancar el exportador

Crea el directorio `/etc/mysqld_exporter/` y el fichero oculto `.my.cnf` con
las credenciales del usuario `exporter`:

```bash
mkdir -p /etc/mysqld_exporter
cd /etc/mysqld_exporter/
nano .my.cnf
```

Contenido de `/etc/mysqld_exporter/.my.cnf`:

```ini
[client]
user=exporter
password=pass123
```

![Creación del directorio /etc/mysqld_exporter y fichero .my.cnf](../img/mariadb-crear-dir-my-cnf.png)

![Contenido del fichero de credenciales /etc/mysqld_exporter/.my.cnf](../img/mariadb-my-cnf-contenido.png)

Comprueba con qué usuario del sistema se ejecuta el servicio `systemd`, asigna
la propiedad del fichero a `prometheus:prometheus` y restringe los permisos a
`600` (`-rw-------`):

```bash
systemctl show prometheus-mysqld-exporter.service -p User -p Group
chown prometheus:prometheus /etc/mysqld_exporter/.my.cnf
chmod 600 /etc/mysqld_exporter/.my.cnf
ls -la
```

![Comprobación del usuario del servicio y cambio de propietario de .my.cnf](../img/mariadb-chown-my-cnf.png)

![Restricción de permisos con chmod 600 sobre .my.cnf](../img/mariadb-chmod-my-cnf.png)

Edita `/etc/default/prometheus-mysqld-exporter` para indicar al demonio la ruta
del fichero de credenciales mediante `--config.my-cnf`:

```bash
nano /etc/default/prometheus-mysqld-exporter
```

```ini
ARGS="--config.my-cnf=/etc/mysqld_exporter/.my.cnf"
```

![Configuración de ARGS en /etc/default/prometheus-mysqld-exporter](../img/mariadb-default-exporter-args.png)

Reinicia el servicio y verifica que pasa a estado **`active (running)`**:

```bash
systemctl restart prometheus-mysqld-exporter.service
systemctl status prometheus-mysqld-exporter.service
```

![Servicio prometheus-mysqld-exporter en estado active (running)](../img/mariadb-exporter-status-running.jpg)

Comprueba nuevamente con `ss -lntp` que el puerto `9104` ya está escuchando y
verifica con `curl` que el exportador devuelve `mysql_up 1`:

```bash
ss -lntp
curl -s localhost:9104/metrics | grep "^mysql_up"
```

![Puerto 9104 en escucha y métrica mysql_up 1 en localhost:9104/metrics](../img/mariadb-ss-9104-curl-metrics.png)

![Métricas del exportador accesibles desde el navegador en 172.26.2.53:9104/metrics](../img/mariadb-exporter-metrics-web.png)

## 5. Añadir el nuevo target en Prometheus

Una vez confirmado el puerto `9104`, añade un nuevo `job_name` en
`/etc/prometheus/prometheus.yml` bajo `scrape_configs`:

```yaml
  - job_name: mariadb
    static_configs:
      - targets: ['172.26.2.53:9104']
        labels:
          instance: 'mariadb'
```

![Configuración del nuevo job mariadb en prometheus.yml](../img/mariadb-prometheus-yml-target.png)

Valida la sintaxis YAML, reinicia Prometheus y comprueba en
`http://172.26.2.53:9090/targets` que el target `mariadb` aparece en estado
**UP**:

```bash
yamllint /etc/prometheus/prometheus.yml
systemctl restart prometheus
```

![Target mariadb en estado UP dentro de Prometheus Targets](../img/mariadb-prometheus-targets-up.png)

## 6. Visualizar métricas de MariaDB en Grafana

1. En Grafana (**Dashboards > New > Import**), importa un panel específico para
   MySQL/MariaDB (por ejemplo **Galera/MariaDB - Overview** o los IDs **`7362`**
   / **`14057`** de `grafana.com`) seleccionando la fuente de datos **prometheus**.
2. Verifica en el dashboard el estado del servicio (**Service Status: UP**), el
   tiempo de actividad (**Service Uptime**), las consultas por segundo
   (**Current QPS**) y las conexiones (**Mysql Connections**).

![Dashboard Galera/MariaDB - Overview en Grafana mostrando métricas en tiempo real](../img/mariadb-grafana-dashboard.png)

## 7. Prueba de estrés en MariaDB con `mysqlslap`

Para comprobar cómo reaccionan las métricas en Grafana bajo carga, crea una
base de datos y una tabla de prueba con algunos registros:

```sql
CREATE DATABASE testdb;
USE testdb;

CREATE TABLE test_table (
  id INT AUTO_INCREMENT PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  value INT NOT NULL
);

INSERT INTO test_table (name, value) VALUES ('Test1', 100), ('Test2', 200), ('Test3', 300);
SELECT * FROM test_table;
```

![Creación de la base de datos testdb y tabla test_table en MariaDB](../img/mariadb-testdb-tabla.jpg)

Instala el paquete `mariadb-client-compat` para disponer de la herramienta
`mysqlslap`:

```bash
apt install -y mariadb-client-compat
```

![Instalación del paquete mariadb-client-compat en Debian](../img/mariadb-instalar-client-compat.png)

Lanza la prueba de carga simulando `100` clientes concurrentes y `10`
iteraciones ejecutando `SELECT * FROM test_table` sobre `testdb`:

```bash
mysqlslap --user=root \
  --password=TU_CLAVE_ROOT \
  --host=localhost \
  --concurrency=100 \
  --iterations=10 \
  --query="SELECT * FROM test_table" \
  --create-schema=testdb
```

![Ejecución de mysqlslap con 100 conexiones concurrentes sobre testdb](../img/mariadb-mysqlslap-estres.png)

En el dashboard **MySQL Overview** de Grafana se observa el pico inmediato de
actividad: **Current QPS** sube hasta `64.29`, **MySQL Connections** alcanza
`79` conexiones simultáneas (`101` en *Max Used Connections*) y **MySQL Client
Thread Activity** registra `79` *Peak Threads Connected* y `76` *Peak Threads
Running*:

![Dashboard MySQL Overview en Grafana durante la prueba de estrés con mysqlslap](../img/mariadb-grafana-stress.png)
