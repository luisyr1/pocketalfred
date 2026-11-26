#!/bin/sh
# Instala el aprendizaje por señales (nucleo/aprendizaje/ y la skill aprender). Se ejecuta EN el
# teléfono, sin root. Idempotente. Detalle en docs/APRENDIZAJE.md.
#
#   sh 09-aprendizaje.sh               copia, prueba, genera el resumen y deja las unidades
#                                      de systemd en ~/.config/systemd/user/ SIN activarlas
#   sh 09-aprendizaje.sh --registrar   además registra el servidor MCP "preferencias" en
#                                      ~/.hermes/config.yaml y lo comprueba (hermes mcp test)
#   sh 09-aprendizaje.sh --activar     además activa el temporizador diario
#                                      (systemctl --user enable --now pocketalfred-preferencias.timer)
#
# Reglas:
# - Programas en ~/.local/lib/pocketalfred/nucleo/aprendizaje/ (700). Datos solo en
#   $XDG_DATA_HOME/pocketalfred/ (preferencias.json y .md, 600). Nada se imprime de las señales.
# - La skill `aprender` se instala como lo hace 05-skills.sh (misma huella en instalado/skills/,
#   copia en respaldos/ si se cambió en el teléfono, `hermes curator lock`), pero solo esa: no
#   toca las demás.
# - --registrar: guarda antes config.yaml en respaldos/, lo relee justo antes de escribir y solo
#   añade el bloque entre "# pocketalfred: preferencias" y "# fin pocketalfred: preferencias"
#   debajo de mcp_servers:. Si el fichero cambió mientras tanto, o ya hay un servidor
#   "preferencias" que no es suyo, no escribe nada.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto/nucleo/skills ~/pocketalfred-instalar'
#   tar cf - -C nucleo aprendizaje skills/aprender | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
#   scp $SSH_OPTS instalar/09-aprendizaje.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/09-aprendizaje.sh --registrar'
#
# Deshacer:
#   systemctl --user disable --now pocketalfred-preferencias.timer   (si se activó)
#   rm ~/.config/systemd/user/pocketalfred-preferencias.{service,timer}; systemctl --user daemon-reload
#   borrar en ~/.hermes/config.yaml las líneas entre las marcas "pocketalfred: preferencias"
#   hermes curator unlock aprender; rm -rf ~/.hermes/skills/pocketalfred/aprender
#   rm -rf ~/.local/lib/pocketalfred/nucleo/aprendizaje
#   rm ~/.local/share/pocketalfred/preferencias.{json,md}   (dato personal)
#
# Variables: ORIGEN (~/pocketalfred-proto/nucleo), HERMES_HOME (~/.hermes), HERMES_BIN.
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/nucleo}"
HH="${HERMES_HOME:-$HOME/.hermes}"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"
INST="$DATOS/instalado"
RESP="$DATOS/respaldos"
LIB="$HOME/.local/lib/pocketalfred/nucleo/aprendizaje"
UNIDADES="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
ahora=$(date -u +%Y%m%dT%H%M%SZ)
REGISTRAR=0; ACTIVAR=0
for a in "$@"; do
    case "$a" in
        --registrar) REGISTRAR=1 ;;
        --activar) ACTIVAR=1 ;;
        *) echo "Opción desconocida: $a" >&2; exit 2 ;;
    esac
done

HERMES="${HERMES_BIN:-$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")}"
[ -f "$ORIGEN/aprendizaje/resumir.py" ] || { echo "No encuentro $ORIGEN/aprendizaje (mira la cabecera)." >&2; exit 1; }

umask 077
mkdir -p "$LIB" "$DATOS" "$INST/skills" "$RESP" "$UNIDADES"
chmod 700 "$DATOS" "$INST" "$INST/skills" "$RESP"

# 1. Programas y pruebas (con datos sintéticos en directorios temporales).
for f in resumir.py servidor_preferencias.py; do install -m 700 "$ORIGEN/aprendizaje/$f" "$LIB/$f"; done
install -m 600 "$ORIGEN/aprendizaje/probar.py" "$LIB/probar.py"
install -m 600 "$ORIGEN/aprendizaje/hermes-mcp-preferencias.yaml" "$LIB/hermes-mcp-preferencias.yaml"
python3 -I "$LIB/probar.py"

# 2. Resumen con las señales reales que haya (no se imprime nada de ellas).
python3 -I "$LIB/resumir.py"

# 3. Unidades de systemd de usuario, sin activar.
for u in pocketalfred-preferencias.service pocketalfred-preferencias.timer; do
    install -m 600 "$ORIGEN/aprendizaje/$u" "$UNIDADES/$u"
done
if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
    systemctl --user daemon-reload
    systemd-analyze --user verify "$UNIDADES/pocketalfred-preferencias.service" \
        "$UNIDADES/pocketalfred-preferencias.timer" && echo "unidades: verificadas (sin activar)"
    if [ "$ACTIVAR" = 1 ]; then
        systemctl --user enable --now pocketalfred-preferencias.timer
        echo "temporizador activado: $(systemctl --user is-enabled pocketalfred-preferencias.timer)"
    fi
else
    echo "unidades: copiadas; no hay systemd de usuario en esta sesión (no se verifican)"
fi

# 4. Skill aprender (mismo registro que 05-skills.sh).
huella() {
    (cd "$1" && find . -type f ! -name '.*' | LC_ALL=C sort | while IFS= read -r f; do
        sha256sum "$f"; done) | sha256sum | cut -d' ' -f1
}
if [ -x "$HERMES" ] && [ -d "$HH/skills" ] && [ -f "$ORIGEN/skills/aprender/SKILL.md" ]; then
    dest="$HH/skills/pocketalfred/aprender"; marca="$INST/skills/aprender.sha256"
    nueva=$(huella "$ORIGEN/skills/aprender")
    if [ -d "$dest" ] && [ ! -f "$marca" ]; then
        echo "skill aprender: ya existe $dest y no la instaló pocketAlfred; no se toca." >&2
    elif [ -d "$dest" ] && [ "$(huella "$dest")" = "$nueva" ]; then
        echo "skill aprender: sin cambios"
    else
        if [ -d "$dest" ] && [ "$(huella "$dest")" != "$(cat "$marca")" ]; then
            mkdir -p "$RESP/skills"; chmod 700 "$RESP/skills"
            cp -a "$dest" "$RESP/skills/aprender-$ahora"
            echo "skill aprender: se había cambiado en el teléfono; copia en $RESP/skills/aprender-$ahora"
        fi
        mkdir -p "$HH/skills/pocketalfred"
        tmp="$HH/skills/pocketalfred/.aprender.tmp.$$"
        rm -rf "$tmp"; cp -R "$ORIGEN/skills/aprender" "$tmp"
        find "$tmp" -type d -exec chmod 700 {} +; find "$tmp" -type f -exec chmod 600 {} +
        rm -rf "$dest"; mv "$tmp" "$dest"
        printf '%s\n' "$nueva" > "$marca"
        "$HERMES" curator lock aprender </dev/null >/dev/null 2>&1 || echo "skill aprender: no se pudo bloquear" >&2
        echo "skill aprender: instalada en $dest"
    fi
    "$HERMES" skills list </dev/null 2>/dev/null | grep -q "│ aprender " \
        && echo "Hermes lista: aprender" || { echo "Hermes NO lista: aprender" >&2; exit 1; }
fi

# 5. Registro del servidor MCP (solo con --registrar).
if [ "$REGISTRAR" = 1 ]; then
    [ -x "$HERMES" ] || { echo "No encuentro hermes ($HERMES)." >&2; exit 1; }
    CONF="$HH/config.yaml"
    [ -f "$CONF" ] || { echo "No existe $CONF." >&2; exit 1; }
    respaldo="$RESP/hermes-config-$ahora.yaml"
    cp -p "$CONF" "$respaldo"; chmod 600 "$respaldo"
    estado=0
    python3 -I - "$CONF" "$respaldo" <<'PY' || estado=$?
import os, re, sys, tempfile
ruta, respaldo = sys.argv[1], sys.argv[2]
MARCA, FIN = "  # pocketalfred: preferencias (instalar/09-aprendizaje.sh)", "  # fin pocketalfred: preferencias"
BLOQUE = [MARCA,
          "  preferencias:",
          '    command: "python3"',
          '    args: ["-I", "${userHome}/.local/lib/pocketalfred/nucleo/aprendizaje/servidor_preferencias.py"]',
          "    tools:",
          '      include: ["preferencias"]',
          FIN]
texto = open(ruta, encoding="utf-8").read()
if texto != open(respaldo, encoding="utf-8").read():
    print("config.yaml cambió mientras se copiaba; no se toca", file=sys.stderr); sys.exit(2)
if MARCA in texto:
    print("mcp preferencias: ya registrado"); sys.exit(3)
lineas = texto.splitlines(keepends=True)
idx = [i for i, l in enumerate(lineas) if re.match(r"^mcp_servers:\s*(#.*)?$", l)]
if len(idx) > 1 or re.search(r"^mcp_servers:\s*[\[{]", texto, re.M):
    print("mcp_servers tiene una forma que no sé editar; no se toca", file=sys.stderr); sys.exit(2)
if idx:
    # ¿Ya hay un servidor "preferencias" ajeno?
    i = idx[0] + 1
    while i < len(lineas) and (lineas[i].startswith((" ", "\t")) or not lineas[i].strip()):
        if re.match(r"^\s{2}preferencias:\s*$", lineas[i]):
            print("ya hay un servidor preferencias que no es de este script; no se toca", file=sys.stderr); sys.exit(2)
        i += 1
    nuevo = lineas[:idx[0] + 1] + [l + "\n" for l in BLOQUE] + lineas[idx[0] + 1:]
else:
    if lineas and not lineas[-1].endswith("\n"):
        lineas[-1] += "\n"
    nuevo = lineas + ["\nmcp_servers:\n"] + [l + "\n" for l in BLOQUE]
st = os.stat(ruta)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(ruta), prefix=".config.yaml.pa-")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    f.writelines(nuevo)
os.chmod(tmp, st.st_mode & 0o777)
# Relee justo antes de sustituir: si otro proceso lo cambió, no se pisa.
if open(ruta, encoding="utf-8").read() != texto:
    os.unlink(tmp); print("config.yaml cambió mientras se editaba; no se toca", file=sys.stderr); sys.exit(2)
os.replace(tmp, ruta)
print("mcp preferencias: registrado en config.yaml")
PY
    case "$estado" in
        0) echo "copia previa: $respaldo" ;;
        3) rm -f "$respaldo" ;;
        *) rm -f "$respaldo"; exit 1 ;;
    esac
    (cd /tmp && "$HERMES" mcp test preferencias </dev/null)
fi
echo "Listo."
