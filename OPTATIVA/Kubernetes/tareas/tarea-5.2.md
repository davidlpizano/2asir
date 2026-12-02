# Tarea 5.2: Trabajando con Deployments (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 5. Deployments](../docs/5.md) · [Chuleta rápida](../chuleta.md)

En esta práctica se crea un **Deployment** con 2 réplicas de `iesgn/test_web:latest`, se verifican los recursos creados automáticamente (Deployment, ReplicaSet y Pods), se prueba el acceso web con `port-forward`, se consultan los registros y se elimina el despliegue.

## 1. Despliegue, inspección, logs y eliminación

Definimos [`tarea52.yaml`](tarea52.yaml) con nombres diferenciados (`deployment-tarea52` y `contenedor-tarea52`), etiqueta `app: web` y `replicas: 2`:

```bash
kubectl apply -f tareas/tarea52.yaml
kubectl get all
kubectl describe deployment/deployment-tarea52
```

Después abrimos un reenvío de puertos (`kubectl port-forward deployment/deployment-tarea52 8082:80`) para acceder desde el navegador, comprobamos las peticiones en los registros y limpiamos el entorno:

```bash
kubectl logs deployment/deployment-tarea52 --tail=10
kubectl delete -f tareas/tarea52.yaml
```

[![Despliegue de deployment-tarea52, recursos creados, logs y eliminación](../img/tareas/t52-01-deploy-apply-logs-delete.png)](../img/tareas/t52-01-deploy-apply-logs-delete.png)
*Figura T5.2.1 — Manifiesto `tarea52.yaml`, creación del Deployment/ReplicaSet/Pods, registro de accesos HTTP en `kubectl logs` y borrado final.*

## Entrega solicitada

Comprime las evidencias en `Tarea_5.2_Nombre_Y_PrimerApellido.zip` con las 5 capturas solicitadas: fichero YAML, `kubectl get all`, `kubectl describe`, acceso desde el navegador mediante `port-forward` y `kubectl logs`.
