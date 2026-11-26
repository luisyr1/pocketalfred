#!/bin/sh
# Lo que corre dentro del phoc de probar-sesion.sh (su -E). Arranca lo mismo
# que las unidades de la sesión real: stevia, el ayudante y el shell. Después
# ejecuta el guion de prueba, o atiende la cola de órdenes ($D/orden) hasta
# "parar" o hasta que pasen PA_SEGUNDOS. Al salir, phoc se cierra.
#
# $1: directorio temporal de la prueba. Variables (las pone probar-sesion.sh):
#   PA_SEGUNDOS, PA_GUION, PA_APAGAR, PA_ARGS_SHELL, PA_CONTENIDO, PA_PEDIR,
#   PA_PIN (verificador simulado del bloqueo), POCKETALFRED_CONF ($D/sesion.conf)
set -u
D=$1
aqui=$(cd "$(dirname "$0")/.." && pwd)
# El shell, el puente y la capa de este mismo árbol (no los instalados).
if [ -z "${POCKETALFRED_SHELL:-}" ] && [ -x "$aqui/../shell/lanzar.sh" ]; then
    POCKETALFRED_SHELL=$(cd "$aqui/../shell" && pwd)/lanzar.sh
    export POCKETALFRED_SHELL
fi

# Entorno para entrar desde otra terminal (grim, tocar.py, notify-send...).
cat > "$D/entorno" <<EOF
export XDG_RUNTIME_DIR='$XDG_RUNTIME_DIR' WAYLAND_DISPLAY='$WAYLAND_DISPLAY'
export DBUS_SESSION_BUS_ADDRESS='$DBUS_SESSION_BUS_ADDRESS'
export XDG_DATA_HOME='${XDG_DATA_HOME:-$HOME/.local/share}' XDG_CURRENT_DESKTOP='$XDG_CURRENT_DESKTOP'
export QT_QPA_PLATFORM=wayland PA_D='$D' PA_AQUI='$aqui'
export POCKETALFRED_CONF='${POCKETALFRED_CONF:-}' POCKETALFRED_SHELL='${POCKETALFRED_SHELL:-}'
export XDG_STATE_HOME='${XDG_STATE_HOME:-}'
export PULSE_SERVER='${PULSE_SERVER:-}' PULSE_CLIENTCONFIG='${PULSE_CLIENTCONFIG:-}'
export SDL_AUDIODRIVER='${SDL_AUDIODRIVER:-}' CANBERRA_DRIVER='${CANBERRA_DRIVER:-}'
export PIPEWIRE_REMOTE='${PIPEWIRE_REMOTE:-}'
EOF
chmod 600 "$D/entorno"

# Las apps con DBusActivatable=true las arranca el bus (el privado de
# dbus-run-session, que nació antes que phoc): sin esto no sabrían a qué
# compositor conectarse. En la sesión real lo hace gnome-session.
dbus-update-activation-environment WAYLAND_DISPLAY XDG_RUNTIME_DIR XDG_DATA_HOME \
    XDG_CURRENT_DESKTOP XDG_SESSION_TYPE 2>/dev/null || true
# Y sin sonido también para lo que arranque el bus (ver probar-sesion.sh).
if [ -n "${PULSE_SERVER:-}" ]; then
    dbus-update-activation-environment PULSE_SERVER PULSE_CLIENTCONFIG SDL_AUDIODRIVER \
        CANBERRA_DRIVER PIPEWIRE_REMOTE 2>/dev/null || true
fi

arranca_shell() {
    # --pedir solo la primera vez (un texto con espacios va en su propio argumento).
    if [ -n "${PA_PEDIR:-}" ] && [ ! -f "$D/pedido" ]; then
        : > "$D/pedido"
        # shellcheck disable=SC2086
        "$aqui/pocketalfred-shell" $PA_ARGS_SHELL "--pedir=$PA_PEDIR" >> "$D/shell.log" 2>&1 &
    else
        # shellcheck disable=SC2086
        "$aqui/pocketalfred-shell" $PA_ARGS_SHELL >> "$D/shell.log" 2>&1 &
    fi
    echo $! > "$D/shell.pid"
}
mata_shell() {
    # Como un fallo: SIGKILL al proceso QML (no a lanzar.sh), sin cerrar nada.
    pkill -KILL -f "main.qml -- --puente=$XDG_RUNTIME_DIR/pocketalfred" || true
}
arranca_ayudante() {
    # Nunca habla con NetworkManager (--agente-red-de-prueba).
    set -- --apagar-tras "${PA_APAGAR:-0}" --agente-red-de-prueba
    [ -n "${POCKETALFRED_CONF:-}" ] && set -- "$@" --config "$POCKETALFRED_CONF"
    [ -n "${PA_PIN:-}" ] && set -- "$@" --verificador-de-prueba "$PA_PIN"
    [ -n "${PA_CONTENIDO:-}" ] && set -- "$@" --registrar-contenido
    # El brillo de la sesión de prueba es el de la pantalla de verdad: solo a propósito.
    [ -n "${PA_BRILLO:-}" ] && set -- "$@" --brillo-de-prueba
    python3 -I "$aqui/ayudante.py" "$@" >> "$D/ayudante.log" 2>&1 &
    echo $! > "$D/ayudante.pid"
}
orden_ayudante() {
    # Una orden al buzón del ayudante, como las del puente.
    (umask 077; mkdir -p "$D/pocketalfred/ordenes"
     printf '{"accion": "%s"}\n' "$1" > "$D/pocketalfred/ordenes/.p$$"
     mv "$D/pocketalfred/ordenes/.p$$" "$D/pocketalfred/ordenes/prueba-$(date +%s%N).json")
}

# Teclado en pantalla, con la distribución de sesion.conf como en la sesión
# real (teclado.sh); su perfil de dconf va en $D/config, y la base del usuario
# solo se lee.
XDG_CONFIG_HOME="$D/config" DCONF_USUARIO="$HOME/.config/dconf/user" \
    sh "$aqui/teclado.sh" --ejecuta > "$D/stevia.log" 2>&1 &
echo $! > "$D/stevia.pid"
# Diálogo de polkit (como org.pocketalfred.Polkit.service). Se registra para la
# sesión de logind de quien lanza la prueba (la de SSH), no para la de Phosh.
if sh "$aqui/conf.sh" --si agente_polkit si && [ -x /usr/libexec/polkit-mate-authentication-agent-1 ]; then
    /usr/libexec/polkit-mate-authentication-agent-1 > "$D/polkit.log" 2>&1 &
    echo $! > "$D/polkit.pid"
fi
arranca_ayudante
arranca_shell

if [ -n "${PA_GUION:-}" ]; then
    # El guion manda órdenes por la cola ($D/orden), igual que desde fuera.
    sh "$PA_GUION" "$D" > "$D/guion.log" 2>&1 &
    guion=$!
fi

fin=$(( $(date +%s) + ${PA_SEGUNDOS:-300} ))
while [ "$(date +%s)" -lt "$fin" ]; do
    # Abrir la FIFO bloquea hasta que alguien escribe; un vigilante la abre
    # al acabar el tiempo (o el guion) para no quedarse aquí para siempre.
    if [ -n "${guion:-}" ] && ! kill -0 "$guion" 2>/dev/null; then break; fi
    ( sleep 5; : > "$D/orden" ) &
    vig=$!
    linea=""
    read -r linea < "$D/orden" || true
    kill "$vig" 2>/dev/null || true
    case "$linea" in
        "") ;;
        shell) kill -0 "$(cat "$D/shell.pid")" 2>/dev/null || arranca_shell ;;
        matar-shell) mata_shell ;;
        bloquear) orden_ayudante bloquear ;;
        matar-capa) pkill -KILL -f "capa.qml -- --modo=bloqueo" || true ;;
        matar-ayudante) kill -KILL "$(cat "$D/ayudante.pid")" 2>/dev/null || true ;;
        ayudante) kill -0 "$(cat "$D/ayudante.pid")" 2>/dev/null || arranca_ayudante ;;
        pin\ *)
            # Solo con el verificador simulado: otro PIN y el ayudante de nuevo.
            if [ -n "${PA_PIN:-}" ]; then
                PA_PIN=${linea#pin }
                kill "$(cat "$D/ayudante.pid")" 2>/dev/null || true
                sleep 1
                arranca_ayudante
            fi ;;
        ejecutar\ *) sh -c "${linea#ejecutar }" >> "$D/ordenes.log" 2>&1 & ;;
        parar) break ;;
        *) echo "orden desconocida: $linea" >> "$D/ordenes.log" ;;
    esac
done

for p in shell ayudante stevia polkit; do
    [ -f "$D/$p.pid" ] && kill "$(cat "$D/$p.pid")" 2>/dev/null || true
done
pkill -P $$ 2>/dev/null || true
wait 2>/dev/null
exit 0
