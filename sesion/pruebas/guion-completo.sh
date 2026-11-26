#!/bin/sh
# Guion de prueba de la sesión pocketAlfred sin nadie delante. Lo ejecuta
# pruebas/dentro.sh dentro del phoc de probar-sesion.sh:
#
#   sesion/probar-sesion.sh --guion sesion/pruebas/guion-completo.sh \
#       --apagar-tras 20 --salida ~/pa-prueba
#
# Comprueba, con capturas en <salida>/ y un resumen en guion.log:
#   01-02  escudo de phoc al arrancar y bajado cuando el shell está listo
#   03     estado real pintado (y sistema.json junto a upower y nmcli, sin
#          nombres de redes)
#   04-05  una notificación convertida en tarjeta "aviso" y cerrada al caducar
#          (NotificationClosed en el bus), y una acción por el buzón del shell
#   06-07  teclado en pantalla con el campo enfocado y texto escrito tocando
#          sus teclas
#   08-10  una app clásica encima, el escudo tapándola al morir el shell, el
#          shell de vuelta y la app cerrada
#   11-16  apps (docs/APPS.md): cajón con las apps instaladas, búsqueda con el
#          teclado, una app abierta desde el resultado, la franja del borde
#          inferior encima de ella, vuelta a Alfred con un deslizamiento corto,
#          carrusel de ventanas con uno largo y la app cerrada desde él
#   reposo CPU y cambios de contexto del shell, el ayudante y el puente en
#          60 s, y la pantalla apagada por inactividad (si --apagar-tras)
#   señales las de senales.jsonl de la prueba (solo tipo, acción, quién e id)
#   b0-b12 con --bloqueo PIN: bloqueo, polkit, diálogo de red y teclado en
#          español (pruebas/guion-bloqueo.sh). Con el bloqueo, usa
#          --apagar-tras 40 (o más): con 20, la espera de los avisos ya
#          bloquea la pantalla y los toques de después van al PIN. Con 40, el
#          reposo de 60 s la bloquea (b0) y guion-bloqueo.sh la desbloquea.
#
# DISPOSITIVO (Pixel 9 Pro XL): todos los toques van en coordenadas físicas de esta pantalla; en otro
# teléfono hay que medirlas de nuevo.
# Las coordenadas son las del Pixel 9 Pro XL (1344x2992, escala 3) con el
# diseño actual de Inicio y stevia en español (teclado = es, el de la prueba):
# si cambia el pie (campo, sugerencias) o la distribución, cámbialas.
set -u
D=$1
cd "$D" || exit 1
P=$(cd "$(dirname "$0")" && pwd)
C="$D/capturas"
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
teclado_visible() {
    # stevia pinta teclas grises en el tercio de abajo; Inicio y el cajón son
    # casi negros ahí (brillo medio < 40 frente a ~90). Sin teclado no se
    # teclea: los toques caerían en la lista de apps y abrirían cualquiera.
    # (grim -g va en coordenadas lógicas: escala 3)
    grim -t ppm -g "0,797 448x200" - 2>/dev/null | python3 -I -c '
import sys
d = sys.stdin.buffer.read()
partes = d.split(b"\n", 3)
px = partes[3]
sys.exit(0 if px and sum(px[::7]) / len(px[::7]) > 40 else 1)'
}
enfoca() {   # enfoca X Y FX FY: toca el campo (X,Y); si no sale el teclado, toca un
             # sitio neutro (FX,FY: sin botones ni filas) y otra vez el campo
    toca "$1" "$2"; sleep 1.5
    teclado_visible && return 0
    # Antes, un toque en el borde del óvalo (fuera de la línea del texto) no
    # enfocaba nada y parecía que el teclado no salía; ahora todo el óvalo
    # enfoca (Entrada.qml, Cajon.qml). Se deja el reintento por si acaso.
    toca "$3" "$4"; sleep 0.8
    toca "$1" "$2"; sleep 1.5
    teclado_visible
}
mide() {   # pid ticks cambios
    for p in "$@"; do
        set -- $(cut -d' ' -f14,15 "/proc/$p/stat")
        # Todos los hilos (un hilo que sondea no se ve en el principal).
        c=$(cat "/proc/$p"/task/*/status | awk '/^(non)?voluntary_ctxt/ {s += $2} END {print s}')
        echo "$p $(($1 + $2)) $c"
    done
}

echo "== escudo"
sleep 0.3
captura 01-escudo-al-arrancar
espera_log ayudante.log "escudo: bajado" 30
sleep 2
captura 02-shell-listo

echo "== estado real (sistema.json frente a upower y nmcli; sin nombres de redes)"
cat "$XDG_RUNTIME_DIR/pocketalfred/sistema.json"
upower -i /org/freedesktop/UPower/devices/DisplayDevice | grep -E "percentage|state"
nmcli -t -f TYPE,STATE connection show --active | grep -v loopback
# --rescan no: un escaneo lo pide polkit, y con el agente de polkit de la prueba
# saldría su diálogo encima de todo (y se comería los toques de después).
nmcli -t -f IN-USE,SIGNAL dev wifi list --rescan no 2>/dev/null | grep '^\*'
nmcli -t -f CONNECTIVITY general
captura 03-estado-real

echo "== avisos"
dbus-monitor --session "type=signal,interface=org.freedesktop.Notifications" > "$D/monitor.log" 2>&1 &
mon=$!
sleep 0.5
notify-send -a Prueba -t 15000 "Aviso de prueba" "Viene de notify-send en el bus privado de la prueba; caduca en 15 s."
gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify "Recados" 0 "" "Recoger el paquete" \
    "Una entrega espera en la portería." '["abrir", "Ver detalle"]' '{"urgency": <byte 2>}' 600000
sleep 1.5
ls "$XDG_DATA_HOME/pocketalfred/tarjetas/"
toca 672 1900 672 700 600       # desplaza Inicio hasta los avisos
sleep 1
captura 04-avisos
espera_log ayudante.log "aviso 1: cerrado (caducado)" 25
grep -A2 "member=NotificationClosed" "$D/monitor.log"
# Acción sin confirmar (como un toque suelto): el ayudante no la invoca.
printf '{"id": 2, "accion": "abrir"}' > "$XDG_RUNTIME_DIR/pocketalfred/avisos/2-prueba.json"
espera_log ayudante.log "aviso 2: acción sin confirmar" 5
# Acción confirmada: la misma respuesta que deja el shell tras «Aplicar».
printf '{"id": 2, "accion": "abrir", "confirmada": true}' > "$XDG_RUNTIME_DIR/pocketalfred/avisos/2-prueba-b.json"
espera_log ayudante.log "aviso 2: acción confirmada" 5
sleep 0.5
grep -A2 "member=ActionInvoked" "$D/monitor.log"
kill "$mon"
ls "$XDG_DATA_HOME/pocketalfred/tarjetas/"
toca 672 700 672 1900 400       # vuelve arriba
sleep 1
captura 05-avisos-cerrados

echo "== teclado"
enfoca 672 2310 672 1000        # campo "Pide lo que quieras" (su centro); neutro: rótulo "Aparece por contexto"
ok_teclado=$?
captura 06-teclado
if [ "$ok_teclado" = 0 ]; then
    echo "sí: teclado en pantalla"
    toca 1139 2411; toca 1005 2561; toca 671 2860   # o, k, espacio en stevia (es)
else
    echo "NO: el teclado no ha salido; no tecleo"
fi
sleep 0.5
captura 07-teclado-texto
python3 -I "$P/ventanas.py"

echo "== app clásica"
orden "ejecutar gio launch /usr/share/applications/org.gnome.Calculator.desktop"
sleep 6
python3 -I "$P/ventanas.py"
captura 08-app-encima
orden matar-shell
espera_log ayudante.log "escudo: subido" 5
sleep 1
captura 09-escudo-tapa-la-app
orden shell
sleep 1
espera_log ayudante.log "escudo: bajado (shell listo)" 30
sleep 3
python3 -I "$P/ventanas.py" cerrar org.gnome.Calculator
sleep 1
python3 -I "$P/ventanas.py"
captura 10-app-cerrada

echo "== apps"
toca 8 1500 900 1500 300        # borde izquierdo de Inicio: cajón
sleep 1.5
captura 11-cajon
python3 -I -c "import json; d = json.load(open('$XDG_RUNTIME_DIR/pocketalfred/apps.json')); print(len(d['apps']), 'apps en el catálogo')"
if enfoca 672 330 300 150; then # buscador del cajón; neutro: rótulo "Apps"
    toca 534 2710; toca 66 2561; toca 1139 2561    # c, a, l (es)
    sleep 1
    captura 12-busqueda
    toca 672 636                # primer resultado (Calculadora)
else
    echo "NO: el teclado no ha salido en el cajón; no tecleo ni abro nada"
    captura 12-busqueda
    orden "ejecutar gio launch /usr/share/applications/org.gnome.Calculator.desktop"
fi
espera_log ayudante.log "orden lanzar_app: lanzada" 10
sleep 4
python3 -I "$P/ventanas.py"
captura 13-app-y-franja
toca 672 2970 672 2700 250 --mantener 0.5   # franja: deslizamiento corto
espera_log ayudante.log "vuelta a Alfred" 5
sleep 1.5
captura 14-vuelta-a-alfred
python3 -I "$P/ventanas.py" activar org.gnome.Calculator
sleep 1.5
toca 672 2970 672 1500 500 --mantener 0.5   # franja: deslizamiento largo
espera_log ayudante.log "shell y vista de ventanas" 5
sleep 1.5
captura 15-carrusel
toca 672 1500 672 600 400       # tarjeta hacia arriba: cerrar
espera_log ayudante.log "orden cerrar_ventana" 5
sleep 2
python3 -I "$P/ventanas.py"
captura 16-cerrada-desde-carrusel
toca 198 144                    # "‹ Inicio"
sleep 1

echo "== reposo (60 s sin tocar nada)"
sleep 8                         # el orbe deja de animar a los 6 s
A=$(cat "$D/ayudante.pid")
Q=$(pgrep -f "main.qml -- --puente=$XDG_RUNTIME_DIR/pocketalfred")
B=$(pgrep -f "puente.py --dir $XDG_RUNTIME_DIR/pocketalfred")
F=$(pgrep -x phoc | while read -r p; do grep -q "$D" "/proc/$p/cmdline" && echo "$p"; done)
mide "$A" "$Q" "$B" "$F" > "$D/antes"
sleep 60
mide "$A" "$Q" "$B" "$F" > "$D/despues"
echo "proceso, CPU en 60 s (centésimas de s), cambios de contexto, RSS"
paste "$D/antes" "$D/despues" | while read -r p t1 c1 _ t2 c2; do
    n=$(tr '\0' ' ' < "/proc/$p/cmdline" | cut -c1-50)
    r=$(awk '/VmRSS/ {print $2 " kB"}' "/proc/$p/status")
    echo "  $n: $((t2 - t1)) cs, $((c2 - c1)) cambios, $r"
done
if grep -q "pantalla: apagada" ayudante.log; then
    echo "sí: pantalla apagada por inactividad"
    grep -q "bloqueo: bloqueada (inactividad)" ayudante.log && echo "sí: y bloqueada"
    toca 300 400                # sobre la hora: no pulsa nada
    espera_log ayudante.log "pantalla: encendida" 5
fi
echo "== señales (senales.jsonl de la prueba: tipo, acción, quién, id)"
python3 -I - "${XDG_DATA_HOME:-}/pocketalfred/senales.jsonl" <<'FIN'
import json, sys
try:
    lineas = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError as e:
    sys.exit(f"sin senales.jsonl ({e.__class__.__name__})")
for l in lineas[-30:]:
    d = json.loads(l)
    print(" ", {k: d.get(k) for k in ("tipo", "accion", "por", "id", "tocada", "iniciativa") if k in d})
FIN

if [ -n "${PA_PIN:-}" ]; then
    echo "== bloqueo (guion-bloqueo.sh)"
    toca 198 144                # por si quedó abierta otra vista
    PA_SIN_PARAR=1 sh "$P/guion-bloqueo.sh" "$D"
fi
echo "== fin"
orden parar
