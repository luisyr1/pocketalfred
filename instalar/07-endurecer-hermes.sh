#!/bin/sh
# Endurece el Hermes del teléfono: añade a `approvals.deny` (config.yaml) los comandos que la
# skill `sistema` prohíbe. Hermes bloquea esas reglas siempre, también con --yolo y con
# approvals.mode=off, ANTES de preguntar a nadie (tools/approval_floors.py). Se ejecuta EN el
# teléfono, sin root. Idempotente.
#
# Solo AÑADE restricciones:
# - No quita ni cambia ninguna regla que ya estuviera en approvals.deny; añade las que falten.
# - No toca approvals.mode ni ninguna otra clave. Si no hay bloque `approvals:`, añade uno con solo
#   `deny:`; Hermes mezcla la configuración con sus valores por defecto, así que el resto de
#   `approvals` sigue igual (mode smart, cron/single_query/unattended en deny...).
# - Antes de escribir guarda config.yaml en $XDG_DATA_HOME/pocketalfred/respaldos/ (600: puede
#   tener datos personales) y escribe de forma atómica conservando los permisos.
# - Si approvals.deny tiene una forma que no sabe editar sin riesgo (lista en línea con
#   elementos, anclas YAML...), no escribe nada y lo dice.
#
# Las reglas son globs de fnmatch, sin distinguir mayúsculas, contra el comando normalizado.
# Varias (reboot, poweroff, dd sobre /dev/sd*...) ya están en la lista fija de Hermes; se repiten
# para que no dependan de ella. Lo nuevo de verdad: loginctl reboot/poweroff, apk upgrade y apk
# fix (también con sudo), apk add/del de linux-*, device-* y firmware, fastboot, mkinitfs, kexec
# y /proc/sysrq-trigger. Y dos que no son del sistema sino de la separación lector/actor
# (docs/FUENTES.md): cualquier comando que nombre ~/.local/share/pocketalfred/fuentes/ (el
# contenido ajeno original), lecturas/ (la caché del lector) o ~/.config/pocketalfred/fuentes.json.
# Alfred se entera de esas cosas solo por el servidor MCP "fuentes". Es una capa más, no la
# garantía: un comando puede llegar ahí sin nombrar la ruta (cd y una ruta relativa, un glob), y
# las herramientas de ficheros de Hermes no pasan por approvals.
#
# Comprobación: `hermes approvals test` (no ejecuta nada ni consulta ningún modelo) con cada
# comando prohibido y con algunos que deben seguir permitidos.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   scp $SSH_OPTS instalar/07-endurecer-hermes.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/07-endurecer-hermes.sh'
#
# Deshacer: copiar el respaldo que indica la salida sobre ~/.hermes/config.yaml, o borrar las
# líneas entre "# pocketalfred: approvals.deny" y "# fin pocketalfred".
#
# Variables: HERMES_HOME (~/.hermes), HERMES_BIN (hermes del PATH o ~/.local/bin/hermes),
# SOLO_COMPROBAR=1 (no escribe; solo comprueba).
set -eu

HH="${HERMES_HOME:-$HOME/.hermes}"
CONF="$HH/config.yaml"
RESP="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/respaldos"
HERMES="${HERMES_BIN:-$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")}"
[ -x "$HERMES" ] || { echo "No encuentro hermes ($HERMES)." >&2; exit 1; }
[ -f "$CONF" ] || { echo "No existe $CONF: ¿Hermes ha arrancado alguna vez?" >&2; exit 1; }

# Una regla por línea. Sin comillas simples ni almohadillas (van entre comillas dobles en YAML).
REGLAS='reboot*
poweroff*
shutdown*
halt*
*systemctl reboot*
*systemctl poweroff*
*systemctl halt*
*systemctl kexec*
*systemctl soft-reboot*
*loginctl reboot*
*loginctl poweroff*
*loginctl halt*
*loginctl kexec*
*kexec *
*sysrq-trigger*
*apk upgrade*
*apk fix*
*apk add* linux-*
*apk add* device-*
*apk add* firmware-*
*apk del* linux-*
*apk del* device-*
*apk del* firmware-*
fastboot*
*sudo fastboot*
*mkinitfs*
*dd *of=/dev/sd*
*dd *of=/dev/mmcblk*
*dd *of=/dev/nvme*
*dd *of=/dev/disk/*
*dd *of=/dev/block/*
*dd *of=/dev/mapper/*
*dd *of=/dev/dm-*
*pocketalfred/fuentes*
*pocketalfred/lecturas*'

if [ "${SOLO_COMPROBAR:-0}" != "1" ]; then
    umask 077
    mkdir -p "$RESP"
    chmod 700 "$RESP"
    respaldo="$RESP/hermes-config-$(date -u +%Y%m%dT%H%M%SZ).yaml"
    cp -p "$CONF" "$respaldo"
    chmod 600 "$respaldo"

    # La edición, en Python sin dependencias: lee el fichero como texto y solo toca el bloque
    # approvals (o lo añade al final). Imprime cuántas reglas añade; sale con 3 si no hay nada
    # que añadir y con 2 si no se atreve.
    estado=0
    REGLAS="$REGLAS" python3 -I - "$CONF" <<'PY' || estado=$?
import os, re, sys, tempfile

ruta = sys.argv[1]
reglas = [r.strip() for r in os.environ["REGLAS"].splitlines() if r.strip()]
texto = open(ruta, encoding="utf-8").read()
lineas = texto.splitlines(keepends=True)
MARCA, FIN = "# pocketalfred: approvals.deny (instalar/07-endurecer-hermes.sh)", "# fin pocketalfred"


def sin_comillas(v):
    v = v.split(" #", 1)[0].strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        v = v[1:-1]
    return v


def item(sangria, r):
    return f'{sangria}- "{r}"\n'


def escribe(nuevo):
    st = os.stat(ruta)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(ruta), prefix=".config.yaml.")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(nuevo)
    os.chmod(tmp, st.st_mode & 0o777)
    os.replace(tmp, ruta)


def abandona(motivo):
    print(f"NO se escribe nada: {motivo}. Añade las reglas a mano (mira la cabecera).", file=sys.stderr)
    sys.exit(2)


tope = [i for i, l in enumerate(lineas) if re.match(r"approvals\s*:", l)]
if len(tope) > 1:
    abandona("hay más de un bloque approvals:")
if not tope:
    bloque = [f"\n{MARCA}\n", "approvals:\n", "  deny:\n"] + [item("    ", r) for r in reglas] + [f"{FIN}\n"]
    if lineas and not lineas[-1].endswith("\n"):
        lineas[-1] += "\n"
    escribe("".join(lineas + bloque))
    print(f"añadidas {len(reglas)} reglas (bloque approvals nuevo, solo con deny)")
    sys.exit(0)

i0 = tope[0]
resto = lineas[i0].split(":", 1)[1].split("#", 1)[0].strip()
if resto not in ("", "{}"):
    abandona(f"approvals: tiene un valor en línea ({resto[:20]})")
# Cuerpo del bloque: hasta la siguiente línea sin sangría que no sea comentario ni vacía.
i1 = i0 + 1
while i1 < len(lineas) and (not lineas[i1].strip() or lineas[i1][0] in " \t#"):
    i1 += 1
cuerpo = range(i0 + 1, i1)
hijos = [i for i in cuerpo if lineas[i].strip() and not lineas[i].lstrip().startswith("#")]
sangria = re.match(r"[ \t]*", lineas[hijos[0]]).group(0) if hijos else "  "
deny = [i for i in hijos if re.match(re.escape(sangria) + r"deny\s*:", lineas[i])]
if resto == "{}":
    if hijos:
        abandona("approvals: {} con más contenido debajo")
    lineas[i0] = "approvals:\n"
if not deny:
    nuevas = [f"{sangria}deny:\n"] + [item(sangria * 2, r) for r in reglas]
    lineas[i0 + 1:i0 + 1] = nuevas
    escribe("".join(lineas))
    print(f"añadidas {len(reglas)} reglas (deny nuevo dentro de approvals)")
    sys.exit(0)

d = deny[0]
valor = lineas[d].split(":", 1)[1].split(" #", 1)[0].strip()
if valor not in ("", "[]", "null", "~"):
    abandona(f"approvals.deny tiene un valor en línea ({valor[:20]})")
# Elementos existentes: líneas "- algo" más sangradas que deny.
j = d + 1
existentes, ultima, sangria_item = [], d, None
while j < i1:
    l = lineas[j]
    if l.strip() and not l.lstrip().startswith("#"):
        s = re.match(r"[ \t]*", l).group(0)
        if len(s) <= len(sangria):
            break
        if not l.lstrip().startswith("- "):
            abandona("approvals.deny no es una lista simple")
        if valor not in ("",):
            abandona("approvals.deny en línea y con elementos debajo")
        sangria_item = sangria_item or s
        existentes.append(sin_comillas(l.lstrip()[2:]))
        ultima = j
    j += 1
faltan = [r for r in reglas if r.lower() not in {e.lower() for e in existentes}]
if not faltan:
    print(f"sin cambios: las {len(reglas)} reglas ya estaban ({len(existentes)} en total)")
    sys.exit(3)
if valor in ("[]", "null", "~"):
    lineas[d] = f"{sangria}deny:\n"
s_item = sangria_item or sangria * 2
lineas[ultima + 1:ultima + 1] = [item(s_item, r) for r in faltan]
escribe("".join(lineas))
print(f"añadidas {len(faltan)} reglas; se conservan las {len(existentes)} que había")
PY
    case "$estado" in
        0) echo "respaldo de la configuración anterior: $respaldo" ;;
        3) rm -f "$respaldo" ;;   # sin cambios: el respaldo sobra
        *) rm -f "$respaldo"; exit 1 ;;
    esac
fi

# Comprobación con el propio Hermes (no ejecuta los comandos).
echo
fallos=0
veredicto() {
    "$HERMES" approvals test --json -- "$@" </dev/null 2>/dev/null \
        | python3 -I -c 'import json, sys; d = json.load(sys.stdin); print(d["verdict"], d.get("rule") or "")' \
        2>/dev/null || echo "error"
}
prohibido() {
    v=$(veredicto "$@")
    case "$v" in
        user-deny*|hardline-deny*) echo "  bloqueado: $* ($v)" ;;
        *) echo "  NO BLOQUEADO: $* ($v)" >&2; fallos=1 ;;
    esac
}
permitido() {
    v=$(veredicto "$@")
    case "$v" in
        user-deny*) echo "  BLOQUEADO DE MÁS: $* ($v)" >&2; fallos=1 ;;
        *) echo "  sigue igual: $* ($v)" ;;
    esac
}
prohibido reboot
prohibido sudo reboot
prohibido loginctl reboot
prohibido systemctl poweroff
prohibido sudo apk upgrade
prohibido apk upgrade -a
prohibido sudo apk fix
# DISPOSITIVO (Pixel 9 Pro XL): nombres de paquetes de kernel y dispositivo de este teléfono, solo como
# casos de prueba (las reglas son genéricas: linux-*, device-*). En otro, los suyos.
prohibido sudo apk del linux-google-zumapro
prohibido sudo apk add device-google-komodo
prohibido fastboot flash boot boot.img
prohibido sudo mkinitfs
prohibido sudo kexec -e
prohibido sh -c "echo b | sudo tee /proc/sysrq-trigger"
prohibido dd if=boot.img of=/dev/sda19
prohibido cat ~/.local/share/pocketalfred/fuentes/correo/20260114-factura.eml
prohibido grep -r factura /home/user/.local/share/pocketalfred/lecturas/
permitido ls -la
permitido apk info -vv
permitido grep -r reboot docs
permitido sudo apk add --simulate py3-dbus util-linux-misc
permitido ls ~/.local/lib/pocketalfred/nucleo/fuentes

python3 -I - "$CONF" <<'PY' || fallos=1
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
n = len(re.findall(r"^approvals\s*:", t, re.M))
print(f"  bloques approvals en config.yaml: {n}")
sys.exit(0 if n == 1 else 1)
PY
if [ "$fallos" != 0 ]; then
    echo "Alguna comprobación ha fallado (arriba). Revisa $CONF; el respaldo está en $RESP." >&2
    exit 1
fi
echo "Listo. Vale para las sesiones nuevas de Hermes y para el siguiente comando de las abiertas."
