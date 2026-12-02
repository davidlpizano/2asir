# Tarea 3.2: Trabajando con Pods (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 3. Pods](../docs/3.md) · [Chuleta rápida](../chuleta.md)

En esta actividad se despliega un Pod con la imagen `iesgn/test_web:latest` (servidor web Apache con una página estática) y se realizan operaciones de inspección, acceso interactivo al `DocumentRoot`, redirección de puertos, consulta de registros y eliminación.

## 1. Definición del Pod y despliegue

Creamos el manifiesto [`tarea32.yaml`](tarea32.yaml) con nombres distintos para el Pod (`pod-tarea32`) y para el contenedor (`contenedor-tarea32`), etiqueta `app: apache2` e imagen `iesgn/test_web:latest`:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-tarea32
  labels:
    app: apache2
spec:
  containers:
    - name: contenedor-tarea32
      image: iesgn/test_web:latest
      imagePullPolicy: Always
      ports:
        - containerPort: 80
```

Aplicamos el manifiesto y comprobamos que el Pod está `Running` con IP `10.244.0.26`:

```bash
kubectl apply -f tareas/tarea32.yaml
kubectl get pods -o wide
```

[![Manifiesto tarea32.yaml, despliegue y estado de pod-tarea32](../img/tareas/t32-01-yaml-apply-get.png)](../img/tareas/t32-01-yaml-apply-get.png)
*Figura T3.2.1 — Definición YAML de `pod-tarea32`, creación del Pod y verificación con `kubectl get pods -o wide`.*

## 2. Información detallada y comprobación del `DocumentRoot`

Consultamos los detalles del Pod con `kubectl describe` y accedemos de forma interactiva para verificar el fichero `index.html` dentro de `/usr/local/apache2/htdocs/`:

```bash
kubectl describe pod/pod-tarea32
kubectl exec -it pod/pod-tarea32 -- ls -la /usr/local/apache2/htdocs/
```

[![Descripción detallada de pod-tarea32 y listado de /usr/local/apache2/htdocs/](../img/tareas/t32-02-describe-exec-htdocs.png)](../img/tareas/t32-02-describe-exec-htdocs.png)
*Figura T3.2.2 — Salida de `kubectl describe pod/pod-tarea32` y comprobación de `index.html` en `/usr/local/apache2/htdocs/`.*

## 3. Redirección de puertos (`8888:80`) y acceso web

Redirigimos el puerto `8888` local al puerto `80` del Pod y accedemos desde el navegador a `http://localhost:8888`:

```bash
kubectl port-forward pod/pod-tarea32 8888:80
```

[![Acceso desde el navegador a iesgn/test_web:latest en localhost:8888](../img/tareas/t32-03-navegador-8888.png)](../img/tareas/t32-03-navegador-8888.png)
*Figura T3.2.3 — Página estática servida por `iesgn/test_web:latest` accesible a través de `http://localhost:8888`.*

## 4. Consulta de logs y eliminación del Pod

Revisamos los registros de Apache para comprobar las peticiones `GET / HTTP/1.1` con código `200`, y finalmente eliminamos el Pod verificando que el namespace queda limpio:

```bash
kubectl logs pod/pod-tarea32 --tail=15
kubectl delete -f tareas/tarea32.yaml
kubectl get pods
```

[![Logs HTTP de pod-tarea32 y eliminación limpia del Pod](../img/tareas/t32-04-logs-delete.png)](../img/tareas/t32-04-logs-delete.png)
*Figura T3.2.4 — Registros de acceso HTTP en Apache y comprobación de borrado tras `kubectl delete -f tareas/tarea32.yaml`.*

## Entrega solicitada

Comprime las evidencias en un único archivo ZIP (`Tarea_3.2_Nombre_Y_PrimerApellido.zip`; ten en cuenta que el enunciado original del aula virtual contenía la errata `Tarea_2.2_...` por si el profesor exige ese nombre literal) con las 6 capturas pedidas: manifiesto YAML, comprobación de creación, `kubectl describe`, `index.html` en `/usr/local/apache2/htdocs/`, acceso en el navegador con `port-forward` (`8888:80`) y `kubectl logs`.
