#!/bin/sh
# Voz local de pocketAlfred: reconocimiento (voz a texto) y síntesis (texto a voz) en la CPU del
# teléfono, sin red una vez instalado. Se ejecuta EN el teléfono, como el usuario normal (sudo solo
# para apk). Idempotente: lo ya descargado y verificado no se vuelve a bajar.
#
#   sh 08-voz.sh               instala lo recomendado: Parakeet TDT 0.6B v3, Silero VAD y la voz
#                              davefx de Piper (unos 760 MB de modelos; ver docs/VOZ.md)
#   sh 08-voz.sh alternativas  añade Whisper base y la voz sharvard de Piper (unos 150 MB más)
#   sh 08-voz.sh medidas       añade todo lo que se comparó en las medidas (unos 1,6 GB en total)
#   sh 08-voz.sh comprobar     solo verifica las sumas de lo que ya hay
#
# Qué instala:
#   - apk: py3-piper-tts (arrastra py3-onnxruntime, py3-numpy y espeak-ng) y uv.
#   - Entorno virtual en $VOZ/venv (Python del sistema, con sus paquetes) con pywhispercpp y
#     onnx-asr fijados por versión y suma sha256 (PyPI).
#   - Modelos en $VOZ/modelos, de las fuentes oficiales, fijados por revisión y suma sha256.
# $VOZ es ${XDG_DATA_HOME:-~/.local/share}/pocketalfred/voz (se cambia con POCKETALFRED_VOZ).
#
# NUNCA abre un dispositivo de audio: no reproduce ni graba nada. Ojo con las herramientas que
# quedan instaladas: `espeak-ng` sin -w/-q y `python -m piper` sin -f reproducen por los
# altavoces. Usa voz/sintetizar.py, que solo escribe ficheros.
#
# Desde el ordenador (SSH_OPTS con las opciones de ssh, p. ej. -i <clave>;
# POCKETALFRED_TELEFONO, el destino SSH: ver instalar/desde-ordenador.sh):
#   scp $SSH_OPTS instalar/08-voz.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
#   ssh -t $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/08-voz.sh'
#
# Deshacer: rm -rf "$VOZ"; sudo apk del py3-piper-tts uv
set -eu

VOZ="${POCKETALFRED_VOZ:-${XDG_DATA_HOME:-$HOME/.local/share}/pocketalfred/voz}"
MOD="$VOZ/modelos"
MODO="${1:-recomendado}"
case $MODO in recomendado|alternativas|medidas|comprobar) ;; *) echo "Uso: $0 [recomendado|alternativas|medidas|comprobar]" >&2; exit 2 ;; esac

umask 077
mkdir -p "$VOZ" "$MOD"
chmod 700 "$VOZ" "$MOD"

# ---- Modelos: conjunto (recomendado, alternativa o medidas)  destino  url  sha256 ----
# Revisiones fijadas (commit de Hugging Face o etiqueta de release de GitHub).
HF=https://huggingface.co
PARAKEET="$HF/istupakov/parakeet-tdt-0.6b-v3-onnx/resolve/8f23f0c03c8761650bdb5b40aaf3e40d2c15f1ce"
CANARY="$HF/istupakov/canary-180m-flash-onnx/resolve/92c2231a4e2b2524277fea759be967d2e6edfc49"
WHISPER="$HF/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1"
PIPER="$HF/rhasspy/piper-voices/resolve/5ec43b186ef915a195d3ddbcfd9916e76c503c3f/es/es_ES"
SILERO="$HF/istupakov/silero-vad-onnx/resolve/b3e3ee3cce4c11ceb63b1a0b229d916069c1ddf6"
KOKORO=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0

MODELOS="
recomendado parakeet-tdt-0.6b-v3/encoder-model.int8.onnx $PARAKEET/encoder-model.int8.onnx 6139d2fa7e1b086097b277c7149725edbab89cc7c7ae64b23c741be4055aff09
recomendado parakeet-tdt-0.6b-v3/decoder_joint-model.int8.onnx $PARAKEET/decoder_joint-model.int8.onnx eea7483ee3d1a30375daedc8ed83e3960c91b098812127a0d99d1c8977667a70
recomendado parakeet-tdt-0.6b-v3/vocab.txt $PARAKEET/vocab.txt d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d
recomendado parakeet-tdt-0.6b-v3/config.json $PARAKEET/config.json 666903c76b9798caf2c210afd4f6cd60b08a8dbf9800ec8d7a3bc0d2148ac466
recomendado silero-vad/silero_vad.onnx $SILERO/silero_vad.onnx 1a153a22f4509e292a94e67d6f9b85e8deb25b4988682b7e174c65279d8788e3
recomendado silero-vad/config.json $SILERO/config.json 1094039d370c82889582ba739a3d1caac5754c8b3a17a66a534200c9f72086e2
recomendado piper/es_ES-davefx-medium.onnx $PIPER/davefx/medium/es_ES-davefx-medium.onnx d2c9224e122321aac3c33343957fff4d0f465226cb74c66b0f520ca3f8c0dd07
recomendado piper/es_ES-davefx-medium.onnx.json $PIPER/davefx/medium/es_ES-davefx-medium.onnx.json 7d82d069eccca0f87963bd23c33166fe1ef6d24a6b231543931bfe692397f256
medidas canary-180m-flash/encoder-model.int8.onnx $CANARY/encoder-model.int8.onnx 996d1c89e6cbc891a7c88bf410884c178ffa474f7b13084522ac74a5e144cc81
medidas canary-180m-flash/decoder-model.int8.onnx $CANARY/decoder-model.int8.onnx 9dd9c447872088c912e916d73751f9621a54085d5bc46788454fe904db51a914
medidas canary-180m-flash/vocab.txt $CANARY/vocab.txt 2dae6fc7815f9640645e0c765522b278ee0cef49b482d91f6913e334628d3e77
medidas canary-180m-flash/config.json $CANARY/config.json f90ace8e35326dcd47c7330b230644fa0835083ed1e89e2f59aa08ba10d74f54
medidas whisper/ggml-tiny-q8_0.bin $WHISPER/ggml-tiny-q8_0.bin c2085835d3f50733e2ff6e4b41ae8a2b8d8110461e18821b09a15c40c42d1cca
alternativa whisper/ggml-base-q8_0.bin $WHISPER/ggml-base-q8_0.bin c577b9a86e7e048a0b7eada054f4dd79a56bbfa911fbdacf900ac5b567cbb7d9
medidas whisper/ggml-small-q5_1.bin $WHISPER/ggml-small-q5_1.bin ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb
medidas whisper/ggml-small-q8_0.bin $WHISPER/ggml-small-q8_0.bin 49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f
alternativa piper/es_ES-sharvard-medium.onnx $PIPER/sharvard/medium/es_ES-sharvard-medium.onnx 234dc4cf0fdb53ccb76b9b2c4d7ef1330364762674c1b78c1b62d8608c528a54
alternativa piper/es_ES-sharvard-medium.onnx.json $PIPER/sharvard/medium/es_ES-sharvard-medium.onnx.json c3d92a576c2fb5ac5120c9feeb6dd09e6577a564e20c75b91981ee1ceb441a90
medidas kokoro/kokoro-v1.0.int8.onnx $KOKORO/kokoro-v1.0.int8.onnx 6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb
medidas kokoro/voices-v1.0.bin $KOKORO/voices-v1.0.bin bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d
medidas kokoro/kokoro_onnx-0.6.1-py3-none-any.whl https://files.pythonhosted.org/packages/60/e1/a27e5a70a525a5ee1fd5357596f07b724d02ff317f134e86cb6e3d9db968/kokoro_onnx-0.6.1-py3-none-any.whl 50c8de4950d601df41428ee5462a48c8a78bef441bf671f2492e070ef44d8a32
"
# GitHub no publica sumas de los modelos de Kokoro: las de arriba se calcularon bajándolos dos
# veces por separado (teléfono y ordenador) el 2026-11-25. De la rueda de kokoro-onnx solo se usa
# su config.json (vocabulario de fonemas); el paquete no se instala porque arrastra phonemizer y
# un espeak-ng para glibc.

# ---- Paquetes de Python (PyPI), fijados por versión y suma ----
# Solo ruedas: musllinux para pywhispercpp (trae whisper.cpp 1.8.5 compilado) y py3-none-any para
# el resto. onnxruntime y numpy vienen de apk (PyPI no tiene onnxruntime para musl).
REQUISITOS='pywhispercpp==1.5.1 --hash=sha256:4183695cec1181aad26f4bf5fca01c1668c99b7de251b5d4fed5954aa90e5d0a
onnx-asr==0.12.0 --hash=sha256:5e7ceca454609819ea7833f61e2302e0c8f6ece4f8a78b66c5daba53cb51de4a
tqdm==4.70.1 --hash=sha256:c293e525e6fef9c20e8728fd4612df02a0aa31bb5fe91ecd93e123b1b7bffa73
platformdirs==4.14.8 --hash=sha256:1e34af590de4d978631b751eb2202f2fee4497537a17c1720b12fcf57b331392'

suma_ok() { [ -f "$1" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ]; }

if [ "$MODO" = comprobar ]; then
    mal=0
    while read -r _c dest _u sum; do
        [ -n "$dest" ] && [ -f "$MOD/$dest" ] || continue
        if suma_ok "$MOD/$dest" "$sum"; then echo "bien  $dest"; else echo "MAL   $dest"; mal=1; fi
    done <<EOF
$MODELOS
EOF
    exit $mal
fi

# ---- 1. Paquetes de Alpine ----
PAQ="py3-piper-tts uv"
falta=
for p in $PAQ; do apk info -e "$p" >/dev/null 2>&1 || falta="$falta $p"; done
if [ -n "$falta" ]; then
    if pgrep -x apk >/dev/null 2>&1; then echo "Hay otro apk en marcha; no sigo." >&2; exit 1; fi
    # shellcheck disable=SC2086
    plan=$(sudo apk add --simulate $falta 2>&1)
    echo "$plan" | grep -E '^\(' || true
    # Paro si el plan toca kernel, dispositivo, firmware, Mesa o la pila de audio, si arrastra un
    # compilador o cabeceras, o si cambia la versión de algo ya instalado.
    if echo "$plan" | grep -E '(Upgrading|Downgrading|Purging|Replacing) ' >/dev/null ||
       echo "$plan" | grep -E 'Installing (linux-|device-|firmware|mesa|pipewire|wireplumber|alsa|pulseaudio|build-base|gcc|clang|llvm|[a-z0-9.+-]*-dev )' >/dev/null; then
        echo "El plan de apk toca algo prohibido; no instalo nada." >&2
        exit 1
    fi
    # shellcheck disable=SC2086
    sudo apk add $falta
fi

# ---- 2. Entorno virtual ----
export UV_NO_CONFIG=1 UV_CACHE_DIR="$VOZ/.cache-uv"
if [ ! -x "$VOZ/venv/bin/python" ]; then
    uv venv -q --python /usr/bin/python3 --system-site-packages "$VOZ/venv"
fi
printf '%s\n' "$REQUISITOS" > "$VOZ/requisitos.txt"
uv pip install -q --python "$VOZ/venv/bin/python" --no-deps --require-hashes -r "$VOZ/requisitos.txt"
"$VOZ/venv/bin/python" -I -c 'import piper, onnx_asr, pywhispercpp.model, onnxruntime' ||
    { echo "El entorno no importa los motores." >&2; exit 1; }

# ---- 3. Modelos ----
while read -r conj dest url sum; do
    [ -n "$dest" ] || continue
    case $MODO:$conj in
        *:recomendado|alternativas:alternativa|medidas:*) ;;
        *) continue ;;
    esac
    f="$MOD/$dest"
    if suma_ok "$f" "$sum"; then echo "ya está  $dest"; continue; fi
    mkdir -p "$(dirname "$f")"
    echo "bajando  $dest"
    curl -fsSL --retry 3 --retry-delay 5 -C - -o "$f.parcial" "$url" ||
        curl -fsSL --retry 3 --retry-delay 5 -o "$f.parcial" "$url"
    if suma_ok "$f.parcial" "$sum"; then
        mv "$f.parcial" "$f"
    else
        rm -f "$f.parcial"
        echo "La suma de $dest no coincide; lo borro." >&2
        exit 1
    fi
done <<EOF
$MODELOS
EOF

K="$MOD/kokoro"
if [ -f "$K/kokoro_onnx-0.6.1-py3-none-any.whl" ] && [ ! -f "$K/config.json" ]; then
    /usr/bin/python3 -I -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); open(sys.argv[2], "wb").write(z.read("kokoro_onnx/config.json"))' \
        "$K/kokoro_onnx-0.6.1-py3-none-any.whl" "$K/config.json"
fi

rm -rf "$VOZ/.cache-uv"
find "$VOZ" -path "$VOZ/venv" -prune -o -type d -exec chmod 700 {} + -o -type f -exec chmod 600 {} +
du -sh "$MOD" "$VOZ/venv" 2>/dev/null || true
echo "Voz instalada en $VOZ"
