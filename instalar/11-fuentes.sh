#!/bin/sh
# Instala el servidor MCP "fuentes" (nucleo/fuentes/): la única vía por la que Alfred se entera de
# correo, mensajes y webs ajenas, siempre a través del lector. Se ejecuta EN el teléfono, sin root.
# Idempotente. Detalle en docs/FUENTES.md.
#
#   sh 11-fuentes.sh               copia, prueba (sin cuota) y crea la carpeta de fuentes
#   sh 11-fuentes.sh --registrar   además registra el servidor en ~/.hermes/config.yaml, lo
#                                  comprueba (hermes mcp test fuentes) y aplica al perfil principal
#                                  las reglas de 07-endurecer-hermes.sh (si está al lado)
#   sh 11-fuentes.sh --ejemplos    además copia los elementos de ejemplo (ficticios) a la fuente
#                                  "ejemplos" (~/.local/share/pocketalfred/fuentes/ejemplos/)
#
# Necesita el lector (instalar/10-lector.sh): el servidor llama a
# ~/.local/lib/pocketalfred/nucleo/lector/leer.py.
#
# Reglas:
# - Programas en ~/.local/lib/pocketalfred/nucleo/fuentes/ (700). Datos solo en
#   $XDG_DATA_HOME/pocketalfred/: fuentes/<nombre>/ (el contenido ajeno, lo deja ahí quien lo
#   trae) y lecturas/ (caché del lector, sin texto original), 700/600.
# - La skill `lector` (que dice a Alfred que use estas herramientas) se instala como lo hace
#   05-skills.sh (misma huella en instalado/skills/, copia en respaldos/ si se cambió en el
#   teléfono, `hermes curator lock`), solo esa. SOUL.md lo pone 05-skills.sh.
# - --registrar: guarda antes config.yaml en respaldos/, lo relee justo antes de escribir y solo
#   añade el bloque entre "# pocketalfred: fuentes" y "# fin pocketalfred: fuentes" debajo de
#   mcp_servers:. Si el fichero cambió mientras tanto, o ya hay un servidor "fuentes" que no es
#   suyo, no escribe nada.
# - No se conecta a ningún correo ni servicio: IMAP y Teams están solo esbozados.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto/nucleo/skills ~/pocketalfred-instalar'
#   tar cf - -C nucleo fuentes skills/lector | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
#   scp $SSH_OPTS instalar/07-endurecer-hermes.sh instalar/11-fuentes.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/11-fuentes.sh --registrar'
#
# Deshacer:
#   borrar en ~/.hermes/config.yaml las líneas entre las marcas "pocketalfred: fuentes"
#   rm -rf ~/.local/lib/pocketalfred/nucleo/fuentes
#   rm -rf ~/.local/share/pocketalfred/lecturas            (caché: dato personal)
#   ~/.local/share/pocketalfred/fuentes/ es contenido de la persona: se borra a mano si se quiere
#   (las reglas de 07 y la skill lector se quedan: solo restringen)
#
# Variables: ORIGEN (~/pocketalfred-proto/nucleo), HERMES_HOME (~/.hermes), HERMES_BIN.
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/nucleo}"
HH="${HERMES_HOME:-$HOME/.hermes}"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"
INST="$DATOS/instalado"
RESP="$DATOS/respaldos"
BASE="$HOME/.local/lib/pocketalfred/nucleo"
LIB="$BASE/fuentes"
AQUI=$(cd "$(dirname "$0")" && pwd)
ahora=$(date -u +%Y%m%dT%H%M%SZ)
REGISTRAR=0; EJEMPLOS=0
for a in "$@"; do
    case "$a" in
        --registrar) REGISTRAR=1 ;;
        --ejemplos) EJEMPLOS=1 ;;
        *) echo "Opción desconocida: $a" >&2; exit 2 ;;
    esac
done

HERMES="${HERMES_BIN:-$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")}"
[ -f "$ORIGEN/fuentes/servidor_fuentes.py" ] || { echo "No encuentro $ORIGEN/fuentes (mira la cabecera)." >&2; exit 1; }
[ -f "$BASE/lector/leer.py" ] || { echo "Falta el lector ($BASE/lector/leer.py): ejecuta antes 10-lector.sh." >&2; exit 1; }

umask 077
mkdir -p "$LIB/adaptadores" "$LIB/ejemplos" "$DATOS/fuentes" "$INST/skills" "$RESP"
chmod 700 "$DATOS" "$DATOS/fuentes" "$INST" "$INST/skills" "$RESP" "$LIB"

# 1. Programas, ejemplos y pruebas (sin cuota: lector simulado y hermes falso, en temporales).
install -m 700 "$ORIGEN/fuentes/servidor_fuentes.py" "$LIB/servidor_fuentes.py"
for f in fuentes.py lector_simulado.py probar.py hermes-mcp-fuentes.yaml; do
    install -m 600 "$ORIGEN/fuentes/$f" "$LIB/$f"
done
for f in "$ORIGEN"/fuentes/adaptadores/*.py; do install -m 600 "$f" "$LIB/adaptadores/"; done
rm -rf "$LIB/ejemplos"; cp -R "$ORIGEN/fuentes/ejemplos" "$LIB/ejemplos"
find "$LIB" -type d -exec chmod 700 {} +
python3 -I "$LIB/probar.py"

# 2. Ejemplos en una fuente de verdad (solo con --ejemplos; son ficticios).
if [ "$EJEMPLOS" = 1 ]; then
    dest="$DATOS/fuentes/ejemplos"
    mkdir -p "$dest"; chmod 700 "$dest"
    for f in "$LIB"/ejemplos/*/*; do install -m 600 "$f" "$dest/"; done
    echo "fuente ejemplos: $(find "$dest" -type f | wc -l) elementos en $dest"
fi

# 3. Skill lector (mismo registro que 05-skills.sh).
huella() {
    (cd "$1" && find . -type f ! -name '.*' | LC_ALL=C sort | while IFS= read -r f; do
        sha256sum "$f"; done) | sha256sum | cut -d' ' -f1
}
if [ -x "$HERMES" ] && [ -d "$HH/skills" ] && [ -f "$ORIGEN/skills/lector/SKILL.md" ]; then
    dest="$HH/skills/pocketalfred/lector"; marca="$INST/skills/lector.sha256"
    nueva=$(huella "$ORIGEN/skills/lector")
    if [ -d "$dest" ] && [ ! -f "$marca" ]; then
        echo "skill lector: ya existe $dest y no la instaló pocketAlfred; no se toca." >&2
    elif [ -d "$dest" ] && [ "$(huella "$dest")" = "$nueva" ]; then
        echo "skill lector: sin cambios"
    else
        if [ -d "$dest" ] && [ "$(huella "$dest")" != "$(cat "$marca")" ]; then
            mkdir -p "$RESP/skills"; chmod 700 "$RESP/skills"
            cp -a "$dest" "$RESP/skills/lector-$ahora"
            echo "skill lector: se había cambiado en el teléfono; copia en $RESP/skills/lector-$ahora"
        fi
        mkdir -p "$HH/skills/pocketalfred"
        tmp="$HH/skills/pocketalfred/.lector.tmp.$$"
        rm -rf "$tmp"; cp -R "$ORIGEN/skills/lector" "$tmp"
        find "$tmp" -type d -exec chmod 700 {} +; find "$tmp" -type f -exec chmod 600 {} +
        rm -rf "$dest"; mv "$tmp" "$dest"
        printf '%s\n' "$nueva" > "$marca"
        "$HERMES" curator lock lector </dev/null >/dev/null 2>&1 || echo "skill lector: no se pudo bloquear" >&2
        echo "skill lector: instalada en $dest"
    fi
fi

# 4. Registro del servidor MCP (solo con --registrar).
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
MARCA, FIN = "  # pocketalfred: fuentes (instalar/11-fuentes.sh)", "  # fin pocketalfred: fuentes"
BLOQUE = [MARCA,
          "  fuentes:",
          '    command: "python3"',
          '    args: ["-I", "${userHome}/.local/lib/pocketalfred/nucleo/fuentes/servidor_fuentes.py"]',
          "    tools:",
          '      include: ["listar_fuentes", "novedades", "detalle"]',
          FIN]
texto = open(ruta, encoding="utf-8").read()
if texto != open(respaldo, encoding="utf-8").read():
    print("config.yaml cambió mientras se copiaba; no se toca", file=sys.stderr); sys.exit(2)
if MARCA in texto:
    print("mcp fuentes: ya registrado"); sys.exit(3)
lineas = texto.splitlines(keepends=True)
idx = [i for i, l in enumerate(lineas) if re.match(r"^mcp_servers:\s*(#.*)?$", l)]
if len(idx) > 1 or re.search(r"^mcp_servers:\s*[\[{]", texto, re.M):
    print("mcp_servers tiene una forma que no sé editar; no se toca", file=sys.stderr); sys.exit(2)
if idx:
    i = idx[0] + 1
    while i < len(lineas) and (lineas[i].startswith((" ", "\t")) or not lineas[i].strip()):
        if re.match(r"^\s{2}fuentes:\s*$", lineas[i]):
            print("ya hay un servidor fuentes que no es de este script; no se toca", file=sys.stderr); sys.exit(2)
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
if open(ruta, encoding="utf-8").read() != texto:
    os.unlink(tmp); print("config.yaml cambió mientras se editaba; no se toca", file=sys.stderr); sys.exit(2)
os.replace(tmp, ruta)
print("mcp fuentes: registrado en config.yaml")
PY
    case "$estado" in
        0) echo "copia previa: $respaldo" ;;
        3) rm -f "$respaldo" ;;
        *) rm -f "$respaldo"; exit 1 ;;
    esac
    (cd /tmp && "$HERMES" mcp test fuentes </dev/null)
    # Reglas approvals.deny (incluidas las de las rutas de fuentes/ y lecturas/). Solo añade.
    if [ -f "$AQUI/07-endurecer-hermes.sh" ]; then
        HERMES_BIN="$HERMES" sh "$AQUI/07-endurecer-hermes.sh"
    fi
fi
echo "Listo. SOUL.md y la skill tarjetas (que también citan las fuentes) los instala 05-skills.sh."
