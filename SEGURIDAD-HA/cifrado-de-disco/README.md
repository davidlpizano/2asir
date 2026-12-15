# Cifrado de volúmenes en Linux con LUKS2 (Práctica P9)

[← Volver a Seguridad y Alta Disponibilidad](../README.md)

Documentación técnica completa de la **Práctica P9 — Cifrado de volúmenes con LUKS (RA1 · CE g)** del módulo *Seguridad y Alta Disponibilidad* (2º CFGS ASIR). Cubre desde los fundamentos de cifrado en reposo (`dm-crypt`, LUKS2 y `cryptsetup`) hasta el apilamiento con **LVM**, la gestión de *keyslots* y cabeceras, el desbloqueo automático en el arranque (`systemd-cryptsetup`), la **baja segura por borrado criptográfico**, las ampliaciones avanzadas (`benchmark`, `reencrypt`, TPM2, Clevis+Tang) y las **10 cuestiones resueltas (C1–C10)**.

## Arquitectura de la práctica

```mermaid
flowchart LR
    U["/srv/proyectos (ext4)"] --> LV["LVM: vg_seguro<br/>(lv_proyectos 1G · lv_backup 500M)"]
    LV --> DM["dm-crypt<br/>/dev/mapper/datos_cifrados<br/>(AES-256-XTS · 4157440 sect.)"]
    DM --> LUKS["LUKS2 (/dev/sdb1)<br/>Cabecera 16 MiB (Argon2id)<br/>Keyslots 0 y 2"]
    LUKS --> DISK["/dev/sdb (2 GiB)"]
```

## Índice de bloques

| Bloque | Contenido principal | Capturas |
| --- | --- | --- |
| [1. Fundamentos y contenedor LUKS2](01-fundamentos-y-contenedor-luks2.md) | `dm-crypt` vs LUKS vs `cryptsetup`, alcance del cifrado en reposo, LUKS1 vs LUKS2, particionado, `luksFormat`, interpretación de `luksDump` y cabecera en claro. | `01`, `02` |
| [2. Capas `dm-crypt`, LVM y verificación](02-capas-dmcrypt-lvm-y-verificacion.md) | Pila *LVM sobre LUKS*, `dmsetup table` (cálculo de `offset`), creación de PV/VG/LV (`vg_seguro`), `ext4` y los **4 `grep`** de verificación real. | `03`, `04` |
| [3. Gestión de claves, *keyslots* y cabecera](03-gestion-claves-keyslots-y-cabecera.md) | Jerarquía de dos niveles, alta de Passphrase B y Keyfile, `luksHeaderBackup`, `luksKillSlot`, desastre con `dd`, restauración, **efecto secundario** y `luksDump` final. | `05`, `06`, `07` |
| [4. Arranque, baja segura y ampliaciones](04-arranque-crypttab-fstab-y-baja-segura.md) | Cadena de arranque y *evil maid*, `/etc/crypttab` y `/etc/fstab`, prueba en caliente, reinicio con *keyfile* y `journalctl`, NBDE/TPM2, `cryptsetup erase` y ampliaciones. | `08`, `09`, `10` |
| [5. Cuestiones C1–C10 y referencia rápida](05-cuestiones-resueltas-y-referencia.md) | Respuestas desarrolladas a **C1–C10** (con foco en **C6, C9 y C10**), *checklist* de los 5 entregables y chuleta de comandos `cryptsetup`. | — |

## Estructura del directorio

```text
cifrado-de-disco/
├── README.md
├── 01-fundamentos-y-contenedor-luks2.md
├── 02-capas-dmcrypt-lvm-y-verificacion.md
├── 03-gestion-claves-keyslots-y-cabecera.md
├── 04-arranque-crypttab-fstab-y-baja-segura.md
├── 05-cuestiones-resueltas-y-referencia.md
├── ejemplos/
│   ├── crypttab.example
│   └── fstab.example
└── img/
    ├── 01-luksformat-blkid-luksdump.png
    ├── 02-cabecera-strings-json.png
    ├── 03-dmsetup-lsblk-lvm.png
    ├── 04-verificacion-grep-cifrado.png
    ├── 05-keyslots-add-test-backup.png
    ├── 06-desastre-restauracion-efecto-secundario.png
    ├── 07-luksdump-final-slots-0-y-2.png
    ├── 08-crypttab-fstab-systemd-journalctl.png
    ├── 09-baja-segura-cryptsetup-erase.png
    └── 10-cryptsetup-benchmark.png
```

## Cobertura de la rúbrica de evaluación (100%)

| Criterio de evaluación | Peso | Dónde está cubierto |
| --- | :---: | --- |
| Volumen creado, pila correcta y verificada (partes 1 y 2) | 25 % | [Bloque 1](01-fundamentos-y-contenedor-luks2.md) y [Bloque 2](02-capas-dmcrypt-lvm-y-verificacion.md) |
| Gestión de credenciales y recuperación de cabecera (parte 3) | 25 % | [Bloque 3](03-gestion-claves-keyslots-y-cabecera.md) |
| Arranque con *passphrase* y con *keyfile* funcionando (parte 4) | 20 % | [Bloque 4](04-arranque-crypttab-fstab-y-baja-segura.md) + [`ejemplos/`](ejemplos/crypttab.example) |
| Cuestiones C1–C10, con especial peso de **C6, C9 y C10** | 30 % | [Bloque 5](05-cuestiones-resueltas-y-referencia.md) |
