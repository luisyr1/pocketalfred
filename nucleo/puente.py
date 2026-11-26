#!/usr/bin/env python3
"""Puente entre el shell QML de pocketAlfred y el agente (Hermes), solo biblioteca estándar.

    puente.py [--simulado] [--dir DIR] [--vigilar-pid PID] [--tarjetas DIR]
              [--hermes RUTA] [--registrar-contenido]

Hacia el agente: `hermes acp` (Agent Client Protocol, JSON-RPC por stdio). Un solo
proceso y una sola sesión mientras vive el puente, así que la conversación mantiene
el contexto entre mensajes, y los eventos llegan en streaming (fragmentos de texto,
llamadas a herramientas, fin de turno). Se descartaron `hermes chat --format
stream-json` (un proceso nuevo por mensaje, con su arranque, y el contexto solo con
--resume) y el servidor de API del gateway (otro puerto, una clave que guardar y un
servicio de ~230 MB).

Hacia el shell: una cola de ficheros en $XDG_RUNTIME_DIR/pocketalfred/ (tmpfs, 700,
se borra al salir). Sin puertos: QML puro no lee SSE ni sockets, pero sí ficheros con
XMLHttpRequest. Es una solución de prototipo; la forma final será un anfitrión C++
con un socket Unix.

    peticiones/<id>.json   lo escribe el shell (XHR PUT): {"id", "texto"} o
                           {"id", "accion": "cancelar"}; el puente lo lee y lo borra.
    eventos/<id>.jsonl     lo escribe el puente: un evento JSON por línea, solo
                           añadiendo; el shell lo sondea cada ~100 ms.
    estado.json            estado del puente (arrancando, listo, ocupado, error).
    acciones/<id>.json     lo escribe el shell (XHR PUT) al deslizar o pulsar en una
                           tarjeta: {"id", "accion", "fichero", ...}; el puente lo
                           atiende y lo borra. Ver "Acciones sobre las tarjetas".

Acciones sobre las tarjetas (las atiende el bucle principal, no el agente: funcionan
aunque Hermes no haya arrancado o no exista). El shell solo lee ficheros; quien los
mueve es el puente, que vive exactamente lo que vive el shell:
    descartar   tarjetas/X.json -> archivo/X.json (con "archivada" y "motivo")
    conservar   "fijada": true          soltar   "fijada": false
    responder   invitación: campos.respuesta (aceptada, quiza, rechazada, pendiente)
    recuperar   archivo/X.json -> tarjetas/X.json, si no ha caducado
    vaciar_caducadas   borra del archivo las caducadas
    vista       la tarjeta estuvo en pantalla (solo deja la señal, una por tarjeta)
Acciones de la bienvenida (cerebros, usar_cerebro {cerebro}, onboarding {nombre,
iniciativa, saltada, cerebro}): las atiende nucleo/onboarding.py (docs/ONBOARDING.md);
deja el estado de los cerebros en bienvenida.json, junto a estado.json.
Acciones de apps (lanzar_app {app}, activar_ventana {ventana}, cerrar_ventana
{ventana}, volver_a_alfred): se validan y pasan al buzón ordenes/ del ayudante
de la sesión (docs/APPS.md). Lo mismo las de Ajustes que son de la sesión (ajuste
{clave, valor}, confirmar_bloqueo {activar}, bloquear, brillo {porcentaje}); las
demás de Ajustes (ajustes, persona, vaciar_archivo, olvidar_aprendido) las atiende
nucleo/ajustes.py y dejan ajustes.json (docs/AJUSTES.md).
Cada acción deja una línea en senales.jsonl (tipo de tarjeta, acción, quién, cuándo y un
id anónimo de la tarjeta; nada del contenido). La señal "caducada" dice además si la
tarjeta se tocó antes ("tocada"). Al arrancar se lanza aprendizaje/resumir.py en segundo
plano. Además, una vez por minuto: las tarjetas caducadas y no fijadas
pasan al archivo (salvo los avisos, que son del ayudante de la sesión), y se borra lo
archivado hace más de 7 días y las entradas del día de hace más de 7 días.

Eventos (campo "t"; "ms" = milisegundos desde que se recibió la petición):
    recibida                      la petición está en cola
    texto        d                fragmento de la respuesta
    pensando                      el modelo razona (sin contenido)
    herramienta  fase=inicio|fin, nombre, llamada, ok (en fin)
    fin          motivo           fin de turno
    error        tipo, mensaje    tipo: sin_sesion, sin_red, limite, tiempo,
                                  nucleo, permiso, otro

Privacidad: el texto de las conversaciones solo pasa por el directorio de arriba. El
registro (stderr) anota tiempos, tamaños y nombres de herramientas, nunca contenido,
salvo con --registrar-contenido. La salida de error de Hermes (que sí incluye el
texto de la petición) no se vuelca: se guarda en memoria para clasificar errores.
"""
import argparse
import collections
import datetime as dt
import hashlib
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
try:
    import onboarding  # noqa: E402  (nucleo/onboarding.py, junto al puente)
except ImportError:      # una instalación vieja sin él: la bienvenida no podrá guardar
    onboarding = None
try:
    import ajustes as ajustes_mod  # noqa: E402  (nucleo/ajustes.py: Ajustes del shell)
except ImportError:
    ajustes_mod = None

ID_VALIDO = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
MAX_TEXTO = 8000

T_ARRANQUE = 90        # s para initialize + session/new
T_PRIMER_EVENTO = 90   # s desde el envío hasta el primer evento del agente
T_TURNO = 300          # s como máximo por turno
T_SILENCIO = 120       # s sin ningún evento a mitad de turno

REGISTRAR_CONTENIDO = False


def registro(*partes):
    print(time.strftime("%H:%M:%S"), "puente:", *partes, file=sys.stderr, flush=True)


def escribe_atomico(ruta, datos):
    tmp = ruta + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(datos)
    os.replace(tmp, ruta)


class Turno:
    """Una petición: escribe sus eventos en eventos/<id>.jsonl."""

    def __init__(self, carpeta, id_, texto):
        self.id = id_
        self.texto = texto
        self.ruta = os.path.join(carpeta, id_ + ".jsonl")
        self.t0 = time.monotonic()
        self.primer_texto = None
        self.caracteres = 0
        self.cola_texto = ""    # últimos caracteres, solo en memoria, para clasificar errores
        self.cancelado = threading.Event()
        self.cerrado = False
        self.lock = threading.Lock()
        self.ultimo_evento = time.monotonic()

    def ms(self):
        return int((time.monotonic() - self.t0) * 1000)

    def emite(self, clase, **campos):
        with self.lock:
            if self.cerrado:
                return
            if clase in ("fin", "error"):
                self.cerrado = True
            ev = {"t": clase, "ms": self.ms()}
            ev.update(campos)
            linea = (json.dumps(ev, ensure_ascii=False) + "\n").encode("utf-8")
            fd = os.open(self.ruta, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            try:
                os.write(fd, linea)   # una sola escritura por línea
            finally:
                os.close(fd)
            self.ultimo_evento = time.monotonic()
        if clase == "texto":
            self.caracteres += len(campos.get("d", ""))
            self.cola_texto = (self.cola_texto + campos.get("d", ""))[-2000:]
            if self.primer_texto is None:
                self.primer_texto = ev["ms"]
                registro(f"[{self.id}] primer fragmento a {ev['ms']} ms")
        elif clase == "herramienta":
            registro(f"[{self.id}] herramienta {campos.get('nombre')} {campos.get('fase')}"
                     + ("" if campos.get("fase") == "inicio" else f" ok={campos.get('ok')}")
                     + f" a {ev['ms']} ms")
        elif clase == "fin":
            registro(f"[{self.id}] fin a {ev['ms']} ms ({self.caracteres} caracteres, motivo {campos.get('motivo')})")
            if REGISTRAR_CONTENIDO:
                registro(f"[{self.id}] (contenido) petición: {self.texto!r}")
        elif clase == "error":
            registro(f"[{self.id}] error {campos.get('tipo')} a {ev['ms']} ms")


# ---------------------------------------------------------------------------
# Agente simulado: para probar el shell sin Hermes ni cuenta.
# ---------------------------------------------------------------------------

class AgenteSimulado:
    nombre = "simulado"

    def __init__(self, tarjetas=None, dia=None):
        self.tarjetas = tarjetas
        self.dia = dia
        self.n = 0

    def arranca(self):
        time.sleep(0.3)

    def para(self):
        pass

    def pide(self, turno):
        self.n += 1
        t = turno.texto.lower()
        if "#error" in t:
            tipo = t.split("#error-", 1)[1].split()[0] if "#error-" in t else "otro"
            time.sleep(0.6)
            turno.emite("error", tipo=tipo, mensaje=MENSAJES.get(tipo, MENSAJES["otro"]))
            return
        time.sleep(0.4)
        turno.emite("pensando")
        time.sleep(0.5)
        crea = any(p in t for p in ("crea", "nota", "tarjeta", "apunta", "recuerda"))
        organiza = any(p in t for p in ("libera", "libéra", "organiza", "tarde"))
        if organiza:
            # Como Hermes con anotar_en_dia: un agente se pone a ello y lo deja en Tu día.
            turno.emite("herramienta", fase="inicio", nombre="mcp__telefono__anotar_en_dia", llamada="sim-d")
            ok = True
            try:
                sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
                import servidor_mcp
                ahora = dt.datetime.now().astimezone().replace(microsecond=0)
                servidor_mcp.anotar_en_dia({
                    "hora": ahora.isoformat(), "titulo": "Reorganizar la tarde", "origen": "agente",
                    "agente": "Agenda", "estado": "en_curso", "progreso": 30,
                    "detalle": "Moviendo lo que se puede mover"}, carpeta=self.dia)
                servidor_mcp.anotar_en_dia({
                    "hora": (ahora + dt.timedelta(hours=3)).isoformat(), "titulo": "Tarde libre",
                    "origen": "agente", "agente": "Agenda", "estado": "previsto",
                    "detalle": "Te aviso si algo no se puede mover"}, carpeta=self.dia)
            except Exception as e:   # noqa: BLE001
                registro("simulado: no pude anotar en el día:", type(e).__name__)
                ok = False
            time.sleep(0.6)
            turno.emite("herramienta", fase="fin", nombre="mcp__telefono__anotar_en_dia", llamada="sim-d", ok=ok)
            self._escribe(turno, "Me pongo con ello: lo tienes en Tu día y te aviso cuando acabe.")
        elif crea:
            # Imita lo que hace Hermes de verdad: descubre la herramienta, la usa,
            # intenta comprobar el resultado con la terminal y se le deniega.
            turno.emite("herramienta", fase="inicio", nombre="tool_describe", llamada="sim-0")
            time.sleep(0.3)
            turno.emite("herramienta", fase="fin", nombre="tool_describe", llamada="sim-0", ok=True)
            turno.emite("herramienta", fase="inicio", nombre="mcp__telefono__crear_tarjeta", llamada="sim-1")
            ok = True
            try:
                sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
                import servidor_mcp
                servidor_mcp.crear_tarjeta({
                    "tipo": "nota", "titulo": "Nota simulada",
                    "campos": {"texto": "Creada por el agente simulado del puente."},
                    "caduca_en_minutos": 5}, carpeta=self.tarjetas)
            except Exception as e:   # noqa: BLE001
                registro("simulado: no pude crear la tarjeta:", type(e).__name__)
                ok = False
            time.sleep(0.8)
            turno.emite("herramienta", fase="fin", nombre="mcp__telefono__crear_tarjeta", llamada="sim-1", ok=ok)
            turno.emite("herramienta", fase="inicio", nombre="terminal", llamada="sim-2")
            time.sleep(0.5)
            turno.emite("permiso", nombre="script execution via -e/-c flag", denegado=True)
            turno.emite("herramienta", fase="fin", nombre="terminal", llamada="sim-2", ok=False)
            self._escribe(turno, "Ya está: una nota que se irá sola en 5 minutos.")
        else:
            self._escribe(turno, "Hola, soy el agente simulado del puente. Esta es la respuesta "
                                 f"número {self.n} de la conversación, y llega a trozos para "
                                 "probar el streaming en la pantalla Petición.")
        turno.emite("fin", motivo="end_turn")

    def _escribe(self, turno, frase):
        for palabra in re.findall(r"\S+\s*", frase):
            if turno.cancelado.is_set():
                turno.emite("fin", motivo="cancelled")
                return
            turno.emite("texto", d=palabra)
            time.sleep(0.06)

    def cancela(self):
        pass


# ---------------------------------------------------------------------------
# Hermes por ACP (JSON-RPC 2.0, un mensaje por línea en stdin/stdout).
# ---------------------------------------------------------------------------

MENSAJES = {
    "sin_sesion": "El núcleo no tiene sesión iniciada con ningún proveedor. Inicia sesión en Hermes "
                  "(hermes auth add openai-codex) y reintenta.",
    "sin_red": "No hay conexión con el proveedor del modelo. Comprueba la red y reintenta.",
    "limite": "El proveedor ha rechazado la petición por límite de uso. Espera un poco y reintenta.",
    "tiempo": "El núcleo tarda demasiado en responder. Reintenta en un momento.",
    "nucleo": "El núcleo (Hermes) no está disponible o se ha cerrado.",
    "permiso": "El agente pidió permiso para una acción que el shell aún no sabe aprobar.",
    "otro": "Algo ha fallado en el núcleo. Reintenta.",
}

PATRONES = [
    ("sin_sesion", re.compile(r"no (inference )?provider|not connected to any (ai )?provider|not (logged|signed) in|no credentials|"
                              r"unauthori[sz]ed|\b401\b|login required|auth(entication)? (failed|required)|"
                              r"token (expired|refresh failed)|re-?authenticate", re.I)),
    ("limite", re.compile(r"\b429\b|rate.?limit|usage limit|quota", re.I)),
    ("sin_red", re.compile(r"connecterror|connection (error|refused|reset)|apiconnectionerror|"
                           r"name or service not known|temporary failure in name resolution|"
                           r"network is unreachable|getaddrinfo|no route to host|proxyerror|"
                           r"timed? ?out", re.I)),
]


def clasifica(lineas):
    texto = "\n".join(lineas)
    for tipo, patron in PATRONES:
        if patron.search(texto):
            return tipo
    return "otro"


class ErrorACP(Exception):
    def __init__(self, tipo, detalle=""):
        super().__init__(detalle or tipo)
        self.tipo = tipo


def gateways_efimeros():
    """PIDs de "hermes ... gateway run --idle-exit" (y su supervisor) de este usuario."""
    pids = {}
    uid = os.getuid()
    for n in os.listdir("/proc"):
        if not n.isdigit():
            continue
        try:
            if os.stat("/proc/" + n).st_uid != uid:
                continue
            with open(f"/proc/{n}/cmdline", "rb") as f:
                args = f.read().decode("utf-8", "replace").split("\0")
        except OSError:
            continue
        if "hermes_cli.main" in args and "gateway" in args and "--idle-exit" in args:
            pids[int(n)] = None
        elif args and args[-1].isdigit() and any(a.endswith("process_supervisor.sh") for a in args):
            pids[int(n)] = int(args[-1])   # supervisor -> pid vigilado
    gw = {p for p, v in pids.items() if v is None}
    return gw | {p for p, v in pids.items() if v in gw}


class AgenteHermes:
    nombre = "hermes"

    def __init__(self, hermes, trabajo):
        self.hermes = hermes
        self.trabajo = trabajo
        self.proc = None
        self.sesion = None
        self.siguiente_id = 0
        self.pendientes = {}          # id -> [Event, respuesta]
        self.lock_envio = threading.Lock()
        self.turno = None
        self.llamadas = {}            # toolCallId -> nombre
        self.stderr = collections.deque(maxlen=60)   # solo en memoria

    # -- proceso ------------------------------------------------------------
    def vivo(self):
        return self.proc is not None and self.proc.poll() is None

    def arranca(self):
        if self.vivo() and self.sesion:
            return
        self.para()
        exe = shutil.which(self.hermes) or self.hermes
        if not os.path.exists(exe):
            raise ErrorACP("nucleo", "no encuentro el ejecutable de Hermes")
        os.makedirs(self.trabajo, mode=0o700, exist_ok=True)
        # `hermes acp` lanza a veces un gateway compartido que se cierra solo tras
        # unos minutos sin uso (--idle-exit) y que escapa del grupo de procesos.
        # Si no existía antes, es nuestro y se cierra con el puente.
        self.gateways_previos = gateways_efimeros()
        t0 = time.monotonic()
        self.stderr.clear()
        self.proc = subprocess.Popen(
            [exe, "acp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            cwd=self.trabajo, start_new_session=True, bufsize=0)
        threading.Thread(target=self._lee_stdout, args=(self.proc,), daemon=True).start()
        threading.Thread(target=self._lee_stderr, args=(self.proc,), daemon=True).start()
        r = self._llama("initialize", {
            "protocolVersion": 1,
            "clientCapabilities": {"fs": {"readTextFile": False, "writeTextFile": False}, "terminal": False},
            "clientInfo": {"name": "pocketalfred-puente", "version": "0.1.0"},
        }, T_ARRANQUE)
        version = (r.get("agentInfo") or {}).get("version", "?")
        r = self._llama("session/new", {"cwd": self.trabajo, "mcpServers": []}, T_ARRANQUE)
        self.sesion = r.get("sessionId")
        if not self.sesion:
            raise ErrorACP("nucleo", "Hermes no devolvió una sesión")
        registro(f"hermes acp listo en {time.monotonic() - t0:.1f} s (versión {version}, pid {self.proc.pid})")

    def para(self):
        p, self.proc, self.sesion = self.proc, None, None
        if p is None:
            return
        try:
            p.stdin.close()
        except OSError:
            pass
        for sig, espera in ((signal.SIGTERM, 5), (signal.SIGKILL, 2)):
            if p.poll() is not None:
                break
            try:
                os.killpg(p.pid, sig)
            except ProcessLookupError:
                break
            try:
                p.wait(espera)
            except subprocess.TimeoutExpired:
                pass
        # Por si quedó algún hijo del grupo (servidores MCP, node...).
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        nuevos = gateways_efimeros() - getattr(self, "gateways_previos", set())
        for pid in nuevos:
            try:
                os.kill(pid, signal.SIGTERM)
            except (ProcessLookupError, PermissionError):
                pass
        registro("hermes acp cerrado" + (f" (y {len(nuevos)} procesos de su gateway efímero)" if nuevos else ""))

    # -- JSON-RPC -----------------------------------------------------------
    def _envia(self, msg):
        datos = (json.dumps(msg, ensure_ascii=False) + "\n").encode("utf-8")
        with self.lock_envio:
            if not self.vivo():
                raise ErrorACP("nucleo", "Hermes no está en marcha")
            self.proc.stdin.write(datos)
            self.proc.stdin.flush()

    def _llama_async(self, metodo, params):
        self.siguiente_id += 1
        id_ = self.siguiente_id
        self.pendientes[id_] = [threading.Event(), None]
        self._envia({"jsonrpc": "2.0", "id": id_, "method": metodo, "params": params})
        return id_

    def _espera(self, id_, plazo):
        ev = self.pendientes[id_][0]
        fin = time.monotonic() + plazo
        while not ev.wait(0.25):
            if not self.vivo():
                self.pendientes.pop(id_, None)
                tipo = clasifica(self.stderr)
                raise ErrorACP("nucleo" if tipo == "otro" else tipo, "Hermes se cerró")
            if time.monotonic() > fin:
                self.pendientes.pop(id_, None)
                raise ErrorACP("tiempo")
        return self._resultado(self.pendientes.pop(id_)[1])

    def _resultado(self, msg):
        if "error" in msg:
            err = msg["error"] or {}
            detalle = f"{err.get('code')} {err.get('message', '')} {json.dumps(err.get('data'))}"
            registro(f"Hermes devolvió el error JSON-RPC {err.get('code')}")
            # Hermes suele explicar el fallo en el propio texto del turno.
            texto = self.turno.cola_texto if self.turno else ""
            tipo = clasifica([detalle, texto] + list(self.stderr))
            raise ErrorACP(tipo if tipo != "otro" else "nucleo", detalle)
        return msg.get("result") or {}

    def _llama(self, metodo, params, plazo):
        return self._espera(self._llama_async(metodo, params), plazo)

    def _lee_stdout(self, proc):
        for linea in proc.stdout:
            try:
                msg = json.loads(linea)
            except ValueError:
                continue
            try:
                if "method" in msg and "id" in msg:
                    self._peticion_del_agente(msg)
                elif "method" in msg:
                    if msg["method"] == "session/update":
                        self._actualizacion((msg.get("params") or {}).get("update") or {})
                elif "id" in msg and msg["id"] in self.pendientes:
                    self.pendientes[msg["id"]][1] = msg
                    self.pendientes[msg["id"]][0].set()
            except Exception as e:   # noqa: BLE001 - un mensaje raro no tumba el puente
                registro("mensaje ACP no procesado:", type(e).__name__)

    def _lee_stderr(self, proc):
        for linea in proc.stderr:
            self.stderr.append(linea.decode("utf-8", "replace").rstrip())

    def _peticion_del_agente(self, msg):
        metodo = msg["method"]
        if metodo == "session/request_permission":
            # Prototipo: sin interfaz de aprobación todavía, se deniega todo lo que
            # pida permiso (comandos peligrosos, ediciones). crear_tarjeta no lo pide.
            params = msg.get("params") or {}
            opciones = params.get("options") or []
            rechazo = next((o.get("optionId") for o in opciones if str(o.get("kind", "")).startswith("reject")), None)
            nombre = str((params.get("toolCall") or {}).get("title", "")).split(":")[0][:60]
            registro(f"permiso denegado para {nombre or 'una acción'}")
            if self.turno:
                self.turno.emite("permiso", nombre=nombre, denegado=True)
            salida = {"outcome": "selected", "optionId": rechazo} if rechazo else {"outcome": "cancelled"}
            self._envia({"jsonrpc": "2.0", "id": msg["id"], "result": {"outcome": salida}})
        else:
            self._envia({"jsonrpc": "2.0", "id": msg["id"],
                         "error": {"code": -32601, "message": "no disponible en pocketAlfred"}})

    def _actualizacion(self, u):
        turno = self.turno
        if turno is None:
            return
        tipo = u.get("sessionUpdate")
        if tipo == "agent_message_chunk":
            c = u.get("content") or {}
            if c.get("type") == "text" and c.get("text"):
                turno.emite("texto", d=c["text"])
        elif tipo == "agent_thought_chunk":
            if not getattr(turno, "pensando", False):
                turno.pensando = True
                turno.emite("pensando")
        elif tipo == "tool_call":
            nombre = str(u.get("title") or "herramienta").split(":")[0].strip()[:60]
            self.llamadas[u.get("toolCallId")] = nombre
            turno.emite("herramienta", fase="inicio", nombre=nombre, llamada=u.get("toolCallId"))
            if u.get("status") in ("completed", "failed"):
                turno.emite("herramienta", fase="fin", nombre=nombre, llamada=u.get("toolCallId"),
                            ok=u.get("status") == "completed")
        elif tipo == "tool_call_update" and u.get("status") in ("completed", "failed") \
                and u.get("toolCallId") in self.llamadas:
            id_ = u.get("toolCallId")
            turno.emite("herramienta", fase="fin", nombre=self.llamadas[id_],
                        llamada=id_, ok=u.get("status") == "completed")
        else:
            turno.ultimo_evento = time.monotonic()   # usage_update y otros: señal de vida

    # -- turnos -------------------------------------------------------------
    def pide(self, turno):
        try:
            self.arranca()
        except ErrorACP as e:
            self.para()
            turno.emite("error", tipo=e.tipo, mensaje=MENSAJES.get(e.tipo, MENSAJES["otro"]))
            return
        self.turno, self.llamadas = turno, {}
        n_stderr = len(self.stderr)
        enviado = time.monotonic()
        turno.ultimo_evento = enviado
        try:
            id_ = self._llama_async("session/prompt", {
                "sessionId": self.sesion, "prompt": [{"type": "text", "text": turno.texto}]})
            ev = self.pendientes[id_][0]
            while not ev.wait(0.25):
                ahora = time.monotonic()
                if not self.vivo():
                    tipo = clasifica(list(self.stderr)[n_stderr:])
                    raise ErrorACP("nucleo" if tipo == "otro" else tipo, "Hermes se cerró")
                sin_eventos = turno.ultimo_evento == enviado
                if turno.cancelado.is_set():
                    self._envia({"jsonrpc": "2.0", "method": "session/cancel", "params": {"sessionId": self.sesion}})
                    turno.cancelado.clear()
                if (sin_eventos and ahora - enviado > T_PRIMER_EVENTO) or ahora - enviado > T_TURNO \
                        or ahora - turno.ultimo_evento > T_SILENCIO:
                    self._envia({"jsonrpc": "2.0", "method": "session/cancel", "params": {"sessionId": self.sesion}})
                    ev.wait(10)
                    self.pendientes.pop(id_, None)
                    nuevas = list(self.stderr)[n_stderr:]
                    tipo = clasifica(nuevas)
                    raise ErrorACP(tipo if tipo in ("sin_red", "sin_sesion", "limite") else "tiempo")
            r = self._resultado(self.pendientes.pop(id_)[1])
            motivo = r.get("stopReason", "end_turn")
            if turno.caracteres == 0 and motivo == "end_turn" and not self.llamadas:
                # Turno vacío: Hermes suele registrar el fallo del proveedor solo en stderr.
                nuevas = list(self.stderr)[n_stderr:]
                raise ErrorACP(clasifica(nuevas), "respuesta vacía")
            if motivo == "refusal":
                raise ErrorACP("otro", "rechazo")
            turno.emite("fin", motivo=motivo)
        except ErrorACP as e:
            if e.tipo == "nucleo" and not self.vivo():
                self.para()
            turno.emite("error", tipo=e.tipo, mensaje=MENSAJES.get(e.tipo, MENSAJES["otro"]))
        except OSError:
            self.para()
            turno.emite("error", tipo="nucleo", mensaje=MENSAJES["nucleo"])
        finally:
            self.turno = None


# ---------------------------------------------------------------------------
# Acciones sobre las tarjetas, archivo de descartadas y limpieza.
# ---------------------------------------------------------------------------

FICHERO_VALIDO = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.json$")
ACCIONES = ("descartar", "conservar", "soltar", "responder", "recuperar", "vaciar_caducadas", "vista")
RESPUESTAS = ("pendiente", "aceptada", "quiza", "rechazada")
POR = ("deslizar", "boton", "sistema", "pantalla")
# Acciones que cuentan como "la persona tocó la tarjeta" (campo "tocada" de la
# tarjeta, que la señal "caducada" lleva después). "vista" no: solo estuvo en pantalla.
TOCAN = ("conservar", "soltar", "responder", "recuperar")
T_SALIDA = 8                 # s como máximo para cerrar; después, os._exit


def id_tarjeta(fichero):
    """Identificador anónimo de una tarjeta para unir sus señales (creada, vista,
    descartada, caducada...) sin guardar nada de su contenido: los 8 primeros
    hexadecimales del sha256 del nombre del fichero, que ya es aleatorio."""
    return hashlib.sha256(fichero.encode("utf-8")).hexdigest()[:8]
DIAS_ARCHIVO = 7
DIAS_DIA = 7
MAX_SENALES = 1024 * 1024    # bytes; al pasar, se quedan las 2000 últimas líneas
PERIODO_LIMPIEZA = 60        # s


def ahora_iso():
    return dt.datetime.now().astimezone().replace(microsecond=0).isoformat()


def iso_a_epoca(valor):
    """Segundos desde la época de una fecha ISO 8601 con zona, o None."""
    try:
        d = dt.datetime.fromisoformat(str(valor).replace("Z", "+00:00"))
    except ValueError:
        return None
    return d.timestamp() if d.tzinfo else None


def lee_json(ruta):
    with open(ruta, encoding="utf-8") as f:
        d = json.load(f)
    if not isinstance(d, dict):
        raise ValueError("no es un objeto")
    return d


def guarda_json(carpeta, nombre, d):
    """Escritura atómica (temporal oculto 600 en la misma carpeta y rename)."""
    tmp = os.path.join(carpeta, "." + nombre + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, os.path.join(carpeta, nombre))


def caducada(d, ahora):
    if d.get("fijada"):
        return False
    t = iso_a_epoca(d.get("caduca"))
    return t is not None and t <= ahora


# Acciones de apps y ventanas: no son del puente sino del ayudante de la
# sesión (sesion/ayudante.py), que tiene el catálogo y habla con phoc. El
# puente solo las valida (forma e identificadores, nunca un comando) y las
# deja en el buzón ordenes/ del ayudante, que vuelve a validarlas contra su
# catálogo y sus ventanas vivas. Sin ayudante (en el ordenador, o en Phosh)
# no hay buzón y no se hace nada.
ACCIONES_APPS = ("lanzar_app", "activar_ventana", "cerrar_ventana", "volver_a_alfred",
                 "ajuste", "confirmar_bloqueo", "bloquear", "brillo")
# Claves de sesion.conf que se cambian desde Ajustes (el ayudante las vuelve a validar;
# "bloqueo" no: se activa o se quita con confirmar_bloqueo, que pide la clave).
CLAVES_AJUSTE = ("apagar_tras", "toque_enciende", "pin_auto", "teclado", "franja", "brillo", "agente_red")
ID_PETICION = re.compile(r"^[A-Za-z0-9_-]{1,40}$")
ID_APP = re.compile(r"^(creacion:[a-z0-9][a-z0-9-]{0,47}|[A-Za-z0-9][A-Za-z0-9._+-]{0,127})$")
ID_VENTANA = re.compile(r"^v[0-9]{1,9}$")


def reenvia_orden(buzon, p):
    accion = p.get("accion")
    orden = {"accion": accion}
    if accion == "lanzar_app":
        if not isinstance(p.get("app"), str) or not ID_APP.match(p["app"]):
            return "id de app no válido"
        orden["app"] = p["app"]
    elif accion in ("activar_ventana", "cerrar_ventana"):
        if not isinstance(p.get("ventana"), str) or not ID_VENTANA.match(p["ventana"]):
            return "ventana no válida"
        orden["ventana"] = p["ventana"]
    elif accion == "ajuste":
        v = p.get("valor")
        if p.get("clave") not in CLAVES_AJUSTE:
            return "clave no válida"
        if not (v is None or isinstance(v, (bool, int, float)) or (isinstance(v, str) and len(v) <= 32)):
            return "valor no válido"
        orden["clave"], orden["valor"] = p["clave"], v
    elif accion == "confirmar_bloqueo":
        if not isinstance(p.get("activar"), bool):
            return "activar no válido"
        orden["activar"] = p["activar"]
    elif accion == "brillo":
        v = p.get("porcentaje")
        if isinstance(v, bool) or not isinstance(v, (int, float)) or not 0 <= v <= 100:
            return "porcentaje no válido"
        orden["porcentaje"] = v
    if isinstance(p.get("peticion"), str) and ID_PETICION.match(p["peticion"]):
        orden["peticion"] = p["peticion"]
    if not os.path.isdir(buzon):
        return "sin ayudante de la sesión"
    nombre = "%d-%s.json" % (time.time_ns(), os.urandom(3).hex())
    tmp = os.path.join(buzon, "." + nombre + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(orden, f)
    os.replace(tmp, os.path.join(buzon, nombre))
    return "al ayudante"


class Archivo:
    def __init__(self, datos):
        self.datos = datos
        self.tarjetas = os.path.join(datos, "tarjetas")
        self.archivo = os.path.join(datos, "archivo")
        self.dia = os.path.join(datos, "dia")
        self.senales = os.path.join(datos, "senales.jsonl")
        self.proxima_limpieza = 0.0
        self.vistas = set()      # ids con señal "vista" en esta ejecución (una por tarjeta)

    def prepara(self):
        old = os.umask(0o077)
        try:
            for d in (self.datos, self.tarjetas, self.archivo):
                os.makedirs(d, mode=0o700, exist_ok=True)
                os.chmod(d, 0o700)
        finally:
            os.umask(old)

    def senal(self, tipo, accion, por, d=None, fichero=None, **extra):
        """Una línea por acción: qué tipo de tarjeta, qué se hizo, quién y cuándo.

        Sin título ni campos: solo lo necesario para aprender qué interesa (y la
        edad de la tarjeta en minutos, para saber si se miró enseguida o tarde).
        Con el fichero, "id": un identificador anónimo de la tarjeta (id_tarjeta).
        """
        linea = {"t": ahora_iso(), "tipo": tipo, "accion": accion, "por": por}
        if fichero:
            linea["id"] = id_tarjeta(fichero)
        creada = iso_a_epoca((d or {}).get("creada"))
        if creada is not None:
            linea["edad_min"] = max(0, int((time.time() - creada) / 60))
        linea.update(extra)
        try:
            fd = os.open(self.senales, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            try:
                os.write(fd, (json.dumps(linea, ensure_ascii=False) + "\n").encode("utf-8"))
            finally:
                os.close(fd)
            if os.path.getsize(self.senales) > MAX_SENALES:
                with open(self.senales, encoding="utf-8") as f:
                    ultimas = f.readlines()[-2000:]
                fd = os.open(self.senales + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    f.writelines(ultimas)
                os.replace(self.senales + ".tmp", self.senales)
        except OSError as e:
            registro("señales: no pude escribir:", type(e).__name__)

    def atiende(self, p):
        """Atiende una acción del shell. Devuelve un texto corto para el registro."""
        accion = p.get("accion")
        if accion not in ACCIONES:
            return "acción desconocida"
        por = p.get("por") if p.get("por") in POR else "boton"
        deshacer = p.get("deshacer") is True
        extra = {"deshacer": True} if deshacer else {}
        if accion == "vaciar_caducadas":
            n = self.vacia_caducadas()
            self.senal("", accion, por, n=n)
            return f"{n} caducadas borradas del archivo"
        fichero = p.get("fichero")
        if not isinstance(fichero, str) or not FICHERO_VALIDO.match(fichero):
            return "fichero no válido"
        if accion == "vista":
            return self.vista(fichero)
        if accion == "recuperar":
            origen = os.path.join(self.archivo, fichero)
            destino = os.path.join(self.tarjetas, fichero)
            if not os.path.isfile(origen):
                return "no está en el archivo"
            if os.path.exists(destino):
                return "ya está en tarjetas"
            d = lee_json(origen)
            if caducada(d, time.time()):
                return "caducada: no se recupera"
            d.pop("archivada", None)
            d.pop("motivo", None)
            d["tocada"] = True
            guarda_json(self.tarjetas, fichero, d)
            os.unlink(origen)
            self.senal(d.get("tipo", ""), accion, por, d, fichero, **extra)
            return "recuperada"
        ruta = os.path.join(self.tarjetas, fichero)
        if not os.path.isfile(ruta):
            return "no existe"
        d = lee_json(ruta)
        tipo = d.get("tipo", "")
        if tipo == "aviso":
            # Los avisos son notificaciones vivas: los cierra el ayudante.
            return "los avisos los cierra el ayudante"
        if accion == "descartar":
            d["archivada"] = ahora_iso()
            d["motivo"] = "descartada"
            guarda_json(self.archivo, fichero, d)
            os.unlink(ruta)
            self.senal(tipo, accion, por, d, fichero, **extra)
            return "archivada"
        if accion in ("conservar", "soltar"):
            d["fijada"] = accion == "conservar"
            d["tocada"] = True
            guarda_json(self.tarjetas, fichero, d)
            self.senal(tipo, accion, por, d, fichero, **extra)
            return "fijada" if d["fijada"] else "suelta"
        if accion == "responder":
            r = p.get("respuesta")
            if tipo != "invitacion" or r not in RESPUESTAS:
                return "respuesta no válida"
            campos = d.setdefault("campos", {})
            if not isinstance(campos, dict):
                return "campos no válidos"
            if r == "pendiente":
                campos.pop("respuesta", None)
            else:
                campos["respuesta"] = r
            d["tocada"] = True
            guarda_json(self.tarjetas, fichero, d)
            self.senal(tipo, accion, por, d, fichero, respuesta=r)
            return "respuesta guardada"
        return "sin hacer"

    def vista(self, fichero):
        """La tarjeta estuvo en pantalla (lo dice el shell): una señal por tarjeta y
        ejecución, sin contenido. No la marca como tocada."""
        i = id_tarjeta(fichero)
        if i in self.vistas:
            return "ya vista"
        ruta = os.path.join(self.tarjetas, fichero)
        if not os.path.isfile(ruta):
            return "no existe"
        d = lee_json(ruta)
        self.vistas.add(i)
        self.senal(d.get("tipo", ""), "vista", "pantalla", d, fichero)
        return "vista anotada"

    def vacia_caducadas(self):
        n = 0
        ahora = time.time()
        for nombre, ruta, d in self._json(self.archivo):
            if d is not None and caducada(d, ahora):
                os.unlink(ruta)
                n += 1
        return n

    @staticmethod
    def _json(carpeta):
        try:
            nombres = sorted(os.listdir(carpeta))
        except FileNotFoundError:
            return
        for n in nombres:
            if n.startswith(".") or not n.endswith(".json"):
                continue
            ruta = os.path.join(carpeta, n)
            try:
                d = lee_json(ruta)
            except (OSError, ValueError):
                d = None
            yield n, ruta, d

    def limpia(self, forzar=False):
        """Caducadas al archivo; archivo y día de hace más de 7 días, fuera."""
        if not forzar and time.monotonic() < self.proxima_limpieza:
            return
        self.proxima_limpieza = time.monotonic() + PERIODO_LIMPIEZA
        ahora = time.time()
        archivadas = purgadas = viejas = 0
        try:
            for n, ruta, d in self._json(self.tarjetas):
                if d is None or d.get("tipo") == "aviso" or not caducada(d, ahora):
                    continue
                d["archivada"] = ahora_iso()
                d["motivo"] = "caducada"
                guarda_json(self.archivo, n, d)
                os.unlink(ruta)
                self.senal(d.get("tipo", ""), "caducada", "sistema", d, n, tocada=d.get("tocada") is True)
                archivadas += 1
            limite = ahora - DIAS_ARCHIVO * 86400
            for n, ruta, d in self._json(self.archivo):
                t = iso_a_epoca((d or {}).get("archivada")) or os.path.getmtime(ruta)
                if t < limite:
                    os.unlink(ruta)
                    purgadas += 1
            limite = ahora - DIAS_DIA * 86400
            for n, ruta, d in self._json(self.dia):
                t = iso_a_epoca((d or {}).get("hora"))
                if t is None:
                    t = os.path.getmtime(ruta)
                if t < limite:
                    os.unlink(ruta)
                    viejas += 1
        except OSError as e:
            registro("limpieza:", type(e).__name__)
        if archivadas or purgadas or viejas:
            registro(f"limpieza: {archivadas} caducadas al archivo, {purgadas} purgadas del archivo, "
                     f"{viejas} entradas viejas del día")


# ---------------------------------------------------------------------------
# Bucle principal: cola de ficheros.
# ---------------------------------------------------------------------------

class Puente:
    def __init__(self, carpeta, agente, vigilar_pid=None, archivo=None, bienvenida=None, ajustes=None):
        self.carpeta = carpeta
        self.bienvenida = bienvenida
        self.ajustes = ajustes
        self.dir_peticiones = os.path.join(carpeta, "peticiones")
        self.dir_eventos = os.path.join(carpeta, "eventos")
        self.dir_acciones = os.path.join(carpeta, "acciones")
        self.archivo = archivo
        self.agente = agente
        self.vigilar_pid = vigilar_pid
        self.cola = collections.deque()
        self.hay_trabajo = threading.Event()
        self.actual = None
        self.salir = threading.Event()
        # Lo pone el manejador de señales. No puede ser self.salir.set(): Event.set
        # toma un Lock no reentrante y, si la señal llega mientras el hilo
        # principal está dentro de ese mismo Event (wait o set), el proceso se
        # bloquea para siempre esperándose a sí mismo (visto: "el shell se ha
        # cerrado: salgo" sin "cerrado", un futex y nada más).
        self.parar = False
        self.intentos = {}    # fichero -> lecturas fallidas (fichero a medio escribir)
        self.estado = None
        self.resumen = None   # proceso de resumir.py lanzado al arrancar

    def pon_estado(self, estado, detalle=""):
        if (estado, detalle) == self.estado:
            return
        self.estado = (estado, detalle)
        escribe_atomico(os.path.join(self.carpeta, "estado.json"), json.dumps(
            {"estado": estado, "detalle": detalle, "agente": self.agente.nombre, "pid": os.getpid()},
            ensure_ascii=False))

    def prepara(self):
        old = os.umask(0o077)
        for d in (self.carpeta, self.dir_peticiones, self.dir_eventos, self.dir_acciones):
            os.makedirs(d, mode=0o700, exist_ok=True)
            os.chmod(d, 0o700)
        os.umask(old)
        if self.archivo:
            try:
                self.archivo.prepara()
            except OSError as e:
                registro("archivo: no pude preparar las carpetas:", type(e).__name__)

    def lanza_resumen(self):
        """Recalcula las preferencias (aprendizaje/resumir.py) en segundo plano, sin
        esperarlo: unos milisegundos, y rota senales.jsonl si toca (docs/APRENDIZAJE.md)."""
        if not self.archivo or self.resumen is not None:
            return
        programa = os.path.join(os.path.dirname(os.path.abspath(__file__)), "aprendizaje", "resumir.py")
        if not os.path.isfile(programa):
            return
        try:
            self.resumen = subprocess.Popen(
                [sys.executable, "-I", programa, "--datos", self.archivo.datos],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                start_new_session=True, close_fds=True)
        except OSError as e:
            registro("aprendizaje: no pude lanzar resumir.py:", type(e).__name__)

    def limpia(self):
        # Todo lo de este directorio es de esta ejecución: conversación incluida.
        for d in (self.dir_peticiones, self.dir_eventos, self.dir_acciones):
            shutil.rmtree(d, ignore_errors=True)
        for n in ("estado.json", "estado.json.tmp", "bienvenida.json", ".bienvenida.json.tmp",
                  "ajustes.json", ".ajustes.json.tmp"):
            try:
                os.unlink(os.path.join(self.carpeta, n))
            except FileNotFoundError:
                pass
        if isinstance(self.agente, AgenteHermes):
            shutil.rmtree(self.agente.trabajo, ignore_errors=True)
        try:
            os.rmdir(self.carpeta)
        except OSError:
            pass

    def trabajador(self):
        try:
            self.pon_estado("arrancando")
            self.agente.arranca()
            self.pon_estado("listo")
        except ErrorACP as e:
            registro("no pude arrancar el agente:", e.tipo)
            self.agente.para()
            self.pon_estado("error", e.tipo)
        except Exception as e:   # noqa: BLE001
            registro("no pude arrancar el agente:", type(e).__name__)
            self.pon_estado("error", "nucleo")
        while not self.salir.is_set() and not self.parar:
            if not self.cola:
                # Sin plazo: lo despiertan una petición o la salida (sin sondeo).
                self.hay_trabajo.wait()
                self.hay_trabajo.clear()
                continue
            turno = self.cola.popleft()
            self.actual = turno
            self.pon_estado("ocupado")
            try:
                self.agente.pide(turno)
            except Exception as e:   # noqa: BLE001
                registro("fallo inesperado en el turno:", type(e).__name__)
                turno.emite("error", tipo="otro", mensaje=MENSAJES["otro"])
            self.actual = None
            vivo = not isinstance(self.agente, AgenteHermes) or self.agente.vivo()
            self.pon_estado("listo" if vivo else "error", "" if vivo else "nucleo")
            self.poda_eventos()

    def poda_eventos(self, conservar=6):
        try:
            f = sorted((os.path.join(self.dir_eventos, n) for n in os.listdir(self.dir_eventos)),
                       key=os.path.getmtime)
        except OSError:
            return
        for ruta in f[:-conservar]:
            try:
                os.unlink(ruta)
            except OSError:
                pass

    def lee_peticiones(self):
        try:
            nombres = sorted(n for n in os.listdir(self.dir_peticiones) if n.endswith(".json"))
        except FileNotFoundError:
            self.prepara()
            return
        for n in nombres:
            ruta = os.path.join(self.dir_peticiones, n)
            try:
                with open(ruta, encoding="utf-8") as f:
                    p = json.load(f)
            except (ValueError, OSError):
                # Puede estar a medio escribir: se reintenta unas veces.
                self.intentos[n] = self.intentos.get(n, 0) + 1
                if self.intentos[n] > 40:
                    registro("petición ilegible descartada")
                    self._borra(ruta, n)
                continue
            self._borra(ruta, n)
            id_ = str(p.get("id", ""))
            if not ID_VALIDO.match(id_):
                registro("petición con id no válido descartada")
                continue
            if p.get("accion") == "cancelar":
                for t in list(self.cola):
                    if t.id == id_:
                        self.cola.remove(t)
                        t.emite("fin", motivo="cancelled")
                if self.actual and self.actual.id == id_:
                    self.actual.cancelado.set()
                registro(f"[{id_}] cancelación pedida")
                continue
            texto = str(p.get("texto", "")).strip()[:MAX_TEXTO]
            turno = Turno(self.dir_eventos, id_, texto)
            if not texto:
                turno.emite("error", tipo="otro", mensaje="La petición está vacía.")
                continue
            turno.emite("recibida", agente=self.agente.nombre, enCola=len(self.cola) + (1 if self.actual else 0))
            registro(f"[{id_}] petición recibida ({len(texto)} caracteres)")
            self.cola.append(turno)
            self.hay_trabajo.set()

    def lee_acciones(self):
        if not self.archivo:
            return
        try:
            nombres = sorted(n for n in os.listdir(self.dir_acciones) if n.endswith(".json"))
        except FileNotFoundError:
            self.prepara()
            return
        for n in nombres:
            ruta = os.path.join(self.dir_acciones, n)
            try:
                with open(ruta, encoding="utf-8") as f:
                    p = json.load(f)
            except (ValueError, OSError):
                self.intentos[n] = self.intentos.get(n, 0) + 1
                if self.intentos[n] > 40:
                    registro("acción ilegible descartada")
                    self._borra(ruta, n)
                continue
            self._borra(ruta, n)
            if not isinstance(p, dict):
                continue
            try:
                if p.get("accion") in ACCIONES_APPS:
                    r = reenvia_orden(os.path.join(self.carpeta, "ordenes"), p)
                elif onboarding and p.get("accion") in onboarding.ACCIONES:
                    r = self.bienvenida.atiende(p) if self.bienvenida else "sin bienvenida"
                elif ajustes_mod and p.get("accion") in ajustes_mod.ACCIONES:
                    r = self.ajustes.atiende(p) if self.ajustes else "sin ajustes"
                else:
                    r = self.archivo.atiende(p)
            except (OSError, ValueError) as e:
                r = "fallo " + type(e).__name__
            # Solo acción y resultado: el nombre del fichero y el contenido no van al registro.
            registro(f"acción {str(p.get('accion'))[:20]}: {r}")

    def _borra(self, ruta, n):
        self.intentos.pop(n, None)
        try:
            os.unlink(ruta)
        except FileNotFoundError:
            pass

    def padre_vivo(self):
        if not self.vigilar_pid:
            return True
        try:
            os.kill(self.vigilar_pid, 0)
            return True
        except ProcessLookupError:
            return False
        except PermissionError:
            return True

    def ejecuta(self):
        self.prepara()
        self.lanza_resumen()
        hilo = threading.Thread(target=self.trabajador, daemon=True)
        hilo.start()
        despertador = Despertador([self.dir_peticiones, self.dir_acciones], self.vigilar_pid)
        try:
            while not self.salir.is_set() and not self.parar:
                self.lee_peticiones()
                self.lee_acciones()
                if self.archivo:
                    self.archivo.limpia()
                if self.resumen not in (None, False) and self.resumen.poll() is not None:
                    self.resumen = False      # recogido (sin zombi); no se relanza
                if not self.padre_vivo():
                    registro("el shell se ha cerrado: salgo")
                    break
                if self.parar:
                    break
                if despertador.inotify is None or self.intentos:
                    # Sin inotify (o con una petición a medio escribir): sondeo corto.
                    despertador.espera(0.05)
                elif despertador.pidfd is not None:
                    # inotify y pidfd despiertan al momento; el plazo solo es
                    # para la limpieza del archivo (una vez por minuto).
                    plazo = self.archivo.proxima_limpieza - time.monotonic() if self.archivo else 3600
                    despertador.espera(min(max(plazo, 1.0), 3600))
                else:
                    despertador.espera(1.0)
        finally:
            # Salida con plazo: si algo se queda colgado (Hermes que no muere, un
            # disco lento), a los T_SALIDA s se sale igual. El vigilante es un
            # hilo demonio: no retiene al intérprete si todo va bien.
            def vigilante():
                time.sleep(T_SALIDA)
                registro(f"cierre colgado más de {T_SALIDA} s: salgo sin terminar")
                os._exit(3)
            threading.Thread(target=vigilante, daemon=True).start()
            self.salir.set()
            self.hay_trabajo.set()
            try:
                self.lee_acciones()   # lo que el shell dejó justo antes de cerrarse
            except Exception as e:   # noqa: BLE001
                registro("acciones al salir:", type(e).__name__)
            if self.actual:
                self.actual.cancelado.set()
            self.agente.para()
            self.limpia()
            registro("cerrado")


class Despertador:
    """Espera sin sondeo: inotify sobre peticiones/, pidfd del shell y señales.

    En reposo el puente no se despierta (antes miraba el directorio cada
    50 ms). inotify va por ctypes con la libc (no hay módulo en la biblioteca
    estándar); si falla, el bucle vuelve al sondeo de siempre.
    """
    IN_CLOSE_WRITE, IN_MOVED_TO = 0x8, 0x80

    def __init__(self, carpetas, pid):
        self.inotify = None
        try:
            import ctypes
            libc = ctypes.CDLL(None, use_errno=True)
            fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
            if fd >= 0:
                if all(libc.inotify_add_watch(fd, os.fsencode(c), self.IN_CLOSE_WRITE | self.IN_MOVED_TO) >= 0
                       for c in carpetas):
                    self.inotify = fd
                else:
                    os.close(fd)
        except (OSError, AttributeError):
            self.inotify = None
        self.pidfd = None
        if pid and hasattr(os, "pidfd_open"):
            try:
                self.pidfd = os.pidfd_open(pid)
            except OSError:
                self.pidfd = None
        # Las señales (SIGTERM...) despiertan el select por este tubo.
        self.senal = None
        try:
            r, w = os.pipe()
            os.set_blocking(r, False)
            os.set_blocking(w, False)
            signal.set_wakeup_fd(w)
            self.senal = r
        except (OSError, ValueError):
            pass

    def espera(self, maximo):
        fds = [f for f in (self.inotify, self.pidfd, self.senal) if f is not None]
        try:
            listos, _, _ = select.select(fds, [], [], maximo)
        except OSError:
            time.sleep(0.05)
            return
        for f in (self.inotify, self.senal):
            if f is not None and f in listos:
                try:
                    while os.read(f, 4096):
                        pass
                except (BlockingIOError, OSError):
                    pass


def carpeta_por_defecto():
    run = os.environ.get("XDG_RUNTIME_DIR")
    if run and os.path.isabs(run) and os.path.isdir(run):
        return os.path.join(run, "pocketalfred")
    # Sin runtime dir: bajo los datos del usuario (700), nunca en /tmp.
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred", "puente")


def main():
    global REGISTRAR_CONTENIDO
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dir", default=carpeta_por_defecto(), help="carpeta de la cola (por defecto $XDG_RUNTIME_DIR/pocketalfred)")
    ap.add_argument("--simulado", action="store_true", help="agente falso, sin Hermes ni cuenta")
    ap.add_argument("--tarjetas", help="carpeta de tarjetas (por defecto $XDG_DATA_HOME/pocketalfred/tarjetas); "
                                       "el archivo, el día y las señales van en su carpeta madre")
    ap.add_argument("--hermes", default=os.environ.get("POCKETALFRED_HERMES") or
                    (shutil.which("hermes") or os.path.expanduser("~/.local/bin/hermes")))
    ap.add_argument("--vigilar-pid", type=int, help="sale cuando muere este proceso (el shell)")
    ap.add_argument("--registrar-contenido", action="store_true",
                    help="DEPURACIÓN: anota el texto de las peticiones en el registro")
    a = ap.parse_args()
    REGISTRAR_CONTENIDO = a.registrar_contenido

    carpeta = os.path.abspath(a.dir)
    if a.tarjetas:
        datos = os.path.dirname(os.path.abspath(a.tarjetas))
    else:
        base = os.environ.get("XDG_DATA_HOME") or ""
        if not os.path.isabs(base):
            base = os.path.expanduser("~/.local/share")
        datos = os.path.join(base, "pocketalfred")
    if a.simulado:
        agente = AgenteSimulado(a.tarjetas, os.path.join(datos, "dia"))
    else:
        agente = AgenteHermes(a.hermes, os.path.join(carpeta, "trabajo"))
    bienvenida = ajustes = None
    programa = os.path.join(os.path.dirname(os.path.abspath(__file__)), "aprendizaje", "resumir.py")

    def recalcula():
        # persona.json (o las señales) cambió: preferencias.md se rehace para que Alfred lo vea ya.
        if not os.path.isfile(programa):
            return
        try:
            subprocess.run([sys.executable, "-I", programa, "--datos", datos, "--no-rotar"],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=30, check=False)
        except (OSError, subprocess.SubprocessError) as e:
            registro("preferencias: no pude recalcularlas:", type(e).__name__)
    if onboarding:
        bienvenida = onboarding.Bienvenida(carpeta, datos, simulado=a.simulado, al_guardar=recalcula)
    if ajustes_mod:
        hermes = a.hermes if a.hermes and os.path.isfile(a.hermes) else None
        ajustes = ajustes_mod.Ajustes(carpeta, datos, simulado=a.simulado, al_guardar=recalcula, hermes=hermes)
    puente = Puente(carpeta, agente, a.vigilar_pid, Archivo(datos), bienvenida, ajustes)

    def termina(_sig, _frm):
        # Solo una bandera: nada de locks dentro de un manejador de señales (ver
        # Puente.parar). El tubo de set_wakeup_fd despierta el select.
        puente.parar = True
    signal.signal(signal.SIGTERM, termina)
    signal.signal(signal.SIGINT, termina)
    signal.signal(signal.SIGHUP, termina)
    registro(f"en marcha (agente {agente.nombre}, pid {os.getpid()})")
    puente.ejecuta()


if __name__ == "__main__":
    main()
