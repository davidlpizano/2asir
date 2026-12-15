# Tarea 5.3: Actualización y *rollback* de una aplicación (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 5. Deployments](../docs/5.md) · [Chuleta rápida](../chuleta.md)

En esta actividad se simula el ciclo de publicación real de una aplicación web desplegando `iesgn/test_web:version1`, actualizando a `version2`, pasando a `version3` (que introduce un fallo en su hoja de estilos CSS) y realizando un **rollback** hacia `version2`.

## 1. Despliegue de `version1` y actualización a `version2`

Partimos de [`tarea53.yaml`](tarea53.yaml) (`iesgn/test_web:version1` con `revisionHistoryLimit: 4` para conservar todo el historial del ejercicio), anotamos la revisión inicial y actualizamos después a `version2`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: deployment-tarea53
  labels:
    app: web-versiones
spec:
  revisionHistoryLimit: 4
  strategy:
    type: RollingUpdate
  replicas: 2
  selector:
    matchLabels:
      app: web-versiones
  template:
    metadata:
      labels:
        app: web-versiones
    spec:
      containers:
        - name: contenedor-tarea53
          image: iesgn/test_web:version1
          ports:
            - name: http
              containerPort: 80
```

```bash
kubectl apply -f tareas/tarea53.yaml
kubectl rollout status deployment/deployment-tarea53
kubectl annotate deployment/deployment-tarea53 kubernetes.io/change-cause="Despliegue inicial iesgn/test_web:version1"

kubectl set image deployment/deployment-tarea53 contenedor-tarea53=iesgn/test_web:version2
kubectl rollout status deployment/deployment-tarea53
kubectl annotate deployment/deployment-tarea53 kubernetes.io/change-cause="Actualización a iesgn/test_web:version2"
```

[![Comparativa en navegador de test_web version1 y version2](../img/tareas/t53-01-web-v1-v2.png)](../img/tareas/t53-01-web-v1-v2.png)
*Figura T5.3.1 — Acceso mediante `kubectl port-forward deployment/deployment-tarea53 8082:80` mostrando la evolución de `version1` a `version2`.*

## 2. Actualización a `version3` (fallo de estilos CSS)

Publicamos `iesgn/test_web:version3` y comprobamos en el navegador que la hoja de estilos no carga correctamente:

```bash
kubectl set image deployment/deployment-tarea53 contenedor-tarea53=iesgn/test_web:version3
kubectl rollout status deployment/deployment-tarea53
kubectl annotate deployment/deployment-tarea53 kubernetes.io/change-cause="Actualización a iesgn/test_web:version3"
```

[![Navegador mostrando el fallo de hoja de estilos en test_web version3](../img/tareas/t53-02-web-v3-fallo-css.png)](../img/tareas/t53-02-web-v3-fallo-css.png)
*Figura T5.3.2 — Error visual en `iesgn/test_web:version3` al fallar la carga del CSS.*

## 3. Historial de revisiones y *rollback* a `version2`

Consultamos el historial (`kubectl rollout history`), ejecutamos `kubectl rollout undo` para revertir a la versión estable anterior (`version2`), verificamos el historial resultante (la revisión 2 pasa a ser la 4) y confirmamos la imagen activa con `-o jsonpath`:

```bash
kubectl rollout history deployment/deployment-tarea53
kubectl rollout undo deployment/deployment-tarea53
kubectl rollout status deployment/deployment-tarea53
kubectl rollout history deployment/deployment-tarea53
kubectl get deployment/deployment-tarea53 -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl delete -f tareas/tarea53.yaml
```

[![Historial de revisiones y rollback de version3 a version2](../img/tareas/t53-03-rollout-history-undo-v2.png)](../img/tareas/t53-03-rollout-history-undo-v2.png)
*Figura T5.3.3 — Historial antes y después de `kubectl rollout undo`, confirmando el retorno a `iesgn/test_web:version2`.*

> [!NOTE]
> Al revertir, Kubernetes reutiliza el ReplicaSet antiguo de `version2` y **re-numera** esa revisión como la última del historial (pasa de revisión `2` a revisión `4`), de modo que siempre queda constancia cronológica de la operación.

Finalmente, comprobamos de nuevo en el navegador (`http://localhost:8082`) que la hoja de estilos y el contenido de `Versión 2` vuelven a mostrarse correctamente:

[![Navegador restaurado en test_web version2 tras el rollback](../img/tareas/t53-04-rollback-rs-navegador-v2.png)](../img/tareas/t53-04-rollback-rs-navegador-v2.png)
*Figura T5.3.4 — Confirmación visual en el navegador de que el *rollback* ha restaurado `iesgn/test_web:version2` sin errores de CSS.*

## Entrega solicitada

Comprime las evidencias en `Tarea_5.3_Nombre_Y_PrimerApellido.zip` con las 6 capturas pedidas: navegador en `version1`, navegador en `version2`, historial tras `version2`, navegador en `version3` (CSS roto), historial tras el *rollback* y navegador restaurado tras el *rollback*.
