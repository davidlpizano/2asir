# Tarea 4.2: Trabajando con ReplicaSet (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 4. ReplicaSets](../docs/4.md) · [Chuleta rápida](../chuleta.md)

En esta práctica se despliega un **ReplicaSet** con 3 réplicas de la imagen `iesgn/test_web:latest` para comprobar su creación, inspección, tolerancia a fallos, escalado a 6 réplicas y eliminación limpia.

## 1. Creación e inspección del ReplicaSet

Definimos el manifiesto [`tarea42.yaml`](tarea42.yaml) con nombres distintos para el ReplicaSet (`replicaset-tarea42`) y el contenedor (`contenedor-tarea42`), `replicas: 3` y etiqueta coincidente `app: tarea42`:

```yaml
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: replicaset-tarea42
spec:
  replicas: 3
  selector:
    matchLabels:
      app: tarea42
  template:
    metadata:
      labels:
        app: tarea42
    spec:
      containers:
        - name: contenedor-tarea42
          image: iesgn/test_web:latest
          ports:
            - containerPort: 80
```

```bash
kubectl apply -f tareas/tarea42.yaml
kubectl get all
kubectl describe rs/replicaset-tarea42
```

[![Manifiesto tarea42.yaml, creación de 3 Pods y describe del ReplicaSet](../img/tareas/t42-01-rs-apply-describe.png)](../img/tareas/t42-01-rs-apply-describe.png)
*Figura T4.2.1 — Despliegue de `replicaset-tarea42` con sus 3 réplicas (`7f2sp`, `grzxm`, `rsz85`) e inspección con `kubectl describe`.*

## 2. Tolerancia a fallos, escalado a 6 réplicas y borrado

Eliminamos manualmente uno de los Pods (`pod/replicaset-tarea42-7f2sp`) y comprobamos que Kubernetes crea de inmediato un nuevo Pod (`replicaset-tarea42-krk4c`) para mantener las 3 réplicas. A continuación escalamos a `6` réplicas, verificamos y eliminamos el ReplicaSet:

```bash
kubectl delete pod/replicaset-tarea42-7f2sp
kubectl get pods -l app=tarea42
kubectl scale rs/replicaset-tarea42 --replicas=6
kubectl get rs,pods -l app=tarea42
kubectl delete -f tareas/tarea42.yaml
```

[![Prueba de tolerancia a fallos, escalado a 6 réplicas y borrado del ReplicaSet](../img/tareas/t42-02-rs-failover-scale6-delete.png)](../img/tareas/t42-02-rs-failover-scale6-delete.png)
*Figura T4.2.2 — Autorrecuperación tras borrar un Pod, escalado dinámico a 6 réplicas y eliminación de `replicaset-tarea42`.*

## 3. Verificación en navegador mediante `port-forward`

Mientras el ReplicaSet está desplegado, podemos comprobar que la aplicación responde correctamente redirigiendo el puerto local `8888` al puerto `80` del ReplicaSet (Kubernetes selecciona automáticamente uno de los Pods activos que coinciden con `app=tarea42`):

```bash
kubectl port-forward rs/replicaset-tarea42 8888:80
```

[![Acceso en el navegador a la aplicación servida por replicaset-tarea42 en localhost:8888](../img/tareas/t42-03-rs-navegador-8888.png)](../img/tareas/t42-03-rs-navegador-8888.png)
*Figura T4.2.3 — Página web de `iesgn/test_web:latest` accesible en `http://localhost:8888` a través de `rs/replicaset-tarea42`.*

## Entrega solicitada

Comprime las evidencias en `Tarea_4.2_Nombre_Y_PrimerApellido.zip` con las 5 capturas pedidas: manifiesto YAML, creación del ReplicaSet con 3 Pods, `kubectl describe`, recreación automática tras eliminar un Pod y Pods tras escalar a 6 réplicas.
