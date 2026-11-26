#!/bin/sh
# Distribución del teclado en pantalla (stevia) en la sesión pocketAlfred, sin
# tocar la del usuario en Phosh ni la del sistema.
#
# stevia toma las distribuciones de la clave de GSettings
# org.gnome.desktop.input-sources sources (dconf del usuario). Aquí se le da a
# stevia, y solo a ella, un perfil de dconf propio (DCONF_PROFILE):
#
#   user-db:pocketalfred          ~/.config/dconf/pocketalfred: solo esa clave
#   file-db:~/.config/dconf/user  el dconf del usuario, de solo lectura, debajo
#
# Lo que no está en la primera base sale de la del usuario; lo que stevia
# guardase iría a la primera. Deshacer: borrar ~/.config/dconf/pocketalfred y
# ~/.config/pocketalfred/dconf/ (o teclado = "" en sesion.conf).
#
#   teclado.sh                prepara el perfil e imprime su ruta (nada si teclado = "")
#   teclado.sh --ejecuta      además arranca stevia con él, sin sonido: en un bus D-Bus
#                             privado con feedback-mudo.py en lugar de feedbackd
#                             (lo usa org.pocketalfred.Teclado.service)
#
# teclado en sesion.conf: una distribución de xkb ("es", "us", "es+cat"...);
# por defecto "es". Variables: POCKETALFRED_CONF, XDG_CONFIG_HOME, DCONF_USUARIO
# (la base del usuario de debajo; por defecto $XDG_CONFIG_HOME/dconf/user).
set -eu
aqui=$(dirname "$(readlink -f "$0")")
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
teclado=$(sh "$aqui/conf.sh" teclado es)

ejecuta=0
[ "${1:-}" = "--ejecuta" ] && ejecuta=1

perfil=""
case "$teclado" in
    "") ;;
    *[!A-Za-z0-9_+-]*|+*)
        echo "teclado: \"$teclado\" no es una distribución válida; uso la del usuario" >&2 ;;
    *)
        if command -v dconf >/dev/null 2>&1; then
            umask 077
            mkdir -p "$cfg/dconf" "$cfg/pocketalfred/dconf"
            tmp=$(mktemp -d "${TMPDIR:-/tmp}/pa-teclado.XXXXXX")
            mkdir "$tmp/d"
            printf '[org/gnome/desktop/input-sources]\nsources=[('"'"'xkb'"'"', '"'"'%s'"'"')]\n' "$teclado" > "$tmp/d/teclado"
            if dconf compile "$tmp/db" "$tmp/d"; then
                mv -f "$tmp/db" "$cfg/dconf/pocketalfred"
                perfil="$cfg/pocketalfred/dconf/perfil"
                printf 'user-db:pocketalfred\nfile-db:%s\n' "${DCONF_USUARIO:-$cfg/dconf/user}" > "$perfil.nuevo"
                mv -f "$perfil.nuevo" "$perfil"
            else
                echo "teclado: dconf compile falló; uso la distribución del usuario" >&2
            fi
            rm -rf "$tmp"
        else
            echo "teclado: sin dconf; uso la distribución del usuario" >&2
        fi ;;
esac

if [ "$ejecuta" = 1 ]; then
    if [ -n "$perfil" ]; then
        DCONF_PROFILE=$perfil
        export DCONF_PROFILE
    fi
    # Sin sonido (docs/SESION.md, «Teclado sin sonido»). stevia pide a feedbackd
    # un evento «importante» por tecla, y el tema por defecto de feedbackd lo
    # convierte en un SONIDO (el perfil global «silent» no lo para). Aquí stevia
    # no ve el feedbackd del usuario: corre en un bus D-Bus de sesión PRIVADO,
    # solo suyo, cuyo único servicio es feedback-mudo.py (contesta como
    # feedbackd y no hace nada). Además, sus clientes de sonido van a servidores
    # que no existen. Si falta algo de esto, stevia NO arranca (mejor sin teclado
    # que con teclado que suena).
    mudo="$aqui/feedback-mudo.py"
    r="${XDG_RUNTIME_DIR:-}/pocketalfred-teclado"
    case "$aqui$r" in
        *[!A-Za-z0-9_./+-]*)
            echo "teclado: ruta con caracteres raros ($aqui); no arranco stevia" >&2; exit 1 ;;
    esac
    if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -f "$mudo" ] || ! command -v dbus-daemon >/dev/null 2>&1; then
        echo "teclado: falta XDG_RUNTIME_DIR, $mudo o dbus-daemon; no arranco stevia (sonaría)" >&2
        exit 1
    fi
    umask 077
    rm -rf "$r"
    mkdir -p "$r/servicios"
    printf '[D-BUS Service]\nName=org.sigxcpu.Feedback\nExec=/usr/bin/python3 -I %s\n' "$mudo" \
        > "$r/servicios/org.sigxcpu.Feedback.service"
    # Como /usr/share/dbus-1/session.conf, pero sin los directorios de servicios
    # del sistema: en este bus no se puede activar nada más (ni feedbackd).
    cat > "$r/bus.conf" <<FIN
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <keep_umask/>
  <listen>unix:dir=$r</listen>
  <auth>EXTERNAL</auth>
  <servicedir>$r/servicios</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
FIN
    printf 'autospawn = no\ndefault-server = unix:/nonexistent/pocketalfred-sin-sonido\n' > "$r/pulse-client.conf"
    PULSE_SERVER=unix:/nonexistent/pocketalfred-sin-sonido
    PULSE_CLIENTCONFIG="$r/pulse-client.conf"
    PIPEWIRE_REMOTE=/nonexistent/pocketalfred-sin-sonido
    SDL_AUDIODRIVER=dummy
    CANBERRA_DRIVER=null
    # Sin bus del usuario no hay bus de accesibilidad que encontrar.
    GTK_A11Y=none
    export PULSE_SERVER PULSE_CLIENTCONFIG PIPEWIRE_REMOTE SDL_AUDIODRIVER CANBERRA_DRIVER GTK_A11Y
    # El bus lo arranca y lo para este script (no dbus-run-session, que si recibe
    # SIGTERM sale sin cerrar su dbus-daemon y lo deja vivo con feedback-mudo).
    # En la sesión real systemd para además todo el cgroup de la unidad.
    # Sin --fork: así el bus y feedback-mudo escriben en el mismo registro que stevia.
    dbus-daemon --config-file="$r/bus.conf" --nofork --print-address=3 3>"$r/direccion" &
    demonio=$!; hijo=""
    i=0
    while [ ! -s "$r/direccion" ]; do
        i=$((i + 1))
        if [ "$i" -gt 100 ] || ! kill -0 "$demonio" 2>/dev/null; then
            kill "$demonio" 2>/dev/null
            echo "teclado: no arranca el bus privado; no arranco stevia (sonaría)" >&2; exit 1
        fi
        sleep 0.1
    done
    DBUS_SESSION_BUS_ADDRESS=$(head -n 1 "$r/direccion")
    unset DBUS_STARTER_ADDRESS DBUS_STARTER_BUS_TYPE
    export DBUS_SESSION_BUS_ADDRESS
    fin() { [ -n "$hijo" ] && kill "$hijo" 2>/dev/null; kill "$demonio" 2>/dev/null; rm -rf "$r"; }
    trap 'fin; exit 143' TERM INT HUP
    phosh-osk-stevia --allow-replacement &
    hijo=$!
    estado=0
    wait "$hijo" || estado=$?
    hijo=""
    fin
    exit "$estado"
fi
[ -n "$perfil" ] && printf '%s\n' "$perfil"
exit 0
