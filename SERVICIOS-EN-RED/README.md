# Servicios en Red

Esta asignatura se centra en los servicios que permiten ofrecer recursos en una
red, especialmente DNS y DHCP, así como su despliegue y administración.

## Contenidos

| Recurso | Descripción |
| --- | --- |
| [Laboratorio DHCP con Kea](dhcp-kea/README.md) | Práctica de DHCPv4 con ISC Kea en alta disponibilidad (`hot-standby`), router virtual con Keepalived y NAT con nftables en Debian mediante Vagrant. |
| [Laboratorio DNS con BIND 9](dns/README.md) | Práctica de servidores DNS maestro/esclavo con BIND 9, transferencias TSIG, subdominio lógico y delegación de subdominios en Debian mediante Vagrant. |
| [Servidores web en AWS (`asir.lan`)](servidores-web/README.md) | Documentación práctica, evidencias en `img/` y scripts depurados para `M1` (`web-apache`, Varnish, PKI, Fail2ban) y `M2` (`web-nginx`, HAProxy, GoAccess, túnel SSH L3). |
| [Rclone — Almacenamiento en la nube](rclone/README.md) | Guía práctica de Rclone en Linux con Google Drive (OAuth 2.0 propio), Dropbox, montaje FUSE y caso real de backups diarios cifrados (Restic + Rclone) en servidor NAS. |

## Nota

El laboratorio está pensado para un entorno aislado de prácticas. Consulta sus
requisitos y advertencias antes de desplegarlo.
