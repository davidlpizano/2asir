# 4. Monitorización de varios servidores

[← Anterior: 3. Añadir Prometheus como Data Source](03-prometheus-data-source.md) · [Índice](README.md) · [Siguiente: 5. Estresando al servidor →](05-panel-y-prueba-carga.md)

Prometheus permite centralizar en un único servidor las métricas de varios
equipos de la red. Para ello, cada servidor adicional debe ejecutar
**Node Exporter** y ser declarado como objetivo (*target*) en el servidor
Prometheus.

## 1. Instalar Node Exporter en los servidores remotos

En cada servidor que quieras monitorizar (por ejemplo `servidor-web` o `nodo2`),
instala únicamente el exportador de métricas:

```bash
sudo apt update
sudo apt install -y prometheus-node-exporter
sudo systemctl enable --now prometheus-node-exporter
```

Comprueba que el servicio está activo y escuchando en el puerto `9100`:

```bash
systemctl status prometheus-node-exporter
ss -tlnp | grep 9100
```

| Comando / Opción | Función |
| --- | --- |
| `prometheus-node-exporter` | Servicio que expone las métricas del sistema en `http://IP_SERVIDOR:9100/metrics`. |
| `systemctl enable --now` | Habilita el arranque automático con el sistema e inicia el servicio de inmediato. |
| `ss -tlnp` | Lista los puertos TCP en escucha (`-t -l -n`) junto con el proceso asociado (`-p`). |

> Asegúrate de que el cortafuegos del servidor remoto permite el tráfico TCP al
> puerto `9100` desde la IP del servidor Prometheus.

## 2. Añadir los servidores en `/etc/prometheus/prometheus.yml`

En el servidor **Prometheus**, edita `/etc/prometheus/prometheus.yml` y añade las
direcciones IP de los nodos remotos dentro del bloque `scrape_configs`:

```yaml
scrape_configs:
  - job_name: "node"
    static_configs:
      - targets:
          - "localhost:9100"
          - "172.26.2.54:9100"
          - "172.26.2.55:9100"
```

Sustituye las direcciones IP por las de tus máquinas reales. También puedes
definir trabajos (`job_name`) separados si deseas agrupar los equipos por rol.

## 3. Validar sintaxis y reiniciar Prometheus

Valida el formato YAML antes de aplicar cambios y reinicia el servicio:

```bash
sudo yamllint /etc/prometheus/prometheus.yml
sudo systemctl restart prometheus
```

## 4. Comprobación en Prometheus y Grafana

1. Abre `http://IP_PROMETHEUS:9090/targets` y verifica que todos los nodos aparecen en estado **UP**.
2. En Grafana, dentro del panel **Node Exporter Full**, utiliza el desplegable superior **Instance** o **Nodename** para alternar entre los distintos servidores monitorizados.

## Evidencias y capturas

> **Pendiente de adjuntar capturas del ejercicio realizado:**
> - Salida de `systemctl status prometheus-node-exporter` en el nodo remoto.
> - Vista de `http://localhost:9090/targets` mostrando varios objetivos en estado **UP**.
> - Selector **Instance / Nodename** en Grafana mostrando los distintos servidores.
