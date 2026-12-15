# 4. Resolución de problemas comunes y endurecimiento

## 4.1. La conexión se queda atascada en `UDPv4 link remote`

**Síntoma:** OpenVPN intenta iniciar el *handshake* TLS indefinidamente sin
recibir respuesta del servidor.

**Causas habituales:**
- El cortafuegos de la red local (aula, empresa o ISP) bloquea el puerto UDP
  (por ejemplo, UDP 53 o UDP 25000).
- Otra VPN activa (WireGuard, Tailscale con *exit node*, otra instancia de
  OpenVPN) está interfiriendo en las rutas.
- El servidor gratuito está caído o saturado.

**Soluciones:**
1. Cambiar a un perfil **TCP puerto 80 o 443** (como `vpnbook-fr231-tcp80.ovpn`):
   ```bash
   sudo openvpn --config ~/Descargas/vpnbook-fr231-tcp80.ovpn
   ```
2. Comprobar si existen otras VPNs activas:
   ```bash
   nmcli connection show --active
   ps aux | grep -E 'openvpn|wireguard'
   ```
3. Desactivar conexiones VPN conflictivas antes de reintentar.

## 4.2. No aparece la interfaz `tun` en `ip a`

**Síntoma:** Al ejecutar `ip a` no figura ninguna interfaz `tun0`/`tun3`.

**Causas habituales:**
- Se pulsó `Ctrl+C` en la terminal interactiva antes de verificar.
- Hay múltiples procesos `openvpn` compitiendo por el mismo nombre `dev tun3`.
- Error de autenticación (`AUTH_FAILED`) porque la contraseña temporal de
  VPNBook cambió.

**Soluciones:**
```bash
# Comprobar procesos activos
ps aux | grep '[o]penvpn'

# Limpiar instancias previas y volver a conectar
sudo killall openvpn
sudo ip link delete tun3 2>/dev/null
sudo openvpn --config ~/Descargas/vpnbook-fr231-tcp80.ovpn
```

Asegúrate de ver `Initialization Sequence Completed` antes de abrir la segunda
terminal para las comprobaciones.

## 4.3. Internet deja de funcionar con la VPN activa

**Síntoma:** El túnel está levantado pero el navegador no carga páginas.

**Diagnóstico metódico por capas:**

```bash
# 1. Comprobar tabla de rutas y ruta de excepción al servidor VPN
ip route
ip route get 8.8.8.8
ip route get 5.196.64.231

# 2. Probar conectividad IP pura (sin DNS)
ping -c 3 8.8.8.8

# 3. Si el ping funciona pero el navegador no, comprobar DNS
dig @8.8.8.8 google.com
resolvectl status
```

Si `ping 8.8.8.8` responde pero `dig google.com` (sin `@8.8.8.8`) falla, el
problema es de **resolución DNS**: el túnel no actualizó `systemd-resolved`.
En modo CLI se corrige instalando `openvpn-systemd-resolved` o conectando vía
NetworkManager (`nm-openvpn`), que configura `resolvectl` automáticamente.

## 4.4. Error de compresión LZO (`Bad LZO decompression header byte`)

En perfiles antiguos de VPNBook (como `vpnbook-ca149-tcp80.ovpn`) aparece la
directiva `comp-lzo`. Cuando el servidor ha desactivado LZO o usa OpenVPN
moderno, la conexión falla con:

```text
Bad LZO decompression header byte: 42
```

Además, la compresión de datos cifrados expone al túnel a ataques de canal
lateral como **VORACLE** (similares a CRIME/BREACH en TLS).

**Solución:** eliminar o comentar `comp-lzo` en el archivo `.ovpn` y añadir:

```ini
compress migrate
allow-compression no
```

## 4.5. Warnings de seguridad y endurecimiento

| Warning en el log | Riesgo / Causa | Solución recomendada |
| --- | --- | --- |
| `Compression for receiving enabled` | Exposición potencial a ataques **VORACLE** si se comprime tráfico cifrado. | Eliminar `comp-lzo` y añadir `compress migrate` junto con `allow-compression no`. |
| `WARNING: No server certificate verification method has been enabled` | Sin verificar el uso extendido del certificado del servidor, otro cliente con certificado de la misma CA podría suplantar al servidor (*MITM*). | En entornos de producción añadir `remote-cert-tls server` (en VPNs gratuitas puede fallar si el certificado del servidor no tiene el atributo `EKU`). |
| `WARNING: this configuration may cache passwords in memory` | Las credenciales podrían permanecer en RAM y exponerse ante un volcado de memoria. | Añadir `auth-nocache` al `.ovpn`. |
| `DEPRECATED OPTION: --cipher set to 'AES-256-CBC'` | Los modos CBC son obsoletos frente a cifrado autenticado AEAD. | Usar `data-ciphers AES-256-GCM:AES-128-GCM` (como ya incorpora `vpnbook-fr231-tcp80.ovpn`). |

---

Anterior: [3. Análisis de rutas, interfaz TUN y conectividad](03-analisis-rutas-y-conectividad.md) ·
Siguiente: [5. Ejercicios resueltos y referencia rápida](05-ejercicios-y-referencia-rapida.md)
