# 01 · Red de laboratorio, túnel L3 (`tun1`) y PKI interna (`ca.asir.lan`)

Guía paso a paso para preparar la red privada `192.168.10.0/24` entre **`M1` (`web-apache`)** y **`M2` (`web-nginx`)** sobre instancias Debian 13 (`trixie`) en AWS, levantar el túnel L3 SSH persistente y desplegar la Autoridad de Certificación interna.

![Arquitectura de red asir.lan](../img/t7-01-arquitectura-asir-lan.png)

---

## 1. Red persistente `asir-lan0` en `M1` y `M2`

Ambas máquinas utilizan una interfaz virtual `dummy` llamada `asir-lan0` gestionada por `systemd-networkd` para mantener sus IPs de laboratorio tras reinicios.

### En `M1` (`web-apache`) — `192.168.10.20` y `192.168.10.30`
1. Crear la definición de interfaz y asignación de IPs:
```bash
sudo tee /etc/systemd/network/10-asir-lan0.netdev >/dev/null <<'EOF'
[NetDev]
Name=asir-lan0
Kind=dummy
EOF

sudo tee /etc/systemd/network/10-asir-lan0.network >/dev/null <<'EOF'
[Match]
Name=asir-lan0

[Network]
Address=192.168.10.20/32
Address=192.168.10.30/32
EOF
```

### En `M2` (`web-nginx`) — `192.168.10.21` y `192.168.10.25`
1. Crear los mismos ficheros cambiando únicamente las IPs en `/etc/systemd/network/10-asir-lan0.network`:
```bash
sudo tee /etc/systemd/network/10-asir-lan0.netdev >/dev/null <<'EOF'
[NetDev]
Name=asir-lan0
Kind=dummy
EOF

sudo tee /etc/systemd/network/10-asir-lan0.network >/dev/null <<'EOF'
[Match]
Name=asir-lan0

[Network]
Address=192.168.10.21/32
Address=192.168.10.25/32
EOF
```

### En ambas máquinas (`M1` y `M2`)
2. Permitir enlace a IPs no locales antes de que el túnel esté arriba y activar `systemd-networkd`:
```bash
echo "net.ipv4.ip_nonlocal_bind = 1" | sudo tee /etc/sysctl.d/99-asir-nonlocal.conf >/dev/null
sudo sysctl -p /etc/sysctl.d/99-asir-nonlocal.conf
sudo systemctl enable --now systemd-networkd
sudo networkctl reload
ip -br addr show asir-lan0
```

---

## 2. Túnel L3 SSH (`tun1`) entre `M2` y `M1`

### Paso 1 — Habilitar túneles SSH en `M1`
En `M1`, permitir `PermitTunnel yes` en `/etc/ssh/sshd_config` y recargar SSH:
```bash
echo "PermitTunnel yes" | sudo tee -a /etc/ssh/sshd_config
sudo systemctl reload ssh
```

### Paso 2 — Autorizar la clave del túnel desde `M2` hacia `M1`
En `M2` (como `root`), generar una clave dedicada `/root/.ssh/id_tunnel` y copiar su clave pública (`/root/.ssh/id_tunnel.pub`) dentro de `/root/.ssh/authorized_keys` en `M1`:
```bash
sudo ssh-keygen -t ed25519 -N "" -f /root/.ssh/id_tunnel
sudo cat /root/.ssh/id_tunnel.pub
```

### Paso 3 — Script y servicio `asir-tun.service` en `M2`
Sustituye `<M1_VPC_IP>` por la IP privada VPC de `M1` (por ejemplo, `172.31.16.51`):
```bash
sudo tee /usr/local/sbin/asir-tun-m2.sh >/dev/null <<'EOF'
#!/bin/bash
set -e
ip tunnel del tun1 2>/dev/null || true
ip link del tun1 2>/dev/null || true
ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes -w 1:1 -i /root/.ssh/id_tunnel root@<M1_VPC_IP> "
  ip addr replace 169.254.10.1/30 dev tun1
  ip link set tun1 up
  ip route replace 192.168.10.21/32 dev tun1
  ip route replace 192.168.10.25/32 dev tun1
  sleep infinity
" &
SSH_PID=$!
for i in $(seq 1 20); do
  if ip link show tun1 >/dev/null 2>&1; then break; fi
  sleep 0.3
done
ip addr replace 169.254.10.2/30 dev tun1
ip link set tun1 up
ip route replace 192.168.10.0/24 dev tun1
wait $SSH_PID
EOF
sudo chmod +x /usr/local/sbin/asir-tun-m2.sh
```

Crear la unidad `systemd` y arrancarla:
```bash
sudo tee /etc/systemd/system/asir-tun.service >/dev/null <<'EOF'
[Unit]
Description=Tunel L3 SSH asir.lan entre M2 y M1
After=network-online.target systemd-networkd.service
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/sbin/asir-tun-m2.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now asir-tun.service
ping -c 3 192.168.10.20
```

---

## 3. PKI interna (`ca.asir.lan`) y certificados SAN en `M1`

En `M1`, crear la jerarquía de dos niveles (**ASIR Root CA** + **ASIR Issuing CA**) en `/opt/asir-pki` y emitir los certificados de servidor en `/etc/ssl/asir/`.

1. Instalar `openssl` y crear directorios:
```bash
sudo apt-get update && sudo apt-get install -y openssl
sudo mkdir -p /opt/asir-pki/{root,issuing,certs} /etc/ssl/asir
sudo chmod 700 /opt/asir-pki
```

2. Generar la **Root CA** (RSA 4096, 10 años):
```bash
sudo openssl genrsa -out /opt/asir-pki/root/rootCA.key 4096
sudo openssl req -x509 -new -nodes -key /opt/asir-pki/root/rootCA.key -sha256 -days 3650 \
  -subj "/C=ES/O=ASIR Lab/CN=ASIR Root CA" \
  -out /opt/asir-pki/root/rootCA.crt
```

3. Generar la **Issuing CA** intermedia (RSA 4096, 5 años, `pathlen:0`):
```bash
sudo openssl genrsa -out /opt/asir-pki/issuing/issuingCA.key 4096
sudo openssl req -new -key /opt/asir-pki/issuing/issuingCA.key \
  -subj "/C=ES/O=ASIR Lab/CN=ASIR Issuing CA" \
  -out /opt/asir-pki/issuing/issuingCA.csr

sudo tee /opt/asir-pki/issuing/ext.cnf >/dev/null <<'EOF'
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,digitalSignature,cRLSign,keyCertSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always,issuer
EOF

sudo openssl x509 -req -in /opt/asir-pki/issuing/issuingCA.csr \
  -CA /opt/asir-pki/root/rootCA.crt -CAkey /opt/asir-pki/root/rootCA.key -CAcreateserial \
  -out /opt/asir-pki/issuing/issuingCA.crt -days 1825 -sha256 -extfile /opt/asir-pki/issuing/ext.cnf
```

4. Emitir los 4 certificados SAN (`web1.asir.lan`, `web2.asir.lan`, `www.asir.lan`, `intranet.asir.lan`, válidos `397` días con `extendedKeyUsage=serverAuth`) y generar sus ficheros `.fullchain.crt` concatenando certificado + `issuingCA.crt`:
```bash
for item in \
  "web1.asir.lan|DNS:web1.asir.lan,IP:192.168.10.20" \
  "web2.asir.lan|DNS:web2.asir.lan,IP:192.168.10.30" \
  "www.asir.lan|DNS:www.asir.lan,IP:192.168.10.25" \
  "intranet.asir.lan|DNS:intranet.asir.lan,IP:192.168.10.21"; do
  CN="${item%%|*}"
  SAN="${item#*|}"
  sudo openssl genrsa -out "/etc/ssl/asir/${CN}.key" 2048
  sudo openssl req -new -key "/etc/ssl/asir/${CN}.key" -subj "/C=ES/O=ASIR Lab/CN=${CN}" -out "/opt/asir-pki/certs/${CN}.csr"
  printf "basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n" "$SAN" | sudo tee "/opt/asir-pki/certs/${CN}.ext" >/dev/null
  sudo openssl x509 -req -in "/opt/asir-pki/certs/${CN}.csr" \
    -CA /opt/asir-pki/issuing/issuingCA.crt -CAkey /opt/asir-pki/issuing/issuingCA.key -CAcreateserial \
    -out "/etc/ssl/asir/${CN}.crt" -days 397 -sha256 -extfile "/opt/asir-pki/certs/${CN}.ext"
  sudo bash -c "cat '/etc/ssl/asir/${CN}.crt' /opt/asir-pki/issuing/issuingCA.crt > '/etc/ssl/asir/${CN}.fullchain.crt'"
  sudo chmod 600 "/etc/ssl/asir/${CN}.key"
done
sudo cp /opt/asir-pki/root/rootCA.crt /etc/ssl/asir/ca-root.crt
```

5. Copiar a **`M2`** (`/etc/ssl/asir/`) los certificados `intranet.asir.lan.*`, `www.asir.lan.*` y `ca-root.crt`, e instalar `ca-root.crt` en el almacén de confianza del **`cliente`** (`/usr/local/share/ca-certificates/asir-root.crt` + `sudo update-ca-certificates`) y en Chrome/Firefox para obtener el candado verde.

| Validación TLS (`testssl`) | Candado en navegador | SNI en Wireshark |
| :---: | :---: | :---: |
| ![PKI testssl](../img/t4-01-pki-tls-testssl.png) | ![Navegador HTTPS](../img/t4-02-navegador-https.png) | ![Wireshark SNI](../img/t4-03-wireshark-https-sni.png) |
