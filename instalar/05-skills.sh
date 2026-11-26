#!/bin/sh
# Instala en el Hermes del teléfono las skills de Alfred (nucleo/skills/), su personalidad
# (nucleo/alfred/SOUL.md) y el selector de cerebros (nucleo/cerebros/). Se ejecuta EN el
# teléfono, sin root. Idempotente: si nada ha cambiado, no toca nada.
#
#   skills      -> $HERMES_HOME/skills/pocketalfred/<nombre>/   (copia)
#   SOUL.md     -> $HERMES_HOME/SOUL.md                         (guarda antes el que hubiera)
#   cerebros    -> ~/.local/lib/pocketalfred/nucleo/cerebros/ y ~/.local/bin/pocketalfred-cerebro
#
# Reglas:
# - Solo toca las carpetas de skills que instaló él (lo recuerda en
#   $XDG_DATA_HOME/pocketalfred/instalado/). Una carpeta con el mismo nombre que no es suya
#   (una skill que Hermes aprendió por su cuenta, por ejemplo) se deja y se avisa.
# - Si una skill suya se cambió en el teléfono, guarda una copia en
#   $XDG_DATA_HOME/pocketalfred/respaldos/ antes de reponerla. Esa copia es dato personal.
# - Bloquea las skills instaladas con `hermes curator lock` para que el agente no las
#   reescriba: el repositorio es la fuente. Las edita una persona y vuelve a instalar.
#   POCKETALFRED_BLOQUEAR=0 lo desactiva.
# - POCKETALFRED_ALMA=0 deja SOUL.md como esté.
#
# Copiar desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'mkdir -p ~/pocketalfred-proto/nucleo ~/pocketalfred-instalar'
#   tar cf - -C nucleo skills alfred cerebros | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
#   scp $SSH_OPTS instalar/05-skills.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/05-skills.sh'
#
# Variables: ORIGEN (por defecto ~/pocketalfred-proto/nucleo), HERMES_HOME (~/.hermes),
# HERMES_BIN (hermes del PATH o ~/.local/bin/hermes).
set -eu

ORIGEN="${ORIGEN:-$HOME/pocketalfred-proto/nucleo}"
HH="${HERMES_HOME:-$HOME/.hermes}"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"
INST="$DATOS/instalado"
RESP="$DATOS/respaldos"
DESTINO="$HH/skills/pocketalfred"
LIB="$HOME/.local/lib/pocketalfred/nucleo/cerebros"
BLOQUEAR="${POCKETALFRED_BLOQUEAR:-1}"
ALMA="${POCKETALFRED_ALMA:-1}"
ahora=$(date -u +%Y%m%dT%H%M%SZ)

HERMES="${HERMES_BIN:-$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")}"
[ -x "$HERMES" ] || { echo "No encuentro hermes ($HERMES). Instálalo antes (02-hermes.sh)." >&2; exit 1; }
[ -d "$HH/skills" ] || { echo "No existe $HH/skills: ¿Hermes ha arrancado alguna vez?" >&2; exit 1; }
[ -d "$ORIGEN/skills" ] || { echo "No encuentro $ORIGEN/skills (mira la cabecera de este script)." >&2; exit 1; }

umask 077
mkdir -p "$INST/skills" "$RESP" "$DESTINO" "$LIB" "$HOME/.local/bin"
chmod 700 "$DATOS" "$INST" "$INST/skills" "$RESP"

# Huella de una carpeta: sha256 de la lista "huella  ruta" de sus ficheros, ordenada.
huella() {
    (cd "$1" && find . -type f ! -name '.*' | LC_ALL=C sort | while IFS= read -r f; do
        sha256sum "$f"; done) | sha256sum | cut -d' ' -f1
}
huella_fichero() { sha256sum "$1" | cut -d' ' -f1; }

instaladas=""
for origen in "$ORIGEN"/skills/*/; do
    origen=${origen%/}
    nombre=${origen##*/}
    [ -f "$origen/SKILL.md" ] || continue
    case "$nombre" in *[!a-z0-9-]*) echo "  $nombre: nombre no válido, se salta" >&2; continue ;; esac
    dest="$DESTINO/$nombre"
    marca="$INST/skills/$nombre.sha256"
    nueva=$(huella "$origen")

    if [ -d "$dest" ]; then
        if [ ! -f "$marca" ]; then
            echo "  $nombre: ya existe $dest y no lo instaló este script; no se toca." >&2
            continue
        fi
        actual=$(huella "$dest")
        if [ "$actual" = "$nueva" ]; then
            echo "  $nombre: sin cambios"
            instaladas="$instaladas $nombre"
            continue
        fi
        if [ "$actual" != "$(cat "$marca")" ]; then
            mkdir -p "$RESP/skills"; chmod 700 "$RESP/skills"
            cp -a "$dest" "$RESP/skills/$nombre-$ahora"
            echo "  $nombre: se había cambiado en el teléfono; copia en $RESP/skills/$nombre-$ahora" \
                 "(dato personal: revísala antes de llevar nada al repositorio)"
        fi
    fi

    tmp="$DESTINO/.$nombre.tmp.$$"
    rm -rf "$tmp"
    cp -R "$origen" "$tmp"
    find "$tmp" -type d -exec chmod 700 {} +
    find "$tmp" -type f -exec chmod 600 {} +
    # Si estaba bloqueada, el bloqueo es por nombre y no impide esta copia (la hace la persona).
    rm -rf "$dest"
    mv "$tmp" "$dest"
    printf '%s\n' "$nueva" > "$marca"
    echo "  $nombre: instalada en $dest"
    instaladas="$instaladas $nombre"
done

if [ -f "$ORIGEN/skills/DESCRIPTION.md" ]; then
    install -m 600 "$ORIGEN/skills/DESCRIPTION.md" "$DESTINO/DESCRIPTION.md"
fi
chmod 700 "$DESTINO"

# Skills que este script instaló antes y ya no están en el repositorio: se avisa, no se borran.
for marca in "$INST"/skills/*.sha256; do
    [ -f "$marca" ] || continue
    n=$(basename "$marca" .sha256)
    [ -d "$ORIGEN/skills/$n" ] || echo "  $n: ya no está en el repositorio; sigue en $DESTINO/$n (bórrala a mano si sobra)"
done

if [ "$BLOQUEAR" != "0" ]; then
    for n in $instaladas; do
        "$HERMES" curator lock "$n" </dev/null >/dev/null 2>&1 || echo "  $n: no se pudo bloquear (hermes curator lock)" >&2
    done
fi

# Personalidad.
if [ "$ALMA" != "0" ] && [ -f "$ORIGEN/alfred/SOUL.md" ]; then
    nueva=$(huella_fichero "$ORIGEN/alfred/SOUL.md")
    if [ -f "$HH/SOUL.md" ] && [ "$(huella_fichero "$HH/SOUL.md")" = "$nueva" ]; then
        echo "SOUL.md: sin cambios"
    else
        if [ -s "$HH/SOUL.md" ]; then
            cp -p "$HH/SOUL.md" "$RESP/SOUL-$ahora.md"
            chmod 600 "$RESP/SOUL-$ahora.md"
            echo "SOUL.md anterior guardado en $RESP/SOUL-$ahora.md"
        fi
        install -m 600 "$ORIGEN/alfred/SOUL.md" "$HH/SOUL.md.pa-tmp"
        mv "$HH/SOUL.md.pa-tmp" "$HH/SOUL.md"
        printf '%s\n' "$nueva" > "$INST/soul.sha256"
        echo "SOUL.md: personalidad de Alfred instalada (vale para las sesiones nuevas)"
    fi
fi

# Selector de cerebros.
if [ -f "$ORIGEN/cerebros/pocketalfred-cerebro" ]; then
    install -m 700 "$ORIGEN/cerebros/pocketalfred-cerebro" "$LIB/pocketalfred-cerebro"
    install -m 600 "$ORIGEN/cerebros/cerebros.json" "$LIB/cerebros.json"
    enlace="$HOME/.local/bin/pocketalfred-cerebro"
    if [ -L "$enlace" ] || [ ! -e "$enlace" ]; then
        ln -sfn "$LIB/pocketalfred-cerebro" "$enlace"
        echo "pocketalfred-cerebro: instalado en $enlace"
    else
        echo "pocketalfred-cerebro: $enlace ya existe y no es un enlace; no se toca" >&2
    fi
fi

# Comprobación: Hermes lista las skills.
echo
lista=$("$HERMES" skills list </dev/null 2>/dev/null || true)
falta=0
for n in $instaladas; do
    if printf '%s\n' "$lista" | grep -q "│ $n "; then
        echo "Hermes lista: $n"
    else
        echo "Hermes NO lista: $n" >&2; falta=1
    fi
done
[ "$falta" = 0 ] || exit 1
echo "Listo. Las sesiones ya abiertas ven las skills nuevas en su siguiente mensaje."
