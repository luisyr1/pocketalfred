"""Motores de voz local de pocketAlfred. Corre DENTRO del entorno virtual de la voz.

No se llama a mano: lo lanzan voz/transcribir.py, voz/sintetizar.py y voz/medir.sh con el Python
de $VOZ/venv (ver instalar/08-voz.sh). Ahí están onnx-asr, pywhispercpp, piper y onnxruntime.

Regla: este módulo trabaja SOLO fichero a fichero. No importa ni abre nada de audio del sistema
(ALSA, PipeWire, PulseAudio, sounddevice, ffplay...). La síntesis escribe un WAV y nada más.

Uso:
  python motores.py stt  <motor> <wav> [--hilos N] [--json]
  python motores.py tts  <motor> <salida.wav> <texto> [--hilos N] [--techo 0.5] [--json]
  python motores.py continuo stt <motor> [--hilos N]
      Deja el modelo cargado y lee de la entrada una ruta de WAV por línea; responde una línea
      JSON por petición ({"texto", "segundos"}). Es la forma de quitarse el tiempo de carga.
  python motores.py vad <wav> [--silencio 700]
      Pasa el WAV por el detector de fin de frase en trozos de 32 ms, como si fuera el micrófono.

Motores de voz a texto: parakeet (recomendado), canary, whisper-tiny, whisper-base,
whisper-small, whisper-small-q5. De texto a voz: piper-davefx (recomendado), piper-sharvard,
kokoro-dora, kokoro-alex (estos dos, solo para medir).
"""

import json
import os
import sys
import time
import wave
from pathlib import Path

import numpy as np

VOZ = Path(os.environ.get("POCKETALFRED_VOZ") or
           Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "pocketalfred/voz")
MOD = VOZ / "modelos"

STT = ("parakeet", "canary", "whisper-tiny", "whisper-base", "whisper-small", "whisper-small-q5")
TTS = ("piper-davefx", "piper-sharvard", "kokoro-dora", "kokoro-alex")
WHISPER = {
    "whisper-tiny": "ggml-tiny-q8_0.bin",
    "whisper-base": "ggml-base-q8_0.bin",
    "whisper-small": "ggml-small-q8_0.bin",
    "whisper-small-q5": "ggml-small-q5_1.bin",
}


# ---------- Audio de fichero ----------

def leer_wav(ruta, frecuencia=16000):
    """WAV PCM de 16 bits (mono o estéreo, cualquier frecuencia) -> float32 mono a `frecuencia`."""
    with wave.open(str(ruta), "rb") as w:
        if w.getsampwidth() != 2:
            raise ValueError(f"{ruta}: hace falta PCM de 16 bits")
        canales, fr = w.getnchannels(), w.getframerate()
        datos = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float32) / 32768.0
    if canales > 1:
        datos = datos.reshape(-1, canales).mean(axis=1)
    if fr != frecuencia:
        datos = remuestrear(datos, fr, frecuencia)
    return datos


def remuestrear(x, de, a):
    """Remuestreo por FFT (suficiente para voz; el micrófono del teléfono da 48 kHz)."""
    n = int(round(len(x) * a / de))
    return np.fft.irfft(np.fft.rfft(x), n).astype(np.float32) * (n / len(x))


TECHO = 0.5  # pico máximo del WAV (-6 dBFS); el volumen de reproducción tendrá su propio techo


def escribir_wav(ruta, muestras, frecuencia, techo=TECHO):
    """float32 -> WAV PCM 16 bits mono, con el pico limitado a `techo` (nunca se amplifica).

    Solo escribe ficheros normales: rechaza "-", /dev, /proc, /sys y cualquier cosa que ya exista
    y no sea un fichero normal (un FIFO, un dispositivo...)."""
    ruta = Path(ruta)
    if str(ruta) == "-" or str(ruta.resolve()).startswith(("/dev/", "/proc/", "/sys/")):
        raise ValueError("La salida tiene que ser un fichero normal")
    if ruta.exists() and not ruta.is_file():
        raise ValueError("La salida tiene que ser un fichero normal")
    muestras = np.asarray(muestras, dtype=np.float32)
    pico = float(np.max(np.abs(muestras))) if muestras.size else 0.0
    if pico > techo:
        muestras = muestras * (techo / pico)
    pcm = (np.clip(muestras, -1.0, 1.0) * 32767.0).astype("<i2")
    tmp = ruta.with_name(ruta.name + ".parcial")
    with wave.open(str(tmp), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(frecuencia)
        w.writeframes(pcm.tobytes())
    os.replace(tmp, ruta)
    return len(pcm) / frecuencia


# ---------- Voz a texto ----------

class Reconocedor:
    def __init__(self, motor, hilos=4):
        if motor not in STT:
            raise ValueError(f"Motor desconocido: {motor} (hay {', '.join(STT)})")
        self.motor, self.hilos = motor, hilos
        t = time.perf_counter()
        if motor.startswith("whisper"):
            from pywhispercpp.model import Model
            self._m = Model(str(MOD / "whisper" / WHISPER[motor]), n_threads=hilos, language="es",
                            print_progress=False, print_realtime=False, print_timestamps=False,
                            single_segment=True, no_context=True, redirect_whispercpp_logs_to=None)
        else:
            import onnx_asr
            import onnxruntime as rt
            op = rt.SessionOptions()
            op.intra_op_num_threads = hilos
            op.inter_op_num_threads = 1
            if motor == "parakeet":
                self._m = onnx_asr.load_model("nemo-parakeet-tdt-0.6b-v3", MOD / "parakeet-tdt-0.6b-v3",
                                              quantization="int8", sess_options=op)
            else:
                self._m = onnx_asr.load_model("nemo-conformer-aed", MOD / "canary-180m-flash",
                                              quantization="int8", sess_options=op)
        self.carga = time.perf_counter() - t

    def transcribir(self, audio):
        """audio: float32 mono 16 kHz. Devuelve (texto, segundos de proceso)."""
        t = time.perf_counter()
        if self.motor.startswith("whisper"):
            texto = " ".join(s.text.strip() for s in self._m.transcribe(audio, n_threads=self.hilos))
        elif self.motor == "canary":
            texto = self._m.recognize(audio, sample_rate=16000, language="es")
        else:
            texto = self._m.recognize(audio, sample_rate=16000)
        return texto.strip(), time.perf_counter() - t


# ---------- Texto a voz ----------

class Sintetizador:
    def __init__(self, motor, hilos=4):
        if motor not in TTS:
            raise ValueError(f"Motor desconocido: {motor} (hay {', '.join(TTS)})")
        self.motor, self.hilos = motor, hilos
        import onnxruntime as rt
        op = rt.SessionOptions()
        op.intra_op_num_threads = hilos
        op.inter_op_num_threads = 1
        t = time.perf_counter()
        if motor.startswith("piper"):
            from piper import PiperVoice
            nombre = {"piper-davefx": "es_ES-davefx-medium", "piper-sharvard": "es_ES-sharvard-medium"}[motor]
            # PiperVoice.load no deja pasar opciones de sesión: se carga y se rehace la sesión.
            self._v = PiperVoice.load(MOD / "piper" / f"{nombre}.onnx")
            self._v.session = rt.InferenceSession(str(MOD / "piper" / f"{nombre}.onnx"), sess_options=op,
                                                  providers=["CPUExecutionProvider"])
            self.frecuencia = self._v.config.sample_rate
        else:
            from piper import espeakbridge
            from piper.phonemize_espeak import ESPEAK_DATA_DIR
            espeakbridge.initialize(str(ESPEAK_DATA_DIR))
            espeakbridge.set_voice("es")
            self._esp = espeakbridge
            d = MOD / "kokoro"
            self._s = rt.InferenceSession(str(d / "kokoro-v1.0.int8.onnx"), sess_options=op,
                                          providers=["CPUExecutionProvider"])
            # Vocabulario de fonemas del paquete kokoro-onnx (su config.json; ver 08-voz.sh).
            self._vocab = json.loads((d / "config.json").read_text(encoding="utf-8"))["vocab"]
            voces = np.load(d / "voices-v1.0.bin")
            self._estilo = voces["ef_dora" if motor == "kokoro-dora" else "em_alex"]
            self.frecuencia = 24000
        self.carga = time.perf_counter() - t

    def sintetizar(self, texto, salida, techo=TECHO):
        """Escribe `salida` (WAV). Devuelve (segundos de audio, segundos de proceso)."""
        t = time.perf_counter()
        if self.motor.startswith("piper"):
            trozos = [c.audio_float_array for c in self._v.synthesize(texto)]
            audio = np.concatenate(trozos) if trozos else np.zeros(0, np.float32)
        else:
            partes = []
            for fon, term, _fin in self._esp.get_phonemes(texto):
                ids = [self._vocab[c] for c in fon + term if c in self._vocab][:510]
                if not ids:
                    continue
                estilo = self._estilo[min(len(ids), len(self._estilo)) - 1]
                sal = self._s.run(None, {"tokens": np.array([[0, *ids, 0]], np.int64),
                                         "style": estilo.astype(np.float32),
                                         "speed": np.array([1.0], np.float32)})
                partes.append(np.asarray(sal[0]).ravel())
            audio = np.concatenate(partes) if partes else np.zeros(0, np.float32)
        proceso = time.perf_counter() - t
        return escribir_wav(salida, audio, self.frecuencia, techo), proceso


# ---------- Fin de frase (Silero VAD) ----------

class FinDeFrase:
    """Detector de fin de frase para pulsar y hablar, por trozos de 32 ms a 16 kHz.

    Se le dan trozos de 512 muestras según llegan del micrófono; `trozo()` devuelve True cuando,
    después de haber oído voz, lleva `silencio_ms` sin oírla. Silero VAD 6.2 (MIT) en ONNX.
    """

    TROZO, CONTEXTO = 512, 64

    def __init__(self, silencio_ms=700, umbral=0.5):
        import onnxruntime as rt
        op = rt.SessionOptions()
        op.intra_op_num_threads = 1
        op.inter_op_num_threads = 1
        self._s = rt.InferenceSession(str(MOD / "silero-vad" / "silero_vad.onnx"), sess_options=op,
                                      providers=["CPUExecutionProvider"])
        self.umbral, self.limite = umbral, max(1, silencio_ms // 32)
        self.reiniciar()

    def reiniciar(self):
        self._estado = np.zeros((2, 1, 128), np.float32)
        self._ctx = np.zeros(self.CONTEXTO, np.float32)
        self.hubo_voz, self._callados = False, 0

    def trozo(self, x):
        """x: 512 muestras float32. Devuelve (probabilidad de voz, ¿fin de frase?)."""
        entrada = np.concatenate([self._ctx, x]).reshape(1, -1).astype(np.float32)
        p, self._estado = self._s.run(["output", "stateN"], {"input": entrada, "state": self._estado,
                                                               "sr": np.array(16000, np.int64)})
        self._ctx = x[-self.CONTEXTO:]
        p = float(p[0, 0])
        if p >= self.umbral:
            self.hubo_voz, self._callados = True, 0
        elif self.hubo_voz and p < self.umbral - 0.15:
            self._callados += 1
        return p, self.hubo_voz and self._callados >= self.limite


def vad_fichero(ruta, silencio_ms=700):
    """Simula el micrófono con un WAV: dónde detecta el fin de frase y cuánto cuesta cada trozo."""
    audio = leer_wav(ruta)
    f = FinDeFrase(silencio_ms)
    n = len(audio) // f.TROZO
    t = time.perf_counter()
    fin = None
    for i in range(n):
        _p, acabado = f.trozo(audio[i * f.TROZO:(i + 1) * f.TROZO])
        if acabado and fin is None:
            fin = (i + 1) * f.TROZO / 16000
    total = time.perf_counter() - t
    return {"audio": len(audio) / 16000, "fin_de_frase": fin, "ms_por_trozo": 1000 * total / max(n, 1)}


# ---------- Línea de órdenes ----------

def _opcion(args, nombre, defecto):
    if nombre in args:
        i = args.index(nombre)
        valor = args[i + 1]
        del args[i:i + 2]
        return valor
    return defecto


def main(args):
    hilos = int(_opcion(args, "--hilos", os.environ.get("POCKETALFRED_VOZ_HILOS", "4")))
    techo = min(float(_opcion(args, "--techo", TECHO)), 1.0)
    como_json = "--json" in args
    args = [a for a in args if a != "--json"]
    if len(args) >= 3 and args[0] == "stt":
        r = Reconocedor(args[1], hilos)
        audio = leer_wav(args[2])
        texto, seg = r.transcribir(audio)
        if como_json:
            print(json.dumps({"texto": texto, "carga": r.carga, "proceso": seg,
                              "audio": len(audio) / 16000}, ensure_ascii=False))
        else:
            print(texto)
        return 0
    if len(args) >= 4 and args[0] == "tts":
        s = Sintetizador(args[1], hilos)
        dur, seg = s.sintetizar(" ".join(args[3:]), args[2], techo)
        if como_json:
            print(json.dumps({"carga": s.carga, "proceso": seg, "audio": dur}))
        return 0
    if len(args) >= 2 and args[0] == "vad":
        print(json.dumps(vad_fichero(args[1], int(_opcion(args, "--silencio", "700")))))
        return 0
    if len(args) >= 3 and args[0] == "continuo" and args[1] == "stt":
        r = Reconocedor(args[2], hilos)
        print(json.dumps({"listo": True, "carga": r.carga}), flush=True)
        for linea in sys.stdin:
            ruta = linea.strip()
            if not ruta:
                continue
            try:
                texto, seg = r.transcribir(leer_wav(ruta))
                print(json.dumps({"texto": texto, "segundos": seg}, ensure_ascii=False), flush=True)
            except Exception as e:  # una petición mala no tumba el proceso
                print(json.dumps({"error": str(e)}, ensure_ascii=False), flush=True)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
