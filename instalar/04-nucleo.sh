#!/bin/sh
# Instala el núcleo de pocketAlfred (nucleo/) para el usuario actual: el
# servidor MCP "telefono" (lo prueba) y el puente shell<->Hermes (puente.py, lo
# arranca shell/lanzar.sh, con onboarding.py para la bienvenida). Se ejecuta EN el teléfono, sin root, sin dependencias
# (solo python3 del sistema). No toca ~/.hermes/config.yaml: el fragmento para
# registrarlo está en nucleo/hermes-mcp.yaml y lo aplica el dueño.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto/nucleo ~/pocketalfred-instalar'
#   scp $SSH_OPTS nucleo/*.py nucleo/hermes-mcp.yaml "$POCKETALFRED_TELEFONO":pocketalfred-proto/nucleo/
#   scp $SSH_OPTS instalar/04-nucleo.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/04-nucleo.sh'
#
# Variables: ORIGEN (por defecto ~/pocketalfred-proto/nucleo).
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/nucleo}"
DESTINO="$HOME/.local/lib/pocketalfred/nucleo"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"

umask 077
mkdir -p "$DESTINO" "$DATOS/tarjetas"
chmod 700 "$DATOS" "$DATOS/tarjetas"
install -m 700 "$ORIGEN/servidor_mcp.py" "$DESTINO/servidor_mcp.py"
install -m 600 "$ORIGEN/probar_mcp.py" "$DESTINO/probar_mcp.py"
install -m 700 "$ORIGEN/puente.py" "$DESTINO/puente.py"
# La bienvenida del shell (docs/ONBOARDING.md): el puente la importa si está a su lado.
install -m 700 "$ORIGEN/onboarding.py" "$DESTINO/onboarding.py"
install -m 600 "$ORIGEN/probar_onboarding.py" "$DESTINO/probar_onboarding.py"
# Ajustes del shell (docs/AJUSTES.md): datos, persona y versiones; el puente lo importa.
install -m 700 "$ORIGEN/ajustes.py" "$DESTINO/ajustes.py"
install -m 600 "$ORIGEN/probar_ajustes.py" "$DESTINO/probar_ajustes.py"
# La versión instalada (commit corto; la escribe desde-ordenador.sh). Sin ella, "0.1".
if [ -f "$ORIGEN/VERSION" ]; then install -m 600 "$ORIGEN/VERSION" "$DESTINO/VERSION"; else rm -f "$DESTINO/VERSION"; fi
python3 -I "$DESTINO/puente.py" --help >/dev/null

# Prueba por stdio en un directorio temporal (no deja tarjetas).
python3 -I "$DESTINO/probar_mcp.py"

echo
echo "Servidor instalado en $DESTINO/servidor_mcp.py"
echo "Puente instalado en $DESTINO/puente.py (lo arranca lanzar.sh)"
echo "Para registrarlo en Hermes, añade a ~/.hermes/config.yaml el bloque de"
echo "$ORIGEN/hermes-mcp.yaml y comprueba con: hermes mcp test telefono"
echo "Herramientas: crear_tarjeta, anotar_en_dia (Tu día), listar_apps y abrir_app"
echo "(apps, solo con la sesión pocketAlfred: docs/APPS.md). Si tools.include no las"
echo "lista todas, añade las que falten (cambia solo esa línea) o Hermes no las verá."
