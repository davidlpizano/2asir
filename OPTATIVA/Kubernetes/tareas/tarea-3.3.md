# Tarea 3.3: Trabajando con un Pod multicontenedor (voluntaria)

[← Volver al índice](../README.md) · [Repasar tema: 3. Pods](../docs/3.md) · [Chuleta rápida](../chuleta.md)

Un **Pod multicontenedor** agrupa varios contenedores que comparten red (`localhost`) y almacenamiento mediante un volumen `emptyDir` (efímero mientras exista el Pod).

En [`pod_multicontenedor.yaml`](pod_multicontenedor.yaml) se definen:

- **Volumen `html` (`emptyDir`):** directorio temporal compartido en memoria/disco del nodo mientras exista el Pod.
- **`contenedor1` (`nginx`):** monta `html` en `/usr/share/nginx/html` para servir la web en el puerto `80`.
- **`contenedor2` (`debian`):** monta `html` en `/html` y añade la fecha actual a `/html/index.html` cada segundo mediante un bucle `while true`.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: pod-multicontenedor
spec:
  volumes:
    - name: html
      emptyDir: {}
  containers:
    - name: contenedor1
      image: nginx
      volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
    - name: contenedor2
      image: debian
      volumeMounts:
        - name: html
          mountPath: /html
      command: ["/bin/sh", "-c"]
      args:
        - while true; do
            date >> /html/index.html;
            sleep 1;
          done
```

> [!NOTE]
> Como `contenedor2` redirige su salida estándar directamente al fichero `/html/index.html` (`>>`), el comando `kubectl logs pod/pod-multicontenedor -c contenedor2` no devolverá texto. La verificación correcta consiste en leer el fichero compartido con `kubectl exec ... -c`.

## 1. Despliegue y lectura del archivo compartido en ambos contenedores

Aplicamos el manifiesto y esperamos a que el Pod muestre `2/2 Running`. Como `contenedor2` redirige su salida a `/html/index.html`, leemos directamente ese fichero indicando el contenedor con `-c`:

```bash
kubectl apply -f tareas/pod_multicontenedor.yaml
kubectl get pods -o wide
kubectl exec pod/pod-multicontenedor -c contenedor1 -- tail -n 5 /usr/share/nginx/html/index.html
kubectl exec pod/pod-multicontenedor -c contenedor2 -- tail -n 5 /html/index.html
```

[![Despliegue de pod-multicontenedor y lectura compartida de index.html](../img/tareas/t33-01-multicontenedor-apply-exec.png)](../img/tareas/t33-01-multicontenedor-apply-exec.png)
*Figura T3.3.1 — Pod `pod-multicontenedor` con `2/2` contenedores en `Running` y comprobación de `index.html` desde `contenedor1` y `contenedor2`.*

## 2. Redirección de puertos (`8081:80`) y verificación en navegador

Redirigimos el puerto `8081` local al puerto `80` de `pod-multicontenedor` y abrimos `http://localhost:8081` en el navegador, donde Nginx sirve las marcas de tiempo escritas cada segundo por `contenedor2`:

```bash
kubectl port-forward pod/pod-multicontenedor 8081:80
```

[![Navegador mostrando las fechas generadas cada segundo en localhost:8081](../img/tareas/t33-02-multicontenedor-navegador-8081.png)](../img/tareas/t33-02-multicontenedor-navegador-8081.png)
*Figura T3.3.2 — Contenido servido por `nginx` (`contenedor1`) actualizado continuamente por `debian` (`contenedor2`) en `http://localhost:8081`.*

Al terminar la práctica, limpia el recurso con `kubectl delete -f tareas/pod_multicontenedor.yaml`.
