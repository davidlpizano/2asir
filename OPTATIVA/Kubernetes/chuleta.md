# Chuleta rápida de Kubernetes (`kubectl` y `minikube`)

[← Volver al índice](README.md)

Referencia rápida de los comandos más usados en laboratorio para gestionar el clúster local, desplegar manifiestos y diagnosticar fallos.

## Gestión del clúster con `minikube`

| Acción | Comando |
| --- | --- |
| Iniciar con Docker | `minikube start --driver=docker` |
| Ver estado del clúster | `minikube status` |
| Listar perfiles y driver | `minikube profile list` |
| Detener sin borrar datos | `minikube stop` |
| Borrar el clúster local | `minikube delete` |
| Abrir una shell en el nodo | `minikube ssh` |
| Ver IP del nodo Minikube | `minikube ip` |

## Contexto e información general

```bash
kubectl config current-context   # Contexto activo (por ejemplo, minikube)
kubectl cluster-info             # Direcciones del control plane y CoreDNS
kubectl get nodes -o wide        # Nodos, versión, IP interna y runtime
kubectl get all                  # Recursos habituales del namespace actual
kubectl get pods -A              # Pods de todos los namespaces
```

## Despliegue y gestión de manifiestos

```bash
kubectl apply -f fichero.yaml    # Crear o actualizar recursos desde YAML (declarativo)
kubectl delete -f fichero.yaml   # Eliminar los recursos definidos en el YAML
kubectl delete pod/mi-pod        # Eliminar un pod por tipo y nombre
```

> [!TIP]
> Para generar rápidamente una plantilla YAML válida sin aplicarla al clúster:
>
> ```bash
> kubectl run pod-prueba --image=nginx:latest --dry-run=client -o yaml > pod.yaml
> kubectl create deployment web --image=nginx:latest --replicas=2 --dry-run=client -o yaml > deploy.yaml
> ```

## Inspección, depuración y acceso

| Qué necesitas | Comando |
| --- | --- |
| Ver estado, IP y nodo de los pods | `kubectl get pods -o wide` |
| Filtrar pods por etiqueta | `kubectl get pods -l app=nginx` |
| Ver eventos, estado e imagen de un pod | `kubectl describe pod/<nombre>` |
| Ver logs del contenedor | `kubectl logs pod/<nombre>` |
| Ver logs de un contenedor en pod multicontenedor | `kubectl logs pod/<nombre> -c <contenedor>` |
| Ver logs a través de un Deployment | `kubectl logs deployment/<nombre>` |
| Abrir shell dentro del contenedor | `kubectl exec -it pod/<nombre> -- /bin/bash` (o `/bin/sh`) |
| Ejecutar comando en un contenedor concreto | `kubectl exec pod/<nombre> -c <contenedor> -- <comando>` |
| Reenviar un puerto local a Pod / RS / Deployment | `kubectl port-forward pod/<nombre> 8080:80` · `rs/<nombre> 8080:80` · `deployment/<nombre> 8080:80` |
| Ver eventos recientes ordenados | `kubectl get events --sort-by=.metadata.creationTimestamp` |

## Escalado, anotaciones y actualizaciones (Deployments y ReplicaSets)

```bash
# Escalar réplicas
kubectl scale deployment/deployment-nginx --replicas=5
kubectl scale rs/replicaset-nginx --replicas=5

# Anotar la causa del cambio para el historial de revisiones
kubectl annotate deployment/deployment-nginx kubernetes.io/change-cause="Despliegue inicial nginx:1.26"

# Actualizar imagen y comprobar despliegue
kubectl set image deployment/deployment-nginx contenedor-nginx=nginx:1.27
kubectl rollout status deployment/deployment-nginx

# Ver historial y revertir (rollback)
kubectl rollout history deployment/deployment-nginx
kubectl rollout undo deployment/deployment-nginx
```

## Diagnóstico rápido de errores frecuentes

| Síntoma | Causa habitual | Cómo comprobarlo |
| --- | --- | --- |
| `ImagePullBackOff` / `ErrImagePull` | Nombre o etiqueta de imagen incorrectos, o falta de conexión al registro. | `kubectl describe pod/<nombre>` (sección `Events`). |
| `CrashLoopBackOff` | El proceso principal del contenedor termina con error nada más arrancar. | `kubectl logs pod/<nombre>` y `kubectl logs --previous pod/<nombre>`. |
| `Pending` prolongado | Faltan recursos de CPU/RAM o no hay nodos `Ready`. | `kubectl describe pod/<nombre>` y `kubectl get nodes`. |
| `CHANGE-CAUSE` aparece como `<none>` | No se anotó `kubernetes.io/change-cause` tras aplicar o actualizar el Deployment. | Ejecutar `kubectl annotate deployment/<nombre> kubernetes.io/change-cause="..."`. |
| `the server doesn't have a resource type` | Se olvidó indicar el tipo de recurso en `kubectl delete <nombre>`. | Usar `kubectl delete pod <nombre>` o `kubectl delete pod/<nombre>`. |

---

[← Volver al índice](README.md)
