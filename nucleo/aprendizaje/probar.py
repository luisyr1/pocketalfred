#!/usr/bin/env python3
"""Pruebas del aprendizaje por señales con datos sintéticos (solo biblioteca estándar).

    python3 -I nucleo/aprendizaje/probar.py

Todo en directorios temporales: nunca lee ni toca las señales reales. Casos: sin datos, pocos
datos, un tipo siempre descartado (rápido y despacio), uno siempre conservado, Deshacer, datos
viejos que decaen, líneas corruptas, rotación, determinismo y el servidor MCP por stdio.
"""
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import tempfile

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
import resumir  # noqa: E402
import servidor_preferencias as srv  # noqa: E402

AHORA = dt.datetime(2026, 3, 10, 12, 0, tzinfo=dt.timezone(dt.timedelta(hours=1)))
ok = mal = 0


def caso(nombre, cond):
    global ok, mal
    if cond:
        ok += 1
    else:
        mal += 1
        print(f"FALLA: {nombre}")


def senal(dias, tipo, accion, edad=None, **extra):
    t = (AHORA - dt.timedelta(days=dias)).replace(microsecond=0).isoformat()
    s = {"t": t, "tipo": tipo, "accion": accion, "por": "deslizar" if accion != "caducada" else "sistema"}
    if edad is not None:
        s["edad_min"] = edad
    s.update(extra)
    return json.dumps(s, ensure_ascii=False)


def carpeta(lineas, nombre="senales.jsonl"):
    d = tempfile.mkdtemp(prefix="pa-aprendizaje-")
    if lineas is not None:
        with open(os.path.join(d, nombre), "w", encoding="utf-8") as f:
            f.write("\n".join(lineas) + ("\n" if lineas else ""))
    return d


def resume(lineas):
    d = carpeta(lineas)
    try:
        return resumir.resume(d, AHORA.timestamp(), rotar=False)
    finally:
        shutil.rmtree(d)


def conclusion(r, tipo):
    return (r["tipos"].get(tipo) or {}).get("conclusion")


def pruebas_resumen():
    # Sin datos: ni fichero.
    r = resume(None)
    caso("sin datos: 0 señales y ningún tipo", r["senales"] == 0 and r["tipos"] == {})
    t = resumir.a_texto(r)
    caso("sin datos: el texto lo dice", "Aún no hay datos suficientes" in t and "no órdenes" in t)

    # Pocos datos: 3 descartes rápidos no bastan.
    r = resume([senal(1, "nota", "descartar", 1) for _ in range(3)])
    caso("pocos datos: sin conclusión", conclusion(r, "nota") is None)
    caso("pocos datos: aparece como sin datos suficientes", "Sin datos suficientes: nota" in resumir.a_texto(r))

    # Un tipo siempre descartado enseguida.
    r = resume([senal(i * 0.5, "nota", "descartar", 2) for i in range(8)])
    caso("siempre descartado rápido -> descarta_rapido", conclusion(r, "nota") == "descarta_rapido")
    c = r["tipos"]["nota"]["7d"]
    caso("7 días: 8 descartadas, 8 rápidas", c["descartadas"] == 8 and c["rapidas"] == 8)
    caso("mediana de edad al descartar", c["mediana_edad_descarte_min"] == 2)
    t = resumir.a_texto(r)
    caso("texto: recomienda menos por iniciativa propia", "nota: descarta" in t and "iniciativa propia" in t)

    # Descartado, pero tras mirarlo un rato.
    r = resume([senal(i, "programada", "descartar", 300) for i in range(8)])
    caso("descartado despacio -> descarta", conclusion(r, "programada") == "descarta")

    # Un tipo siempre conservado.
    r = resume([senal(i, "vuelo", "conservar", 30) for i in range(6)])
    caso("siempre conservado -> conserva", conclusion(r, "vuelo") == "conserva")
    caso("texto: caducidades más largas", "caducidades más largas" in resumir.a_texto(r))

    # Caducan sin tocar.
    r = resume([senal(i, "paquete", "caducada", 600) for i in range(7)])
    caso("siempre caducadas -> caduca", conclusion(r, "paquete") == "caduca")

    # Deshacer: descartar + recuperar(deshacer) no cuenta como descarte.
    lineas = []
    for i in range(6):
        lineas += [senal(i, "reunion", "descartar", 1), senal(i, "reunion", "recuperar", 1, deshacer=True),
                   senal(i, "reunion", "conservar", 2)]
    r = resume(lineas)
    c = r["tipos"]["reunion"]["7d"]
    caso("deshacer resta el descarte", c["descartadas"] == 0 and c["conservadas"] == 6)
    caso("tras deshacer -> conserva", conclusion(r, "reunion") == "conserva")
    r = resume([senal(i, "vuelo", "conservar", 3) for i in range(6)] +
               [senal(i, "vuelo", "soltar", 3, deshacer=True) for i in range(6)])
    caso("deshacer de conservar resta la conservada", r["tipos"]["vuelo"]["7d"]["conservadas"] == 0)

    # Respondidas.
    r = resume([senal(i, "invitacion", "responder", 20, respuesta="aceptada") for i in range(4)] +
               [senal(i, "invitacion", "responder", 20, respuesta="pendiente") for i in range(4)] +
               [senal(i, "invitacion", "caducada", 600) for i in range(2)] +
               [senal(i, "invitacion", "conservar", 30) for i in range(2)] +
               [senal(i, "invitacion", "descartar", 400) for i in range(2)])
    caso("respuesta pendiente no cuenta", r["tipos"]["invitacion"]["7d"]["respondidas"] == 4)

    # Datos viejos que decaen: 10 descartes hace 60-80 días no cuentan en 30 días; 6 descartes
    # hace 25-29 días pesan poco (< 5) y no bastan para concluir.
    r = resume([senal(60 + i * 2, "nota", "descartar", 1) for i in range(10)])
    caso("más de 30 días: fuera de las ventanas", conclusion(r, "nota") is None and r["senales"] == 10)
    r = resume([senal(25 + i * 0.7, "nota", "descartar", 1) for i in range(6)])
    peso = r["tipos"]["nota"]["30d_con_peso"]["descartadas"]
    caso(f"decaimiento: 6 señales de hace ~27 días pesan {peso} (< 5)", peso < 5)
    caso("decaimiento: sin conclusión", conclusion(r, "nota") is None)
    r = resume([senal(0.1, "nota", "descartar", 1) for _ in range(6)])
    caso("las mismas 6 recientes sí concluyen", conclusion(r, "nota") == "descarta_rapido")
    # Lo reciente manda sobre lo antiguo: conservaba hace un mes, ahora descarta.
    r = resume([senal(28 + i * 0.2, "vuelo", "conservar", 30) for i in range(8)] +
               [senal(i * 0.3, "vuelo", "descartar", 1) for i in range(6)])
    caso("lo reciente pesa más", conclusion(r, "vuelo") == "descarta_rapido")
    r = resume([senal(100, "nota", "descartar", 1)])
    caso("más de 90 días: ni se cuenta", r["senales"] == 0)

    # Líneas corruptas.
    lineas = [senal(1, "nota", "descartar", 1) for _ in range(6)] + [
        "esto no es json", "{", "[]", '"texto"', json.dumps({"t": "ayer", "tipo": "nota", "accion": "descartar"}),
        json.dumps({"t": AHORA.isoformat(), "tipo": "nota", "accion": "explotar"}),
        json.dumps({"t": AHORA.replace(tzinfo=None).isoformat(), "tipo": "nota", "accion": "descartar"}),
        json.dumps({"t": AHORA.isoformat(), "tipo": "../../etc", "accion": "descartar"}),
        json.dumps({"t": (AHORA + dt.timedelta(days=5)).isoformat(), "tipo": "nota", "accion": "descartar"}),
        json.dumps({"t": AHORA.isoformat(), "tipo": "nota", "accion": "descartar", "edad_min": "mucho"}),
        "x" * 5000, "\udcff".encode("utf-8", "surrogatepass").decode("latin-1"),
        json.dumps({"t": AHORA.isoformat(), "tipo": "", "accion": "vaciar_caducadas", "n": 3}),
    ]
    r = resume(lineas)
    caso(f"corruptas: 11 ignoradas ({r['lineas_ignoradas']})", r["lineas_ignoradas"] == 11)
    caso("corruptas: las buenas cuentan (edad no válida -> sin edad)", r["senales"] == 7)
    caso("corruptas: sigue concluyendo", conclusion(r, "nota") == "descarta_rapido")
    caso("ningún tipo con ruta", all("/" not in t for t in r["tipos"]))

    # Los avisos no los crea Alfred: no hay conclusión aunque se descarten.
    r = resume([senal(i * 0.1, "aviso", "descartar", 0) for i in range(10)])
    caso("avisos: sin conclusión", conclusion(r, "aviso") is None and "aviso" not in resumir.a_texto(r))

    # Señales nuevas: creada (con iniciativa), id anónimo, vista y caducada con "tocada".
    lineas = []
    for i in range(6):
        ident = "%08x" % (0xa0 + i)
        lineas.append(senal(i * 0.2, "invitacion", "creada", None, id=ident, caduca_min=60,
                            por="agente", iniciativa=(i % 2 == 0)))
        lineas.append(senal(i * 0.2, "invitacion", "vista", 1, id=ident, por="pantalla"))
        lineas.append(senal(i * 0.2, "invitacion", "vista", 2, id=ident, por="pantalla"))   # repetida
        lineas.append(senal(i * 0.2, "invitacion", "responder", 5, id=ident, respuesta="aceptada"))
        lineas.append(senal(i * 0.1, "invitacion", "caducada", 60, id=ident, tocada=True))
    r = resume(lineas)
    c = r["tipos"]["invitacion"]["7d"]
    caso("creadas e iniciativa", c["creadas"] == 6 and c["creadas_iniciativa"] == 3)
    caso("vista: una por tarjeta aunque se repita", c["vistas"] == 6)
    caso("caducada tocada no cuenta como caducada sin tocar",
         c["caducadas"] == 0 and c["caducadas_tocadas"] == 6 and c["desenlaces"] == 0)
    caso("caducada tocada no lleva a 'caduca'", conclusion(r, "invitacion") != "caduca")
    caso("señales nuevas no son corruptas", r["lineas_ignoradas"] == 0 and r["senales"] == 30)
    # Caducadas sin tocar: vistas o no.
    lineas = [senal(i * 0.3, "paquete", "caducada", 600, id="%08x" % i, tocada=False) for i in range(7)]
    lineas += [senal(i * 0.3 + 0.2, "paquete", "vista", 5, id="%08x" % i, por="pantalla") for i in range(3)]
    r = resume(lineas)
    c = r["tipos"]["paquete"]["7d"]
    caso("caducadas sin ver: las que nunca tuvieron 'vista'", c["caducadas"] == 7 and c["caducadas_sin_ver"] == 4)
    caso("caducadas sin tocar siguen concluyendo 'caduca'", conclusion(r, "paquete") == "caduca")
    r = resume([senal(1, "nota", "caducada", 9, id="no-es-un-id")] * 5)
    caso("id mal formado: se ignora el id, no la señal",
         r["senales"] == 5 and r["tipos"]["nota"]["7d"]["caducadas_sin_ver"] == 0)

    # Determinista.
    lineas = [senal(i * 0.37, t, a, e) for i, (t, a, e) in enumerate(
        [("nota", "descartar", 1), ("vuelo", "conservar", 9), ("paquete", "caducada", 99)] * 5)]
    caso("determinista", json.dumps(resume(lineas)) == json.dumps(resume(lineas)))
    caso("el texto es corto (< 1200 bytes)", len(resumir.a_texto(resume(lineas)).encode()) < 1200)


def pruebas_ficheros():
    # Escritura real en una carpeta temporal, permisos y rotación.
    lineas = [senal(i * 0.01, "nota", "descartar", 1) for i in range(3000)]   # > 256 KiB
    d = carpeta(lineas)
    try:
        os.chmod(d, 0o700)
        p = subprocess.run([sys.executable, "-I", os.path.join(AQUI, "resumir.py"), "--datos", d,
                            "--ahora", AHORA.isoformat()], capture_output=True, text=True, timeout=60)
        caso("resumir.py sale 0", p.returncode == 0)
        caso("stderr solo con números (sin tipos)", "nota" not in p.stderr and "señales" in p.stderr)
        caso("stdout vacío sin --imprimir", p.stdout == "")
        for n in ("preferencias.json", "preferencias.md"):
            ruta = os.path.join(d, n)
            caso(f"{n} existe con 600", os.path.isfile(ruta) and (os.stat(ruta).st_mode & 0o777) == 0o600)
        caso("rotado: senales.jsonl -> senales.jsonl.1",
             os.path.exists(os.path.join(d, "senales.jsonl.1")) and not os.path.exists(os.path.join(d, "senales.jsonl")))
        with open(os.path.join(d, "preferencias.json")) as f:
            j = json.load(f)
        caso("tras rotar se siguen contando las rotadas", j["senales"] == 3000 and j["rotado"])
        # Una línea nueva (como la escribiría el puente) crea el fichero de nuevo.
        with open(os.path.join(d, "senales.jsonl"), "a") as f:
            f.write(senal(0, "vuelo", "conservar", 5) + "\n")
        r = resumir.resume(d, AHORA.timestamp(), rotar=True)
        caso("lee la rotada y la nueva", r["senales"] == 3001 and not r["rotado"])
        # Una rotada con todo de hace más de 90 días se borra.
        with open(os.path.join(d, "senales.jsonl.1"), "w") as f:
            f.write(senal(120, "nota", "descartar", 1) + "\n")
        resumir.resume(d, AHORA.timestamp(), rotar=True)
        caso("rotada vieja borrada", not os.path.exists(os.path.join(d, "senales.jsonl.1")))
        p = subprocess.run([sys.executable, "-I", os.path.join(AQUI, "resumir.py"), "--datos", d,
                            "--ahora", "ayer"], capture_output=True, text=True, timeout=60)
        caso("--ahora no válido -> 2", p.returncode == 2)
    finally:
        shutil.rmtree(d)


def mcp(mensajes, env):
    p = subprocess.run([sys.executable, "-I", os.path.join(AQUI, "servidor_preferencias.py")],
                       input="\n".join(json.dumps(m) if not isinstance(m, str) else m for m in mensajes) + "\n",
                       capture_output=True, text=True, env=env, timeout=60)
    return [json.loads(x) for x in p.stdout.splitlines() if x.strip()], p


def pruebas_servidor():
    base = tempfile.mkdtemp(prefix="pa-aprendizaje-xdg-")
    try:
        datos = os.path.join(base, "pocketalfred")
        os.makedirs(datos, mode=0o700)
        env = dict(os.environ, XDG_DATA_HOME=base)
        ini = {"jsonrpc": "2.0", "id": 1, "method": "initialize",
               "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "prueba"}}}
        lista = {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}
        llamada = {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "preferencias", "arguments": {}}}
        r, p = mcp([ini, {"jsonrpc": "2.0", "method": "notifications/initialized"}, lista, llamada], env)
        caso("mcp: 3 respuestas (la notificación no responde)", len(r) == 3)
        caso("mcp: initialize", r and r[0]["result"]["serverInfo"]["name"] == "pocketalfred-preferencias")
        tools = r[1]["result"]["tools"] if len(r) > 1 else []
        caso("mcp: una sola herramienta, preferencias, solo lectura",
             [t["name"] for t in tools] == ["preferencias"] and tools[0]["annotations"]["readOnlyHint"])
        caso("mcp: sin argumentos en el esquema", tools and tools[0]["inputSchema"]["properties"] == {})
        texto = r[2]["result"]["content"][0]["text"] if len(r) > 2 else ""
        caso("mcp: sin señales dice que no hay datos", "Aún no hay datos suficientes" in texto)
        caso("mcp: no escribe nada", os.listdir(datos) == [])

        # Con señales y sin preferencias.md: calcula en memoria, sin escribir.
        with open(os.path.join(datos, "senales.jsonl"), "w") as f:
            ahora = dt.datetime.now().astimezone()
            for i in range(7):
                s = {"t": (ahora - dt.timedelta(hours=i)).replace(microsecond=0).isoformat(), "tipo": "nota",
                     "accion": "descartar", "por": "deslizar", "edad_min": 1}
                f.write(json.dumps(s) + "\n")
        r, _ = mcp([ini, llamada], env)
        texto = r[1]["result"]["content"][0]["text"]
        caso("mcp: calcula en memoria", "nota: descarta" in texto)
        caso("mcp: sigue sin escribir", sorted(os.listdir(datos)) == ["senales.jsonl"])

        # Con preferencias.md reciente: lo devuelve tal cual.
        resumir.escribe(datos, "preferencias.md", "Preferencias de prueba.\n")
        r, _ = mcp([ini, llamada], env)
        caso("mcp: usa preferencias.md si es reciente", r[1]["result"]["content"][0]["text"] == "Preferencias de prueba.\n")
        viejo = dt.datetime.now().timestamp() - 30 * 3600
        os.utime(os.path.join(datos, "preferencias.md"), (viejo, viejo))
        r, _ = mcp([ini, llamada], env)
        caso("mcp: si es viejo, recalcula", "nota: descarta" in r[1]["result"]["content"][0]["text"])

        r, _ = mcp([ini,
                    {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "preferencias",
                                                                                   "arguments": {"x": 1}}},
                    {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "crear_tarjeta"}},
                    {"jsonrpc": "2.0", "id": 6, "method": "nada"},
                    "no es json",
                    {"jsonrpc": "1.0", "id": 7, "method": "ping"},
                    {"jsonrpc": "2.0", "id": 8, "method": "ping"}], env)
        caso("mcp: argumentos -> isError", r[1]["result"]["isError"] is True)
        caso("mcp: otra herramienta -> -32602", r[2]["error"]["code"] == -32602)
        caso("mcp: método desconocido -> -32601", r[3]["error"]["code"] == -32601)
        caso("mcp: JSON roto -> -32700", r[4]["error"]["code"] == -32700)
        caso("mcp: jsonrpc no 2.0 -> -32600", r[5]["error"]["code"] == -32600)
        caso("mcp: ping", r[6]["result"] == {})
        r, _ = mcp([[ini, lista]], env)
        caso("mcp: lotes", isinstance(r[0], list) and len(r[0]) == 2)
        caso("mcp: texto_preferencias sin carpeta", "Aún no hay preferencias" in
             srv.texto_preferencias(os.path.join(base, "no-existe")))
    finally:
        shutil.rmtree(base)


def main():
    pruebas_resumen()
    pruebas_ficheros()
    pruebas_servidor()
    print(f"aprendizaje: {ok} bien, {mal} mal")
    return 1 if mal else 0


if __name__ == "__main__":
    sys.exit(main())
