#!/bin/sh
# La bienvenida (docs/ONBOARDING.md) de punta a punta, con toques simulados y el
# teclado en pantalla en el paso del nombre, sin nadie delante:
#
#   sesion/probar-sesion.sh --bienvenida --guion sesion/pruebas/guion-bienvenida.sh \
#       --salida ~/pa-prueba -- --simulado --fps
#
# --bienvenida: la prueba arranca sin la marca, así que la bienvenida sale sola
# (como la primera vez). Con --simulado los cerebros son datos de prueba (tocar
# uno no cambia nada de Hermes) y la petición final la contesta el agente
# simulado: no gasta cuota. --fps: el shell anota los fotogramas en shell.log.
#
# Capturas en <salida>/ y resumen en guion.log:
#   w1     paso 1 (bienvenida)
#   w2-w3  paso 2: el teclado sale solo al llegar; «Ana» tecleado con stevia
#   w4     paso 3: otro cerebro elegido (simulado) y uno sin sesión desplegado
#   w5     paso 4: «Pregunto casi todo»; después se avanza deslizando
#   w6-w8  pasos 5 a 7
#   w9     la petición propuesta enviada (pantalla Petición)
#   w10    Inicio: un toque en el BORDE del óvalo del campo saca el teclado
#   y comprueba persona.json, onboarding.json (600), preferencias.md con el
#   nombre, la petición en el registro, y que stevia ha hablado solo con su
#   feedbackd mudo (sin sonido).
#
# DISPOSITIVO (Pixel 9 Pro XL): todos los toques van en coordenadas físicas de esta pantalla; en otro
# teléfono hay que medirlas de nuevo.
# Coordenadas del Pixel 9 Pro XL (1344x2992, escala 3) con Bienvenida.qml y
# stevia en español (teclado = es).
set -u
D=$1
cd "$D" || exit 1
P=$(cd "$(dirname "$0")" && pwd)
C="$D/capturas"
toca() { python3 -I "$P/tocar.py" "$@" >/dev/null; }
captura() { grim "$C/$1.png" && echo "captura $1"; }
desliza() { toca 1100 1700 200 1700 300; }   # hacia la izquierda: siguiente paso
teclado_visible() {   # como en guion-completo.sh (grim -g en coordenadas lógicas)
    grim -t ppm -g "0,797 448x200" - 2>/dev/null | python3 -I -c '
import sys
d = sys.stdin.buffer.read()
px = d.split(b"\n", 3)[3]
sys.exit(0 if px and sum(px[::7]) / len(px[::7]) > 40 else 1)'
}
si() { if "$@"; then echo "sí: $*"; else echo "NO: $*"; fi; }
datos="${XDG_DATA_HOME:?}/pocketalfred"

sleep 6
echo "== paso 1"
captura w1-bienvenida
toca 1020 2816; sleep 2.5                 # Seguir

echo "== paso 2: nombre con el teclado en pantalla"
if teclado_visible; then
    echo "sí: el teclado sale solo en el paso del nombre"
    captura w2-nombre
    toca 96 2710; toca 66 2562; toca 938 2712; toca 66 2562   # mayúsculas, a, n, a
    sleep 1
else
    echo "NO: el teclado no ha salido; no tecleo"
    captura w2-nombre
fi
captura w3-nombre-escrito
toca 1020 2160; sleep 2.5                 # Seguir (con el teclado abierto, más arriba)
teclado_visible && echo "NO: el teclado sigue abierto en el paso 3" || echo "sí: el teclado se esconde al salir del nombre"

echo "== paso 3: cerebro"
toca 670 1246; sleep 2                    # el segundo cerebro (simulado: no ejecuta nada)
toca 670 1486; sleep 1.5                  # uno sin sesión: se despliega la orden para el terminal
captura w4-cerebro
toca 1020 2762; sleep 2                   # Seguir

echo "== paso 4: iniciativa; luego, deslizando"
toca 670 820; sleep 1                     # Pregunto casi todo
captura w5-iniciativa
desliza; sleep 2.2; captura w6-privacidad
desliza; sleep 2.2; captura w7-voz
desliza; sleep 2.2; captura w8-listo

echo "== paso 7: la petición propuesta"
toca 1160 980; sleep 6
captura w9-peticion

echo "== lo guardado"
ls -l "$datos/persona.json" "$datos/onboarding.json" "$datos/preferencias.md" 2>&1 | cut -c1-10,50-
si grep -q '"nombre": "Ana"' "$datos/persona.json"
si grep -q '"iniciativa": "pregunta"' "$datos/persona.json"
si grep -q '"saltada": false' "$datos/onboarding.json"
si grep -q '"cerebro": "chatgpt-astra"' "$datos/onboarding.json"
si grep -q '«Ana»' "$datos/preferencias.md"
si grep -q "acción onboarding: guardada" "$D/shell.log"
si grep -q "turno .* fin a" "$D/shell.log"

echo "== Inicio: el borde del óvalo del campo"
toca 200 150; sleep 2                     # ‹ Inicio
toca 672 2360; sleep 1.5                  # 17 px lógicos bajo el centro: fuera de la línea del texto
if teclado_visible; then echo "sí: el teclado sale al primer toque (borde del óvalo)"
else echo "NO: el primer toque en el borde del óvalo no saca el teclado"; fi
captura w10-inicio-teclado

echo "== sin sonido"
grep "feedback-mudo" "$D/stevia.log" | tail -1
si grep -q "feedback-mudo" "$D/stevia.log"
if grep -q "feedback-mudo" "$D/phoc.log"; then echo "NO: stevia habló con el feedbackd mudo de la prueba, no con el suyo"
else echo "sí: stevia no ve el bus de la sesión (el mudo de la prueba no recibió nada)"; fi
[ -e "$XDG_RUNTIME_DIR/pulse" ] && echo "NO: hay pulse/ en el runtime dir" || echo "sí: sin pulse/ en el runtime dir"

echo "== fotogramas (shell.log)"
grep "fps:" "$D/shell.log" | tail -25 | tr '\n' ' '; echo
echo "fin del guion"
