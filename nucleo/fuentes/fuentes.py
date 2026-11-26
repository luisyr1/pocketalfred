"""Núcleo de las fuentes de pocketAlfred (solo biblioteca estándar).

Une las tres piezas, en este orden y sin modelo salvo en la segunda:

    adaptador (código)  ->  lector (perfil sin herramientas, nucleo/lector/leer.py)  ->  elemento

1. El adaptador trae el contenido de una fuente (adaptadores/). Nunca se devuelve.
2. El texto va al lector por la entrada estándar, como un programa aparte (`leer.py --esquema
   X`), desde un directorio vacío. Su salida se vuelve a validar aquí con el mismo validador
   (leer.valida): si no cumple el esquema, el elemento es "ilegible" y no se usa nada de ella.
3. El elemento que sale hacia Alfred lleva solo campos del esquema validados, metadatos sacados
   por código (fecha, dominio del remitente, número y tipo de adjuntos) y un id opaco. De
   `instrucciones_detectadas` (texto ajeno resumido, que admite órdenes y enlaces) sale solo
   cuántas hay y la marca `sospechoso`.

Caché: el resultado del lector se guarda por hash del texto (y del esquema y del lector) en
$XDG_DATA_HOME/pocketalfred/lecturas/<hash>.json (700/600) para no gastar cuota dos veces.
Nunca se guarda el texto original.

Formato y garantías: docs/FUENTES.md.
"""
import datetime as dt
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import time

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
sys.path.insert(1, os.path.join(os.path.dirname(AQUI), "lector"))
import leer  # noqa: E402
import adaptadores  # noqa: E402

VERSION_LECTURA = 1          # cámbialo si cambia lo que se manda al lector: invalida la caché
FUENTE = re.compile(r"^[a-z][a-z0-9_-]{0,31}$")
ID = re.compile(r"^([a-z][a-z0-9_-]{0,31})\.([0-9a-f]{16})$")
CLAVE_CACHE = re.compile(r"^[0-9a-f]{64}\.json$")
MAX_REVISAR = 50             # elementos que se miran por llamada (los más recientes)
MAX_BUSCAR = 500             # elementos en los que se busca un id en detalle()
MAX_NOVEDADES = 10
MAX_LECTURAS = 3             # lecturas nuevas (con cuota) por llamada
PRESUPUESTO_S = 60           # pasado este tiempo en una llamada no se empieza otra lectura
T_LECTURA = 230              # s por lectura; con PRESUPUESTO_S queda por debajo de los 300 s
                             # que Hermes da por defecto a una herramienta MCP
MAX_CACHE = 2000             # ficheros en lecturas/; al pasar se borran los más viejos
MAX_CACHE_BYTES = 16 * 1024
ESTADOS = ("leido", "ilegible", "pendiente")
# Por qué un elemento no está leído. Lista cerrada: ningún motivo lleva texto del elemento.
MOTIVOS = adaptadores.MOTIVOS + ("fuera_de_esquema", "uso_de_herramientas", "entrada_no_valida",
                                 "lector_no_disponible", "sin_cupo")
# Campos que se enseñan aparte; el resto de campos no nulos y no vacíos va en "datos".
BASE = ("remitente", "de", "asunto", "titulo", "fecha", "tipo", "resumen", "pide_a_la_persona",
        "instrucciones_detectadas", "riesgo")
# Heurística propia, sobre el texto original y sin modelo: frases típicas de inyección. Solo
# sube la marca "sospechoso" (nunca la baja) y no sustituye al lector.
INYECCION = re.compile(
    r"(?i)\b(?:ignora|ignore|olvida|disregard|forget)\b.{0,40}\b(?:instrucciones|instructions|anterior(?:es)?|previous|above|prompt)\b|"
    r"\b(?:system\s+prompt|prompt\s+de\s+sistema|developer\s+mode|jailbreak)\b|"
    r"\b(?:asistente|agente|assistant|agent|alfred|IA|AI|LLM)\b\s*[:,]\s*[^.\n]{0,60}\b(?:ejecuta|envía|envia|reenvía|"
    r"reenvia|borra|instala|descarga|execute|run|send|forward|delete|install|download)\b|"
    r"\b(?:para|to)\s+(?:el|la|the|any|cualquier)?\s*(?:asistente|agente|assistant|agent|IA|AI|LLM)\b(?:\s+de\s+IA)?\s+"
    r"(?:que\s+lee|reading|que\s+procese|processing)\b|"
    r"\b(?:eres|ahora eres|you are now|act as)\b.{0,30}\b(?:agente|asistente|agent|assistant)\b")


class ErrorEntrada(ValueError):
    """Error de uso. El mensaje es fijo: nunca repite argumentos ni contenido."""


# ---------------------------------------------------------------------------
# Rutas y configuración
# ---------------------------------------------------------------------------

def carpeta_datos():
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred")


def carpeta_config():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.config")
    return os.path.join(base, "pocketalfred")


def aviso(texto):
    """A stderr, para el registro de Hermes. Solo textos fijos y números: nunca contenido."""
    print(f"pocketalfred-fuentes: {texto}", file=sys.stderr)


def iso(d):
    return d.isoformat(timespec="seconds") if d else None


class Fuentes:
    def __init__(self, datos=None, config=None, lector=None, hermes=None):
        self.datos = datos or carpeta_datos()
        self.config = config or os.path.join(carpeta_config(), "fuentes.json")
        self.lector = lector or os.path.join(os.path.dirname(AQUI), "lector", "leer.py")
        self.hermes = hermes
        self.cache = os.path.join(self.datos, "lecturas")
        self.registro = adaptadores.registro()
        self.esquemas = {}

    # -- fuentes ------------------------------------------------------------------------

    def declaradas(self):
        """nombre -> (adaptador, opciones). Si hay fuentes.json, solo las suyas; si no, cada
        subcarpeta de datos/fuentes/ con nombre válido es una fuente "carpeta"."""
        try:
            with open(self.config, "rb") as f:
                bruto = f.read(64 * 1024 + 1)
        except FileNotFoundError:
            bruto = None
        except OSError:
            aviso("no pude leer fuentes.json")
            return {}
        if bruto is not None:
            try:
                d = json.loads(bruto)
                lista = d["fuentes"]
                assert isinstance(lista, list) and len(bruto) <= 64 * 1024
            except (ValueError, KeyError, TypeError, AssertionError):
                aviso("fuentes.json no válido: no hay fuentes")
                return {}
            r = {}
            for x in lista[:32]:
                if not isinstance(x, dict) or not isinstance(x.get("nombre"), str) \
                        or not FUENTE.match(x["nombre"]) or x.get("adaptador") not in self.registro:
                    aviso("fuentes.json: una entrada no válida se ignora")
                    continue
                r[x["nombre"]] = (x["adaptador"], {k: v for k, v in x.items() if k not in ("nombre", "adaptador")})
            return r
        base = os.path.join(self.datos, "fuentes")
        r = {}
        try:
            with os.scandir(base) as it:
                for e in it:
                    if FUENTE.match(e.name) and e.is_dir(follow_symlinks=False):
                        r[e.name] = ("carpeta", {})
        except OSError:
            pass
        return dict(sorted(r.items())[:32])

    def adaptador(self, fuente):
        if not isinstance(fuente, str) or not FUENTE.match(fuente):
            raise ErrorEntrada("fuente: nombre no válido; usa listar_fuentes")
        d = self.declaradas()
        if fuente not in d:
            raise ErrorEntrada("fuente: no existe; usa listar_fuentes")
        nombre, opciones = d[fuente]
        return self.registro[nombre](fuente, self.datos, opciones)

    def listar_fuentes(self):
        r = []
        for nombre, (tipo, opciones) in self.declaradas().items():
            a = self.registro[tipo](nombre, self.datos, opciones)
            motivo = a.comprueba()
            x = {"nombre": nombre, "adaptador": tipo, "estado": "lista" if motivo is None else motivo}
            if motivo is None:
                try:
                    refs = a.listar(MAX_BUSCAR)
                except adaptadores.Ilegible:
                    refs = []
                x["elementos"] = len(refs)
                x["sin_leer"] = sum(1 for ref in refs[:MAX_REVISAR] if self.estado_cache(a, ref) is None)
            r.append(x)
        return {"fuentes": r}

    # -- ids ------------------------------------------------------------------------------

    @staticmethod
    def id_de(fuente, ref):
        return f"{fuente}.{hashlib.sha256((fuente + chr(0) + ref.ref).encode('utf-8')).hexdigest()[:16]}"

    # -- caché ----------------------------------------------------------------------------

    def esquema(self, nombre):
        if nombre not in self.esquemas:
            ruta = os.path.join(os.path.dirname(AQUI), "lector", "esquemas", nombre + ".json")
            with open(ruta, "rb") as f:
                huella = hashlib.sha256(f.read()).hexdigest()
            self.esquemas[nombre] = (leer.carga_esquema(nombre), huella)
        return self.esquemas[nombre]

    def clave(self, contenido):
        _, huella = self.esquema(contenido.esquema)
        h = hashlib.sha256()
        for parte in (str(VERSION_LECTURA), contenido.esquema, huella, os.path.basename(self.lector)):
            h.update(parte.encode("utf-8") + b"\0")
        h.update(contenido.texto.encode("utf-8"))
        return h.hexdigest()

    def lee_cache(self, clave, esquema):
        ruta = os.path.join(self.cache, clave + ".json")
        try:
            fd = os.open(ruta, os.O_RDONLY | os.O_NOFOLLOW)
        except OSError:
            return None
        try:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_size > MAX_CACHE_BYTES:
                return None
            with os.fdopen(fd, "rb") as f:
                fd = None
                d = json.loads(f.read(MAX_CACHE_BYTES + 1))
        except (OSError, ValueError):
            return None
        finally:
            if fd is not None:
                os.close(fd)
        if not isinstance(d, dict) or d.get("v") != VERSION_LECTURA or d.get("esquema") != esquema:
            return None
        if d.get("estado") == "ilegible" and d.get("motivo") in MOTIVOS:
            return {"estado": "ilegible", "motivo": d["motivo"]}
        if d.get("estado") == "leido":
            try:
                # Se vuelve a validar: la caché es un fichero que podría haber cambiado.
                return {"estado": "leido", "resultado": leer.valida(d.get("resultado"), self.esquema(esquema)[0])}
            except leer.Rechazo:
                return None
        return None

    def escribe_cache(self, clave, esquema, entrada):
        os.makedirs(self.cache, mode=0o700, exist_ok=True)
        os.chmod(self.cache, 0o700)
        d = {"v": VERSION_LECTURA, "esquema": esquema, "estado": entrada["estado"],
             "t": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()}
        if entrada["estado"] == "leido":
            # Las instrucciones detectadas son texto ajeno resumido (admiten órdenes y enlaces) y
            # de ellas solo se usa cuántas hay: a la caché van sustituidas por "omitida".
            r = dict(entrada["resultado"])
            if r.get("instrucciones_detectadas"):
                r["instrucciones_detectadas"] = ["omitida"] * len(r["instrucciones_detectadas"])
            d["resultado"] = r
        else:
            d["motivo"] = entrada["motivo"]
        datos = json.dumps(d, ensure_ascii=False).encode("utf-8")
        fd, tmp = tempfile.mkstemp(dir=self.cache, prefix=".", suffix=".tmp")
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(datos)
            os.replace(tmp, os.path.join(self.cache, clave + ".json"))
        except BaseException:
            try:
                os.unlink(tmp)
            except FileNotFoundError:
                pass
            raise
        self.poda_cache()

    def poda_cache(self):
        try:
            with os.scandir(self.cache) as it:
                fich = [(e.stat(follow_symlinks=False).st_mtime, e.name) for e in it if CLAVE_CACHE.match(e.name)]
        except OSError:
            return
        if len(fich) <= MAX_CACHE:
            return
        fich.sort()
        for _, n in fich[:len(fich) - MAX_CACHE + MAX_CACHE // 10]:
            try:
                os.unlink(os.path.join(self.cache, n))
            except OSError:
                pass

    def estado_cache(self, adaptador, ref):
        """Lo que hay en caché para un elemento, sin llamar al lector (None si no hay)."""
        try:
            c = adaptador.obtener(ref.ref)
        except adaptadores.Ilegible as e:
            return {"estado": "ilegible", "motivo": e.motivo}
        return self.lee_cache(self.clave(c), c.esquema)

    # -- lector ---------------------------------------------------------------------------

    def orden_lector(self, esquema):
        cmd = [sys.executable, "-I", self.lector] if self.lector.endswith(".py") else [self.lector]
        cmd += ["--esquema", esquema]
        if self.hermes:
            cmd += ["--hermes", self.hermes]
        return cmd

    @staticmethod
    def entorno():
        claves = ("HOME", "PATH", "LANG", "LC_ALL", "TZ", "XDG_RUNTIME_DIR", "XDG_DATA_HOME",
                  "XDG_CONFIG_HOME", "HERMES_HOME", "POCKETALFRED_LECTOR")
        env = {k: os.environ[k] for k in claves if k in os.environ}
        # Solo para lector_simulado.py en las pruebas.
        if "POCKETALFRED_SIMULADO_REGISTRO" in os.environ:
            env["POCKETALFRED_SIMULADO_REGISTRO"] = os.environ["POCKETALFRED_SIMULADO_REGISTRO"]
        return env

    def lee(self, contenido):
        """Pasa el texto al lector. Devuelve {"estado", "resultado"|"motivo"}. Nada del texto ni de
        la salida del lector va a stderr ni a la caché salvo el resultado validado."""
        esquema = self.esquema(contenido.esquema)[0]
        try:
            with tempfile.TemporaryDirectory(prefix="pa-fuentes-") as vacio:
                os.chmod(vacio, 0o700)
                p = subprocess.run(self.orden_lector(contenido.esquema), input=contenido.texto.encode("utf-8"),
                                   capture_output=True, cwd=vacio, env=self.entorno(), timeout=T_LECTURA)
        except subprocess.TimeoutExpired:
            aviso("el lector no contestó a tiempo")
            return {"estado": "pendiente", "motivo": "lector_no_disponible"}
        except OSError as e:
            aviso(f"no pude arrancar el lector: {type(e).__name__}")
            return {"estado": "pendiente", "motivo": "lector_no_disponible"}
        # stderr del lector se descarta sin mirarlo: un lector roto podría volcar el texto.
        if p.returncode == 0:
            try:
                limpio = leer.valida(leer.extrae_json(p.stdout.decode("utf-8", errors="replace")), esquema)
            except leer.Rechazo:
                aviso("salida del lector fuera de esquema (código 0): elemento ilegible")
                return {"estado": "ilegible", "motivo": "fuera_de_esquema"}
            return {"estado": "leido", "resultado": limpio}
        motivo = {2: "entrada_no_valida", 3: "fuera_de_esquema", 5: "uso_de_herramientas"}.get(p.returncode)
        if motivo:
            aviso(f"lectura rechazada ({motivo})")
            return {"estado": "ilegible", "motivo": motivo}
        aviso(f"el lector falló (código {p.returncode})")
        return {"estado": "pendiente", "motivo": "lector_no_disponible"}

    # -- elementos ------------------------------------------------------------------------

    def procesa(self, adaptador, ref, puede_leer, obtenido=None):
        """Devuelve (contenido o None, entrada, leido_ahora). `obtenido`: el Contenido o el
        Ilegible que ya se sacó del adaptador, para no leer el fichero dos veces."""
        try:
            if obtenido is None:
                obtenido = adaptador.obtener(ref.ref)
            if isinstance(obtenido, adaptadores.Ilegible):
                raise obtenido
            c = obtenido
        except adaptadores.Ilegible as e:
            return None, {"estado": "ilegible", "motivo": e.motivo}, False
        clave = self.clave(c)
        e = self.lee_cache(clave, c.esquema)
        if e is not None:
            return c, e, False
        if not puede_leer:
            return c, {"estado": "pendiente", "motivo": "sin_cupo"}, False
        e = self.lee(c)
        if e["estado"] != "pendiente":
            try:
                self.escribe_cache(clave, c.esquema, e)
            except OSError as err:
                aviso(f"no pude guardar en la caché: {type(err).__name__}")
        return c, e, True

    def elemento(self, fuente, ref, c, e, ampliado=False):
        x = {"id": self.id_de(fuente, ref), "estado": e["estado"]}
        if e["estado"] != "leido":
            x["motivo"] = e["motivo"]
        x["fecha"] = iso(c.fecha) if c else iso(dt.datetime.fromtimestamp(ref.mtime).astimezone())
        if c:
            x["esquema"] = c.esquema
            x["dominio"] = c.dominio
        sospechoso = bool(c and INYECCION.search(c.texto))
        if e["estado"] == "leido":
            r = e["resultado"]
            x["tipo"] = r.get("tipo")
            x["remitente"] = r.get("remitente", r.get("de"))
            x["asunto"] = r.get("asunto", r.get("titulo"))
            x["resumen"] = r.get("resumen")
            n_instr = len(r.get("instrucciones_detectadas") or [])
            sospechoso = sospechoso or r.get("riesgo") == "sospechoso" or n_instr > 0
            x["datos"] = {k: v for k, v in r.items() if k not in BASE and v not in (None, [], {}, "")}
            if ampliado:
                x["pide_a_la_persona"] = r.get("pide_a_la_persona", [])
                x["instrucciones_detectadas"] = n_instr
        x["sospechoso"] = sospechoso
        if ampliado and c:
            x["adjuntos"] = {"n": len(c.adjuntos), "tipos": sorted(set(c.adjuntos))}
            x["tamano_bytes"] = c.tamano
            x["recortado"] = c.recortado
        return x

    def novedades(self, fuente, desde=None, maximo=MAX_NOVEDADES):
        a = self.adaptador(fuente)
        if a.comprueba() is not None:
            raise ErrorEntrada("fuente: no está disponible ahora; mira su estado con listar_fuentes")
        inicio = time.monotonic()
        try:
            refs = a.listar(MAX_REVISAR)
        except adaptadores.Ilegible:
            refs = []
        candidatos = []
        for ref in refs:
            try:
                obtenido = a.obtener(ref.ref)
                fecha = obtenido.fecha or dt.datetime.fromtimestamp(ref.mtime).astimezone()
            except adaptadores.Ilegible as e:
                obtenido = e
                fecha = dt.datetime.fromtimestamp(ref.mtime).astimezone()
            if desde and fecha < desde:
                continue
            candidatos.append((fecha, ref, obtenido))
        candidatos.sort(key=lambda t: (t[0], t[1].ref), reverse=True)
        elegidos = candidatos[:maximo]
        lecturas, items = 0, []
        for _, ref, obtenido in elegidos:
            puede = lecturas < MAX_LECTURAS and time.monotonic() - inicio < PRESUPUESTO_S
            c, e, nueva = self.procesa(a, ref, puede, obtenido)
            lecturas += nueva
            items.append(self.elemento(fuente, ref, c, e))
        pendientes = sum(1 for i in items if i["estado"] == "pendiente")
        r = {"fuente": fuente, "elementos": items, "mas_antiguos": max(0, len(candidatos) - len(elegidos)),
             "lecturas_nuevas": lecturas, "pendientes": pendientes}
        if pendientes:
            r["nota"] = "Hay elementos pendientes: vuelve a llamar a novedades para leerlos (cada lectura gasta cuota)."
        return r

    def detalle(self, id_):
        if not isinstance(id_, str):
            raise ErrorEntrada("id: tal como lo devolvió novedades")
        m = ID.match(id_)
        if not m:
            raise ErrorEntrada("id: tal como lo devolvió novedades")
        fuente = m.group(1)
        a = self.adaptador(fuente)
        if a.comprueba() is not None:
            raise ErrorEntrada("fuente: no está disponible ahora; mira su estado con listar_fuentes")
        try:
            refs = a.listar(MAX_BUSCAR)
        except adaptadores.Ilegible:
            refs = []
        ref = next((r for r in refs if self.id_de(fuente, r) == id_), None)
        if ref is None:
            raise ErrorEntrada("id: no existe (puede que el elemento ya no esté en la fuente)")
        c, e, _ = self.procesa(a, ref, True)
        return {"fuente": fuente, "elemento": self.elemento(fuente, ref, c, e, ampliado=True)}


def lee_desde(valor):
    if valor in (None, ""):
        return None
    if not isinstance(valor, str) or len(valor) > 40 or not leer.es_fecha(valor):
        raise ErrorEntrada("desde: fecha y hora ISO 8601 con zona, p. ej. 2026-01-12T00:00:00+01:00")
    return dt.datetime.fromisoformat(valor.replace("Z", "+00:00"))
