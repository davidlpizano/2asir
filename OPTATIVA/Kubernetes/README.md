# Kubernetes

[Volver a Optativa](../README.md)

Kubernetes es una plataforma de orquestación de contenedores que permite
implementar, escalar y gestionar aplicaciones distribuidas de forma automatizada.

Cada apartado de este tema se encuentra en la carpeta [`docs/`](docs/) y sigue
una secuencia progresiva para facilitar el estudio y la práctica en local.

## Índice

| Apartado | Contenido |
| --- | --- |
| [1. Introducción](docs/1.md) | Arquitectura del clúster, plano de control, nodos, pods y ventajas de Kubernetes. |
| [2. Instalación](docs/2.md) | Instalación de `minikube` y `kubectl`, arranque con Docker, verificación y autocompletado. |
| [3. Pods](docs/3.md) | Manifiestos YAML, ciclo de vida, `describe`, `exec`, `port-forward`, limpieza y práctica guiada. |
| [4. ReplicaSets](docs/4.md) | Mantenimiento de réplicas, escalado, autorrecuperación y diferencia con Deployment. |
| [5. Deployments](docs/5.md) | Despliegue declarativo, escalado, actualizaciones progresivas y *rollbacks*. |

## Estructura del directorio

```text
Kubernetes/
├── README.md
├── chuleta.md
├── docs/
│   ├── 1.md
│   ├── 2.md
│   ├── 3.md
│   ├── 4.md
│   └── 5.md
├── img/
│   ├── kubectl-get-all.png
│   └── minikubestatus.png
├── manifests/
│   ├── deployment.yaml
│   ├── pod.yaml
│   └── replicaset.yaml
└── tareas/
    ├── pod_multicontenedor.yaml
    ├── tarea-3.2.md
    └── tarea32.yaml
```

## Práctica y referencia rápida

| Recurso | Descripción | Archivos |
| --- | --- | --- |
| [Chuleta rápida (`kubectl` y `minikube`)](chuleta.md) | Comandos esenciales de clúster, despliegue, depuración, escalado y diagnóstico de errores. | [`chuleta.md`](chuleta.md) |
| Manifiestos de ejemplo | Plantillas YAML listas para aplicar con `kubectl apply -f`. | [`pod.yaml`](manifests/pod.yaml) · [`replicaset.yaml`](manifests/replicaset.yaml) · [`deployment.yaml`](manifests/deployment.yaml) · [`pod_multicontenedor.yaml`](tareas/pod_multicontenedor.yaml) |
| [Tarea 3.2: Trabajando con Pods](tareas/tarea-3.2.md) | Despliegue, inspección, `exec`, `port-forward`, consulta de logs y borrado de un Pod web. | [`tarea32.yaml`](tareas/tarea32.yaml) |

## Conceptos clave

| Concepto | Descripción |
| --- | --- |
| **Clúster** | Conjunto de máquinas que ejecutan el plano de control y las cargas de trabajo. |
| **Nodo** | Máquina física o virtual del clúster donde se ejecutan los contenedores. |
| **Pod** | Unidad mínima desplegable; agrupa uno o varios contenedores que comparten red y almacenamiento. |
| **ReplicaSet** | Garantiza que siempre exista el número deseado de réplicas de un pod. |
| **Deployment** | Describe el estado deseado de una aplicación y gestiona sus actualizaciones y escalado. |
| **Service** | Expone de forma estable un conjunto de pods dentro o fuera del clúster. |
| **`kubectl`** | Herramienta de línea de comandos para administrar el clúster. |

## Primeros comandos

```bash
# Consultar el contexto actual y la información del clúster
kubectl config current-context
kubectl cluster-info

# Listar nodos, pods y despliegues en todos los namespaces
kubectl get nodes
kubectl get pods -A
kubectl get deployments -A
```

> [!NOTE]
> Los comandos de `kubectl` requieren acceso a un clúster en ejecución (por
> ejemplo, Minikube en local) y un contexto configurado en `~/.kube/config`.
