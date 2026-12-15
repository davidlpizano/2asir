# Kubernetes

[← Volver a Optativa](../README.md)

**Kubernetes** (K8s) es una plataforma de orquestación de contenedores que permite implementar, escalar y gestionar aplicaciones distribuidas de forma automatizada y declarativa.

Cada apartado de este tema se encuentra en [`docs/`](docs/) con explicaciones paso a paso, salidas reales del clúster local en Minikube y prácticas guiadas en [`tareas/`](tareas/).

## Índice de unidades

| Apartado | Contenido | Prácticas asociadas |
| --- | --- | --- |
| [1. Introducción](docs/1.md) | Arquitectura del clúster, plano de control real en `kube-system`, *namespaces*, modelo declarativo y API de Kubernetes. | — |
| [2. Instalación](docs/2.md) | Verificación de Docker, instalación de `minikube` y `kubectl`, contenedor `minikube`, contextos, *addons* y autocompletado. | — |
| [3. Pods](docs/3.md) | Anatomía YAML, ciclo de vida, `describe`, `exec`, `port-forward`, `logs`, etiquetas, `kubectl explain` y pod multicontenedor. | [Tarea 3.2: Pods](tareas/tarea-3.2.md)<br>[Tarea 3.3: Pod multicontenedor](tareas/tarea-3.3.md) |
| [4. ReplicaSets](docs/4.md) | Gestión declarativa, bucle de reconciliación, `Controlled By`, tolerancia a fallos, escalado y diferencia con Deployment. | [Tarea 4.2: ReplicaSet](tareas/tarea-4.2.md) |
| [5. Deployments](docs/5.md) | Estrategias `RollingUpdate`/`Recreate`, escalado, `logs`, historial de revisiones (`--revision=N`), *rollbacks* y caso multicapa Guestbook+Redis. | [Tarea 5.2: Deployments](tareas/tarea-5.2.md)<br>[Tarea 5.3: Versiones y rollback](tareas/tarea-5.3.md) |
| [6. Servicios](docs/6.md) | Interconexión de Pods, DNS interno, `Endpoints`, balanceo de carga y tipos de Service (`ClusterIP`, `NodePort`, `LoadBalancer`, `ExternalName`). | — |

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
│   ├── 5.md
│   └── 6.md
├── img/
│   ├── ud1/        # Capturas de namespaces, plano de control (kube-system) y API
│   ├── ud2/        # Capturas de instalación, Minikube en Docker, contextos y addons
│   ├── ud3/        # Capturas del ciclo de vida de Pods, etiquetas y kubectl explain
│   ├── ud4/        # Capturas de ReplicaSets, ownerReference, autorrecuperación y escalado
│   ├── ud5/        # Capturas de Deployments, detalle de revisiones, rolling updates y rollbacks
│   ├── ud6/        # Capturas de Services (ClusterIP, NodePort y exposición de MariaDB)
│   ├── chuleta/    # Captura de diagnóstico con events y kubectl explain
│   └── tareas/     # Evidencias paso a paso de terminal y navegador (tareas 3.2 a 5.3)
├── manifests/
│   ├── pod.yaml
│   ├── replicaset.yaml
│   ├── deployment.yaml
│   ├── mediawiki-deployment.yaml
│   ├── guestbook-deployment.yaml
│   ├── guestbook-srv.yaml
│   ├── redis-deployment.yaml
│   ├── redis-srv.yaml
│   ├── mariadb-deployment.yaml
│   └── mariadb-srv.yaml
└── tareas/
    ├── tarea-3.2.md · tarea32.yaml
    ├── tarea-3.3.md · pod_multicontenedor.yaml
    ├── tarea-4.2.md · tarea42.yaml
    ├── tarea-5.2.md · tarea52.yaml
    └── tarea-5.3.md · tarea53.yaml
```

## Práctica y referencia rápida

| Recurso | Descripción | Archivos |
| --- | --- | --- |
| [Chuleta rápida (`kubectl` y `minikube`)](chuleta.md) | Comandos esenciales de clúster, despliegue, depuración, anotaciones, escalado y diagnóstico de errores. | [`chuleta.md`](chuleta.md) |
| Manifiestos de ejemplo | Plantillas YAML listas para aplicar con `kubectl apply -f`. | [`pod.yaml`](manifests/pod.yaml) · [`replicaset.yaml`](manifests/replicaset.yaml) · [`deployment.yaml`](manifests/deployment.yaml) · [`mediawiki-deployment.yaml`](manifests/mediawiki-deployment.yaml) · [`guestbook-deployment.yaml`](manifests/guestbook-deployment.yaml) · [`guestbook-srv.yaml`](manifests/guestbook-srv.yaml) · [`redis-deployment.yaml`](manifests/redis-deployment.yaml) · [`redis-srv.yaml`](manifests/redis-srv.yaml) · [`mariadb-deployment.yaml`](manifests/mariadb-deployment.yaml) · [`mariadb-srv.yaml`](manifests/mariadb-srv.yaml) |
| [Tarea 3.2: Trabajando con Pods](tareas/tarea-3.2.md) | Despliegue de `iesgn/test_web:latest`, `describe`, `exec` en `DocumentRoot`, `port-forward` (`8888:80`), `logs` y borrado. | [`tarea32.yaml`](tareas/tarea32.yaml) |
| [Tarea 3.3: Pod multicontenedor](tareas/tarea-3.3.md) | Contenedores `nginx` y `debian` compartiendo un volumen `emptyDir` (`/html` ↔ `/usr/share/nginx/html`). | [`pod_multicontenedor.yaml`](tareas/pod_multicontenedor.yaml) |
| [Tarea 4.2: Trabajando con ReplicaSet](tareas/tarea-4.2.md) | ReplicaSet con 3 réplicas, tolerancia a fallos, escalado a 6 réplicas, acceso web y limpieza. | [`tarea42.yaml`](tareas/tarea42.yaml) |
| [Tarea 5.2: Trabajando con Deployments](tareas/tarea-5.2.md) | Despliegue de aplicación web, inspección de ReplicaSet/Pods, `port-forward`, `logs` y borrado. | [`tarea52.yaml`](tareas/tarea52.yaml) |
| [Tarea 5.3: Actualizaciones y *rollback*](tareas/tarea-5.3.md) | Despliegue progresivo `version1` → `version2` → `version3` (fallo CSS) y reversión con `kubectl rollout undo`. | [`tarea53.yaml`](tareas/tarea53.yaml) |

## Conceptos clave

| Concepto | Descripción |
| --- | --- |
| **Clúster** | Conjunto de máquinas que ejecutan el plano de control y las cargas de trabajo. |
| **Nodo** | Máquina física o virtual (o contenedor Docker en Minikube) donde se ejecutan los contenedores. |
| **Pod** | Unidad mínima desplegable; agrupa uno o varios contenedores que comparten red y almacenamiento. |
| **ReplicaSet** | Garantiza que siempre exista el número deseado de réplicas de un pod. |
| **Deployment** | Describe el estado deseado de una aplicación y gestiona sus ReplicaSets, actualizaciones y *rollbacks*. |
| **Service** | Expone de forma estable un conjunto de pods dentro o fuera del clúster. |
| **`kubectl`** | Herramienta de línea de comandos para administrar el clúster. |

## Entorno de pruebas utilizado

- **Equipo local:** Ubuntu Linux (`amd64`, `PC203`)
- **Clúster local:** Minikube `v1.39.0` con driver `docker`, Kubernetes `v1.37.0` y *runtime* `containerd://2.3.4`
- **CLI:** `kubectl` con autocompletado habilitado en `~/.bashrc`
