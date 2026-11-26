#!/bin/sh
# Lanza el shell de pocketAlfred (runtime "qml" de Qt 6) y, con él, el puente
# con el núcleo (nucleo/puente.py, que arranca "hermes acp"). Al cerrarse el
# shell se cierra el puente, y el puente cierra Hermes.
#
#   ./lanzar.sh                 pantalla completa
#   ./lanzar.sh --ventana       ventana de 448x998 (para el ordenador)
#   ./lanzar.sh --fps           además mide fotogramas por segundo
#   ./lanzar.sh --simulado      puente con agente falso (sin Hermes ni cuenta)
#   ./lanzar.sh --sin-puente    no arranca el puente
#   ./lanzar.sh --pedir "Di hola"                 envía ese texto al arrancar
#   ./lanzar.sh --captura x.png --salir-tras 10   captura y sale
#   ./lanzar.sh --desplazar fin                   desplaza Inicio (pruebas)
#   ./lanzar.sh --pantalla dia                    abre en Tu día (o peticion, archivo, apps, ventanas, ajustes)
#   ./lanzar.sh --recorte 18:52:64                zona de la cámara a evitar (o "no"; por
#                                                 defecto la del teléfono, ninguna con --ventana).
#                                                 DISPOSITIVO (Pixel 9 Pro XL): ese valor por
#                                                 defecto es el agujero de la cámara de este teléfono
#   ./lanzar.sh --pantalla apps --buscar calc     cajón con una búsqueda (capturas)
#   ./lanzar.sh --escribir calcu                  texto en el campo, sin enviar (capturas)
#   ./lanzar.sh --transicion dia:0.5              transición a medias (capturas)
#   ./lanzar.sh --deslizar-tarjeta 0:-140         tarjeta a medio deslizar (capturas)
#   ./lanzar.sh --onboarding                      abre la bienvenida aunque ya se hiciera
#   ./lanzar.sh --onboarding-paso 3               bienvenida en ese paso, de 1 a 7 (capturas)
#   ./lanzar.sh --onboarding-guion seguir,terminar   la recorre sin tacto (pruebas)
#   ./lanzar.sh --registrar-contenido             DEPURACIÓN: el puente anota
#                                                 el texto de las peticiones
#
# Desde SSH en el teléfono basta con ./lanzar.sh: busca el socket Wayland de
# la sesión gráfica del usuario (hay que haber iniciado sesión en Phosh).
# Para cerrarlo desde fuera: pkill -f '[m]ain.qml -- --puente=' (el puente
# lo nota en un segundo y sale, cerrando Hermes).
set -eu

aqui=$(cd "$(dirname "$0")" && pwd)
datos="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred"
# El shell vigila estas carpetas desde el principio (FolderListModel no se
# entera de una carpeta que aparece después): tarjetas, línea de tiempo y
# archivo de descartadas. Datos personales: 700.
(umask 077; mkdir -p "$datos/tarjetas" "$datos/dia" "$datos/archivo")

# El shell lee las tarjetas y los eventos del puente con XMLHttpRequest sobre
# file://, y deja las peticiones con PUT.
export QML_XHR_ALLOW_FILE_READ=1
export QML_XHR_ALLOW_FILE_WRITE=1
# Registro siempre a stderr (sin terminal, Qt lo mandaría al journal).
export QT_FORCE_STDERR_LOGGING=1
# Desde SSH no hay entorno gráfico: si la sesión de este usuario tiene un
# socket Wayland (phoc de Phosh), se usa ese. Con QT_QPA_PLATFORM puesto
# (por ejemplo offscreen en el ordenador) no se toca nada.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${QT_QPA_PLATFORM:-}" ]; then
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    s=$(ls "$XDG_RUNTIME_DIR" 2>/dev/null | grep -m1 -E '^wayland-[0-9]+$' || true)
    if [ -n "$s" ]; then export WAYLAND_DISPLAY="$s"; fi
fi
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ] && [ -z "${QT_QPA_PLATFORM:-}" ]; then
    echo "No hay sesión gráfica de este usuario: inicia sesión en la pantalla del teléfono y vuelve a lanzarlo." >&2
    exit 1
fi
# En el teléfono, Wayland; en el ordenador se respeta lo que haya.
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"
fi

# Runtime de Qt 6: "qml" donde exista (Arch: qml6). En Alpine/postmarketOS el
# paquete qt6-qtdeclarative solo trae qmlscene, fuera del PATH; sirve igual
# porque la raíz de main.qml es un Window.
qml=""
for c in qml6 qml /usr/lib/qt6/bin/qml /usr/lib/qt6/bin/qmlscene; do
    if command -v "$c" >/dev/null 2>&1; then qml="$c"; break; fi
done
[ -n "$qml" ] || { echo "No encuentro el runtime qml de Qt 6 (paquete qt6-qtdeclarative)" >&2; exit 1; }

# Opciones con valor como "--opcion=valor": qmlscene no respeta "--" y
# cargaría el valor suelto como si fuera el fichero QML. Las del puente se
# quedan aquí.
simulado=""; con_puente=1; contenido=""; tarjetas=""
n=$#
while [ "$n" -gt 0 ]; do
    a=$1; shift; n=$((n - 1))
    case "$a" in
        --simulado) simulado=1 ;;
        --sin-puente) con_puente="" ;;
        --registrar-contenido) contenido=1 ;;
        --captura|--salir-tras|--tarjetas|--pedir|--puente|--desplazar|--pantalla|--transicion|--deslizar-tarjeta|--buscar|--escribir|--onboarding-paso|--onboarding-guion|--recorte|--ajustes-bajar)
            [ "$n" -gt 0 ] || { echo "Falta el valor de $a" >&2; exit 1; }
            [ "$a" = --tarjetas ] && tarjetas=$1
            set -- "$@" "$a=$1"; shift; n=$((n - 1)) ;;
        --tarjetas=*) tarjetas=${a#--tarjetas=}; set -- "$@" "$a" ;;
        *) set -- "$@" "$a" ;;
    esac
done

if [ -n "$tarjetas" ]; then
    m=$(dirname "$tarjetas")
    (umask 077; mkdir -p "$tarjetas" "$m/dia" "$m/archivo")
fi

# Cola del puente: en el runtime dir del usuario (tmpfs, 700, se vacía al
# salir). Nunca en /tmp, que pueden leer otros.
run="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -d "$run" ]; then cola="$run/pocketalfred"
else cola="${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/puente"; fi
(umask 077; mkdir -p "$cola/peticiones" "$cola/eventos" "$cola/acciones")

# El puente: junto al repo (../nucleo) o instalado (~/.local/lib/pocketalfred).
puente=""
for c in "${POCKETALFRED_PUENTE:-}" "$aqui/../nucleo/puente.py" "$HOME/.local/lib/pocketalfred/nucleo/puente.py"; do
    if [ -n "$c" ] && [ -f "$c" ]; then puente=$c; break; fi
done

"$qml" "$aqui/main.qml" -- --puente="$cola" "$@" &
pid_qml=$!
pid_puente=""
if [ -n "$con_puente" ]; then
    if [ -z "$puente" ]; then
        echo "No encuentro nucleo/puente.py: el shell funcionará sin núcleo." >&2
    else
        set -- --dir "$cola" --vigilar-pid "$pid_qml"
        [ -n "$simulado" ] && set -- "$@" --simulado
        [ -n "$tarjetas" ] && set -- "$@" --tarjetas "$tarjetas"
        [ -n "$contenido" ] && set -- "$@" --registrar-contenido
        python3 -I "$puente" "$@" &
        pid_puente=$!
    fi
fi

termina() { kill "$pid_qml" 2>/dev/null || true; }
trap termina INT TERM HUP
estado=0
wait "$pid_qml" || estado=$?
# wait vuelve antes de tiempo si llega una señal: se espera de nuevo.
while kill -0 "$pid_qml" 2>/dev/null; do wait "$pid_qml" || estado=$?; done
if [ -n "$pid_puente" ]; then
    kill "$pid_puente" 2>/dev/null || true
    wait "$pid_puente" 2>/dev/null || true
fi
exit "$estado"
