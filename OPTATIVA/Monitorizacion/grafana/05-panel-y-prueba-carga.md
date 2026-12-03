# 5. Estresando al servidor (`Node Exporter Full` y `stress-ng`)

[← Anterior: 4. Varios servidores](04-varios-servidores.md) · [Índice](README.md) · [Siguiente: 6. Consultas personalizadas y paneles →](06-consultas-y-paneles.md)

Una vez añadida la fuente de datos Prometheus en Grafana, se puede importar un
panel predefinido para visualizar las métricas de Node Exporter y comprobar su
respuesta en tiempo real generando una carga controlada con `stress-ng`.

## Importar el panel Node Exporter Full

1. Inicia sesión en Grafana en `http://localhost:3000` y ve a **Dashboards > New > Import**.
2. En **Import via grafana.com**, introduce el ID **`1860`** (*Node Exporter Full*) y pulsa **Load**.
3. Selecciona **prometheus** en el desplegable de fuente de datos **Prometheus** y pulsa **Import**.
4. En la barra superior del panel, ajusta el filtro de instancia (`Job: node`, `Nodename: monitoring`, `Instance: 172.26.2.53:9100`), un rango temporal corto (**Last 5 minutes**) y el refresco automático (**Refresh: 5s**) para observar las variaciones casi en tiempo real.

## Instalación de `stress-ng`

`stress-ng` es una herramienta de línea de comandos diseñada para someter de
forma controlada a pruebas de esfuerzo distintos subsistemas del equipo (CPU,
memoria virtual, entrada/salida o disco) y validar tanto la estabilidad del
sistema como los paneles de monitorización.

En Debian o Ubuntu, instala el paquete con:

```bash
sudo apt update
sudo apt install -y stress-ng
```

En distribuciones basadas en Fedora/RHEL, puede instalarse con `sudo dnf install -y stress-ng`.

## Prueba de carga en memoria

Para generar una carga sostenida en la memoria RAM del nodo `monitoring`, ejecuta:

```bash
stress-ng --vm 1 --vm-bytes 1200M --vm-hang 0 --timeout 120s
```

### ¿Qué hace cada opción?

| Opción | Función |
| --- | --- |
| `--vm 1` | Inicia 1 proceso trabajador (*stressor*) de memoria virtual. |
| `--vm-bytes 1200M` | Reserva `1200 MiB` (`~1,17 GiB`) de memoria en dicho trabajador. |
| `--vm-hang 0` | Mantiene la memoria activa continuamente sin pausas intermedias antes de reescribir páginas. |
| `--timeout 120s` | Detiene la prueba automáticamente a los 120 segundos (2 minutos) y libera los recursos. |

![Ejecución de prueba de memoria con stress-ng](../img/stress-ng-memoria.png)

En la salida de consola se observa que:

- `stress-ng` inicia 1 trabajador `vm` con una duración máxima de 2 minutos (`setting to a 2 mins run per stressor`).
- Al comprobar que el equipo dispone únicamente de `1270 MB` libres sumando RAM y *swap*, avisa de que conviene utilizar `--oom-avoid` para evitar que el *OOM killer* del kernel finalice procesos por falta de memoria.
- El proceso reservado utiliza `1.17G` de memoria durante la prueba.

## Comprobación en el panel de Grafana

![Panel Node Exporter Full en Grafana durante la prueba con stress-ng](../img/grafana-node-exporter-stress.png)

En el bloque **Quick CPU / Mem / Disk** del panel *Node Exporter Full* sobre el
equipo `monitoring` (`1` núcleo de CPU, `2 GiB` de RAM, `1 GiB` de *swap* y
`7 GiB` en el sistema de archivos raíz) se aprecia el impacto inmediato de la
prueba:

- **RAM Used (`92.4%`)**: el indicador entra en zona crítica (rojo) al sumarse los `~1,17 GiB` reservados por `stress-ng` al consumo base del sistema operativo sobre los `2 GiB` totales.
- **SWAP Used (`6.6%`)**: ante la presión de memoria, el sistema comienza a mover páginas menos utilizadas al área de intercambio.
- **CPU Busy (`22.8%`) y Sys Load (`24.0%`)**: reflejan la actividad continua del trabajador escribiendo y recorriendo la memoria asignada (`--vm-hang 0`).
- **Pressure**: muestra los indicadores PSI (*Pressure Stall Information*) de espera por contención de recursos (`CPU 10.7%`, `Mem 4.2%`, `I/O 1.9%`).

Al cumplirse los `120s` indicados en `--timeout`, `stress-ng` finaliza
automáticamente, libera la memoria reservada y los medidores de RAM y CPU
descienden de nuevo a sus valores habituales en el panel.

## Prueba de carga en CPU

Para estresar la CPU del nodo `monitoring` usando todos sus núcleos disponibles
durante un minuto, ejecuta:

```bash
stress-ng --cpu $(nproc) --timeout 60s
```

| Opción | Función |
| --- | --- |
| `--cpu $(nproc)` | Lanza tantos trabajadores (*stressors*) de CPU como núcleos detecte `nproc` (`1` en este equipo). |
| `--timeout 60s` | Detiene la prueba automáticamente tras 60 segundos (1 minuto). |

![Ejecución de prueba de CPU con stress-ng](../img/stress-ng-cpu.png)

En la salida de consola se confirma la ejecución de 1 trabajador `cpu` durante
1 minuto y la finalización correcta sin fallos (`passed: 1: cpu (1)`,
`failed: 0`, `successful run completed in 1 min`).

### Comprobación de CPU en el panel de Grafana

![Panel Node Exporter Full en Grafana durante la prueba de CPU con stress-ng](../img/grafana-node-exporter-stress-cpu.png)

En el panel **Node Exporter Full** se observa claramente la saturación de CPU
mientras la RAM permanece estable (`RAM Used 37.6%`):

- **CPU Busy (`85.9%`)**: sube hasta la zona naranja al consumirse casi toda la capacidad del único núcleo.
- **Sys Load (`153.0%`)**: supera el `100%` (zona roja), lo que indica cola de procesos esperando turno de ejecución en ese núcleo.
- **Pressure (`CPU 45.8%`)**: refleja la contención por tiempo de CPU frente a `0.0%` en memoria.
- **CPU Basic**: en la parte inferior, la gráfica temporal muestra el repunte repentino de actividad al final del intervalo.
