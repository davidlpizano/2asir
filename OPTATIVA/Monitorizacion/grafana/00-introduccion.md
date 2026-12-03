# 0. Introducción a Prometheus y Grafana

[Índice](README.md) · [Siguiente: 1. Instalación de Prometheus →](01-prometheus-node-exporter.md)

La monitorización moderna de sistemas separa la **recolección y almacenamiento
de métricas** de su **visualización y alerta**. En esta práctica se combinan dos
herramientas estándar del ecosistema DevOps: **Prometheus** y **Grafana**.

![Arquitectura de monitorización con Prometheus y Grafana](../img/prometheus-grafana-arquitectura.svg)

## ¿Qué es Prometheus?

**Prometheus** es un sistema de monitorización y base de datos de series
temporales (*TSDB*). Funciona mediante un modelo *pull*: cada cierto intervalo
(*scrape interval*), consulta por HTTP el endpoint `/metrics` de los servicios o
exportadores configurados (*targets*) y guarda los valores con su marca de
tiempo y etiquetas.

| Componente | Función | Puerto habitual |
| --- | --- | --- |
| **Servidor Prometheus** | Recolecta métricas, las almacena y resuelve consultas **PromQL**. | `9090` |
| **Node Exporter** | Expone métricas del sistema operativo (CPU, RAM, disco, red). | `9100` |
| **MySQLd Exporter** | Expone métricas internas de servidores MySQL o MariaDB. | `9104` |

## ¿Qué es Grafana?

**Grafana** es una plataforma de visualización y observabilidad. Se conecta a
una o varias fuentes de datos (como Prometheus) para representar métricas en
paneles gráficos (*dashboards*), construir consultas personalizadas y disparar
notificaciones cuando se supera un umbral configurado.

## Flujo de trabajo en la práctica

1. Instalar **Prometheus** y **Node Exporter** en el servidor de monitorización.
2. Instalar **Grafana** y conectar **Prometheus** como fuente de datos (*Data Source*).
3. Incorporar nuevos nodos remotos al archivo `/etc/prometheus/prometheus.yml`.
4. Verificar la respuesta de los paneles generando carga controlada con `stress-ng`.
5. Diseñar consultas PromQL personalizadas, alertas por correo (Gmail) y monitorizar un servicio **MariaDB**.
