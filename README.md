# 2.º de ASIR

Este repositorio reúne los apuntes, guías técnicas, laboratorios y material
práctico del segundo curso de **Administración de Sistemas Informáticos en Red (ASIR)**.

Está organizado por asignaturas para facilitar tanto el estudio por temas como
la consulta rápida de comandos, manifiestos y configuraciones durante las
prácticas de laboratorio.

## Mapa de asignaturas

| Asignatura | Qué incluye | Acceso directo destacado |
| --- | --- | --- |
| [Administración de Sistemas Operativos (ASO)](ASO/README.md) | Administración Linux/PowerShell, scripting en Bash y programación de tareas. | [Chuleta de Bash](ASO/tema1/chuleta.md) · [Ejercicios](ASO/tema1/ejercicios.md) |
| [Administración de Sistemas Gestores de Bases de Datos (ASGBD)](ASGBD/README.md) | Repaso de SQL, administración de SGBD y programación con PL/SQL. | [Tema 0](ASGBD/tema0/README.md) · [Tema 1: PL/SQL](ASGBD/tema1/README.md) |
| [Implantación de Aplicaciones Web (IAW)](IAW/README.md) | Servidores web, PHP, formularios, sesiones y acceso a bases de datos con PDO. | [PHP](IAW/tema2/README.md) · [PDO y SQL](IAW/tema3/README.md) |
| [Servicios en Red](SERVICIOS-EN-RED/README.md) | DNS (BIND 9), DHCP (Kea HA), Apache, HTTPS, caché HTTP con Varnish y almacenamiento en la nube con Rclone. | [Lab DHCP Kea](SERVICIOS-EN-RED/dhcp-kea/README.md) · [Lab DNS](SERVICIOS-EN-RED/dns/README.md) · [Web + Varnish](SERVICIOS-EN-RED/servidores-web/README.md) · [Rclone](SERVICIOS-EN-RED/rclone/README.md) |
| [Seguridad y Alta Disponibilidad](SEGURIDAD-HA/README.md) | Seguridad de sistemas, cortafuegos, NAT y continuidad ante fallos. | [Cortafuegos y NAT con `nftables`](SEGURIDAD-HA/cortafuegos-nftables/README.md) |
| [Optativa](OPTATIVA/README.md) | Contenedores, control de versiones y monitorización de sistemas. | [Kubernetes](OPTATIVA/Kubernetes/README.md) · [Chuleta Kubernetes](OPTATIVA/Kubernetes/chuleta.md) · [Monitorización](OPTATIVA/Monitorizacion/README.md) · [Grafana](OPTATIVA/Monitorizacion/grafana/README.md) · [Git](OPTATIVA/Git-para-principiantes/README.md) |

## Chuletas y guías de consulta rápida

- **Kubernetes (`kubectl` y `minikube`):** [chuleta de comandos y diagnóstico](OPTATIVA/Kubernetes/chuleta.md) y [manifiestos listos para aplicar](OPTATIVA/Kubernetes/manifests/pod.yaml)
- **Bash scripting:** [chuleta de variables, condiciones y bucles](ASO/tema1/chuleta.md)
- **Cortafuegos en Linux (`nftables`):** [gestión, depuración y equivalencias con `iptables`](SEGURIDAD-HA/cortafuegos-nftables/04-gestion-depuracion-y-equivalencias.md)
- **Git básico:** [guía rápida de flujo local y remoto](OPTATIVA/Git-para-principiantes/README.md)

## Estructura general

```text
.
├── ASGBD/              # Bases de datos y PL/SQL
├── ASO/                # Administración de sistemas, Bash y tareas
├── IAW/                # Aplicaciones web, PHP y acceso a datos
├── OPTATIVA/           # Kubernetes, Git y Monitorización (Prometheus/Grafana)
├── SEGURIDAD-HA/       # Seguridad, nftables y alta disponibilidad
└── SERVICIOS-EN-RED/   # Laboratorios Vagrant (DNS, DHCP Kea) y servidores web (AWS)
```
