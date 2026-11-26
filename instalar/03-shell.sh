#!/bin/sh
# Prepara el prototipo del shell en el teléfono. Se ejecuta EN el teléfono,
# después de que desde-ordenador.sh haya copiado shell/ a ~/pocketalfred-proto/.
set -eu

destino="$HOME/pocketalfred-proto"
datos="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/tarjetas"

[ -f "$destino/main.qml" ] || { echo "Falta $destino/main.qml: copia antes shell/" >&2; exit 1; }
chmod +x "$destino/lanzar.sh" "$destino/ejemplos/poner_ejemplo.py"
mkdir -p "$datos"

echo "Shell listo en $destino"
echo "Tarjetas en $datos"
echo "Lanzar con la sesión de Phosh iniciada (también desde SSH):"
echo "  $destino/lanzar.sh            # --fps para medir fluidez"
echo "  $destino/lanzar.sh --simulado # agente falso, sin gastar cuota"
echo "El puente con Hermes lo instala 04-nucleo.sh en ~/.local/lib/pocketalfred/nucleo."
echo "Cerrar desde SSH: pkill -f '[m]ain.qml -- --puente='"
