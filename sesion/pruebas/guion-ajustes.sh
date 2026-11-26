#!/bin/sh
# Prueba de Ajustes (docs/AJUSTES.md) y del PIN que se envía solo, sin nadie
# delante y SIN contraseñas reales:
#
#   sesion/probar-sesion.sh --verificador 2468 --guion sesion/pruebas/guion-ajustes.sh \
#       --salida ~/pa-prueba
#
# --verificador: el VERIFICADOR SIMULADO del ayudante (acepta ese PIN y nada más;
# PAM no interviene), con el bloqueo desactivado: se activa desde Ajustes. El
# brillo no se toca (la sesión de prueba no tiene pantalla propia: logind
# cambiaría la de verdad; ver --brillo-de-prueba del ayudante).
# Capturas en <salida>/, resumen en guion.log:
#   a1     Ajustes, abierto tocando la línea de estado de Inicio
#   a2-a3  activar el bloqueo: pide la clave (puntos que crecen); una clave mala
#   a4     activado: "Bloquear ahora"; sesion.conf y pin.json (solo la forma)
#   a5     bloqueada, PIN de 4: cuatro círculos y sin botón
#   a6     un PIN automático mal: se borra y se puede seguir a mano (con botón)
#   a7     cambio de PIN (6 dígitos): el automático con 4 falla, a mano desbloquea
#   a8     bloqueada otra vez: seis círculos
#   a9     el shell muere y vuelve con la pantalla bloqueada: sigue bloqueada
#   a10    apagar tras 5 min, un toque no enciende, sin desbloqueo automático
#   a11    quitar el bloqueo (pide la clave)
#
# DISPOSITIVO (Pixel 9 Pro XL): todos los toques van en coordenadas físicas de esta pantalla; en otro
# teléfono hay que medirlas de nuevo.
# Coordenadas del Pixel 9 Pro XL (1344x2992, escala 3) con Ajustes.qml y
# PantallaBloqueo.qml actuales (las teclas, como en guion-bloqueo.sh).
set -u
D=$1
cd "$D" || exit 1
P=$(cd "$(dirname "$0")" && pwd)
C="$D/capturas"
PIN=${PA_PIN:-}
[ -n "$PIN" ] || { echo "NO: sin PA_PIN (usa probar-sesion.sh --verificador PIN)"; exit 1; }
PIN6=${PIN}13
orden() { echo "$*" > "$D/orden"; }
toca() { python3 -I "$P/tocar.py" "$@" >/dev/null; }
captura() { grim "$C/$1.png" && echo "captura $1"; }
espera_log() {   # espera_log <fichero> <texto> <segundos>
    i=0
    while ! grep -q "$2" "$1" 2>/dev/null; do
        i=$((i + 1)); [ "$i" -gt $(( $3 * 5 )) ] && { echo "NO: '$2' en ${1##*/}"; return 1; }
        sleep 0.2
    done
    echo "sí: '$2' en ${1##*/}"
}
cuenta() { grep -c "$1" ayudante.log; }
espera_cuenta() {   # espera_cuenta <texto> <n> <segundos>
    i=0
    while [ "$(cuenta "$1")" -lt "$2" ]; do
        i=$((i + 1)); [ "$i" -gt $(( $3 * 5 )) ] && { echo "NO: '$1' x$2"; return 1; }
        sleep 0.2
    done
    echo "sí: '$1' x$2"
}
conf() { grep -E "^[[:space:]]*$1[[:space:]]*=" "$POCKETALFRED_CONF" | tail -n 1 | tr -s ' '; }
forma() { cat "$XDG_STATE_HOME/pocketalfred/pin.json" 2>/dev/null || echo "(sin pin.json)"; }
tecla() {
    case "$1" in
        1) toca 342 1863 ;; 2) toca 672 1863 ;; 3) toca 1002 1863 ;;
        4) toca 342 2097 ;; 5) toca 672 2097 ;; 6) toca 1002 2097 ;;
        7) toca 342 2331 ;; 8) toca 672 2331 ;; 9) toca 1002 2331 ;;
        0) toca 672 2565 ;; borrar) toca 1002 2565 ;; boton) toca 672 2808 ;;
    esac
    sleep 0.15
}
digitos() { n=$1; while [ -n "$n" ]; do tecla "${n%"${n#?}"}"; n=${n#?}; done; }

# Ajustes (sin aviso de pendientes arriba): interruptores a la derecha.
INT_BLOQUEO="1152 810"; CHIP_5MIN="663 1200"; INT_TOQUE="1152 1515"; INT_PINAUTO="1152 1749"
BLOQUEAR_AHORA="342 1962"; LINEA_ESTADO="672 222"

espera_log ayudante.log "escudo: bajado" 30
sleep 3

echo "== a1: Ajustes desde la línea de estado"
toca $LINEA_ESTADO; sleep 1.5
captura a1-ajustes
grep -q "ajustes: ajustes" shell.log 2>/dev/null && echo "sí: el shell pidió ajustes.json" || true

echo "== a2-a3: activar el bloqueo (pide la clave)"
toca $INT_BLOQUEO
espera_log ayudante.log "ajustes: pido la clave para activar" 5
espera_log ayudante.log "capa confirmar: en marcha" 5
sleep 2
digitos 13; sleep 0.4
captura a2-confirmar-sin-forma
tecla borrar; tecla borrar
digitos 1111; tecla boton
espera_log ayudante.log "clave incorrecta al confirmar" 5
sleep 0.8
captura a3-confirmar-mal
echo "bloqueo en sesion.conf: $(conf bloqueo)"
digitos "$PIN"; tecla boton
espera_log ayudante.log "bloqueo: activado desde Ajustes" 5
sleep 1.5
captura a4-activado
echo "bloqueo en sesion.conf: $(conf bloqueo)"
echo "forma: $(forma)"

echo "== a5-a6: bloqueada con PIN de 4 (se envía solo)"
toca $BLOQUEAR_AHORA
espera_log ayudante.log "bloqueo: pantalla de bloqueo pintada" 10
sleep 1; toca 672 1500; sleep 1
captura a5-cuatro-circulos
digitos 1357                     # al cuarto se envía solo
espera_cuenta "intento fallido" 1 5
sleep 0.8
captura a6-automatico-mal-sigue-a-mano
digitos "$PIN"; tecla boton      # a mano (tras el fallo hay botón)
espera_cuenta "bloqueo: desbloqueada" 1 5
sleep 1

echo "== a7: cambio de PIN a 6 dígitos"
orden "pin $PIN6"
espera_cuenta "bloqueo: activado (VERIFICADOR" 2 15
sleep 2
orden bloquear
espera_cuenta "bloqueo: pantalla de bloqueo pintada" 2 10
sleep 1; toca 672 1500; sleep 1
digitos "$(echo "$PIN6" | cut -c1-4)"      # el automático con 4: falla
espera_cuenta "intento fallido" 2 8
sleep 0.8
digitos "$PIN6"; tecla boton
espera_cuenta "bloqueo: desbloqueada" 2 8
sleep 1
captura a7-desbloqueada-con-6
echo "forma: $(forma)"

echo "== a8-a9: seis círculos; el shell muere bloqueado"
orden bloquear
espera_cuenta "bloqueo: pantalla de bloqueo pintada" 3 10
sleep 1; toca 672 1500; sleep 1
captura a8-seis-circulos
orden matar-shell; sleep 2; orden shell
sleep 8
[ -e "$XDG_RUNTIME_DIR/pocketalfred/bloqueada" ] && echo "sí: sigue bloqueada tras reiniciar el shell" \
    || echo "NO: se desbloqueó al reiniciar el shell"
captura a9-shell-reiniciado-sigue-bloqueada
toca 672 1500; sleep 1
digitos "$PIN6"                 # sale solo al sexto
espera_cuenta "bloqueo: desbloqueada" 3 8
sleep 1.5

echo "== a10: ajustes en caliente"
toca $LINEA_ESTADO; sleep 1.5
toca $CHIP_5MIN; sleep 1
toca $INT_TOQUE; sleep 1
toca $INT_PINAUTO; sleep 1.5
captura a10-ajustes-cambiados
for k in apagar_tras toque_enciende pin_auto; do echo "$k: $(conf $k)"; done
echo "forma: $(forma)"

echo "== a11: quitar el bloqueo"
toca $INT_PINAUTO; sleep 1     # de vuelta: sin forma, puntos que crecen
toca $INT_BLOQUEO
espera_cuenta "capa confirmar: en marcha" 2 5
sleep 1.5
captura a11-quitar
digitos "$PIN6"; tecla boton
espera_log ayudante.log "bloqueo: desactivado desde Ajustes" 5
sleep 1
echo "bloqueo en sesion.conf: $(conf bloqueo)"
echo "forma: $(forma)"

echo "== registros: ni la clave ni su longitud"
for f in ayudante.log shell.log; do
    if grep -qE "$PIN|longitud|dígitos" "$f" 2>/dev/null; then echo "NO: $f lo menciona"; else echo "sí: $f limpio"; fi
done
echo "== fin de Ajustes"
[ -n "${PA_SIN_PARAR:-}" ] || orden parar
