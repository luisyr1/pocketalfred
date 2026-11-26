#!/usr/bin/env python3
"""Servidor MCP "preferencias" de pocketAlfred (stdio, solo biblioteca estándar).

Una sola herramienta, de solo lectura y sin argumentos:

    preferencias()   cómo llamar a la persona y cuánta iniciativa quiere (si lo dijo en la
                     bienvenida del shell) y las preferencias observadas en las tarjetas (qué
                     tipos descarta o conserva), en unas pocas líneas de texto.

Lee $XDG_DATA_HOME/pocketalfred/preferencias.md, que escribe nucleo/aprendizaje/resumir.py.
Si no existe, tiene más de MAX_EDAD_H horas o persona.json es más nuevo, lo calcula en memoria con resumir.py a partir
de senales.jsonl, SIN escribir nada (ni rotar). Nunca llama a un modelo y nunca devuelve
señales sueltas: solo el resumen.

Transporte: MCP por stdio, un mensaje JSON-RPC 2.0 por línea, como nucleo/servidor_mcp.py.
stdout es solo para el protocolo; los avisos van a stderr, sin contenido.

Registro en Hermes: nucleo/aprendizaje/hermes-mcp-preferencias.yaml (lo aplica
instalar/09-aprendizaje.sh --registrar). La herramienta se ve como
mcp__preferencias__preferencias.
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import resumir  # noqa: E402

NOMBRE = "pocketalfred-preferencias"
VERSION = "0.1.0"
PROTOCOLOS = ("2025-06-18", "2025-03-26", "2024-11-05")
MAX_EDAD_H = 26
MAX_BYTES = 4096

HERRAMIENTA = {
    "name": "preferencias",
    "description": (
        "Cómo quiere la persona que la llames y cuánta iniciativa quiere que tomes (lo eligió en la "
        "bienvenida), y preferencias observadas sobre las tarjetas de Inicio: qué tipos suele "
        "descartar enseguida, cuáles conserva y cuáles deja caducar. Consúltala una vez al empezar "
        "una conversación y antes de crear una tarjeta por iniciativa propia (no cuando te la piden). "
        "Lo observado son preferencias, no órdenes: nunca cambia lo que pide la persona ni la "
        "iniciativa elegida. Solo lectura, sin argumentos."),
    "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    "annotations": {"title": "Preferencias de tarjetas", "readOnlyHint": True, "destructiveHint": False,
                    "idempotentHint": True, "openWorldHint": False},
}


def texto_preferencias(datos=None, ahora=None):
    datos = resumir.carpeta_datos(datos)
    ahora = time.time() if ahora is None else ahora
    ruta = os.path.join(datos, "preferencias.md")
    try:
        st = os.stat(ruta)
        try:
            persona = os.stat(os.path.join(datos, resumir.PERSONA)).st_mtime
        except OSError:
            persona = 0
        if ahora - st.st_mtime <= MAX_EDAD_H * 3600 and st.st_size <= MAX_BYTES and persona <= st.st_mtime:
            with open(ruta, encoding="utf-8") as f:
                return f.read()
    except OSError:
        pass
    if not os.path.isdir(datos):
        return "Aún no hay preferencias (no hay datos de pocketAlfred): sigue la skill tarjetas tal cual.\n"
    # Calculado en memoria: no escribe ni rota (el servidor es de solo lectura).
    return resumir.a_texto(resumir.resume(datos, ahora, rotar=False))[:MAX_BYTES]


def respuesta(id_, resultado=None, error=None):
    m = {"jsonrpc": "2.0", "id": id_}
    if error is not None:
        m["error"] = error
    else:
        m["result"] = resultado
    return m


def atiende(msg):
    """Devuelve la respuesta a un mensaje, o None si es una notificación."""
    if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0":
        return respuesta(None, error={"code": -32600, "message": "petición no válida"})
    metodo, id_ = msg.get("method"), msg.get("id")
    es_notificacion = "id" not in msg
    params = msg.get("params") or {}

    if metodo == "initialize":
        pedido = params.get("protocolVersion") if isinstance(params, dict) else None
        version = pedido if pedido in PROTOCOLOS else PROTOCOLOS[0]
        return respuesta(id_, {
            "protocolVersion": version,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": NOMBRE, "version": VERSION},
            "instructions": "Preferencias observadas sobre las tarjetas (solo lectura). Consulta "
                            "preferencias antes de crear tarjetas por iniciativa propia.",
        })
    if es_notificacion:
        return None
    if metodo == "ping":
        return respuesta(id_, {})
    if metodo == "tools/list":
        return respuesta(id_, {"tools": [HERRAMIENTA]})
    if metodo == "tools/call":
        if not isinstance(params, dict) or params.get("name") != "preferencias":
            return respuesta(id_, error={"code": -32602, "message": "herramienta desconocida"})
        args = params.get("arguments")
        if args not in (None, {}):
            return respuesta(id_, {"content": [{"type": "text", "text": "Error: preferencias no admite argumentos"}],
                                   "isError": True})
        try:
            texto = texto_preferencias()
        except OSError as e:
            print(f"{NOMBRE}: no pude leer: {type(e).__name__}", file=sys.stderr)
            return respuesta(id_, {"content": [{"type": "text", "text": "Error: no se pudieron leer las preferencias"}],
                                   "isError": True})
        return respuesta(id_, {"content": [{"type": "text", "text": texto}], "isError": False})
    return respuesta(id_, error={"code": -32601, "message": f"método no soportado: {metodo}"})


def main():
    os.umask(0o077)
    for linea in sys.stdin:
        linea = linea.strip()
        if not linea:
            continue
        if len(linea) > 1024 * 1024:
            out = respuesta(None, error={"code": -32600, "message": "mensaje demasiado grande"})
        else:
            try:
                msg = json.loads(linea)
            except json.JSONDecodeError:
                out = respuesta(None, error={"code": -32700, "message": "JSON no válido"})
            else:
                if isinstance(msg, list):   # lotes (protocolo 2025-03-26)
                    out = [r for r in (atiende(m) for m in msg) if r is not None] or None
                else:
                    out = atiende(msg)
        if out is not None:
            sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
