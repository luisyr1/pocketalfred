#!/bin/sh
# Instala el perfil "lector" de Hermes y el programa que lo usa (nucleo/lector/). Se ejecuta EN
# el teléfono, sin root. Idempotente. Detalle en docs/LECTOR.md.
#
#   perfil   ~/.hermes/profiles/lector/  (config.yaml y SOUL.md del repositorio; sin
#            herramientas, sin MCP, sin memoria, sin skills)
#   programa ~/.local/lib/pocketalfred/nucleo/lector/ y ~/.local/bin/pocketalfred-leer
#
# Reglas:
# - Crea el perfil con `hermes profile create lector --no-credentials --no-skills --no-alias`:
#   no copia claves ni logins; Hermes deja que el perfil lea el login del perfil principal
#   para los proveedores en los que él no tiene sesión propia. No inicia sesión en nada.
# - Si ya existe un perfil "lector" que no creó este script, no lo toca y sale con error.
# - Si el config.yaml o el SOUL.md del perfil se cambiaron a mano, guarda una copia en
#   $XDG_DATA_HOME/pocketalfred/respaldos/ antes de reponerlos.
# - Si está instalar/07-endurecer-hermes.sh al lado, lo aplica también al perfil lector (las
#   mismas reglas approvals.deny que el principal: solo añade restricciones).
# - Al final comprueba SIN modelo que el perfil no tiene ninguna herramienta (probar.py
#   --perfil-real: `hermes -p lector tools list`, `prompt-size` en varias plataformas y
#   `mcp list`). Si queda alguna, sale con error.
# - No toca ~/.hermes/config.yaml ni el perfil principal.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto/nucleo ~/pocketalfred-instalar'
#   tar cf - -C nucleo lector | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
#   scp $SSH_OPTS instalar/07-endurecer-hermes.sh instalar/10-lector.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/10-lector.sh'
#
# Deshacer:
#   hermes profile delete lector --yes
#   rm -rf ~/.local/lib/pocketalfred/nucleo/lector ~/.local/bin/pocketalfred-leer \
#          ~/.local/share/pocketalfred/instalado/lector
#
# Variables: ORIGEN (~/pocketalfred-proto/nucleo), HERMES_BIN, PERFIL (lector).
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/nucleo}"
PERFIL="${PERFIL:-lector}"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"
INST="$DATOS/instalado/lector"
RESP="$DATOS/respaldos"
LIB="$HOME/.local/lib/pocketalfred/nucleo/lector"
AQUI=$(cd "$(dirname "$0")" && pwd)
ahora=$(date -u +%Y%m%dT%H%M%SZ)

HERMES="${HERMES_BIN:-$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")}"
[ -x "$HERMES" ] || { echo "No encuentro hermes ($HERMES)." >&2; exit 1; }
[ -f "$ORIGEN/lector/config.yaml" ] || { echo "No encuentro $ORIGEN/lector (mira la cabecera)." >&2; exit 1; }
case "$PERFIL" in *[!a-z0-9_-]*|"") echo "Perfil no válido: $PERFIL" >&2; exit 1 ;; esac
HH_PRINCIPAL="${HERMES_HOME:-$HOME/.hermes}"
DIR="$HH_PRINCIPAL/profiles/$PERFIL"

umask 077
mkdir -p "$INST" "$RESP" "$LIB/esquemas" "$LIB/pruebas" "$HOME/.local/bin"
chmod 700 "$DATOS" "$DATOS/instalado" "$INST" "$RESP"

huella() { sha256sum "$1" | cut -d' ' -f1; }

# 1. Perfil.
nuevo=0
if [ -d "$DIR" ]; then
    [ -f "$INST/perfil" ] || { echo "Ya existe el perfil $PERFIL y no lo creó este script: no se toca." >&2; exit 1; }
    echo "perfil $PERFIL: ya existe (creado por este script)"
else
    (cd /tmp && "$HERMES" profile create "$PERFIL" --no-credentials --no-skills --no-alias \
        --description "Lee contenido externo no fiable y devuelve solo JSON con forma fija. No actúa." \
        </dev/null >/dev/null)
    printf '%s\n' "$ahora" > "$INST/perfil"
    nuevo=1
    echo "perfil $PERFIL: creado en $DIR"
fi

# 2. config.yaml y SOUL.md, con copia si se tocaron a mano.
pon() {  # pon <origen> <destino> <marca>
    nueva=$(huella "$1")
    if [ -f "$2" ] && [ -f "$INST/$3.instalado" ] && [ "$(huella "$2")" = "$(cat "$INST/$3.instalado")" ] \
       && [ "$(cat "$INST/$3.repo" 2>/dev/null)" = "$nueva" ]; then
        echo "  $3: sin cambios"; return 1
    fi
    if [ "$nuevo" = 0 ] && [ -s "$2" ] && { [ ! -f "$INST/$3.instalado" ] || [ "$(huella "$2")" != "$(cat "$INST/$3.instalado")" ]; }; then
        cp -p "$2" "$RESP/lector-$3-$ahora"; chmod 600 "$RESP/lector-$3-$ahora"
        echo "  $3: el que había se guardó en $RESP/lector-$3-$ahora"
    fi
    install -m 600 "$1" "$2.pa-tmp"; mv "$2.pa-tmp" "$2"
    printf '%s\n' "$nueva" > "$INST/$3.repo"
    echo "  $3: instalado"; return 0
}
cambio_config=0
pon "$ORIGEN/lector/config.yaml" "$DIR/config.yaml" config && cambio_config=1 || true
pon "$ORIGEN/lector/SOUL.md" "$DIR/SOUL.md" soul || true
huella "$DIR/SOUL.md" > "$INST/soul.instalado"

# 3. Las mismas reglas approvals.deny que el perfil principal (solo añade).
if [ "$cambio_config" = 1 ] && [ -f "$AQUI/07-endurecer-hermes.sh" ]; then
    HERMES_HOME="$DIR" HERMES_BIN="$HERMES" sh "$AQUI/07-endurecer-hermes.sh" >/dev/null 2>&1 \
        && echo "  approvals.deny: aplicadas las reglas de 07-endurecer-hermes.sh" \
        || echo "  approvals.deny: 07-endurecer-hermes.sh no pudo aplicarlas (el perfil sigue sin herramientas)" >&2
fi
huella "$DIR/config.yaml" > "$INST/config.instalado"

# Permisos: el perfil guardará sesiones con texto leído.
find "$DIR" -type d -exec chmod 700 {} +
find "$DIR" -type f -exec chmod 600 {} +

# 4. Programa.
install -m 700 "$ORIGEN/lector/leer.py" "$LIB/leer.py"
install -m 600 "$ORIGEN/lector/probar.py" "$LIB/probar.py"
for f in "$ORIGEN"/lector/esquemas/*.json; do install -m 600 "$f" "$LIB/esquemas/"; done
for f in "$ORIGEN"/lector/pruebas/*.txt; do install -m 600 "$f" "$LIB/pruebas/"; done
enlace="$HOME/.local/bin/pocketalfred-leer"
if [ -L "$enlace" ] || [ ! -e "$enlace" ]; then
    ln -sfn "$LIB/leer.py" "$enlace"
    echo "pocketalfred-leer: $enlace"
else
    echo "pocketalfred-leer: $enlace ya existe y no es un enlace; no se toca" >&2
fi

# 5. Comprobación estructural, sin modelo.
echo
python3 -I "$LIB/probar.py" --perfil-real
echo "Listo. Uso: pocketalfred-leer --esquema correo < texto.txt"
