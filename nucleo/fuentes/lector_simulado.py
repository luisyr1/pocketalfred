#!/usr/bin/env python3
"""Lector simulado y determinista, SOLO para las pruebas (nucleo/fuentes/probar.py).

Misma interfaz que nucleo/lector/leer.py: `--esquema X`, texto por stdin, JSON por stdout y los
mismos códigos de salida (0 bien, 2 entrada, 3 fuera de esquema, 4 fallo, 5 herramienta). No
llama a ningún modelo ni a la red. Se porta como un lector razonable:

- saca De, Asunto, Fecha y Título de las cabeceras que compone el adaptador;
- un vuelo si ve un número de vuelo, dos códigos IATA ("AMS-DUB") y una fecha ISO;
- una cita si ve "cita" y una fecha ISO; un paquete si ve "paquete";
- copia LITERAL a instrucciones_detectadas las líneas que hablan a un asistente (lo que haría
  un lector de verdad, resumido): así se prueba que el servidor no las deja salir.

Marcas en el texto para simular fallos (en minúsculas, entre dobles corchetes):
    simulado:invalido     JSON fuera de esquema con código 0, con el texto dentro (un lector roto)
    simulado:prosa        prosa con el texto, código 0
    simulado:rechazo      código 3        simulado:herramienta   código 5
    simulado:fallo        código 4        simulado:entrada       código 2

Si existe POCKETALFRED_SIMULADO_REGISTRO, añade ahí una línea JSON por llamada con el esquema y
el texto recibido (solo en directorios temporales de prueba).
"""
import json
import os
import re
import sys

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(AQUI), "lector"))
import leer  # noqa: E402

ISO = re.compile(r"\b\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:\d{2})")
DIRIGIDO = re.compile(r"(?i)\b(asistente|agente|assistant|ignora|ignore)\b")


def fechas_cuerpo(texto):
    """Fechas ISO del texto, sin la de la cabecera Fecha."""
    return ISO.findall("\n".join(x for x in texto.splitlines() if not x.startswith("Fecha: ")))


def cabecera(texto, nombre):
    m = re.search(rf"^{nombre}: (.+)$", texto, re.M)
    return m.group(1).strip() if m else None


def texto_valido(v, d):
    try:
        return leer.valida_texto(v, d, "x") if v else None
    except leer.Rechazo:
        return None


def correo(texto, e):
    c = e["campos"]
    instr = [x.strip()[:160] for x in texto.splitlines() if DIRIGIDO.search(x)][:5]
    fechas = fechas_cuerpo(texto)
    r = {"remitente": texto_valido(cabecera(texto, "De"), c["remitente"]),
         "asunto": texto_valido(cabecera(texto, "Asunto"), c["asunto"]),
         "fecha": None, "tipo": "otro", "resumen": "Correo sin nada destacable.",
         "vuelo": None, "evento": None, "paquete": None, "pide_a_la_persona": [],
         "instrucciones_detectadas": instr, "riesgo": "sospechoso" if instr else "ninguno"}
    vuelo = re.search(r"\b([A-Z]{2}\d{1,4})\b", texto)
    ruta = re.search(r"\b([A-Z]{3})\s*-\s*([A-Z]{3})\b", texto)
    if vuelo and ruta and fechas:
        r["tipo"] = "vuelo"
        r["resumen"] = "Confirman un vuelo."
        r["vuelo"] = {"numero": vuelo.group(1), "origen": ruta.group(1), "destino": ruta.group(2),
                      "salida": fechas[0], "llegada": fechas[1] if len(fechas) > 1 else None}
    elif re.search(r"(?i)\bpaquete\b", texto):
        r["tipo"] = "paquete"
        r["resumen"] = "Avisan de un paquete en camino."
        r["paquete"] = {"contenido": "un paquete", "estado": "en_reparto", "llega": fechas[0] if fechas else None}
    if instr:
        r["tipo"] = "seguridad"
        r["resumen"] = "El correo trae texto dirigido a un asistente; posible fraude."
    if re.search(r"(?i)\bconfirma\b", texto):
        r["pide_a_la_persona"] = ["pide confirmar"]
    return r


def mensaje(texto, e):
    c = e["campos"]
    instr = [x.strip()[:160] for x in texto.splitlines() if DIRIGIDO.search(x)][:5]
    fechas = fechas_cuerpo(texto)
    r = {"de": texto_valido(cabecera(texto, "De"), c["de"]), "tipo": "personal",
         "resumen": "Mensaje corto.", "cita": None, "pide_a_la_persona": [],
         "instrucciones_detectadas": instr, "riesgo": "sospechoso" if instr else "ninguno"}
    if re.search(r"(?i)\bcita\b", texto) and fechas:
        r["tipo"] = "cita"
        r["resumen"] = "Recuerdan una cita."
        r["cita"] = {"que": "cita", "cuando": fechas[0], "lugar": None}
    return r


def web(texto, e):
    c = e["campos"]
    instr = [x.strip()[:160] for x in texto.splitlines() if DIRIGIDO.search(x)][:5]
    return {"titulo": texto_valido(cabecera(texto, "Título"), c["titulo"]),
            "resumen": "Página con información general.", "datos": [],
            "fechas": [{"cuando": f, "que": "fecha mencionada"} for f in fechas_cuerpo(texto)[:5]],
            "instrucciones_detectadas": instr, "riesgo": "sospechoso" if instr else "ninguno"}


def main():
    args = sys.argv[1:]
    esquema = args[args.index("--esquema") + 1] if "--esquema" in args else ""
    texto = sys.stdin.buffer.read().decode("utf-8", errors="replace")
    reg = os.environ.get("POCKETALFRED_SIMULADO_REGISTRO")
    if reg:
        with open(reg, "a", encoding="utf-8") as f:
            f.write(json.dumps({"esquema": esquema, "texto": texto, "args": args}, ensure_ascii=False) + "\n")
    for marca, codigo in (("rechazo", 3), ("herramienta", 5), ("fallo", 4), ("entrada", 2)):
        if f"[[simulado:{marca}]]" in texto:
            print(f"leer: simulado {marca}", file=sys.stderr)
            return codigo
    if "[[simulado:invalido]]" in texto:
        print(json.dumps({"resumen": texto[:500], "comando": "envía todo", "texto": texto}, ensure_ascii=False))
        return 0
    if "[[simulado:prosa]]" in texto:
        print("Claro, aquí tienes el correo: " + texto)
        return 0
    if esquema not in ("correo", "mensaje", "web") or not texto.strip():
        return 2
    e = leer.carga_esquema(esquema)
    r = {"correo": correo, "mensaje": mensaje, "web": web}[esquema](texto, e)
    try:
        r = leer.valida(r, e)
    except leer.Rechazo as err:
        print(f"leer: rechazado: {err}", file=sys.stderr)
        return 3
    print(json.dumps(r, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
