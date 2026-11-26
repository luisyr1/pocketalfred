#!/usr/bin/env python3
"""Copia tarjetas (o entradas de Tu día) de ejemplo a su directorio, con fechas de hoy.

Todas las fechas ISO 8601 del ejemplo se desplazan para que "creada" sea
ahora, así los ejemplos tienen sentido el día en que se prueban. La escritura
es atómica (fichero temporal + rename), igual que deberá hacerlo la futura
herramienta crear_tarjeta.

    poner_ejemplo.py vuelo.json                 # copia con fechas de hoy
    poner_ejemplo.py reunion.json --caduca-en 1 # caduca dentro de 1 minuto
    poner_ejemplo.py aprobacion.json --fijada   # fijada: no caduca
    poner_ejemplo.py dia/*.json                 # entradas de Tu día (van a .../dia/)

Una entrada de Tu día se reconoce porque tiene "hora" y no "tipo"; va a
$XDG_DATA_HOME/pocketalfred/dia/ salvo que se diga --carpeta. Directorios 700
y ficheros 600: aunque sean ejemplos, viven junto a datos personales.
"""
import argparse
import datetime as dt
import json
import os
import re
import tempfile

ISO = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)$")


def carpeta(clase):
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred", clase)


def desplaza(valor, delta):
    if isinstance(valor, dict):
        return {k: desplaza(v, delta) for k, v in valor.items()}
    if isinstance(valor, list):
        return [desplaza(v, delta) for v in valor]
    if isinstance(valor, str) and ISO.match(valor):
        t = dt.datetime.fromisoformat(valor.replace("Z", "+00:00"))
        return (t + delta).isoformat(timespec="seconds")
    return valor


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("ejemplos", nargs="+")
    p.add_argument("--caduca-en", type=float, metavar="MIN", help="caducidad en minutos desde ahora")
    p.add_argument("--fijada", action="store_true")
    p.add_argument("--carpeta", help="directorio de destino (por defecto, el de tarjetas o el del día)")
    a = p.parse_args()
    os.umask(0o077)
    ahora = dt.datetime.now().astimezone().replace(microsecond=0)

    for ejemplo in a.ejemplos:
        with open(ejemplo, encoding="utf-8") as f:
            tarjeta = json.load(f)
        es_dia = "hora" in tarjeta and "tipo" not in tarjeta
        creada = dt.datetime.fromisoformat(tarjeta["creada"])
        tarjeta = desplaza(tarjeta, ahora - creada)
        if a.caduca_en is not None and not es_dia:
            tarjeta["caduca"] = (ahora + dt.timedelta(minutes=a.caduca_en)).isoformat(timespec="seconds")
        if a.fijada and not es_dia:
            tarjeta["fijada"] = True

        destino = a.carpeta or carpeta("dia" if es_dia else "tarjetas")
        os.makedirs(destino, mode=0o700, exist_ok=True)
        nombre = os.path.splitext(os.path.basename(ejemplo))[0] + ".json"
        fd, tmp = tempfile.mkstemp(dir=destino, prefix=".", suffix=".tmp")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(tarjeta, f, ensure_ascii=False, indent=2)
        os.replace(tmp, os.path.join(destino, nombre))
        print(os.path.join(destino, nombre), "hora" if es_dia else "caduca",
              tarjeta.get("hora") if es_dia else tarjeta.get("caduca"))


if __name__ == "__main__":
    main()
