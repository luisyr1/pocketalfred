#!/usr/bin/env python3
"""Servidor MCP "telefono" de pocketAlfred (stdio, solo biblioteca estándar).

Ofrece cuatro herramientas:

    crear_tarjeta(tipo, titulo, campos, caduca_en_minutos, fijada)
    anotar_en_dia(hora, titulo, origen, detalle, agente, estado, progreso,
                  tarjeta, entrada)
    listar_apps()      nombres e identificadores del catálogo de apps
    abrir_app(id)      abre una app del catálogo por su id (docs/APPS.md)

La segunda escribe una entrada de la línea de tiempo "Tu día" en
$XDG_DATA_HOME/pocketalfred/dia/ (formato en docs/DIA.md). crear_tarjeta anota
además, por su cuenta, una entrada cuando la tarjeta tiene una hora propia
(vuelo, reunión, invitación, programada, paquete con franja).

Tipos: vuelo, reunion, aprobacion, nota, invitacion, programada y paquete. El
formato de cada uno (campos, obligatorios, límites) está en docs/TARJETAS.md y
en ESQUEMAS, más abajo; la descripción que lee el modelo se genera de ahí.

que escribe una tarjeta JSON (formato version 1, el que lee
shell/componentes/AlmacenTarjetas.qml) en

    $XDG_DATA_HOME/pocketalfred/tarjetas/   (por defecto ~/.local/share/...)

Reglas:
- El nombre del fichero lo genera el servidor; el modelo nunca da rutas.
- Escritura atómica: fichero temporal oculto en el mismo directorio + rename.
- Directorio 700, fichero 600.
- Entradas validadas: tipo de una lista cerrada, campos de una lista cerrada por
  tipo (salvo "nota"), obligatorios, fechas ISO 8601 con zona, longitudes y
  tamaños máximos, sin caracteres de control.

Transporte: MCP por stdio, un mensaje JSON-RPC 2.0 por línea. stdout es solo
para el protocolo; los avisos van a stderr. No hace falta el SDK "mcp".

Registro en Hermes (~/.hermes/config.yaml), ver nucleo/LEEME.md.
"""
import datetime as dt
import hashlib
import json
import os
import re
import secrets
import sys
import tempfile

NOMBRE = "pocketalfred-telefono"
VERSION = "0.4.0"
PROTOCOLOS = ("2025-06-18", "2025-03-26", "2024-11-05")

TIPOS = ("vuelo", "reunion", "aprobacion", "nota", "invitacion", "programada", "paquete")
# "programada" se llamó antes "embargo": el shell sigue pintando las tarjetas
# antiguas guardadas con ese tipo, pero el servidor ya no las crea.
# No está "aviso": esas tarjetas son notificaciones de apps y las escribe solo
# el ayudante de la sesión (sesion/ayudante.py). Si el modelo pudiera crearlas,
# podría hacerse pasar por una app ("Banco: confirma...") y la tarjeta no
# tendría detrás ninguna notificación que cerrar ni acciones de verdad.
MAX_TITULO = 120
MAX_TEXTO = 500          # cada valor de texto dentro de "campos"
MAX_CLAVES = 24          # claves por objeto dentro de "campos"
MAX_LISTA = 10           # elementos por lista dentro de "campos"
MAX_PROFUNDIDAD = 3      # campos -> lista -> objeto
MAX_BYTES = 16 * 1024    # tamaño del JSON final
MAX_TARJETAS = 200       # ficheros *.json en el directorio
MIN_CADUCA, MAX_CADUCA = 1, 7 * 24 * 60   # minutos

CLAVE = re.compile(r"^[A-Za-z][A-Za-z0-9_]{0,31}$")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f  ]")


class ErrorEntrada(ValueError):
    pass


# Campos de cada tipo: lista cerrada. Cada campo es (clase, obligatorio, ayuda).
# Clases:
#   texto   texto de hasta MAX_TEXTO caracteres
#   fecha   fecha y hora ISO 8601 CON zona ("2026-01-16T07:05:00+01:00" o "...Z")
#   entero  número entero (con su rango en RANGOS)
#   opcion  uno de los valores de OPCIONES
#   textos  lista de textos (hasta MAX_LISTA); un texto suelto se convierte en lista
#   datos   lista de {valor, texto} (hasta MAX_LISTA)
# "nota" es el único tipo abierto: claves libres con valores sencillos.
ESQUEMAS = {
    "vuelo": {
        "vuelo": ("texto", False, "código del vuelo, p. ej. XX 1234"),
        "estado": ("texto", False, "en hora, retrasado 20 min, embarcando, cancelado..."),
        "origen": ("texto", True, "código del aeropuerto de salida, p. ej. VIE"),
        "ciudadOrigen": ("texto", False, "ciudad de salida"),
        "destino": ("texto", True, "código del aeropuerto de llegada, p. ej. OSL"),
        "ciudadDestino": ("texto", False, "ciudad de llegada"),
        "salida": ("fecha", True, "hora de salida"),
        "llegada": ("fecha", False, "hora de llegada"),
        "embarque": ("fecha", False, "hora de embarque"),
        "terminal": ("texto", False, "terminal, p. ej. T4"),
        "puerta": ("texto", False, "puerta, p. ej. B12"),
        "asiento": ("texto", False, "asiento, p. ej. 14C"),
    },
    "reunion": {
        "inicio": ("fecha", True, "hora de inicio"),
        "fin": ("fecha", False, "hora de fin"),
        "lugar": ("texto", False, "sala o enlace corto"),
        "datos": ("datos", False, "hasta 3 cifras [{valor, texto}], p. ej. {valor: '3', texto: 'temas abiertos'}"),
        "accion": ("texto", False, "texto del botón, p. ej. Leer resumen"),
    },
    "aprobacion": {
        "importe": ("texto", False, "importe con moneda, p. ej. 238 €"),
        "detalle": ("texto", False, "quién espera y por qué"),
        "accion": ("texto", False, "texto del botón, p. ej. Aprobar"),
    },
    "invitacion": {
        "de": ("texto", True, "quién invita (nombre de pila)"),
        "inicio": ("fecha", True, "inicio del evento"),
        "fin": ("fecha", False, "fin del evento"),
        "lugar": ("texto", False, "dónde (sala, sitio o 'videollamada')"),
        "choca": ("texto", False, "con qué choca ese día, p. ej. 'Dentista 10:30'; vacío u omitido si no choca"),
        "respuesta": ("opcion", False, "pendiente (por defecto), aceptada, quiza o rechazada"),
    },
    "programada": {
        "asunto": ("texto", True, "qué se publicará o contará"),
        "desde": ("fecha", True, "desde cuándo se puede publicar o contar"),
        "borrador": ("texto", False, "estado del borrador, p. ej. 'borrador al 80 %'"),
        "progreso": ("entero", False, "porcentaje del borrador, 0 a 100"),
        "notas": ("textos", False, "hasta 3 notas cortas"),
    },
    "paquete": {
        "contenido": ("texto", True, "qué es"),
        "remitente": ("texto", False, "quién lo envía"),
        "estado": ("opcion", True, "preparado, en_reparto o entregado"),
        "franjaInicio": ("fecha", False, "inicio de la franja de entrega"),
        "franjaFin": ("fecha", False, "fin de la franja de entrega"),
        "paradas": ("entero", False, "paradas que faltan antes de la tuya, si se sabe"),
    },
}
OPCIONES = {
    ("invitacion", "respuesta"): ("pendiente", "aceptada", "quiza", "rechazada"),
    ("paquete", "estado"): ("preparado", "en_reparto", "entregado"),
}
RANGOS = {
    ("programada", "progreso"): (0, 100),
    ("paquete", "paradas"): (0, 999),
}
# Pares (antes, después) que deben ir en orden.
ORDEN = (("inicio", "fin"), ("salida", "llegada"), ("embarque", "salida"), ("franjaInicio", "franjaFin"))


def fecha(valor, nombre):
    valor = texto(valor, nombre, 40)
    try:
        d = dt.datetime.fromisoformat(valor.replace("Z", "+00:00").replace("z", "+00:00"))
    except ValueError:
        d = None
    if d is None or d.tzinfo is None or "T" not in valor.upper():
        raise ErrorEntrada(f"{nombre}: fecha y hora ISO 8601 con zona, p. ej. 2026-01-16T07:05:00+01:00")
    return d


def valida_campos(tipo, campos):
    """Comprueba los campos de un tipo cerrado y devuelve una copia normalizada."""
    esquema = ESQUEMAS[tipo]
    limpio, fechas = {}, {}
    for clave, valor in campos.items():
        ruta = f"campos.{clave}"
        if clave not in esquema:
            raise ErrorEntrada(f"{ruta}: no existe en el tipo {tipo} (admitidos: {', '.join(esquema)})")
        clase = esquema[clave][0]
        if valor is None or valor == "" or valor == []:
            continue   # vacío = sin dato
        if clase == "texto":
            if isinstance(valor, (int, float)) and not isinstance(valor, bool):
                valor = str(valor)
            limpio[clave] = texto(valor, ruta, MAX_TEXTO)
        elif clase == "fecha":
            fechas[clave] = fecha(valor, ruta)
            limpio[clave] = fechas[clave].isoformat(timespec="seconds")
        elif clase == "entero":
            if isinstance(valor, float) and valor.is_integer():
                valor = int(valor)
            minimo, maximo = RANGOS[(tipo, clave)]
            if isinstance(valor, bool) or not isinstance(valor, int) or not minimo <= valor <= maximo:
                raise ErrorEntrada(f"{ruta}: número entero entre {minimo} y {maximo}")
            limpio[clave] = valor
        elif clase == "opcion":
            validos = OPCIONES[(tipo, clave)]
            if isinstance(valor, str):
                valor = valor.strip().lower().replace(" ", "_").replace("á", "a")
            if valor not in validos:
                raise ErrorEntrada(f"{ruta}: uno de {', '.join(validos)}")
            limpio[clave] = valor
        elif clase == "textos":
            if isinstance(valor, str):
                valor = [valor]
            if not isinstance(valor, list):
                raise ErrorEntrada(f"{ruta}: lista de textos")
            if len(valor) > MAX_LISTA:
                raise ErrorEntrada(f"{ruta}: máximo {MAX_LISTA} elementos")
            limpio[clave] = [texto(v, f"{ruta}[{i}]", MAX_TEXTO) for i, v in enumerate(valor)]
        elif clase == "datos":
            if not isinstance(valor, list):
                raise ErrorEntrada(f"{ruta}: lista de objetos {{valor, texto}}")
            if len(valor) > MAX_LISTA:
                raise ErrorEntrada(f"{ruta}: máximo {MAX_LISTA} elementos")
            lista = []
            for i, d in enumerate(valor):
                if not isinstance(d, dict) or set(d) - {"valor", "texto"}:
                    raise ErrorEntrada(f"{ruta}[{i}]: objeto con solo valor y texto")
                lista.append({k: texto(str(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else v,
                                       f"{ruta}[{i}].{k}", MAX_TEXTO, vacio=True) for k, v in d.items()})
            limpio[clave] = lista
    for clave, (clase, obligatorio, ayuda) in esquema.items():
        if obligatorio and clave not in limpio:
            raise ErrorEntrada(f"campos.{clave}: obligatorio en el tipo {tipo} ({ayuda})")
    for antes, despues in ORDEN:
        if antes in fechas and despues in fechas and fechas[despues] < fechas[antes]:
            raise ErrorEntrada(f"campos.{despues}: no puede ser anterior a campos.{antes}")
    return limpio


def valida_nota(campos):
    """nota: claves libres (con forma de identificador) y valores sencillos."""
    for clave, valor in campos.items():
        if isinstance(valor, (list, dict)):
            raise ErrorEntrada(f"campos.{clave}: en una nota los valores son texto, número o sí/no")
    return campos


def carpeta_datos():
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    if not os.path.isabs(base):
        # La especificación XDG manda ignorar rutas relativas.
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred")


def carpeta_tarjetas():
    return os.path.join(carpeta_datos(), "tarjetas")


def carpeta_dia():
    return os.path.join(carpeta_datos(), "dia")


def texto(valor, nombre, maximo, vacio=False):
    if not isinstance(valor, str):
        raise ErrorEntrada(f"{nombre}: debe ser texto")
    valor = CONTROL.sub("", valor).strip()
    if not valor and not vacio:
        raise ErrorEntrada(f"{nombre}: no puede estar vacío")
    if len(valor) > maximo:
        raise ErrorEntrada(f"{nombre}: máximo {maximo} caracteres")
    return valor


def limpia_campos(valor, ruta="campos", nivel=0):
    if nivel > MAX_PROFUNDIDAD:
        raise ErrorEntrada(f"{ruta}: demasiado anidado")
    if isinstance(valor, bool) or valor is None:
        return valor
    if isinstance(valor, (int, float)):
        if valor != valor or valor in (float("inf"), float("-inf")):
            raise ErrorEntrada(f"{ruta}: número no válido")
        return valor
    if isinstance(valor, str):
        return texto(valor, ruta, MAX_TEXTO, vacio=True)
    if isinstance(valor, list):
        if len(valor) > MAX_LISTA:
            raise ErrorEntrada(f"{ruta}: máximo {MAX_LISTA} elementos")
        return [limpia_campos(v, f"{ruta}[{i}]", nivel + 1) for i, v in enumerate(valor)]
    if isinstance(valor, dict):
        if len(valor) > MAX_CLAVES:
            raise ErrorEntrada(f"{ruta}: máximo {MAX_CLAVES} claves")
        limpio = {}
        for k, v in valor.items():
            if not isinstance(k, str) or not CLAVE.match(k):
                raise ErrorEntrada(f"{ruta}: clave no válida {str(k)[:40]!r} (letras, cifras y _, máx. 32)")
            limpio[k] = limpia_campos(v, f"{ruta}.{k}", nivel + 1)
        return limpio
    raise ErrorEntrada(f"{ruta}: tipo de dato no admitido")


def valida(args):
    if not isinstance(args, dict):
        raise ErrorEntrada("argumentos: debe ser un objeto")
    sobran = set(args) - {"tipo", "titulo", "campos", "caduca_en_minutos", "fijada", "iniciativa"}
    if sobran:
        raise ErrorEntrada(f"argumentos desconocidos: {', '.join(sorted(sobran))}")
    tipo = args.get("tipo")
    if tipo not in TIPOS:
        raise ErrorEntrada(f"tipo: uno de {', '.join(TIPOS)}")
    titulo = texto(args.get("titulo"), "titulo", MAX_TITULO)
    campos = args.get("campos", {})
    if campos is None:
        campos = {}
    if not isinstance(campos, dict):
        raise ErrorEntrada("campos: debe ser un objeto")
    campos = limpia_campos(campos)
    campos = valida_nota(campos) if tipo == "nota" else valida_campos(tipo, campos)
    minutos = args.get("caduca_en_minutos")
    if isinstance(minutos, bool) or not isinstance(minutos, (int, float)) \
            or not (MIN_CADUCA <= minutos <= MAX_CADUCA):
        raise ErrorEntrada(f"caduca_en_minutos: número entre {MIN_CADUCA} y {MAX_CADUCA}")
    fijada = args.get("fijada", False)
    if not isinstance(fijada, bool):
        raise ErrorEntrada("fijada: debe ser true o false")
    iniciativa = args.get("iniciativa")
    if iniciativa is not None and not isinstance(iniciativa, bool):
        raise ErrorEntrada("iniciativa: debe ser true o false")
    return tipo, titulo, campos, float(minutos), fijada


def anota_creada(carpeta, nombre, tipo, minutos, iniciativa):
    """Señal "creada" en senales.jsonl (junto a la carpeta de tarjetas), sin contenido:
    tipo, caducidad, si fue por iniciativa propia y el id anónimo de la tarjeta (los 8
    primeros hexadecimales del sha256 del nombre del fichero, igual que el puente)."""
    linea = {"t": dt.datetime.now().astimezone().replace(microsecond=0).isoformat(), "tipo": tipo,
             "accion": "creada", "por": "agente", "caduca_min": int(round(minutos)),
             "id": hashlib.sha256(nombre.encode("utf-8")).hexdigest()[:8]}
    if iniciativa is not None:
        linea["iniciativa"] = iniciativa
    ruta = os.path.join(os.path.dirname(os.path.abspath(carpeta)), "senales.jsonl")
    fd = os.open(ruta, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    try:
        os.write(fd, (json.dumps(linea, ensure_ascii=False) + "\n").encode("utf-8"))
    finally:
        os.close(fd)


def crear_tarjeta(args, carpeta=None):
    tipo, titulo, campos, minutos, fijada = valida(args)
    iniciativa = args.get("iniciativa")
    ahora = dt.datetime.now().astimezone().replace(microsecond=0)
    tarjeta = {
        "version": 1,
        "tipo": tipo,
        "titulo": titulo,
        "creada": ahora.isoformat(),
        "caduca": (ahora + dt.timedelta(minutes=minutos)).isoformat(timespec="seconds"),
        "fijada": fijada,
        "campos": campos,
    }
    datos = json.dumps(tarjeta, ensure_ascii=False, indent=2).encode("utf-8")
    if len(datos) > MAX_BYTES:
        raise ErrorEntrada(f"tarjeta demasiado grande (máximo {MAX_BYTES} bytes)")

    carpeta = carpeta or carpeta_tarjetas()
    prepara_carpeta(carpeta)
    if sum(1 for n in os.listdir(carpeta) if n.endswith(".json")) >= MAX_TARJETAS:
        raise ErrorEntrada(f"hay {MAX_TARJETAS} tarjetas o más; retira alguna antes")

    # Nombre generado aquí: fecha UTC, tipo (de la lista cerrada) y azar.
    nombre = nombre_nuevo(tipo)
    escribe_atomico(carpeta, nombre, datos)
    r = {"fichero": nombre, "tipo": tipo, "caduca": tarjeta["caduca"], "fijada": fijada}
    # Señal para el aprendizaje (docs/APRENDIZAJE.md). Un fallo no deshace la tarjeta.
    try:
        anota_creada(carpeta, nombre, tipo, minutos, iniciativa)
    except OSError as e:
        print(f"{NOMBRE}: no pude anotar la señal creada: {type(e).__name__}", file=sys.stderr)
    # Si la tarjeta tiene una hora propia, también va a la línea de tiempo.
    # Un fallo aquí no deshace la tarjeta: se dice en el resultado.
    try:
        entrada = anota_tarjeta(tarjeta, nombre, carpeta_dia_de(carpeta))
    except (ErrorEntrada, OSError) as e:
        print(f"{NOMBRE}: no pude anotar la tarjeta en el día: {type(e).__name__}", file=sys.stderr)
        entrada = None
    if entrada:
        r["dia"] = entrada
    return r


def prepara_carpeta(carpeta):
    os.makedirs(carpeta, mode=0o700, exist_ok=True)
    os.chmod(carpeta, 0o700)


def nombre_nuevo(clase):
    return "%s-%s-%s.json" % (
        dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ"), clase, secrets.token_hex(4))


def escribe_atomico(carpeta, nombre, datos):
    """Fichero temporal oculto (0600) en el mismo directorio y rename."""
    fd, tmp = tempfile.mkstemp(dir=carpeta, prefix=".", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(datos)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, os.path.join(carpeta, nombre))
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise


def carpeta_dia_de(carpeta_de_tarjetas):
    """La carpeta dia/ hermana de la de tarjetas (las dos bajo pocketalfred/)."""
    return os.path.join(os.path.dirname(os.path.abspath(carpeta_de_tarjetas)), "dia")


# ---------------------------------------------------------------------------
# Línea de tiempo "Tu día" (docs/DIA.md)
# ---------------------------------------------------------------------------

ORIGENES = ("yo", "agente")
ESTADOS = ("hecho", "en_curso", "previsto")
MAX_DETALLE = 300
MAX_AGENTE = 24
MAX_DIA = 300                        # ficheros *.json en dia/
DIA_ATRAS, DIA_ADELANTE = 2, 31      # días admitidos alrededor de ahora
FICHERO_TARJETA = re.compile(r"^\d{8}T\d{6}Z-[a-z]+(-[0-9]+)?-[0-9a-f]{8}\.json$")
FICHERO_DIA = re.compile(r"^\d{8}T\d{6}Z-dia-[0-9a-f]{8}\.json$")
ARGS_DIA = ("hora", "titulo", "detalle", "origen", "agente", "estado", "progreso", "tarjeta", "entrada")

# Campo con la hora propia de cada tipo de tarjeta (para anotarla en el día).
HORA_DE_TIPO = {"vuelo": "salida", "reunion": "inicio", "invitacion": "inicio",
                "programada": "desde", "paquete": "franjaInicio"}


def hhmm(iso):
    m = re.search(r"T(\d{2}):(\d{2})", iso or "")
    return f"{m.group(1)}:{m.group(2)}" if m else ""


def detalle_de_tarjeta(t):
    c = t.get("campos", {})
    tipo = t["tipo"]
    if tipo == "vuelo":
        d = f"{c.get('origen', '')} → {c.get('destino', '')}"
        if c.get("puerta"):
            d += f" · puerta {c['puerta']}"
        return d
    if tipo == "reunion":
        return c.get("lugar", "")
    if tipo == "invitacion":
        return "invita " + c.get("de", "") + (f" · {c['lugar']}" if c.get("lugar") else "")
    if tipo == "programada":
        return "ya se puede publicar"
    if tipo == "paquete":
        return "llega " + hhmm(c.get("franjaInicio")) + (f"–{hhmm(c['franjaFin'])}" if c.get("franjaFin") else "")
    return ""


def anota_tarjeta(tarjeta, nombre, carpeta):
    """Entrada automática para una tarjeta con hora propia. Devuelve el fichero o None."""
    campo = HORA_DE_TIPO.get(tarjeta["tipo"])
    hora = tarjeta.get("campos", {}).get(campo) if campo else None
    if not hora:
        return None
    try:
        r = anotar_en_dia({"hora": hora, "titulo": tarjeta["titulo"],
                           "detalle": detalle_de_tarjeta(tarjeta)[:MAX_DETALLE],
                           "origen": "yo", "tarjeta": nombre}, carpeta)
    except ErrorEntrada:
        # Fuera de la ventana de la línea de tiempo (un vuelo dentro de dos
        # meses): la tarjeta vale igual.
        return None
    return r["fichero"]


def valida_dia(args, ahora):
    if not isinstance(args, dict):
        raise ErrorEntrada("argumentos: debe ser un objeto")
    sobran = set(args) - set(ARGS_DIA)
    if sobran:
        raise ErrorEntrada(f"argumentos desconocidos: {', '.join(sorted(sobran))} (admitidos: {', '.join(ARGS_DIA)})")
    if args.get("hora") in (None, ""):
        raise ErrorEntrada("hora: obligatoria (fecha y hora ISO 8601 con zona)")
    hora = fecha(args.get("hora"), "hora")
    if not ahora - dt.timedelta(days=DIA_ATRAS) <= hora <= ahora + dt.timedelta(days=DIA_ADELANTE):
        raise ErrorEntrada(f"hora: entre {DIA_ATRAS} días antes y {DIA_ADELANTE} días después de ahora")
    entrada = {"version": 1, "hora": hora.isoformat(timespec="seconds"),
               "titulo": texto(args.get("titulo"), "titulo", MAX_TITULO)}
    detalle = args.get("detalle")
    if detalle not in (None, ""):
        entrada["detalle"] = texto(detalle, "detalle", MAX_DETALLE)
    origen = args.get("origen")
    if origen not in ORIGENES:
        raise ErrorEntrada("origen: yo (algo de la persona) o agente (trabajo de un agente)")
    entrada["origen"] = origen
    agente = args.get("agente")
    if agente not in (None, ""):
        if origen != "agente":
            raise ErrorEntrada("agente: solo con origen agente")
        entrada["agente"] = texto(agente, "agente", MAX_AGENTE)
    estado = args.get("estado")
    if estado in (None, ""):
        estado = "previsto" if hora > ahora else "hecho"
    if isinstance(estado, str):
        estado = estado.strip().lower().replace(" ", "_")
    if estado not in ESTADOS:
        raise ErrorEntrada(f"estado: uno de {', '.join(ESTADOS)}")
    entrada["estado"] = estado
    progreso = args.get("progreso")
    if progreso is not None:
        if isinstance(progreso, float) and progreso.is_integer():
            progreso = int(progreso)
        if isinstance(progreso, bool) or not isinstance(progreso, int) or not 0 <= progreso <= 100:
            raise ErrorEntrada("progreso: número entero entre 0 y 100")
        if estado != "en_curso":
            raise ErrorEntrada("progreso: solo con estado en_curso")
        entrada["progreso"] = progreso
    tarjeta = args.get("tarjeta")
    if tarjeta not in (None, ""):
        if not isinstance(tarjeta, str) or not FICHERO_TARJETA.match(tarjeta):
            raise ErrorEntrada("tarjeta: nombre de fichero de una tarjeta, tal como lo devolvió crear_tarjeta")
        entrada["tarjeta"] = tarjeta
    reemplaza = args.get("entrada")
    if reemplaza not in (None, ""):
        if not isinstance(reemplaza, str) or not FICHERO_DIA.match(reemplaza):
            raise ErrorEntrada("entrada: nombre de fichero de una entrada, tal como lo devolvió anotar_en_dia")
    else:
        reemplaza = None
    return entrada, reemplaza


def anotar_en_dia(args, carpeta=None):
    ahora = dt.datetime.now().astimezone().replace(microsecond=0)
    entrada, reemplaza = valida_dia(args, ahora)
    entrada["creada"] = ahora.isoformat()
    datos = json.dumps(entrada, ensure_ascii=False, indent=2).encode("utf-8")
    carpeta = carpeta or carpeta_dia()
    prepara_carpeta(carpeta)
    if reemplaza:
        if not os.path.isfile(os.path.join(carpeta, reemplaza)):
            raise ErrorEntrada("entrada: no existe (puede que ya se haya retirado); anota una nueva")
        nombre = reemplaza
    else:
        if sum(1 for n in os.listdir(carpeta) if n.endswith(".json")) >= MAX_DIA:
            raise ErrorEntrada(f"hay {MAX_DIA} entradas o más en el día")
        nombre = nombre_nuevo("dia")
    escribe_atomico(carpeta, nombre, datos)
    return {"fichero": nombre, "hora": entrada["hora"], "estado": entrada["estado"],
            "actualizada": bool(reemplaza)}


CUANDO = (
    ("vuelo", "un vuelo concreto de la persona"),
    ("invitacion", "alguien invita a la persona a un evento o reunión de calendario y falta responder "
                   "(la tarjeta trae Aceptar, Quizá y Rechazar); si hay quien invita, es invitacion y no reunion"),
    ("reunion", "una reunión propia ya decidida, para tenerla a mano"),
    ("programada", "algo con fecha antes de la cual no se puede publicar ni contar (un anuncio, un artículo)"),
    ("paquete", "un envío o paquete en camino"),
    ("aprobacion", "algo que un agente ha preparado y espera el OK (un pago, una reserva)"),
    ("nota", "cualquier otra cosa breve (campos libres: texto y pares clave/valor sencillos)"),
)


def describe_campos(tipo):
    partes = []
    for clave, (clase, obligatorio, ayuda) in ESQUEMAS[tipo].items():
        partes.append(f"{clave}{'*' if obligatorio else ''} ({ayuda})")
    return "; ".join(partes)


DESCRIPCION = (
    "Muestra UNA tarjeta en la pantalla Inicio del teléfono. Elige el tipo por lo que es:\n"
    + "\n".join(f"- {t}: {c}" for t, c in CUANDO)
    + "\nCampos de cada tipo (* = obligatorio; las claves que no son del tipo se rechazan; "
      "fechas ISO 8601 con zona, p. ej. 2026-01-16T07:05:00+01:00):\n"
    + "\n".join(f"- {t}: {describe_campos(t)}" for t in ESQUEMAS)
    + "\nTítulo corto (máx. 120): en vuelo, el destino ('Vuelo a Oslo'); en invitacion, el nombre "
      "del evento; en programada, lo que se publicará; en paquete, lo que llega. "
      "Caducidad sensata: vuelo, 1 h tras la llegada; reunion e invitacion, hasta su fin; "
      "programada, 2 h tras la fecha; paquete, hasta el fin de la franja o del día. "
      "La tarjeta desaparece sola al caducar, salvo si está fijada. No inventes datos que no te han dado: "
      "omite el campo."
)

HERRAMIENTA = {
    "name": "crear_tarjeta",
    "title": "Crear tarjeta en Inicio",
    "description": DESCRIPCION,
    "inputSchema": {
        "type": "object",
        "properties": {
            "tipo": {"type": "string", "enum": list(TIPOS)},
            "titulo": {"type": "string", "minLength": 1, "maxLength": MAX_TITULO},
            "campos": {"type": "object",
                       "description": "Datos de la tarjeta según su tipo (ver la descripción de la herramienta)."},
            "caduca_en_minutos": {"type": "number", "minimum": MIN_CADUCA, "maximum": MAX_CADUCA,
                                  "description": "Minutos desde ahora hasta que la tarjeta se retire sola."},
            "fijada": {"type": "boolean", "default": False,
                       "description": "true solo si la persona pide conservarla; una tarjeta fijada no caduca."},
            "iniciativa": {"type": "boolean",
                           "description": "true si la creas por iniciativa propia (nadie la ha pedido); "
                                          "false si la persona la ha pedido. Solo sirve para aprender "
                                          "qué tarjetas interesan; no cambia la tarjeta."},
        },
        "required": ["tipo", "titulo", "caduca_en_minutos"],
        "additionalProperties": False,
    },
}


DESCRIPCION_DIA = (
    "Anota UNA entrada en la línea de tiempo \"Tu día\" del teléfono (pantalla Tu día y resumen de Inicio). "
    "Úsala para el trabajo de un agente (origen agente: lo que hace, cuándo y cómo va) y para cosas "
    "de la persona sin tarjeta (origen yo: un plan, un hito). NO la uses para lo que ya tiene tarjeta "
    "con hora (vuelo, reunion, invitacion, programada, paquete): crear_tarjeta ya lo anota sola.\n"
    "Campos: hora* (ISO 8601 con zona, entre 2 días antes y 31 días después de ahora); titulo* (máx. 120); "
    "origen* (yo o agente); detalle (máx. 300); agente (nombre corto del agente, máx. 24, solo con "
    "origen agente); estado (hecho, en_curso o previsto; por defecto previsto si la hora es futura y "
    "hecho si no); progreso (0 a 100, solo con en_curso); tarjeta (fichero de una tarjeta relacionada, "
    "tal como lo devolvió crear_tarjeta); entrada (fichero de una entrada que ya anotaste, para "
    "actualizarla, p. ej. el progreso, en lugar de crear otra). No inventes datos: omite el campo."
)

HERRAMIENTA_DIA = {
    "name": "anotar_en_dia",
    "title": "Anotar en Tu día",
    "description": DESCRIPCION_DIA,
    "inputSchema": {
        "type": "object",
        "properties": {
            "hora": {"type": "string", "description": "ISO 8601 con zona, p. ej. 2026-01-16T17:30:00+01:00"},
            "titulo": {"type": "string", "minLength": 1, "maxLength": MAX_TITULO},
            "detalle": {"type": "string", "maxLength": MAX_DETALLE},
            "origen": {"type": "string", "enum": list(ORIGENES)},
            "agente": {"type": "string", "maxLength": MAX_AGENTE},
            "estado": {"type": "string", "enum": list(ESTADOS)},
            "progreso": {"type": "integer", "minimum": 0, "maximum": 100},
            "tarjeta": {"type": "string"},
            "entrada": {"type": "string"},
        },
        "required": ["hora", "titulo", "origen"],
        "additionalProperties": False,
    },
}

# ---------------------------------------------------------------------------
# Apps (docs/APPS.md): el catálogo lo publica el ayudante de la sesión en
# $XDG_RUNTIME_DIR/pocketalfred/apps.json; las órdenes van a su buzón ordenes/.
# Hermes pasa las variables XDG_* a los servidores MCP, así que el runtime dir
# es el de la sesión. El modelo solo ve nombres e identificadores, y solo
# puede abrir por identificador del catálogo: nunca un comando.
# ---------------------------------------------------------------------------

ID_APP = re.compile(r"^(creacion:[a-z0-9][a-z0-9-]{0,47}|[A-Za-z0-9][A-Za-z0-9._+-]{0,127})$")
MAX_LISTA_APPS = 200


def carpeta_sesion():
    run = os.environ.get("XDG_RUNTIME_DIR") or ""
    if not os.path.isabs(run):
        run = f"/run/user/{os.getuid()}"
    return os.path.join(run, "pocketalfred")


def lee_catalogo(carpeta=None):
    ruta = os.path.join(carpeta or carpeta_sesion(), "apps.json")
    try:
        with open(ruta, "rb") as f:
            d = json.loads(f.read(2 * 1024 * 1024))
    except FileNotFoundError:
        raise ErrorEntrada("no hay catálogo de apps: la sesión pocketAlfred no está en marcha en el teléfono")
    except (OSError, ValueError):
        raise ErrorEntrada("el catálogo de apps no se puede leer ahora; reintenta en un momento")
    apps = d.get("apps") if isinstance(d, dict) else None
    if not isinstance(apps, list):
        raise ErrorEntrada("catálogo de apps no válido")
    r = []
    for a in apps:
        if isinstance(a, dict) and isinstance(a.get("id"), str) and ID_APP.match(a["id"]) \
                and isinstance(a.get("nombre"), str):
            r.append({"id": a["id"], "nombre": CONTROL.sub("", a["nombre"]).strip()[:60],
                      "creacion": a.get("tipo") == "creacion"})
    return r


def listar_apps(args, carpeta=None):
    if args not in (None, {}):
        raise ErrorEntrada("listar_apps no lleva argumentos")
    apps = lee_catalogo(carpeta)[:MAX_LISTA_APPS]
    # Solo nombre e identificador (y si es una creación de Alfred): nada de
    # uso reciente, descripciones ni rutas.
    return {"apps": [{"id": a["id"], "nombre": a["nombre"]} for a in apps if not a["creacion"]],
            "creaciones": [{"id": a["id"], "nombre": a["nombre"]} for a in apps if a["creacion"]]}


def abrir_app(args, carpeta=None):
    if not isinstance(args, dict) or set(args) != {"id"}:
        raise ErrorEntrada("argumentos: solo id (el identificador que devolvió listar_apps)")
    aid = args["id"]
    if not isinstance(aid, str) or not ID_APP.match(aid):
        raise ErrorEntrada("id: identificador del catálogo, tal como lo devolvió listar_apps")
    carpeta = carpeta or carpeta_sesion()
    app = next((a for a in lee_catalogo(carpeta) if a["id"] == aid), None)
    if not app:
        raise ErrorEntrada("id: no está en el catálogo; usa listar_apps")
    buzon = os.path.join(carpeta, "ordenes")
    if not os.path.isdir(buzon):
        raise ErrorEntrada("la sesión pocketAlfred no está en marcha (no hay quien abra la app)")
    datos = json.dumps({"accion": "lanzar_app", "app": aid}).encode("utf-8")
    escribe_atomico(buzon, nombre_nuevo("orden"), datos)
    return {"id": aid, "nombre": app["nombre"]}


HERRAMIENTA_LISTAR = {
    "name": "listar_apps",
    "title": "Apps instaladas",
    "description": "Lista las apps clásicas instaladas en el teléfono y las creaciones de Alfred "
                   "(solo nombre e identificador). Úsala antes de abrir_app, o para saber si ya hay "
                   "una app para algo antes de construir una.",
    "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
}
HERRAMIENTA_ABRIR = {
    "name": "abrir_app",
    "title": "Abrir una app",
    "description": "Abre en el teléfono una app del catálogo por su identificador (el que devuelve "
                   "listar_apps). Si ya está abierta, la trae al frente. Úsala cuando la persona pide "
                   "abrir una app concreta o cuando una app existente resuelve la petición mejor que una "
                   "tarjeta. No ejecuta comandos: solo ids del catálogo.",
    "inputSchema": {"type": "object", "properties": {"id": {"type": "string", "maxLength": 140}},
                    "required": ["id"], "additionalProperties": False},
}

HERRAMIENTAS = {"crear_tarjeta": (HERRAMIENTA, crear_tarjeta), "anotar_en_dia": (HERRAMIENTA_DIA, anotar_en_dia),
                "listar_apps": (HERRAMIENTA_LISTAR, listar_apps), "abrir_app": (HERRAMIENTA_ABRIR, abrir_app)}


def texto_resultado(nombre, r):
    if nombre == "listar_apps":
        partes = [f"{a['nombre']} ({a['id']})" for a in r["apps"]]
        crea = [f"{a['nombre']} ({a['id']})" for a in r["creaciones"]]
        return ("Apps: " + (", ".join(partes) or "ninguna") + ". Creaciones de Alfred: "
                + (", ".join(crea) or "ninguna") + ".")
    if nombre == "abrir_app":
        return f"Abriendo {r['nombre']} en el teléfono."
    if nombre == "anotar_en_dia":
        return f"Entrada {'actualizada' if r['actualizada'] else 'anotada'} en Tu día ({r['estado']}, {r['hora']})."
    extra = " También está en Tu día." if r.get("dia") else ""
    return f"Tarjeta creada ({r['tipo']}), caduca {r['caduca']}.{extra}"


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
            "instructions": "Herramientas del teléfono de pocketAlfred. "
                            "Usa crear_tarjeta para enseñar información breve en Inicio y "
                            "anotar_en_dia para el trabajo de los agentes en la línea de tiempo Tu día. "
                            "listar_apps y abrir_app abren apps clásicas por su identificador.",
        })
    if es_notificacion:
        return None   # notifications/initialized, cancelled... nada que responder
    if metodo == "ping":
        return respuesta(id_, {})
    if metodo == "tools/list":
        return respuesta(id_, {"tools": [h for h, _ in HERRAMIENTAS.values()]})
    if metodo == "tools/call":
        if not isinstance(params, dict) or params.get("name") not in HERRAMIENTAS:
            return respuesta(id_, error={"code": -32602, "message": "herramienta desconocida"})
        nombre = params["name"]
        try:
            r = HERRAMIENTAS[nombre][1](params.get("arguments") or {})
        except ErrorEntrada as e:
            return respuesta(id_, {"content": [{"type": "text", "text": f"Error: {e}"}], "isError": True})
        except OSError as e:
            print(f"{NOMBRE}: error de disco: {e}", file=sys.stderr)
            return respuesta(id_, {"content": [{"type": "text", "text": "Error: no se pudo guardar"}],
                                   "isError": True})
        return respuesta(id_, {
            "content": [{"type": "text", "text": texto_resultado(nombre, r)}],
            "structuredContent": r,
            "isError": False,
        })
    return respuesta(id_, error={"code": -32601, "message": f"método no soportado: {metodo}"})


def main():
    os.umask(0o077)
    for linea in sys.stdin:
        linea = linea.strip()
        if not linea:
            continue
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
