#!/bin/sh
# Comprobaciones previas en el teléfono, antes de tocar nada.
# Se ejecuta EN el teléfono (lo llama desde-ordenador.sh). No modifica nada.
#
# Sale con error si hay otro apk en marcha: el teléfono lo pueden estar
# usando otras personas o procesos (instalaciones, actualizaciones).
#
# AVISO DE AUDIO (Pixel 9 Pro XL y teléfonos parecidos): los altavoces de este port no tienen
# firmware de protección. El port actual pone un techo de volumen en hardware: suena flojo a
# propósito y NO hay que compensarlo (ni subiendo el límite ni amplificando por software). En
# otro port u otro teléfono sin ese límite, reproducir sonido a volumen normal puede dañar los
# altavoces. pocketAlfred no reproduce audio y en su sesión el teclado va mudo, pero no controla
# lo que hagan otras apps.
set -eu

echo "== teléfono =="
uptime
uname -m
. /etc/os-release && echo "$PRETTY_NAME"
echo "usuario: uid $(id -u)"

# -x: solo el proceso "apk"; apk-polkit-server y apk-inhibit son demonios
# que corren siempre en postmarketOS y no bloquean la base de datos.
if pgrep -x apk >/dev/null 2>&1; then
    echo "Hay un apk en marcha; espera a que termine:" >&2
    pgrep -a -x apk >&2
    exit 1
fi

if sudo -n true 2>/dev/null; then
    echo "sudo: sin contraseña"
else
    echo "sudo: pide contraseña (ejecuta los pasos con apk a mano, con terminal)"
fi

# La sesión gráfica de "user" deja su socket en /run/user/<uid>. Si solo
# está la pantalla de acceso (greetd/phrog), su phoc corre como el usuario
# greetd con otro runtime dir, y el shell no puede ni debe usarlo.
sockets=$(ls "/run/user/$(id -u)" 2>/dev/null | grep -E '^wayland-[0-9]+$' || true)
if [ -n "$sockets" ]; then
    echo "sesión gráfica: $sockets"
else
    echo "sin sesión gráfica de $(id -un): hay que iniciar sesión en la pantalla"
fi

cat <<'AVISO'
AVISO DE AUDIO: en el Pixel 9 Pro XL los altavoces no tienen firmware de protección. Este port
limita el volumen en hardware: suena flojo a propósito y no hay que compensarlo. En otro port sin
ese límite, sonido a volumen normal puede dañar los altavoces. pocketAlfred no reproduce audio y
su sesión deja el teclado mudo, pero no controla otras apps.
AVISO
echo "ok"
