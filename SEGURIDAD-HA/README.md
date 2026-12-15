# Seguridad y Alta Disponibilidad

Esta asignatura aborda la protección de sistemas y servicios, así como las
medidas necesarias para mantenerlos operativos ante fallos y contingencias.

## Contenidos

| Tema | Descripción |
| --- | --- |
| [Cortafuegos y NAT en Linux con `nftables`](cortafuegos-nftables/README.md) | Fundamentos de Netfilter, seguimiento de conexiones (`conntrack`), arquitectura y sintaxis de `nftables`, NAT (`SNAT`, `MASQUERADE`, `DNAT`), plantillas, depuración y ejercicios. |
| [Configuración y Análisis de OpenVPN en Ubuntu](vpn-openvpn/README.md) | Fundamentos de VPN, anatomía de `.ovpn` (`vpnbook-fr231-tcp80.ovpn`), conexión CLI/NetworkManager/`systemd`, comparativa antes/después (`ip a`, rutas, IP pública, `ping`, DNS), capturas reales, resolución de problemas, endurecimiento y ejercicios resueltos. |

## Objetivo

Se busca comprender tanto la seguridad aplicada como la continuidad y
resiliencia de los servicios.
