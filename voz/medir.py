"""Medidas de la voz local. Lo lanza voz/medir.sh con el Python del entorno de la voz.

  medir.py stt <motor> <hilos> <lista.tsv> <salida.jsonl>
      lista.tsv: ruta_wav<TAB>texto_de_referencia. Carga el modelo una vez y transcribe todo.
  medir.py tts <motor> <hilos> <frases.tsv> <dir_wav> <salida.jsonl>
      frases.tsv: nombre<TAB>texto. Escribe un WAV por frase (nunca lo reproduce).
  medir.py resumen <dir_resultados>
      Tabla en Markdown con lo medido y la tasa de error por palabra (WER).

Cada .jsonl lleva una línea de cabecera (carga, memoria máxima, carga del sistema) y una por
fichero. La primera transcripción después de cargar se marca como "fria".
"""

import json
import os
import resource
import sys
import time
import unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))


def _carga_sistema():
    try:
        return Path("/proc/loadavg").read_text().split()[0]
    except OSError:
        return "?"


def _rss_max_mb():
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024


def stt(motor, hilos, lista, salida):
    import motores
    filas = [l.rstrip("\n").split("\t", 1) for l in Path(lista).read_text(encoding="utf-8").splitlines() if l.strip()]
    carga_antes = _carga_sistema()
    r = motores.Reconocedor(motor, int(hilos))
    with open(salida, "w", encoding="utf-8") as f:
        cab = {"tipo": "cabecera", "motor": motor, "hilos": int(hilos), "carga_modelo": r.carga,
               "loadavg": carga_antes}
        lineas = []
        for i, (ruta, ref) in enumerate(filas):
            audio = motores.leer_wav(ruta)
            texto, seg = r.transcribir(audio)
            lineas.append({"tipo": "stt", "wav": Path(ruta).name, "audio": len(audio) / 16000,
                           "proceso": seg, "fria": i == 0, "ref": ref, "hip": texto})
        cab["rss_max_mb"] = _rss_max_mb()
        cab["loadavg_despues"] = _carga_sistema()
        for d in [cab, *lineas]:
            f.write(json.dumps(d, ensure_ascii=False) + "\n")


def tts(motor, hilos, frases, dir_wav, salida):
    import motores
    filas = [l.rstrip("\n").split("\t", 1) for l in Path(frases).read_text(encoding="utf-8").splitlines() if l.strip()]
    Path(dir_wav).mkdir(parents=True, exist_ok=True)
    carga_antes = _carga_sistema()
    s = motores.Sintetizador(motor, int(hilos))
    lineas = []
    for i, (nombre, texto) in enumerate(filas):
        dur, seg = s.sintetizar(texto, Path(dir_wav) / f"{nombre}.wav")
        lineas.append({"tipo": "tts", "nombre": nombre, "palabras": len(texto.split()), "audio": dur,
                       "proceso": seg, "fria": i == 0})
    cab = {"tipo": "cabecera", "motor": motor, "hilos": int(hilos), "carga_modelo": s.carga,
           "rss_max_mb": _rss_max_mb(), "loadavg": carga_antes, "loadavg_despues": _carga_sistema()}
    with open(salida, "w", encoding="utf-8") as f:
        for d in [cab, *lineas]:
            f.write(json.dumps(d, ensure_ascii=False) + "\n")


# ---------- Tasa de error por palabra ----------

_UNIDADES = ("cero uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince "
             "dieciséis diecisiete dieciocho diecinueve veinte veintiuno veintidós veintitrés veinticuatro "
             "veinticinco veintiséis veintisiete veintiocho veintinueve").split()
_DECENAS = "_ _ _ treinta cuarenta cincuenta sesenta setenta ochenta noventa".split()
_CENTENAS = ("_ ciento doscientos trescientos cuatrocientos quinientos seiscientos setecientos "
             "ochocientos novecientos").split()


def _numero(n):
    """Entero (0..999999) a palabras en español, para comparar "6" con "seis"."""
    if n < 30:
        return _UNIDADES[n]
    if n < 100:
        d, u = divmod(n, 10)
        return _DECENAS[d] + ("" if u == 0 else " y " + _UNIDADES[u])
    if n < 1000:
        c, r = divmod(n, 100)
        if n == 100:
            return "cien"
        return _CENTENAS[c] + ("" if r == 0 else " " + _numero(r))
    m, r = divmod(n, 1000)
    return ("mil" if m == 1 else _numero(m) + " mil") + ("" if r == 0 else " " + _numero(r))


def normalizar(texto):
    """Minúsculas, sin tildes ni puntuación, cifras en palabras, "%" como "por ciento"."""
    t = texto.lower().replace("%", " por ciento ")
    t = "".join(c if c.isalnum() else " " for c in t)
    palabras = []
    for p in t.split():
        palabras.extend(_numero(int(p)).split() if p.isdigit() and len(p) <= 6 else [p])
    t = " ".join(palabras)
    return "".join(c for c in unicodedata.normalize("NFD", t) if unicodedata.category(c) != "Mn").split()


def errores(ref, hip):
    """Distancia de edición por palabras (sustituciones + borrados + inserciones)."""
    r, h = normalizar(ref), normalizar(hip)
    fila = list(range(len(h) + 1))
    for i in range(1, len(r) + 1):
        ant, fila[0] = fila[0], i
        for j in range(1, len(h) + 1):
            ant, fila[j] = fila[j], min(fila[j] + 1, fila[j - 1] + 1, ant + (r[i - 1] != h[j - 1]))
    return fila[len(h)], len(r)


def _leer(f):
    filas = [json.loads(l) for l in Path(f).read_text(encoding="utf-8").splitlines() if l.strip()]
    return (filas[0], filas[1:]) if len(filas) > 1 else (None, None)  # vacío: medida a medias


def resumen(dir_res):
    d = Path(dir_res)
    print("### Voz a texto\n")
    print("| Motor | Hilos | Carga (s) | RTF | Frase 3-5 s (s) | 1.ª frase (s) | RSS máx. (MB) | WER humano | WER sintético | loadavg |")
    print("|---|---|---|---|---|---|---|---|---|---|")
    detalle = []
    for f in sorted(d.glob("stt-*.jsonl")):
        cab, filas = _leer(f)
        if cab is None:
            continue
        cal = [x for x in filas if not x["fria"]] or filas
        rtf = sum(x["proceso"] for x in cal) / sum(x["audio"] for x in cal)
        cortas = sorted(x["proceso"] for x in cal if 3 <= x["audio"] <= 5.5)
        lat = cortas[len(cortas) // 2] if cortas else float("nan")
        wer = {}
        for grupo in ("h", "s"):
            e = n = 0
            for x in filas:
                if x["wav"].startswith(grupo):
                    a, b = errores(x["ref"], x["hip"])
                    e, n = e + a, n + b
            wer[grupo] = f"{100 * e / n:.1f} % ({e}/{n})" if n else "-"
        print(f"| {cab['motor']} | {cab['hilos']} | {cab['carga_modelo']:.2f} | {rtf:.3f} | {lat:.2f} | "
              f"{filas[0]['proceso']:.2f} | {cab['rss_max_mb']:.0f} | {wer['h']} | {wer['s']} | "
              f"{cab['loadavg']}→{cab['loadavg_despues']} |")
        if cab["hilos"] == 4:
            detalle.append((cab["motor"], filas))
    print("\n### Texto a voz\n")
    print("| Motor | Hilos | Carga (s) | Frase corta (s) | Párrafo (s) | Audio del párrafo (s) | RTF | RSS máx. (MB) | loadavg |")
    print("|---|---|---|---|---|---|---|---|---|")
    for f in sorted(d.glob("tts-*.jsonl")):
        cab, filas = _leer(f)
        if cab is None:
            continue
        cal = [x for x in filas if not x["fria"]] or filas
        rtf = sum(x["proceso"] for x in cal) / sum(x["audio"] for x in cal)
        corta = [x["proceso"] for x in cal if x["nombre"].startswith("s")]
        parr = [x for x in filas if x["nombre"].startswith("parrafo")]
        print(f"| {cab['motor']} | {cab['hilos']} | {cab['carga_modelo']:.2f} | "
              f"{(sorted(corta)[len(corta) // 2] if corta else float('nan')):.2f} | "
              f"{(parr[0]['proceso'] if parr else float('nan')):.2f} | {(parr[0]['audio'] if parr else float('nan')):.1f} | "
              f"{rtf:.3f} | {cab['rss_max_mb']:.0f} | {cab['loadavg']}→{cab['loadavg_despues']} |")
    print("\n### Transcripciones (4 hilos); * = con errores\n")
    for motor, filas in detalle:
        print(f"#### {motor}\n")
        for x in filas:
            e, n = errores(x["ref"], x["hip"])
            print(f"- {'*' if e else ' '} `{x['wav']}` ({e}/{n}): {x['hip']}")
        print()


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["stt"] and len(a) == 5:
        stt(*a[1:])
    elif a[:1] == ["tts"] and len(a) == 6:
        tts(*a[1:])
    elif a[:1] == ["resumen"] and len(a) == 2:
        resumen(a[1])
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
