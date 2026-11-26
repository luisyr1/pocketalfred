#!/bin/sh
# Prueba del bloqueo de pantalla, de los diálogos de contraseña del sistema y
# del teclado en español, sin nadie delante y SIN contraseñas reales:
#
#   sesion/probar-sesion.sh --bloqueo 2468 --guion sesion/pruebas/guion-bloqueo.sh \
#       --salida ~/pa-prueba
#
# --bloqueo activa el VERIFICADOR SIMULADO del ayudante (acepta ese PIN y nada
# más; PAM no interviene). Lo llama también guion-completo.sh si hay PA_PIN.
# Capturas en <salida>/, resumen en guion.log:
#   b1     una app (Calculadora) abierta antes de bloquear
#   b2     bloqueo pintado (reposo: hora, fecha, cuántas tarjetas)
#   b3     un toque donde está la app: lo recibe el bloqueo (pasa a pedir el PIN)
#   b4     tres PIN incorrectos: no desbloquea y pide esperar
#   b5-b6  la pantalla de bloqueo muere (SIGKILL): escudo arriba, sin desbloquear;
#          el ayudante la vuelve a pintar
#   b7-b8  el ayudante muere: escudo de phoc; al volver arranca bloqueado
#   b9     PIN correcto: desbloquea, y la app no recibió nada
#   b10    diálogo de polkit (pkexec true; se cancela, no se escribe nada)
#   b11    diálogo de contraseña de red (agente de prueba en el bus privado; se cancela)
#   b12    teclado en pantalla en español
#
# DISPOSITIVO (Pixel 9 Pro XL): todos los toques van en coordenadas físicas de esta pantalla; en otro
# teléfono hay que medirlas de nuevo.
# Coordenadas del Pixel 9 Pro XL (1344x2992, escala 3) con PantallaBloqueo.qml
# actual: teclado de 3x4 teclas de 96x64 (espacio 14) centrado, encima del
# botón Desbloquear.
set -u
D=$1
cd "$D" || exit 1
P=$(cd "$(dirname "$0")" && pwd)
C="$D/capturas"
PIN=${PA_PIN:-}
[ -n "$PIN" ] || { echo "NO: sin PA_PIN (usa probar-sesion.sh --bloqueo PIN)"; exit 1; }
orden() { echo "$*" > "$D/orden"; }
toca() { python3 -I "$P/tocar.py" "$@" >/dev/null; }
captura() { grim "$C/$1.png" && echo "captura $1"; }
# Lo que el ayudante ha anotado desde que empezó esta parte de la prueba
# (guion-completo.sh la llama al final, con el registro ya largo).
desde=0
nuevo() { tail -n +$((desde + 1)) "$1" 2>/dev/null; }
espera_log() {   # espera_log <fichero> <texto> <segundos>
    i=0
    while ! nuevo "$1" | grep -q "$2"; do
        i=$((i + 1)); [ "$i" -gt $(( $3 * 5 )) ] && { echo "NO: '$2' en ${1##*/}"; return 1; }
        sleep 0.2
    done
    echo "sí: '$2' en ${1##*/}"
}
cuenta() { nuevo ayudante.log | grep -c "$1"; }
abierta() {   # sí/NO según no haya ningún desbloqueo nuevo desde $1
    [ "$(cuenta "bloqueo: desbloqueada")" = "$1" ] && echo "sí: $2" || echo "NO: $2"
}

# Teclas del PIN (píxeles físicos).
tecla() {
    case "$1" in
        1) toca 342 1863 ;; 2) toca 672 1863 ;; 3) toca 1002 1863 ;;
        4) toca 342 2097 ;; 5) toca 672 2097 ;; 6) toca 1002 2097 ;;
        7) toca 342 2331 ;; 8) toca 672 2331 ;; 9) toca 1002 2331 ;;
        0) toca 672 2565 ;; borrar) toca 1002 2565 ;; desbloquear) toca 672 2808 ;;
    esac
    sleep 0.15
}
teclea() {   # teclea <dígitos>
    n=$1
    while [ -n "$n" ]; do
        d=${n%"${n#?}"}; n=${n#?}
        tecla "$d"
    done
    tecla desbloquear
}

if ! grep -q "escudo: bajado" ayudante.log 2>/dev/null; then
    espera_log ayudante.log "escudo: bajado" 30
    sleep 2
fi
grep -q "bloqueo: activado (VERIFICADOR SIMULADO DE PRUEBA)" ayudante.log \
    && echo "sí: bloqueo activado con el verificador simulado" \
    || { echo "NO: el bloqueo no está activado"; grep "bloqueo" ayudante.log; exit 1; }

# Con --apagar-tras, la inactividad ya puede haber bloqueado (es lo que debe
# pasar): se comprueba y se desbloquea antes de empezar.
if [ -e "$XDG_RUNTIME_DIR/pocketalfred/bloqueada" ]; then
    echo "== bloqueo: ya estaba bloqueada"
    grep "bloqueo: bloqueada" ayudante.log | tail -n 1
    grep -q "pantalla: apagada" ayudante.log && echo "sí: se apagó la pantalla"
    toca 300 400; sleep 1.5      # enciende la pantalla si estaba apagada
    captura b0-bloqueada-por-inactividad
    desde=$(wc -l < ayudante.log)
    toca 672 1500; sleep 0.8
    teclea "$PIN"
    espera_log ayudante.log "bloqueo: desbloqueada" 5
    sleep 1
fi
desde=$(wc -l < ayudante.log)

echo "== bloqueo: una app debajo"
orden "ejecutar gio launch /usr/share/applications/org.gnome.Calculator.desktop"
sleep 6
python3 -I "$P/ventanas.py"
captura b1-app-antes-de-bloquear

echo "== bloqueo: bloquear"
orden bloquear
espera_log ayudante.log "bloqueo: pantalla de bloqueo pintada" 15
sleep 1.5
captura b2-bloqueo
python3 -I -c "
import json; d = json.load(open('$XDG_RUNTIME_DIR/pocketalfred/bloqueo.json'))
print('bloqueo.json:', sorted(d), 'tarjetas =', d['tarjetas'])"

echo "== bloqueo: un toque donde está la app"
toca 336 2350                   # zona de las teclas de la Calculadora
sleep 1
captura b3-toque-lo-recibe-el-bloqueo

echo "== bloqueo: PIN incorrecto tres veces"
for i in 1 2 3; do
    teclea 1111
    espera_log ayudante.log "intento fallido $i" 5
done
abierta 0 "sigue bloqueada tras 3 PIN incorrectos"
grep "intento fallido 3" ayudante.log
sleep 0.8                       # que la pantalla relea bloqueo.json
captura b4-espera
teclea "$PIN"                   # dentro de la espera de 5 s: ni el correcto se acepta
sleep 1
abierta 0 "durante la espera no se acepta ni el PIN correcto"

echo "== bloqueo: muere la pantalla de bloqueo"
orden matar-capa
espera_log ayudante.log "la pantalla de bloqueo ha muerto" 5
sleep 0.3
captura b5-capa-muerta-escudo
abierta 0 "sigue bloqueada sin la capa"
espera_log ayudante.log "capa bloqueo: en marcha" 5
i=0; while [ "$(cuenta "pantalla de bloqueo pintada")" -lt 2 ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
echo "pintada $(cuenta "pantalla de bloqueo pintada") veces"
sleep 1
captura b6-capa-de-nuevo

echo "== bloqueo: muere el ayudante"
orden matar-ayudante
sleep 1.5
captura b7-ayudante-muerto-escudo
pgrep -f "capa.qml -- --modo=bloqueo" >/dev/null && echo "NO: la capa sigue viva sin ayudante" \
    || echo "sí: la capa muere con el ayudante (PDEATHSIG)"
orden ayudante
espera_log ayudante.log "seguía bloqueada (el ayudante se ha reiniciado)" 10
i=0; while [ "$(cuenta "pantalla de bloqueo pintada")" -lt 3 ] && [ $i -lt 75 ]; do sleep 0.2; i=$((i + 1)); done
sleep 1.5
captura b8-ayudante-vuelve-bloqueado
abierta 0 "sigue bloqueada tras morir y volver el ayudante"

echo "== bloqueo: PIN correcto"
sleep 6                         # que pase la espera del tercer fallo (5 s)
toca 672 1500                   # reposo -> PIN
sleep 0.8
teclea "$PIN"
espera_log ayudante.log "bloqueo: desbloqueada" 5
sleep 1.5
captura b9-desbloqueada
python3 -I "$P/ventanas.py"
[ -e "$XDG_RUNTIME_DIR/pocketalfred/bloqueada" ] && echo "NO: queda la marca bloqueada" \
    || echo "sí: sin marca de bloqueo"
python3 -I "$P/ventanas.py" cerrar org.gnome.Calculator
sleep 1

echo "== polkit: pkexec true (se cancela; no se escribe contraseña)"
pkexec true > "$D/pkexec.log" 2>&1 &
pk=$!
sleep 4
captura b10-polkit
python3 -I "$P/ventanas.py" | grep -q "polkit-mate-authentication-agent-1" \
    && echo "sí: diálogo de polkit en pantalla" || echo "NO: no hay diálogo de polkit"
kill "$pk" 2>/dev/null
wait "$pk" 2>/dev/null; echo "pkexec salió con $? (cancelado)"
sleep 1.5
pgrep -f polkit-mate-authentication-agent-1 >/dev/null && echo "agente de polkit vivo"

echo "== red: diálogo del agente de secretos (de prueba; se cancela)"
gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/NetworkManager/SecretAgent \
    --method org.freedesktop.NetworkManager.SecretAgent.GetSecrets \
    "{'connection': {'id': <'Red de prueba'>}, '802-11-wireless': {'ssid': <[byte 0x52, 0x65, 0x64, 0x20, 0x64, 0x65, 0x20, 0x70, 0x72, 0x75, 0x65, 0x62, 0x61]>}, '802-11-wireless-security': {'key-mgmt': <'wpa-psk'>}}" \
    /org/freedesktop/NetworkManager/Settings/9999 802-11-wireless-security "[]" 1 > "$D/agente-red.log" 2>&1 &
gd=$!
espera_log ayudante.log "red: pido una contraseña" 5
sleep 2
captura b11-dialogo-red
gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/NetworkManager/SecretAgent \
    --method org.freedesktop.NetworkManager.SecretAgent.CancelGetSecrets \
    /org/freedesktop/NetworkManager/Settings/9999 802-11-wireless-security >/dev/null 2>&1
wait "$gd" 2>/dev/null
echo "GetSecrets: $(tr '\n' ' ' < "$D/agente-red.log" | cut -c1-160)"

echo "== teclado en español"
toca 672 2360; sleep 1          # campo "Pide lo que quieras"
toca 672 1000; sleep 0.8         # fuera (rótulo) y otra vez: el primer foco a veces no saca a stevia
toca 672 2360; sleep 1.5
captura b12-teclado-es
echo "== fin del bloqueo"
[ -n "${PA_SIN_PARAR:-}" ] || orden parar
