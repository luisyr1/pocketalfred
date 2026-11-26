#!/bin/sh
# Paquetes de espacio de usuario que necesita el prototipo (Alpine/postmarketOS).
# Se ejecuta EN el teléfono. Solo "apk add": nunca upgrade ni fix, nunca
# paquetes de kernel, de dispositivo, firmware ni Mesa.
#
# Probado en postmarketOS edge (Qt 6.12.0, noviembre de 2026):
#   qt6-qtdeclarative 64 MiB, qt6-qtwayland 4 MiB, grim 66 KiB; arrastran
#   qt6-qtbase (16 MiB), qt6-qtbase-wayland, qt6-qtbase-x11 (20 MiB),
#   qt6-qtsvg y unas pocas bibliotecas xcb. Unos 110 MiB en total.
#
# Ojo: qt6-qtdeclarative de Alpine NO trae el runtime "qml" (va en
# qt6-qtdeclarative-dev, que arrastra las cabeceras). Trae
# /usr/lib/qt6/bin/qmlscene, fuera del PATH, y shell/lanzar.sh lo usa.
set -eu

# Hermes Agent (instalador oficial): bash, git, curl, tar; en musl el Node.js
# que trae Hermes enlaza con la libstdc++ del sistema.
HERMES="bash git curl tar libstdc++ ca-certificates"

# Shell en Qt Quick: módulos QtQuick + qmlscene y la plataforma Wayland.
QT="qt6-qtdeclarative qt6-qtwayland"

# Sesión propia (docs/SESION.md): layer-shell-qt para la pantalla de bloqueo
# y los diálogos de contraseña (capa overlay de shell/capa.qml), y mate-polkit,
# el diálogo de polkit (su autostart es solo para MATE: en Phosh no arranca).
# Unos 1,8 MiB entre los dos (con mate-common y mate-polkit-lang).
SESION="layer-shell-qt mate-polkit"

# Utilidades de prueba: captura de pantalla en Wayland y python3 para
# shell/ejemplos/poner_ejemplo.py.
PRUEBAS="grim python3"

# -x: apk-polkit-server y apk-inhibit corren siempre y no son "apk".
if pgrep -x apk >/dev/null 2>&1; then
    echo "Hay otro apk en marcha; no sigo." >&2
    exit 1
fi

# Primero en simulacro: si tocara kernel, dispositivo, firmware o Mesa, paro.
# shellcheck disable=SC2086
plan=$(sudo apk add --simulate $HERMES $QT $SESION $PRUEBAS 2>&1)
echo "$plan"
if echo "$plan" | grep -E '(Installing|Upgrading|Downgrading|Purging|Replacing) (linux-|device-|firmware-|mesa)' >/dev/null; then
    echo "El plan toca kernel, dispositivo, firmware o Mesa; no instalo nada." >&2
    exit 1
fi

# shellcheck disable=SC2086
sudo apk add $HERMES $QT $SESION $PRUEBAS
