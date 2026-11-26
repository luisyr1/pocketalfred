#!/bin/sh
# Medidas reproducibles de la voz local (ver docs/VOZ.md). Todo es fichero a fichero: NO se
# reproduce ni se graba audio, y un vigilante corta la medida si el proceso abre un dispositivo de
# sonido (/dev/snd) o cualquier socket (PipeWire y PulseAudio van por socket).
#
#   voz/medir.sh preparar [dir]   EN EL ORDENADOR (curl y ffmpeg): baja de Tatoeba las 12 frases
#                                 humanas de voz/pruebas/humano.tsv y las pasa a WAV de 16 kHz.
#                                 Luego cópialas al teléfono, a $VOZ/pruebas/humano/.
#   voz/medir.sh [medir]          EN EL TELÉFONO: texto a voz y voz a texto con 1, 4 y 8 hilos
#                                 (los motores por defecto piden instalar/08-voz.sh medidas).
#   voz/medir.sh resumen [dir]    tabla en Markdown de una medida ya hecha.
#
# DISPOSITIVO (Pixel 9 Pro XL): la elección de núcleos es la del Tensor G4; en otro SoC, mira cuáles son los
# grandes (lscpu) y cambia nucleos().
# Hilos y núcleos (Tensor G4): 1 hilo en la cpu7 (Cortex-X4), 4 en las cpu4-7 (3 A720 + X4) y 8 en
# todas. Con 4 hilos se mide todo el conjunto (12 humanas + 20 sintéticas); con 1 y 8, solo 8
# frases (las 4 primeras de cada grupo), que bastan para el factor de tiempo real.
#
# Variables: POCKETALFRED_VOZ (~/.local/share/pocketalfred/voz), MOTORES_STT, MOTORES_TTS, HILOS y
# MEDIDA (directorio de resultados; si se repite, se salta lo que ya está medido).
# Por defecto los resultados van a $VOZ/medidas/<fecha>/ (fuera del repo: son registros).
set -eu

aqui=$(cd "$(dirname "$0")" && pwd)
VOZ="${POCKETALFRED_VOZ:-${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/voz}"
MOTORES_STT="${MOTORES_STT:-parakeet canary whisper-tiny whisper-base whisper-small whisper-small-q5}"
MOTORES_TTS="${MOTORES_TTS:-piper-davefx piper-sharvard kokoro-dora}"
HILOS="${HILOS:-4 1 8}"
modo="${1:-medir}"

preparar() {
    dest="${1:-./audios-prueba}"
    command -v ffmpeg >/dev/null || { echo "Hace falta ffmpeg (solo convierte ficheros)." >&2; exit 1; }
    mkdir -p "$dest/mp3"
    tail -n +2 "$aqui/pruebas/humano.tsv" | while IFS='	' read -r nombre audio _frase _voz _lic _texto; do
        [ -f "$dest/$nombre.wav" ] && continue
        curl -fsSL -o "$dest/mp3/$nombre.mp3" "https://tatoeba.org/audio/download/$audio"
        # -nostdin y salida a fichero: ffmpeg no toca ningún dispositivo de audio.
        ffmpeg -nostdin -loglevel error -y -i "$dest/mp3/$nombre.mp3" -ac 1 -ar 16000 -c:a pcm_s16le \
            -f wav "$dest/$nombre.wav"
    done
    echo "WAV en $dest. Cópialos a \$VOZ/pruebas/humano/ en el teléfono."
}

# Ejecuta "$@" vigilando sus descriptores: si aparece /dev/snd o un socket, lo mata y falla.
vigilado() {
    "$@" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        if ls -l "/proc/$pid/fd" 2>/dev/null | grep -E '/dev/snd|socket:' >/dev/null; then
            kill "$pid" 2>/dev/null || true
            echo "ALERTA: el proceso abrió un dispositivo de sonido o un socket; medida cortada." >&2
            ls -l "/proc/$pid/fd" >&2 2>/dev/null || true
            exit 3
        fi
        sleep 0.1
    done
    wait "$pid"
}

nucleos() { case $1 in 1) echo 7 ;; 4) echo 4-7 ;; *) echo 0-7 ;; esac; }

medir() {
    PY="$VOZ/venv/bin/python"
    [ -x "$PY" ] || { echo "No hay entorno en $VOZ/venv: ejecuta instalar/08-voz.sh medidas." >&2; exit 1; }
    ls "$VOZ"/pruebas/humano/h*.wav >/dev/null 2>&1 ||
        { echo "Faltan los WAV humanos en $VOZ/pruebas/humano (voz/medir.sh preparar)." >&2; exit 1; }
    RES="${MEDIDA:-$VOZ/medidas/$(date -u +%Y%m%d-%H%M)}"
    mkdir -p "$RES"
    chmod 700 "$VOZ/medidas" "$RES"
    echo "Resultados en $RES"

    # 1. Texto a voz. Con 4 hilos se guardan los WAV de las frases s*, que luego sirven de prueba.
    for h in $HILOS; do
        for m in $MOTORES_TTS; do
            [ -s "$RES/tts-$m-h$h.jsonl" ] && continue
            echo "tts $m, $h hilos (loadavg $(cut -d' ' -f1 /proc/loadavg))"
            vigilado taskset -c "$(nucleos "$h")" "$PY" -I "$aqui/medir.py" tts "$m" "$h" \
                "$aqui/pruebas/frases.tsv" "$RES/wav/$m-h$h" "$RES/tts-$m-h$h.jsonl"
        done
    done

    # 2. Listas de voz a texto: humanas (h*) y sintéticas de las dos voces de Piper (s*).
    tail -n +2 "$aqui/pruebas/humano.tsv" | while IFS='	' read -r n _a _f _v _l texto; do
        printf '%s\t%s\n' "$VOZ/pruebas/humano/$n.wav" "$texto"
    done > "$RES/lista-humano.tsv"
    : > "$RES/lista-sint.tsv"
    for voz in davefx sharvard; do
        d="$RES/wav/piper-$voz-h4"
        [ -d "$d" ] || continue
        grep '^s' "$aqui/pruebas/frases.tsv" | while IFS='	' read -r n texto; do
            ln -sf "$d/$n.wav" "$RES/wav/s${voz%"${voz#?}"}-$n.wav"
            printf '%s\t%s\n' "$RES/wav/s${voz%"${voz#?}"}-$n.wav" "$texto"
        done >> "$RES/lista-sint.tsv"
    done
    cat "$RES/lista-humano.tsv" "$RES/lista-sint.tsv" > "$RES/lista-4.tsv"
    { head -n 4 "$RES/lista-humano.tsv"; head -n 4 "$RES/lista-sint.tsv"; } > "$RES/lista-corta.tsv"

    # 3. Voz a texto.
    for h in $HILOS; do
        lista="$RES/lista-corta.tsv"
        [ "$h" = 4 ] && lista="$RES/lista-4.tsv"
        for m in $MOTORES_STT; do
            [ -s "$RES/stt-$m-h$h.jsonl" ] && continue
            echo "stt $m, $h hilos (loadavg $(cut -d' ' -f1 /proc/loadavg))"
            vigilado taskset -c "$(nucleos "$h")" "$PY" -I "$aqui/medir.py" stt "$m" "$h" "$lista" \
                "$RES/stt-$m-h$h.jsonl"
        done
    done
    "$PY" -I "$aqui/medir.py" resumen "$RES" | tee "$RES/resumen.md"
}

case $modo in
    preparar) preparar "${2:-}" ;;
    medir) medir ;;
    resumen) "$VOZ/venv/bin/python" -I "$aqui/medir.py" resumen "${2:?falta el directorio}" ;;
    *) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
