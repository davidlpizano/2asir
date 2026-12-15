# Tarea 5.2: Trabajando con Deployments (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 5. Deployments](../docs/5.md) · [Chuleta rápida](../chuleta.md)

En esta práctica se crea un **Deployment** con 2 réplicas de `iesgn/test_web:latest`, se verifican los recursos creados automáticamente (Deployment, ReplicaSet y Pods), se prueba el acceso web con `port-forward`, se consultan los registros y se elimina el despliegue.

## 1. Definición del manifiesto y despliegue

Definimos [`tarea52.yaml`](tarea52.yaml) con nombres diferenciados (`deployment-tarea52` y `contenedor-tarea52`), estrategia `RollingUpdate`, `revisionHistoryLimit: 2`, etiqueta `app: web` y `replicas: 2`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: deployment-tarea52
  labels:
    app: web
spec:
  revisionHistoryLimit: 2
  strategy:
    type: RollingUpdate
  replicas: 2
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: contenedor-tarea52
          image: iesgn/test_web:latest
          ports:
            - name: http
              containerPort: 80
```

Aplicamos el manifiesto, comprobamos todos los objetos creados (`Deployment`, `ReplicaSet` y `2` Pods), consultamos los registros HTTP tras probar la web y eliminamos al finalizar:

```bash
kubectl apply -f tareas/tarea52.yaml
kubectl get all
kubectl logs deployment/deployment-tarea52 --tail=10
kubectl delete -f tareas/tarea52.yaml
```

[![Despliegue de deployment-tarea52, recursos creados, logs y eliminación](../img/tareas/t52-01-deploy-apply-logs-delete.png)](../img/tareas/t52-01-deploy-apply-logs-delete.png)
*Figura T5.2.1 — Manifiesto `tarea52.yaml`, creación del Deployment/ReplicaSet/Pods, registro de accesos HTTP en `kubectl logs` y borrado final.*

## 2. Inspección detallada con `kubectl describe`

Con `kubectl describe` verificamos el selector (`app=web`), el estado de las réplicas (`2 desired | 2 updated | 2 total | 2 available`), la estrategia `RollingUpdate`, las condiciones (`Available: True`, `Progressing: True`) y el evento `ScalingReplicaSet`:

```bash
kubectl describe deployment/deployment-tarea52
```

[![Salida completa de kubectl describe deployment/deployment-tarea52](../img/tareas/t52-02-deploy-describe.png)](../img/tareas/t52-02-deploy-describe.png)
*Figura T5.2.2 — Detalle completo de `deployment-tarea52` con su plantilla de Pod, estrategia de despliegue y eventos.*

## 3. Acceso desde el navegador (`kubectl port-forward`)

Abrimos el reenvío local de puertos (`8082:80`) directamente sobre el Deployment y comprobamos en el navegador `http://localhost:8082` que Apache sirve la página de `iesgn/test_web:latest`:

```bash
kubectl port-forward deployment/deployment-tarea52 8082:80
```

[![Acceso desde el navegador a deployment-tarea52 en localhost:8082](../img/tareas/t52-03-navegador-8082.png)](../img/tareas/t52-03-navegador-8082.png)
*Figura T5.2.3 — Verificación visual de `iesgn/test_web:latest` en `http://localhost:8082` mediante `kubectl port-forward`.*

## Entrega solicitada

Comprime las evidencias en `Tarea_5.2_Nombre_Y_PrimerApellido.zip` con las 5 capturas solicitadas: fichero YAML, `kubectl get all`, `kubectl describe`, acceso desde el navegador mediante `port-forward` y `kubectl logs`.
