#!/usr/bin/env python3
"""Voz a texto en local: imprime la transcripción de un WAV.

  voz/transcribir.py <fichero.wav> [--motor parakeet] [--hilos 4] [--json]

Solo biblioteca estándar: lanza voz/motores.py con el Python del entorno de la voz
($POCKETALFRED_VOZ/venv, por defecto ~/.local/share/pocketalfred/voz/venv; lo crea
instalar/08-voz.sh). Lee un fichero; no abre el micrófono ni ningún dispositivo de audio.
El WAV tiene que ser PCM de 16 bits; mono o estéreo y a cualquier frecuencia (se pasa a 16 kHz).

Cada llamada carga el modelo (unos 2 s con Parakeet). Para pulsar y hablar conviene dejarlo
cargado: `motores.py continuo stt parakeet` (ver docs/VOZ.md).
"""

import argparse
import os
import subprocess
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent


def directorio_voz():
    if os.environ.get("POCKETALFRED_VOZ"):
        return Path(os.environ["POCKETALFRED_VOZ"])
    datos = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    return datos / "pocketalfred" / "voz"


def main():
    p = argparse.ArgumentParser(description="Transcribe un WAV en español con el motor local.")
    p.add_argument("wav")
    p.add_argument("--motor", default=os.environ.get("POCKETALFRED_STT", "parakeet"))
    p.add_argument("--hilos", type=int, default=int(os.environ.get("POCKETALFRED_VOZ_HILOS", "4")))
    p.add_argument("--json", action="store_true", help="salida JSON con tiempos")
    a = p.parse_args()

    wav = Path(a.wav)
    if not wav.is_file():
        print(f"No es un fichero: {wav}", file=sys.stderr)
        return 2
    python = directorio_voz() / "venv" / "bin" / "python"
    if not python.exists():
        print(f"No encuentro {python}: ejecuta instalar/08-voz.sh", file=sys.stderr)
        return 1
    orden = [str(python), "-I", str(AQUI / "motores.py"), "stt", a.motor, str(wav), "--hilos", str(a.hilos)]
    if a.json:
        orden.append("--json")
    return subprocess.call(orden, stdin=subprocess.DEVNULL)


if __name__ == "__main__":
    sys.exit(main())
