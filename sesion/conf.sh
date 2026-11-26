#!/bin/sh
# Lee una clave de ~/.config/pocketalfred/sesion.conf (formato en docs/SESION.md).
#
#   conf.sh CLAVE DEFECTO          imprime el valor (o DEFECTO si no está)
#   conf.sh --si CLAVE DEFECTO     sale con 0 si el valor es "si" (para ExecCondition=)
#
# Variables: POCKETALFRED_CONF (otra ruta; la usa la sesión de prueba).
# Sin eval ni source: el fichero es texto del usuario, no un guion.
set -u
si=0
[ "${1:-}" = "--si" ] && { si=1; shift; }
[ $# -eq 2 ] || { echo "uso: conf.sh [--si] CLAVE DEFECTO" >&2; exit 2; }
clave=$1 defecto=$2
conf="${POCKETALFRED_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/pocketalfred/sesion.conf}"

valor=$defecto
if [ -f "$conf" ]; then
    # "|" delante: distingue "clave vacía" (teclado = "") de "no está".
    v=$(sed -n "s/#.*//; s/^[[:space:]]*$clave[[:space:]]*=[[:space:]]*/|/p" "$conf" 2>/dev/null \
        | tail -n 1 | sed 's/[[:space:]]*$//; s/^|"/|/; s/"$//')
    [ -n "$v" ] && valor=${v#|}
fi
if [ "$si" = 1 ]; then
    case "$valor" in si|sí|Si|Sí|SI|yes|true|1|on) exit 0 ;; *) exit 1 ;; esac
fi
printf '%s\n' "$valor"
