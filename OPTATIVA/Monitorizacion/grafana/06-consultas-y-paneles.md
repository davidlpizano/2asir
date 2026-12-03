# 6. Creación de consultas personalizadas y diseño de nuevos paneles

[← Anterior: 5. Estresando al servidor](05-panel-y-prueba-carga.md) · [Índice](README.md) · [Siguiente: 7. Alertas con Gmail →](07-alertas-gmail.md)

Además de importar paneles predefinidos, Grafana permite crear *dashboards*
propios con consultas **PromQL** adaptadas a las métricas concretas que se
deseen vigilar.

## Consultas PromQL útiles con Node Exporter

| Métrica / Objetivo | Consulta PromQL | Qué calcula |
| --- | --- | --- |
| **Uso de CPU (%)** | `100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)` | Porcentaje de CPU ocupado por instancia en los últimos 5 minutos. |
| **RAM usada (%)** | `100 * (1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))` | Porcentaje real de memoria RAM consumida respecto al total. |
| **Espacio libre en `/` (%)** | `100 * (node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})` | Porcentaje de espacio disponible en el sistema de archivos raíz. |
| **Tráfico de red recibido** | `rate(node_network_receive_bytes_total{device!="lo"}[5m])` | Tasa de recepción en bytes/segundo excluyendo la interfaz `lo`. |
| **Estado del nodo** | `up{job="node"}` | Devuelve `1` si el objetivo responde y `0` si está caído. |

### Prueba rápida de consultas desde terminal

También puedes verificar una consulta PromQL directamente contra la API HTTP de
Prometheus usando `curl`:

```bash
curl -sG 'http://localhost:9090/api/v1/query' \
  --data-urlencode 'query=up{job="node"}'
```

## Crear un nuevo Dashboard y añadir paneles en Grafana

1. En Grafana (`http://localhost:3000`), ve a **Dashboards > New > New dashboard**.
2. Pulsa **Add visualization** y selecciona **prometheus** como fuente de datos.
3. Cambia el editor de consultas a modo **Code** (para escribir PromQL directamente).
4. Introduce una consulta, por ejemplo el uso de RAM por instancia:
   ```promql
   100 * (1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))
   ```
5. En el panel derecho de configuración:
   - **Panel options > Title**: asigna un nombre descriptivo (por ejemplo, `Uso de RAM (%)`).
   - **Standard options > Unit**: selecciona **Percent (0-100)**.
   - **Thresholds**: define umbrales de color (por ejemplo, amarillo a partir de `75` y rojo a partir de `90`).
6. Pulsa **Apply** y repite el proceso para añadir otros paneles (CPU, disco, red o estado `up`).
7. Pulsa el icono **Save dashboard**, indica un nombre (por ejemplo, `Panel personalizado ASIR`) y guarda.

## Dashboard portátil: `Mi Dashboard – David`

Se ha creado y validado (`python3 -m json.tool`) el archivo JSON portátil [`mi-dashboard-david.json`](mi-dashboard-david.json) listo para importar en **Grafana 13.3.1** (`http://172.26.2.53:3000`), con refresco cada `5s`, ventana `now-15m` a `now` y entrada de fuente de datos `${DS_PROMETHEUS}` (`prometheus`).

### Paneles y consultas verificadas contra Prometheus (`http://172.26.2.53:9090`)

| Panel | Tipo | Unidad / Umbrales | Consulta PromQL |
| --- | --- | --- | --- |
| **Uso de CPU (%)** | `timeseries` | `%` (`70` amarillo, `90` rojo) | `100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[2m])) * 100)` |
| **Memoria RAM libre (%)** | `gauge` | `%` (`0` rojo, `15` amarillo, `30` verde) | `100 * (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)` |
| **Actividad de disco (escritura/s)** | `timeseries` | `Bps` | `rate(node_disk_written_bytes_total{device!~"sr.*"}[1m])` |
| **Red - Bytes recibidos (1m)** | `timeseries` | `Bps` | `rate(node_network_receive_bytes_total{device!="lo"}[1m])` |

### Importación, prueba de estrés y comprobación (Práctica 06)

1. **Estresar el sistema y observar los 4 paneles**:
   Genera carga controlada en el nodo monitorizado (por ejemplo, con `stress-ng` sobre CPU, memoria y disco) y comprueba la subida en **Uso de CPU (%)**, el descenso en **Memoria RAM libre (%)** y los picos en **Actividad de disco (escritura/s)**:
   ```bash
   stress-ng --cpu 1 --vm 1 --vm-bytes 512M --hdd 1 --timeout 60s
   ```
2. **Exportar, borrar y reimportar el dashboard**:
   - Exporta el dashboard a JSON desde **Share > Export** (marcando **Export for sharing externally** para mantener `${DS_PROMETHEUS}` portátil, como en [`mi-dashboard-david.json`](mi-dashboard-david.json)).
   - Borra el dashboard original en **Dashboards**.
   - Impórtalo de nuevo desde **Dashboards > New > Import**, selecciona `prometheus` cuando solicite `DS_PROMETHEUS` y verifica que los 4 paneles cargan correctamente.
- **Nota sobre la API de Grafana**: al consultar `/api/datasources` sin autenticación, Grafana responde `401 Unauthorized` (requiere credenciales o token de API para automatizar consultas/importación vía HTTP).

## Evidencias y capturas

### Panel Gauge con consulta PromQL en modo Code

En el editor de paneles de Grafana (visualización **Gauge**), usando la fuente de datos `prometheus` y el editor en modo **Code**, se consulta el porcentaje de tiempo de CPU inactiva (`mode="idle"`) de la instancia `roma` en una ventana de 5 minutos:

```promql
rate(node_cpu_seconds_total{mode="idle", instance="roma"}[5m])*100
```

El indicador muestra `98.9` % de CPU libre (equivalente a ~`1.1` % de uso en ese intervalo):

![Panel Gauge en Grafana con consulta PromQL sobre node_cpu_seconds_total en la instancia roma](../img/grafana-panel-gauge-cpu-roma.jpg)

### Dashboard `Mi Dashboard – David` en reposo

Con el archivo [`mi-dashboard-david.json`](mi-dashboard-david.json) importado en Grafana (`http://172.26.2.53:3000`), los 4 paneles muestran las métricas en tiempo real de las instancias `172.26.2.53:9100`, `ia`, `paris` y `roma` (en reposo, `172.26.2.53:9100` registra `5.92%` de CPU y `60.0%` de RAM libre):

![Dashboard Mi Dashboard - David en Grafana con los 4 paneles en reposo](../img/grafana-mi-dashboard-david.png)

### Prueba de esfuerzo con `stress-ng` y variación en los paneles

Ejecución en `monitoring` (`172.26.2.53`) de la prueba combinada de CPU, memoria y disco (`stress-ng --cpu 1 --vm 1 --vm-bytes 512M --hdd 1 --timeout 60s`), completada en 1 minuto sin errores (`passed: 3`):

![Ejecución de stress-ng en el nodo monitoring](../img/stress-ng-practica06.png)

Durante la prueba, el panel **Uso de CPU (%)** en `172.26.2.53:9100` sube de `5.92%` a `64.7%` y **Actividad de disco (escritura/s)** registra un pico cercano a `70 MB/s`:

![Dashboard Mi Dashboard - David durante la prueba de estrés con stress-ng](../img/grafana-mi-dashboard-david-stress.png)
