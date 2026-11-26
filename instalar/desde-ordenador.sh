#!/bin/sh
# Reproduce el prototipo en el teléfono desde el ordenador, por SSH (USB).
#
#   instalar/desde-ordenador.sh            todo: paquetes, Hermes y shell
#   instalar/desde-ordenador.sh shell      solo copia y prepara el shell (con capa.qml,
#                                          la pantalla de bloqueo), el núcleo (04), las
#                                          skills, SOUL.md y los cerebros (05), sesion/
#                                          (para probar-sesion.sh y 06-sesion.sh), las
#                                          reglas de Hermes (07), el aprendizaje (09), el
#                                          lector (10) y las fuentes (11)
#
# No instala la sesión propia (06-sesion.sh, con sudo y aparte) ni activa nada:
# ni el bloqueo de pantalla, ni el temporizador del aprendizaje, ni el registro
# de los servidores MCP en Hermes (preferencias, fuentes).
#
# Variables:
#   POCKETALFRED_TELEFONO  destino SSH, usuario@dirección. Por defecto user@172.16.42.1: el
#                          usuario y la dirección USB estándar de postmarketOS. Algunos ports
#                          usan otra subred USB; mira la dirección con `ip addr` en el teléfono.
#                          Es el ÚNICO sitio con un valor por defecto: las cabeceras de los
#                          demás scripts y los documentos usan la variable.
#                          (TELEFONO, el nombre antiguo, sigue valiendo.)
#   SSH_OPTS               opciones extra para ssh/scp (por ejemplo "-i ~/.ssh/mi_clave")
set -eu

TELEFONO="${POCKETALFRED_TELEFONO:-${TELEFONO:-user@172.16.42.1}}"
SSH_OPTS="${SSH_OPTS:-}"
raiz=$(cd "$(dirname "$0")/.." && pwd)

# shellcheck disable=SC2086
t() { ssh -o ConnectTimeout=5 $SSH_OPTS "$TELEFONO" "$@"; }
# shellcheck disable=SC2086
copia() { scp -q $SSH_OPTS "$@"; }

t 'mkdir -p ~/pocketalfred-proto ~/pocketalfred-instalar'
copia "$raiz"/instalar/*.sh "$TELEFONO:pocketalfred-instalar/"
t 'sh ~/pocketalfred-instalar/00-comprobar-telefono.sh'

if [ "${1:-todo}" = "todo" ]; then
    # apk con sudo puede pedir contraseña: -t para tener terminal.
    # shellcheck disable=SC2086
    ssh -t $SSH_OPTS "$TELEFONO" 'sh ~/pocketalfred-instalar/01-paquetes.sh'
    t 'bash ~/pocketalfred-instalar/02-hermes.sh'
fi

# Copia del shell (sin datos: tarjetas, día y archivo viven fuera, en
# XDG_DATA_HOME). Los ejemplos incluyen ejemplos/dia/ (entradas de Tu día).
copia -r "$raiz"/shell/main.qml "$raiz"/shell/capa.qml "$raiz"/shell/lanzar.sh "$raiz"/shell/componentes "$raiz"/shell/ejemplos \
    "$TELEFONO:pocketalfred-proto/"
t 'sh ~/pocketalfred-instalar/03-shell.sh'

# Núcleo: servidor MCP y puente con Hermes, a ~/.local/lib/pocketalfred/nucleo.
t 'mkdir -p ~/pocketalfred-proto/nucleo'
copia "$raiz"/nucleo/*.py "$raiz"/nucleo/hermes-mcp.yaml "$TELEFONO:pocketalfred-proto/nucleo/"
# Versión para Ajustes › Acerca de: el commit corto (solo se lee git, no se cambia nada).
version=$(git -C "$raiz" rev-parse --short=7 HEAD 2>/dev/null || true)
if [ -n "$version" ]; then
    printf '%s\n' "$version" | t 'cat > ~/pocketalfred-proto/nucleo/VERSION'
else
    t 'rm -f ~/pocketalfred-proto/nucleo/VERSION'
fi
t 'sh ~/pocketalfred-instalar/04-nucleo.sh'

# Skills, SOUL.md y selector de cerebros (05; idempotente, sin sudo).
# shellcheck disable=SC2086
tar cf - --exclude=__pycache__ -C "$raiz/nucleo" skills alfred cerebros | ssh $SSH_OPTS "$TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
t 'sh ~/pocketalfred-instalar/05-skills.sh'

# Sesión: los scripts de prueba sin pantalla (probar-sesion.sh, pruebas/) a
# ~/pocketalfred-proto/sesion. Instalar la sesión en sí es 06-sesion.sh, aparte.
# shellcheck disable=SC2086
tar cf - --exclude=__pycache__ -C "$raiz" sesion | ssh $SSH_OPTS "$TELEFONO" 'tar xf - -C ~/pocketalfred-proto'

# Reglas de aprobación de Hermes (07; copia de config.yaml antes, solo añade reglas).
t 'sh ~/pocketalfred-instalar/07-endurecer-hermes.sh'

# Aprendizaje por señales (docs/APRENDIZAJE.md): nucleo/aprendizaje y la skill aprender, a
# ~/.local/lib/pocketalfred/nucleo/aprendizaje. Sin --registrar ni --activar: registrar el
# servidor MCP en Hermes y activar el temporizador los decide la persona dueña. El puente
# lanza resumir.py desde ahí al arrancar.
t 'mkdir -p ~/pocketalfred-proto/nucleo/skills'
# shellcheck disable=SC2086
tar cf - --exclude=__pycache__ -C "$raiz/nucleo" aprendizaje skills/aprender | ssh $SSH_OPTS "$TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
t 'sh ~/pocketalfred-instalar/09-aprendizaje.sh'

# Lector (docs/LECTOR.md): perfil "lector" de Hermes sin herramientas y pocketalfred-leer.
# shellcheck disable=SC2086
tar cf - --exclude=__pycache__ -C "$raiz/nucleo" lector | ssh $SSH_OPTS "$TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
t 'sh ~/pocketalfred-instalar/10-lector.sh'

# Fuentes (docs/FUENTES.md): servidor MCP que da a Alfred correo, mensajes y webs ya pasados por el
# lector. Sin --registrar: registrarlo en Hermes lo decide la persona dueña
# (sh ~/pocketalfred-instalar/11-fuentes.sh --registrar).
# shellcheck disable=SC2086
tar cf - --exclude=__pycache__ -C "$raiz/nucleo" fuentes skills/lector | ssh $SSH_OPTS "$TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
t 'sh ~/pocketalfred-instalar/11-fuentes.sh'
