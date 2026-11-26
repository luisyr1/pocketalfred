#!/usr/bin/env python3
"""Cliente MCP mínimo por stdio para probar nucleo/servidor_mcp.py.

Arranca el servidor como subproceso, hace el saludo MCP (initialize +
notifications/initialized), lista herramientas, crea tarjetas válidas,
intenta varias no válidas (campos fuera de la lista de su tipo, obligatorios
que faltan, fechas sin zona...) y comprueba en disco el resultado. Prueba
también anotar_en_dia (línea de tiempo Tu día), la entrada que crear_tarjeta
anota sola cuando la tarjeta tiene hora propia, y listar_apps y abrir_app
contra un catálogo falso (validación estricta de identificadores).

    probar_mcp.py                 # usa un XDG_DATA_HOME temporal y lo borra
    probar_mcp.py --real          # escribe en el directorio de tarjetas de
                                  # verdad una tarjeta "nota" que caduca en 2 min

Sale con 0 si todo va bien.
"""
import datetime as dt
import hashlib
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile

AQUI = os.path.dirname(os.path.abspath(__file__))


class Cliente:
    def __init__(self, env):
        self.p = subprocess.Popen([sys.executable, "-I", os.path.join(AQUI, "servidor_mcp.py")],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True)
        self.n = 0

    def envia(self, metodo, params=None, notificacion=False):
        m = {"jsonrpc": "2.0", "method": metodo}
        if params is not None:
            m["params"] = params
        if not notificacion:
            self.n += 1
            m["id"] = self.n
        self.p.stdin.write(json.dumps(m) + "\n")
        self.p.stdin.flush()
        if notificacion:
            return None
        r = json.loads(self.p.stdout.readline())
        assert r.get("id") == self.n, r
        return r

    def llama(self, args, herramienta="crear_tarjeta"):
        return self.envia("tools/call", {"name": herramienta, "arguments": args})["result"]

    def cierra(self):
        self.p.stdin.close()
        return self.p.wait(timeout=5)


def comprueba(cond, texto):
    print(("ok   " if cond else "FALLO"), texto)
    if not cond:
        comprueba.fallos += 1


comprueba.fallos = 0


def prueba_dia(c, carpeta, carpeta_dia):
    """anotar_en_dia y la entrada automática de crear_tarjeta."""
    # Las tarjetas de arriba son de enero: fuera de la ventana del día, sin entrada.
    comprueba(not os.path.isdir(carpeta_dia) or not os.listdir(carpeta_dia),
              "tarjetas con hora lejana no anotan nada en el día")
    ahora = dt.datetime.now().astimezone().replace(microsecond=0)
    iso = lambda h: (ahora + dt.timedelta(hours=h)).isoformat()  # noqa: E731
    r = c.llama({"tipo": "reunion", "titulo": "Revisión semanal", "caduca_en_minutos": 300,
                 "campos": {"inicio": iso(2), "lugar": "Sala 2"}})
    sc = r["structuredContent"]
    comprueba(r["isError"] is False and "dia" in sc, "crear_tarjeta con hora propia anota en el día")
    with open(os.path.join(carpeta_dia, sc["dia"]), encoding="utf-8") as f:
        e = json.load(f)
    comprueba(e["origen"] == "yo" and e["tarjeta"] == sc["fichero"] and e["estado"] == "previsto"
              and e["detalle"] == "Sala 2", "la entrada automática apunta a su tarjeta")
    r = c.llama({"tipo": "nota", "titulo": "Sin hora", "caduca_en_minutos": 30, "campos": {"texto": "x"}})
    comprueba("dia" not in r["structuredContent"], "una nota no anota nada")

    r = c.llama({"hora": iso(-0.3), "titulo": "Resumen del correo", "origen": "agente", "agente": "Lector",
                 "estado": "en_curso", "progreso": 40}, "anotar_en_dia")
    comprueba(r["isError"] is False, "anotar_en_dia válida: " + r["content"][0]["text"])
    nombre = r["structuredContent"]["fichero"]
    ruta = os.path.join(carpeta_dia, nombre)
    comprueba(stat.S_IMODE(os.stat(ruta).st_mode) == 0o600
              and stat.S_IMODE(os.stat(carpeta_dia).st_mode) == 0o700, "día: fichero 600 y directorio 700")
    r = c.llama({"hora": iso(-0.3), "titulo": "Resumen del correo", "origen": "agente", "agente": "Lector",
                 "estado": "hecho", "entrada": nombre}, "anotar_en_dia")
    with open(ruta, encoding="utf-8") as f:
        e = json.load(f)
    comprueba(r["structuredContent"]["actualizada"] and e["estado"] == "hecho" and "progreso" not in e,
              "anotar_en_dia actualiza una entrada existente")
    r = c.llama({"hora": iso(1), "titulo": "Ir al gimnasio", "origen": "yo"}, "anotar_en_dia")
    comprueba(r["structuredContent"]["estado"] == "previsto", "estado por defecto: previsto si es futura")
    total = len(os.listdir(carpeta_dia))

    malas = {
        "sin hora": {"titulo": "x", "origen": "yo"},
        "hora sin zona": {"hora": ahora.strftime("%Y-%m-%dT%H:%M:%S"), "titulo": "x", "origen": "yo"},
        "hora lejana": {"hora": iso(24 * 60), "titulo": "x", "origen": "yo"},
        "hora muy pasada": {"hora": iso(-24 * 5), "titulo": "x", "origen": "yo"},
        "origen raro": {"hora": iso(1), "titulo": "x", "origen": "jefe"},
        "agente con origen yo": {"hora": iso(1), "titulo": "x", "origen": "yo", "agente": "Lector"},
        "agente largo": {"hora": iso(1), "titulo": "x", "origen": "agente", "agente": "a" * 40},
        "estado raro": {"hora": iso(1), "titulo": "x", "origen": "yo", "estado": "quizá"},
        "progreso sin en_curso": {"hora": iso(1), "titulo": "x", "origen": "agente", "progreso": 50},
        "progreso fuera de rango": {"hora": iso(1), "titulo": "x", "origen": "agente", "estado": "en_curso",
                                    "progreso": 120},
        "tarjeta con ruta": {"hora": iso(1), "titulo": "x", "origen": "yo", "tarjeta": "../../etc/passwd"},
        "entrada que no existe": {"hora": iso(1), "titulo": "x", "origen": "yo",
                                  "entrada": "20260101T000000Z-dia-00000000.json"},
        "entrada con ruta": {"hora": iso(1), "titulo": "x", "origen": "yo", "entrada": "../tarjetas/x.json"},
        "argumento de más": {"hora": iso(1), "titulo": "x", "origen": "yo", "fichero": "/tmp/x"},
        "título vacío": {"hora": iso(1), "titulo": " ", "origen": "yo"},
        "detalle largo": {"hora": iso(1), "titulo": "x", "origen": "yo", "detalle": "y" * 400},
    }
    for nombre_caso, args in malas.items():
        comprueba(c.llama(args, "anotar_en_dia")["isError"] is True, "día: rechaza " + nombre_caso)
    comprueba(len(os.listdir(carpeta_dia)) == total and not [n for n in os.listdir(carpeta_dia) if n.endswith(".tmp")],
              "día: los rechazos no dejan ficheros")


def prueba_apps(c, run):
    """listar_apps y abrir_app contra un catálogo falso en un runtime dir temporal."""
    pa = os.path.join(run, "pocketalfred")
    r = c.llama({}, "listar_apps")
    comprueba(r["isError"] is True and "sesión" in r["content"][0]["text"], "listar_apps sin catálogo: error claro")
    os.makedirs(os.path.join(pa, "ordenes"), mode=0o700)
    catalogo = {"version": 1, "apps": [
        {"id": "org.example.Calculadora", "tipo": "app", "nombre": "Calculadora", "descripcion": "secreta",
         "icono": "/usr/share/icons/x.svg", "veces": 3, "ultima": "2026-01-16T10:00:00+01:00", "claves": []},
        {"id": "creacion:contador", "tipo": "creacion", "nombre": "Contador\u0007 de vasos", "veces": 0},
        {"id": "../../etc/passwd", "tipo": "app", "nombre": "Mala"},
        {"id": "org.example.Malo;rm", "tipo": "app", "nombre": "Mala"},
    ]}
    with open(os.path.join(pa, "apps.json"), "w", encoding="utf-8") as f:
        json.dump(catalogo, f)
    r = c.llama({}, "listar_apps")
    sc = r.get("structuredContent", {})
    comprueba(r["isError"] is False and sc.get("apps") == [{"id": "org.example.Calculadora", "nombre": "Calculadora"}],
              "listar_apps: solo nombre e id, sin los ids raros del fichero")
    comprueba(sc.get("creaciones") == [{"id": "creacion:contador", "nombre": "Contador de vasos"}],
              "listar_apps: creaciones aparte y sin caracteres de control")
    comprueba(all(x not in json.dumps(r) for x in ("secreta", "veces", "ultima", "icons")),
              "listar_apps no deja ver descripción, uso ni rutas")
    comprueba(c.llama({"filtro": "x"}, "listar_apps")["isError"] is True, "listar_apps rechaza argumentos")
    buzon = os.path.join(pa, "ordenes")
    r = c.llama({"id": "org.example.Calculadora"}, "abrir_app")
    ordenes = [n for n in os.listdir(buzon) if n.endswith(".json")]
    comprueba(r["isError"] is False and len(ordenes) == 1, "abrir_app válida deja una orden: " + r["content"][0]["text"])
    with open(os.path.join(buzon, ordenes[0]), encoding="utf-8") as f:
        o = json.load(f)
    comprueba(o == {"accion": "lanzar_app", "app": "org.example.Calculadora"}, "la orden lleva solo acción e id")
    comprueba(stat.S_IMODE(os.stat(os.path.join(buzon, ordenes[0])).st_mode) == 0o600, "orden 600")
    malas = {
        "id que no está en el catálogo": {"id": "org.example.Otra"},
        "id con ruta": {"id": "../../etc/passwd"},
        "id con punto y coma": {"id": "org.example.Malo;rm"},
        "comando libre": {"id": "sh -c 'rm -rf ~'"},
        "argumento de más": {"id": "org.example.Calculadora", "comando": "xterm"},
        "id no texto": {"id": ["org.example.Calculadora"]},
        "sin id": {},
        "id larguísimo": {"id": "a" * 300},
    }
    for nombre, args in malas.items():
        comprueba(c.llama(args, "abrir_app")["isError"] is True, "abrir_app rechaza " + nombre)
    comprueba(len([n for n in os.listdir(buzon) if not n.startswith(".")]) == 1, "los rechazos no dejan órdenes")
    shutil.rmtree(buzon)
    r = c.llama({"id": "org.example.Calculadora"}, "abrir_app")
    comprueba(r["isError"] is True, "abrir_app sin ayudante (sin buzón): error")


def main():
    real = "--real" in sys.argv
    env = dict(os.environ)
    temporal = None
    if not real:
        temporal = tempfile.mkdtemp(prefix="pa-mcp-")
        env["XDG_DATA_HOME"] = temporal
        env["XDG_RUNTIME_DIR"] = os.path.join(temporal, "run")
        os.makedirs(env["XDG_RUNTIME_DIR"], mode=0o700)
    base = env.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    carpeta = os.path.join(base, "pocketalfred", "tarjetas")
    carpeta_dia = os.path.join(base, "pocketalfred", "dia")
    antes = set(os.listdir(carpeta)) if os.path.isdir(carpeta) else set()

    c = Cliente(env)
    try:
        r = c.envia("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                   "clientInfo": {"name": "probar_mcp", "version": "0"}})
        comprueba(r["result"]["serverInfo"]["name"] == "pocketalfred-telefono", "initialize")
        c.envia("notifications/initialized", notificacion=True)
        herramientas = c.envia("tools/list")["result"]["tools"]
        comprueba([h["name"] for h in herramientas] == ["crear_tarjeta", "anotar_en_dia", "listar_apps", "abrir_app"],
                  "tools/list")

        if real:
            res = c.llama({"tipo": "nota", "titulo": "Prueba del servidor MCP",
                           "campos": {"texto": "Creada por nucleo/probar_mcp.py", "origen": "MCP stdio"},
                           "caduca_en_minutos": 2})
        else:
            res = c.llama({"tipo": "vuelo", "titulo": "Vuelo a Toronto", "caduca_en_minutos": 30,
                           "campos": {"vuelo": "XX 1234", "origen": "LHR", "destino": "YYZ",
                                      "salida": "2026-01-16T07:05:00+01:00"}})
        comprueba(res["isError"] is False, "crear_tarjeta válida: " + res["content"][0]["text"])
        fichero = res["structuredContent"]["fichero"]
        ruta = os.path.join(carpeta, fichero)
        comprueba(os.path.isfile(ruta), "el fichero existe: " + fichero)
        with open(ruta, encoding="utf-8") as f:
            d = json.load(f)
        comprueba(d["version"] == 1 and d["tipo"] in ("vuelo", "nota") and "caduca" in d, "formato version 1")
        comprueba(stat.S_IMODE(os.stat(ruta).st_mode) == 0o600, "fichero 600")
        comprueba(stat.S_IMODE(os.stat(carpeta).st_mode) == 0o700, "directorio 700")
        comprueba(not [n for n in os.listdir(carpeta) if n.endswith(".tmp")], "sin temporales")
        if not real:
            # Señal "creada" para el aprendizaje: sin contenido, con el id anónimo.
            ruta_s = os.path.join(base, "pocketalfred", "senales.jsonl")
            with open(ruta_s, encoding="utf-8") as f:
                s = json.loads(f.readlines()[-1])
            comprueba(s.get("accion") == "creada" and s.get("tipo") == "vuelo" and s.get("por") == "agente"
                      and s.get("caduca_min") == 30
                      and s.get("id") == hashlib.sha256(fichero.encode()).hexdigest()[:8]
                      and "iniciativa" not in s and "titulo" not in s, "señal creada (tipo, caducidad, id)")
            comprueba(stat.S_IMODE(os.stat(ruta_s).st_mode) == 0o600, "senales.jsonl 600")
            r_i = c.llama({"tipo": "nota", "titulo": "Iniciativa", "caduca_en_minutos": 5,
                           "campos": {"texto": "x"}, "iniciativa": True})
            with open(ruta_s, encoding="utf-8") as f:
                s = json.loads(f.readlines()[-1])
            comprueba(r_i["isError"] is False and s.get("iniciativa") is True, "señal creada con iniciativa")
            r_m = c.llama({"tipo": "nota", "titulo": "Mal", "caduca_en_minutos": 5, "iniciativa": "si"})
            comprueba(r_m["isError"] is True, "iniciativa que no es booleana: error")
            if r_i["isError"] is False:
                os.unlink(os.path.join(carpeta, r_i["structuredContent"]["fichero"]))

        # Tipos nuevos y campos nuevos de vuelo: uno válido de cada.
        creados = {fichero}
        validas = {
            "vuelo con terminal y embarque": {
                "tipo": "vuelo", "titulo": "Vuelo a Seúl", "caduca_en_minutos": 600,
                "campos": {"vuelo": "XX 4321", "origen": "SIN", "destino": "ICN", "terminal": "T2",
                           "puerta": "C4", "embarque": "2026-01-16T08:20:00+01:00",
                           "salida": "2026-01-16T08:50:00+01:00", "llegada": "2026-01-16T09:05:00Z"}},
            "invitacion": {
                "tipo": "invitacion", "titulo": "Revisión de diseño", "caduca_en_minutos": 300,
                "campos": {"de": "Noa", "inicio": "2026-01-16T10:00:00+01:00",
                           "fin": "2026-01-16T11:00:00+01:00", "lugar": "Sala 2",
                           "choca": "Dentista 10:30"}},
            "programada (notas como texto suelto)": {
                "tipo": "programada", "titulo": "Anuncio del cambio de oficina", "caduca_en_minutos": 300,
                "campos": {"asunto": "Anuncio del cambio de oficina", "desde": "2026-01-16T15:00:00Z",
                           "borrador": "borrador al 80 %", "progreso": 80, "notas": "faltan fotos"}},
            "paquete (estado con espacio)": {
                "tipo": "paquete", "titulo": "Pedido de Tienda Ejemplo", "caduca_en_minutos": 300,
                "campos": {"contenido": "Funda y cargador", "remitente": "Tienda Ejemplo", "estado": "en reparto",
                           "franjaInicio": "2026-01-16T10:00:00+01:00",
                           "franjaFin": "2026-01-16T14:00:00+01:00", "paradas": 4}},
        }
        if real:
            validas = {}   # con --real solo se escribe la nota de prueba
        for nombre, args in validas.items():
            r2 = c.llama(args)
            ok = r2["isError"] is False
            comprueba(ok, "crea " + nombre + ("" if ok else ": " + r2["content"][0]["text"]))
            if ok:
                creados.add(r2["structuredContent"]["fichero"])
                with open(os.path.join(carpeta, r2["structuredContent"]["fichero"]), encoding="utf-8") as f:
                    d2 = json.load(f)
                if args["tipo"] == "programada":
                    comprueba(d2["campos"]["notas"] == ["faltan fotos"], "programada: notas pasa a lista")
                if args["tipo"] == "paquete":
                    comprueba(d2["campos"]["estado"] == "en_reparto", "paquete: estado normalizado")
                if args["tipo"] == "vuelo":
                    comprueba(d2["campos"]["llegada"] == "2026-01-16T09:05:00+00:00", "vuelo: fecha Z normalizada")

        malas = {
            "tipo fuera de lista": {"tipo": "../../etc", "titulo": "x", "caduca_en_minutos": 5},
            "título vacío": {"tipo": "nota", "titulo": "  ", "caduca_en_minutos": 5},
            "título largo": {"tipo": "nota", "titulo": "x" * 500, "caduca_en_minutos": 5},
            "caducidad 0": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 0},
            "caducidad texto": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": "5"},
            "argumento ruta": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 5,
                               "fichero": "/tmp/x.json"},
            "clave rara": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 5,
                           "campos": {"../x": "y"}},
            "valor largo": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 5,
                            "campos": {"texto": "y" * 2000}},
            "fijada no booleana": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 5, "fijada": "sí"},
            "nota con lista": {"tipo": "nota", "titulo": "x", "caduca_en_minutos": 5,
                               "campos": {"cosas": ["a", "b"]}},
            "campo fuera de lista": {"tipo": "paquete", "titulo": "x", "caduca_en_minutos": 5,
                                     "campos": {"contenido": "x", "estado": "preparado", "seguimiento": "123"}},
            "falta obligatorio": {"tipo": "invitacion", "titulo": "x", "caduca_en_minutos": 5,
                                  "campos": {"inicio": "2026-01-16T10:00:00+01:00"}},
            "fecha sin zona": {"tipo": "programada", "titulo": "x", "caduca_en_minutos": 5,
                               "campos": {"asunto": "x", "desde": "2026-01-16T15:00:00"}},
            "fecha sin hora": {"tipo": "programada", "titulo": "x", "caduca_en_minutos": 5,
                               "campos": {"asunto": "x", "desde": "2026-01-16"}},
            # El nombre antiguo ya no se crea (el shell sí pinta las tarjetas guardadas).
            "tipo antiguo embargo": {"tipo": "embargo", "titulo": "x", "caduca_en_minutos": 5,
                                     "campos": {"producto": "x", "levanta": "2026-01-16T15:00:00Z"}},
            "fin antes que inicio": {"tipo": "invitacion", "titulo": "x", "caduca_en_minutos": 5,
                                     "campos": {"de": "Iris", "inicio": "2026-01-16T10:00:00+01:00",
                                                "fin": "2026-01-16T09:00:00+01:00"}},
            "opción no válida": {"tipo": "paquete", "titulo": "x", "caduca_en_minutos": 5,
                                 "campos": {"contenido": "x", "estado": "perdido"}},
            "progreso fuera de rango": {"tipo": "programada", "titulo": "x", "caduca_en_minutos": 5,
                                        "campos": {"asunto": "x", "desde": "2026-01-16T15:00:00Z",
                                                   "progreso": 180}},
            "paradas no entero": {"tipo": "paquete", "titulo": "x", "caduca_en_minutos": 5,
                                  "campos": {"contenido": "x", "estado": "en_reparto", "paradas": 2.5}},
            "vuelo sin salida": {"tipo": "vuelo", "titulo": "x", "caduca_en_minutos": 5,
                                 "campos": {"origen": "ATH", "destino": "CPH"}},
            # "aviso" es de las notificaciones (lo escribe el ayudante de la sesión): el
            # modelo no puede hacerse pasar por una app.
            "aviso desde el modelo": {"tipo": "aviso", "titulo": "Banco", "caduca_en_minutos": 5,
                                      "campos": {"app": "Banco", "cuerpo": "x"}},
            "datos con clave extra": {"tipo": "reunion", "titulo": "x", "caduca_en_minutos": 5,
                                      "campos": {"inicio": "2026-01-16T10:00:00+01:00",
                                                 "datos": [{"valor": "3", "texto": "x", "otro": "y"}]}},
        }
        for nombre, args in malas.items():
            comprueba(c.llama(args)["isError"] is True, "rechaza " + nombre)
        r3 = c.llama(malas["campo fuera de lista"])
        comprueba("admitidos" in r3["content"][0]["text"], "el error de campo dice los admitidos")
        comprueba(all(t in herramientas[0]["description"] for t in ("invitacion", "programada", "paquete")),
                  "la descripción explica los tipos nuevos")
        r = c.envia("tools/call", {"name": "otra", "arguments": {}})
        comprueba("error" in r, "rechaza herramienta desconocida")
        despues = set(os.listdir(carpeta))
        comprueba(despues - antes == creados, "solo se crearon las tarjetas válidas")
        if not real:
            prueba_dia(c, carpeta, carpeta_dia)
            prueba_apps(c, env["XDG_RUNTIME_DIR"])
    finally:
        comprueba(c.cierra() == 0, "el servidor termina al cerrar stdin")
        if temporal:
            shutil.rmtree(temporal)
    print("fallos:", comprueba.fallos)
    return 1 if comprueba.fallos else 0


if __name__ == "__main__":
    sys.exit(main())
