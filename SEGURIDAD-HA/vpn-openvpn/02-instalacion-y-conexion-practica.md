# 2. Instalación y conexión práctica a OpenVPN

## 2.1. Requisitos previos

- Sistema operativo **Ubuntu 22.04 LTS** o superior.
- Privilegios de administración (`sudo`).
- Archivo de configuración `.ovpn`: en este laboratorio utilizamos
  `vpnbook-fr231-tcp80.ovpn` (`5.196.64.231`, TCP puerto `80`).
- Credenciales de acceso vigentes de VPNBook:
  - **Usuario**: `vpnbook`
  - **Contraseña**: la contraseña temporal vigente publicada en VPNBook (se
    rota periódicamente; no debe guardarse en claro en repositorios Git).

## 2.2. Instalación de OpenVPN

Actualiza los índices de paquetes, instala `openvpn` y comprueba la versión
disponible:

```bash
sudo apt update
sudo apt install openvpn -y
openvpn --version
```

Si también deseas gestionar perfiles `.ovpn` desde la interfaz gráfica o
`nmcli` en Ubuntu Desktop, instala el complemento de NetworkManager:

```bash
sudo apt install network-manager-openvpn network-manager-openvpn-gnome -y
```

En el equipo del laboratorio contamos con **OpenVPN 2.7.0** compilado con
**OpenSSL 3.5.5**, soporte AEAD y LZO:

![Versión de OpenVPN y proceso activo](img/03-version-y-proceso-openvpn.png)

## 2.3. Conexión manual (modo interactivo por CLI)

El modo interactivo es ideal para pruebas y aprendizaje porque muestra la
negociación completa en tiempo real directamente en la terminal:

```bash
cd ~/Descargas
sudo openvpn --config vpnbook-fr231-tcp80.ovpn
```

> [!TIP]
> Se recomienda utilizar **TCP puerto 80** (`vpnbook-fr231-tcp80.ovpn`) o **TCP
> 443** frente a UDP 53/25000 en redes de centros educativos o corporativos, ya
> que los cortafuegos perimetrales suelen bloquear puertos UDP no estándar pero
> permiten salida por los puertos web 80 y 443.

Cuando OpenVPN solicite autenticación, introduce las credenciales:

```text
Enter Auth Username: vpnbook
Enter Auth Password: [contraseña_actual]
```

La conexión se considera establecida al aparecer:

```text
Initialization Sequence Completed
```

### Análisis del log de conexión

| Línea del log | Qué significa |
| --- | --- |
| `TCP connection established with [AF_INET]5.196.64.231:80` | Se completa el *handshake* TCP con el servidor VPNBook FR231. |
| `Control Channel: TLSv1.3, cipher TLS_AES_256_GCM_SHA384` | Se negocia el canal de control cifrado con TLS 1.3. |
| `Data Channel: cipher 'AES-256-GCM', peer-id: ...` | Se configura el canal de datos cifrado autenticado para el tráfico IP del usuario. |
| `TUN/TAP device tun3 opened` | El núcleo Linux crea la interfaz virtual `tun3` definida en `dev tun3`. |
| `net_route_v4_add: 0.0.0.0/1 via 10.102.65.169 dev [NULL]` | Con `redirect-gateway def1`, añade la mitad inferior del espacio IPv4 hacia el túnel. |
| `net_route_v4_add: 128.0.0.0/1 via 10.102.65.169 dev [NULL]` | Añade la mitad superior del espacio IPv4 hacia el túnel. |
| `Initialization Sequence Completed` | Túnel operativo; ya puedes abrir una **segunda terminal** para verificar rutas y conectividad. |

> [!IMPORTANT]
> No pulses `Ctrl+C` en la terminal donde corre OpenVPN en modo interactivo o
> cerrarás el túnel inmediatamente. Abre otra terminal para ejecutar los
> comandos de verificación.

## 2.4. Conexión mediante NetworkManager (`nmcli`)

En escritorios Ubuntu es muy habitual importar el archivo `.ovpn` en
NetworkManager para activar/desactivar la VPN sin mantener una terminal abierta:

```bash
# Importar el perfil .ovpn
nmcli connection import type openvpn file ~/Descargas/vpnbook-fr231-tcp80.ovpn

# Configurar el usuario en el perfil importado
nmcli connection modify vpnbook-fr231-tcp80 +vpn.data "username=vpnbook"

# Conectar solicitando la contraseña de forma interactiva
nmcli --ask connection up vpnbook-fr231-tcp80

# Comprobar conexiones activas
nmcli connection show --active
```

Como se aprecia en la captura anterior (`ps -eo user,pid,cmd | grep '[o]penvpn'`),
NetworkManager lanza `/usr/sbin/openvpn` bajo el usuario sin privilegios
`nm-openvpn`, añadiendo automáticamente medidas como `--auth-nocache` y
gestionando las rutas y DNS a través de `nm-openvpn-service` y
`systemd-resolved`.

## 2.5. Automatización como servicio `systemd` con credenciales externas

Para entornos de servidor o conexiones desatendidas al arranque, OpenVPN se
gestiona con la plantilla `openvpn-client@.service`:

1. **Crear el archivo de credenciales protegido** (solo lectura para `root`):

```bash
sudo install -m 600 -o root -g root /dev/null /etc/openvpn/client/vpnbook-auth.txt
sudo tee /etc/openvpn/client/vpnbook-auth.txt >/dev/null <<'EOF'
vpnbook
<CONTRASEÑA_ACTUAL>
EOF
```

2. **Copiar el perfil a `/etc/openvpn/client/` con extensión `.conf`**:

```bash
sudo cp ~/Descargas/vpnbook-fr231-tcp80.ovpn /etc/openvpn/client/vpnbook-fr231.conf
sudo chmod 600 /etc/openvpn/client/vpnbook-fr231.conf
```

3. **Referenciar el archivo de credenciales y endurecer el perfil** editando
   `/etc/openvpn/client/vpnbook-fr231.conf`:

```ini
auth-user-pass /etc/openvpn/client/vpnbook-auth.txt
auth-nocache
compress migrate
allow-compression no
```

4. **Habilitar e iniciar el servicio**:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now openvpn-client@vpnbook-fr231
sudo systemctl status openvpn-client@vpnbook-fr231
```

Puedes consultar una plantilla lista para adaptar en
[`ejemplos/openvpn-client-hardened.conf`](ejemplos/openvpn-client-hardened.conf).

---

Anterior: [1. Fundamentos de VPN y anatomía de un archivo `.ovpn`](01-fundamentos-vpn-y-anatomia-ovpn.md) ·
Siguiente: [3. Análisis de rutas, interfaz TUN y conectividad](03-analisis-rutas-y-conectividad.md)
