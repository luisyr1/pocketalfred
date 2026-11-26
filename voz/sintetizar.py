#!/usr/bin/env python3
"""Texto a voz en local: escribe un WAV. NUNCA lo reproduce ni abre un dispositivo de audio.

  voz/sintetizar.py "<texto>" <salida.wav> [--motor piper-davefx] [--techo 0.5] [--hilos 4]
  voz/sintetizar.py - <salida.wav>          (el texto llega por la entrada estándar)

Solo biblioteca estándar: lanza voz/motores.py con el Python del entorno de la voz
($POCKETALFRED_VOZ/venv; lo crea instalar/08-voz.sh). La salida tiene que ser un fichero normal
(se rechazan "-", /dev, /proc, /sys, FIFOs y dispositivos). --techo limita el pico del WAV
(0.5 = -6 dBFS por defecto; nunca se amplifica): no sustituye al techo de volumen del sistema.
"""

import argparse
import os
import stat
import subprocess
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent


def directorio_voz():
    if os.environ.get("POCKETALFRED_VOZ"):
        return Path(os.environ["POCKETALFRED_VOZ"])
    datos = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    return datos / "pocketalfred" / "voz"


def salida_valida(ruta):
    if str(ruta) == "-":
        return False
    real = ruta.resolve()
    if str(real).startswith(("/dev/", "/proc/", "/sys/", "/run/")):
        return False
    if real.exists() and not stat.S_ISREG(real.stat().st_mode):
        return False
    return real.parent.is_dir()


def main():
    p = argparse.ArgumentParser(description="Sintetiza texto en español a un fichero WAV.")
    p.add_argument("texto", help='texto, o "-" para leerlo de la entrada estándar')
    p.add_argument("salida")
    p.add_argument("--motor", default=os.environ.get("POCKETALFRED_TTS", "piper-davefx"))
    p.add_argument("--techo", type=float, default=0.5, help="pico máximo, de 0 a 1 (0.5 = -6 dBFS)")
    p.add_argument("--hilos", type=int, default=int(os.environ.get("POCKETALFRED_VOZ_HILOS", "4")))
    p.add_argument("--json", action="store_true", help="imprime tiempos en JSON")
    a = p.parse_args()

    texto = sys.stdin.read() if a.texto == "-" else a.texto
    texto = " ".join(texto.split())
    if not texto:
        print("No hay texto.", file=sys.stderr)
        return 2
    salida = Path(a.salida)
    if not salida_valida(salida):
        print(f"La salida tiene que ser un fichero normal en un directorio existente: {salida}", file=sys.stderr)
        return 2
    if not 0 < a.techo <= 1:
        print("--techo va de 0 a 1", file=sys.stderr)
        return 2
    python = directorio_voz() / "venv" / "bin" / "python"
    if not python.exists():
        print(f"No encuentro {python}: ejecuta instalar/08-voz.sh", file=sys.stderr)
        return 1
    orden = [str(python), "-I", str(AQUI / "motores.py"), "tts", a.motor, str(salida.resolve()),
             "--hilos", str(a.hilos), "--techo", str(a.techo)]
    if a.json:
        orden.append("--json")
    orden.append(texto)  # el texto, siempre el último argumento
    return subprocess.call(orden, stdin=subprocess.DEVNULL)


if __name__ == "__main__":
    sys.exit(main())
