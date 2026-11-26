#!/bin/sh
# Levanta la sesión pocketAlfred completa en un phoc SIN PANTALLA, para
# probarla sin nadie delante. Se ejecuta EN el teléfono, como el usuario
# normal (nunca root). No toca el phoc del sistema, greetd ni la sesión real:
#
#   - phoc propio con WLR_BACKENDS=headless y la GPU real (render node),
#     salida virtual de 1344x2992 a escala 3 (la del Pixel 9 Pro XL);
#   - bus D-Bus de sesión privado (dbus-run-session): stevia, el servidor de
#     notificaciones y los portales no chocan con una sesión real;
#   - XDG_RUNTIME_DIR temporal (700): ni el sonido ni otros servicios del
#     usuario son visibles dentro;
#   - tarjetas y entradas de Tu día en un XDG_DATA_HOME temporal con los
#     ejemplos del repositorio (salvo --tarjetas-reales);
#   - dentro corre lo mismo que arrancan las unidades de la sesión real:
#     stevia, sesion/ayudante.py y sesion/pocketalfred-shell (pruebas/dentro.sh).
#
# Uso:
#   sesion/probar-sesion.sh [opciones] [-- opciones de lanzar.sh]
#     --sin-escudo         phoc sin -S (sin escudo de arranque)
#     --segundos N         cuánto dura la sesión si no hay guion (por defecto 300)
#     --guion FICHERO      guion de prueba (sh) que corre dentro; recibe el
#                          directorio temporal como $1 (ver pruebas/guion-completo.sh)
#     --salida DIR         copia ahí capturas y registros al acabar
#     --apagar-tras S      inactividad antes de apagar la pantalla (por defecto 0: nunca)
#     --tarjetas-reales    usa ~/.local/share/pocketalfred (tarjetas, día y archivo
#                          reales: datos personales; el puente archiva de verdad
#                          las caducadas)
#     --ejemplos "a b"     tarjetas de ejemplo (por defecto "vuelo invitacion aprobacion nota")
#     --sin-dia            sin las entradas de ejemplo de Tu día
#     --bienvenida         sin la marca de la bienvenida en los datos temporales: sale
#                          la bienvenida al arrancar, como la primera vez (por defecto
#                          la prueba pone la marca, para que Inicio quede a la vista)
#     --pedir TEXTO        el shell envía ese texto al arrancar (sin --simulado en
#                          las opciones de lanzar.sh, va a Hermes de verdad)
#     --registrar-contenido  el ayudante anota app y resumen de cada aviso (DEPURACIÓN)
#     --conf FICHERO       sesion.conf de la prueba (por defecto, uno propio con
#                          el bloqueo desactivado); se copia a <dir>/sesion.conf
#     --bloqueo PIN        activa el bloqueo con el VERIFICADOR SIMULADO: acepta
#                          ese PIN y nada más (nunca PAM ni la contraseña real)
#     --verificador PIN    el VERIFICADOR SIMULADO sin activar el bloqueo (para
#                          activarlo desde Ajustes: pruebas/guion-ajustes.sh)
#     --teclado X          distribución del teclado en pantalla (por defecto es)
#   Por defecto el shell va con --simulado (sin Hermes, sin gastar cuota).
#
# Sin sonido: nada de la prueba debe hablar con un servidor de sonido. Los
# clientes de PulseAudio van a un servidor que no existe y sin autoarranque
# (PULSE_SERVER, PULSE_CLIENTCONFIG), SDL y libcanberra con controladores
# nulos, y feedbackd (vibración y sonidos del teclado, que el bus arrancaría
# para stevia) no arranca: el bus privado tiene delante otro
# org.sigxcpu.Feedback, feedback-mudo.py, que contesta y no hace nada
# (sin nadie que conteste, stevia aborta en la primera tecla).
#
# Mientras dura, el directorio temporal tiene "entorno" (para entrar desde
# otra terminal: . <dir>/entorno) y una cola de órdenes "orden" (FIFO):
#   echo 'shell' > <dir>/orden          arranca el shell si no está
#   echo 'matar-shell' > <dir>/orden    mata el shell con SIGKILL (prueba del escudo)
#   echo 'ejecutar gio launch /usr/share/applications/org.gnome.Calculator.desktop' > <dir>/orden
#   echo 'bloquear' > <dir>/orden       bloquea la pantalla (con --bloqueo)
#   echo 'matar-capa' > <dir>/orden     SIGKILL a la pantalla de bloqueo (no debe desbloquear)
#   echo 'matar-ayudante' > <dir>/orden SIGKILL al ayudante; 'ayudante' lo vuelve a arrancar
#   echo 'pin 246813' > <dir>/orden     otro PIN para el verificador simulado (reinicia el
#                                       ayudante: como si la persona cambiara su contraseña)
#   echo 'parar' > <dir>/orden          cierra la sesión
# Los procesos que se arrancan con "ejecutar" son hijos de la sesión de prueba
# y mueren con ella.
#
# Herramientas de prueba sin instalar nada (pruebas/): tocar.py X Y (toque con
# puntero virtual), ventanas.py [activar|cerrar APP_ID], globales.py. Capturas:
# grim <png> (con el entorno cargado).
set -eu

aqui=$(cd "$(dirname "$0")" && pwd)
escudo="-S"; segundos=300; guion=""; salida=""; apagar=0; reales=""; contenido=""
ejemplos="vuelo invitacion aprobacion nota"; con_dia=1; pedir=""
conf=""; pin=""; teclado="es"; bienvenida=""; verificador=""
while [ $# -gt 0 ]; do
    case "$1" in
        --sin-escudo) escudo="" ;;
        --segundos) segundos=$2; shift ;;
        --guion) guion=$(cd "$(dirname "$2")" && pwd)/$(basename "$2"); shift ;;
        --salida) salida=$2; shift ;;
        --apagar-tras) apagar=$2; shift ;;
        --tarjetas-reales) reales=1 ;;
        --registrar-contenido) contenido=1 ;;
        --ejemplos) ejemplos=$2; shift ;;
        --sin-dia) con_dia="" ;;
        --bienvenida) bienvenida=1 ;;
        --pedir) pedir=$2; shift ;;
        --conf) conf=$2; shift ;;
        --bloqueo) pin=$2; shift ;;
        --verificador) verificador=$2; shift ;;
        --teclado) teclado=$2; shift ;;
        --) shift; break ;;
        *) echo "opción desconocida: $1" >&2; exit 1 ;;
    esac
    shift
done
[ "$(id -u)" -ne 0 ] || { echo "No lo ejecutes como root." >&2; exit 1; }
args_shell="${*:---simulado}"

D=$(mktemp -d /tmp/pa-sesion.XXXXXX)
chmod 700 "$D"
mkdir -p "$D/capturas"
# DISPOSITIVO (Pixel 9 Pro XL): salida de 1344x2992 a escala 3. En otro teléfono, su resolución y su escala
# (y las coordenadas de sesion/pruebas/).
printf '[output:HEADLESS-1]\nmode = 1344x2992\nscale = 3\n' > "$D/phoc.ini"
mkfifo -m 600 "$D/orden"
mkdir -m 700 "$D/config" "$D/servicios"

# sesion.conf de la prueba (nunca el del usuario).
if [ -n "$conf" ]; then
    cp "$conf" "$D/sesion.conf"
else
    printf 'bloqueo = no\nteclado = %s\nagente_polkit = si\nagente_red = no\n' "$teclado" > "$D/sesion.conf"
fi
if [ -n "$pin" ]; then
    grep -v '^[[:space:]]*bloqueo[[:space:]]*=' "$D/sesion.conf" > "$D/sesion.conf.n" || true
    echo 'bloqueo = si' >> "$D/sesion.conf.n"
    mv "$D/sesion.conf.n" "$D/sesion.conf"
fi
chmod 600 "$D/sesion.conf"
[ -n "$pin" ] || pin=$verificador
# Estado del ayudante (la forma del PIN, pin.json) en el directorio de la prueba,
# nunca en el ~/.local/state real.
mkdir -m 700 "$D/estado"

# Sin sonido (ver la cabecera). El bus privado usa la configuración de sesión
# del sistema con un directorio de servicios propio delante, que gana a
# /usr/share/dbus-1/services.
printf '[D-BUS Service]\nName=org.sigxcpu.Feedback\nExec=/usr/bin/python3 -I %s/feedback-mudo.py\n' "$aqui" \
    > "$D/servicios/org.sigxcpu.Feedback.service"
cat > "$D/bus.conf" <<FIN
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <servicedir>$D/servicios</servicedir>
  <include>/usr/share/dbus-1/session.conf</include>
</busconfig>
FIN
printf 'autospawn = no\ndefault-server = unix:/nonexistent/pocketalfred-sin-sonido\n' > "$D/pulse-client.conf"

if [ -z "$reales" ]; then
    export XDG_DATA_HOME="$D/datos"
    (umask 077; mkdir -p "$XDG_DATA_HOME/pocketalfred/tarjetas" "$XDG_DATA_HOME/pocketalfred/dia" \
        "$XDG_DATA_HOME/pocketalfred/archivo")
    ej="$aqui/../shell/ejemplos"
    [ -d "$ej" ] || ej="$HOME/pocketalfred-proto/ejemplos"
    for e in $ejemplos; do
        [ -f "$ej/$e.json" ] && python3 -I "$ej/poner_ejemplo.py" "$ej/$e.json" >/dev/null || true
    done
    if [ -n "$con_dia" ] && [ -d "$ej/dia" ]; then
        python3 -I "$ej/poner_ejemplo.py" "$ej"/dia/*.json >/dev/null || true
    fi
    # La marca de la bienvenida (docs/ONBOARDING.md): sin ella, la bienvenida tapa
    # Inicio y los guiones tocarían en ella.
    if [ -z "$bienvenida" ]; then
        (umask 077; printf '{"version": 1, "hecha": "%s", "saltada": true}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
            > "$XDG_DATA_HOME/pocketalfred/onboarding.json")
    fi
fi

limpia() {
    for p in shell ayudante stevia polkit; do
        [ -f "$D/$p.pid" ] && kill "$(cat "$D/$p.pid")" 2>/dev/null || true
    done
    if [ -n "$salida" ]; then
        (umask 077; mkdir -p "$salida")
        cp -p "$D"/capturas/* "$salida"/ 2>/dev/null || true
        cp -p "$D"/*.log "$salida"/ 2>/dev/null || true
        echo "capturas y registros en $salida"
    fi
    # Una app GTK abierta en la prueba arranca xdg-document-portal en el bus
    # privado, que monta un FUSE en $D/doc; muerto el bus, queda colgado y
    # rm no puede con él.
    # Lo mismo con gvfsd-fuse en $D/gvfs.
    for m in doc gvfs; do
        if [ -d "$D/$m" ]; then fusermount3 -u -z "$D/$m" 2>/dev/null || fusermount -u -z "$D/$m" 2>/dev/null || true; fi
    done
    rm -rf "$D"
    # Algún cliente del bus privado que sale tarde recrea a veces un pulse/
    # vacío (un cliente de PulseAudio buscando servidor; en este runtime dir
    # no hay ninguno): se repite hasta que siga sin aparecer 3 s seguidos (15 s como mucho).
    quieto=0
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        sleep 1
        if [ -e "$D" ]; then rm -rf "$D"; quieto=0; else quieto=$((quieto + 1)); fi
        [ "$quieto" -ge 3 ] && break
    done
    [ ! -e "$D" ] || echo "aviso: queda $D (bórralo a mano)" >&2
}
trap limpia EXIT INT TERM HUP

echo "sesión de prueba en $D (entorno: . $D/entorno)"
export XDG_RUNTIME_DIR="$D" WLR_BACKENDS=headless WLR_RENDERER=gles2 \
    WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128 WLR_HEADLESS_OUTPUTS=1 \
    QT_QPA_PLATFORM=wayland QT_WAYLAND_DISABLE_WINDOWDECORATION=1 \
    XDG_CURRENT_DESKTOP=pocketAlfred XDG_SESSION_TYPE=wayland \
    PA_SEGUNDOS="$segundos" PA_GUION="$guion" PA_APAGAR="$apagar" \
    PA_ARGS_SHELL="$args_shell" PA_CONTENIDO="$contenido" PA_PEDIR="$pedir" PA_PIN="$pin" \
    POCKETALFRED_CONF="$D/sesion.conf" XDG_STATE_HOME="$D/estado"
bus="--config-file=$D/bus.conf"
export PULSE_SERVER="unix:/nonexistent/pocketalfred-sin-sonido" PULSE_CLIENTCONFIG="$D/pulse-client.conf" \
    SDL_AUDIODRIVER=dummy CANBERRA_DRIVER=null PIPEWIRE_REMOTE=/nonexistent/pocketalfred-sin-sonido
estado=0
# shellcheck disable=SC2086
timeout $((segundos + 120)) dbus-run-session $bus -- phoc $escudo --no-xwayland -C "$D/phoc.ini" \
    -E "$aqui/pruebas/dentro.sh $D" > "$D/phoc.log" 2>&1 || estado=$?
echo "phoc ha salido (código $estado)"
exit "$estado"
