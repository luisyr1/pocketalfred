#!/usr/bin/env python3
"""Bienvenida (onboarding) del shell: lo que guarda y lo que consulta (solo biblioteca estándar).

Lo usa nucleo/puente.py, que atiende las acciones del shell (docs/ONBOARDING.md). Escribe, en
la carpeta de datos de pocketAlfred ($XDG_DATA_HOME/pocketalfred, 700) y con permisos 600:

    persona.json      lo que la persona ha dicho en la bienvenida: cómo llamarla y cuánta
                      iniciativa quiere. Lo lee aprendizaje/resumir.py y lo pone al principio
                      de preferencias.md, que es lo que Alfred consulta.
    onboarding.json   la marca: la bienvenida está hecha (o saltada). Sin ella, el shell
                      la enseña al arrancar.

Y en la cola del puente ($XDG_RUNTIME_DIR/pocketalfred, se borra al salir):

    bienvenida.json   estado de los cerebros (con sesión o sin ella) y resultado del último
                      cambio de cerebro, para el paso "El cerebro".

Los cerebros se consultan con `pocketalfred-cerebro listar --json` y se cambian con
`pocketalfred-cerebro usar <id>` (nucleo/cerebros/). Ninguno de los dos inicia sesiones ni lee
credenciales: la sesión la dice `hermes auth status`. Esto tampoco: nunca pide, recibe ni
guarda contraseñas, claves o tokens. Con --simulado del puente, los cerebros son datos falsos
y no se ejecuta nada.

    python3 -I onboarding.py marca [--datos DIR]     dice si la bienvenida está hecha
    python3 -I onboarding.py olvidar [--datos DIR]   borra la marca: vuelve a salir al arrancar
"""
import argparse
import datetime as dt
import json
import os
import re
import subprocess
import sys
import threading

VERSION = 1
PERSONA = "persona.json"
MARCA = "onboarding.json"
ESTADO = "bienvenida.json"
NIVELES = ("pregunta", "equilibrada", "autonoma")
MAX_NOMBRE = 40
ID_CEREBRO = re.compile(r"^[a-z0-9][a-z0-9-]{0,31}$")
ACCIONES = ("cerebros", "usar_cerebro", "onboarding")
T_LISTAR = 150     # s: `hermes auth status` por cada proveedor
T_USAR = 120       # s: el cambio tarda unos 16 s en el teléfono

# Para el modo simulado: qué proveedores "tienen sesión".
SIMULADO_CON_SESION = ("openai-codex",)


def ahora_iso():
    return dt.datetime.now().astimezone().replace(microsecond=0).isoformat()


def carpeta_datos(explicita=None):
    if explicita:
        return explicita
    base = os.environ.get("XDG_DATA_HOME") or ""
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred")


def escribe_json(carpeta, nombre, d):
    """Escritura atómica: temporal oculto 600 en la misma carpeta (700) y rename."""
    old = os.umask(0o077)
    try:
        os.makedirs(carpeta, mode=0o700, exist_ok=True)
    finally:
        os.umask(old)
    tmp = os.path.join(carpeta, "." + nombre + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, os.path.join(carpeta, nombre))


def lee_json(ruta):
    try:
        with open(ruta, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    return d if isinstance(d, dict) else None


# --- lo que dice la persona -------------------------------------------------------

def limpia_nombre(valor):
    """Nombre o apodo: texto de una línea, sin caracteres de control ni comillas que rompan
    el «...» de preferencias.md, como mucho MAX_NOMBRE caracteres. "" si no queda nada."""
    if not isinstance(valor, str):
        return ""
    t = "".join(" " if (ord(c) < 32 or ord(c) == 127 or c in "«»\"`<>{}[]\\") else c for c in valor)
    t = " ".join(t.split())
    return t[:MAX_NOMBRE].strip()


def guarda_persona(datos, nombre, iniciativa):
    """Guarda persona.json. Sin nombre, la clave no se escribe (se borra si había)."""
    if iniciativa not in NIVELES:
        raise ValueError("iniciativa no válida")
    d = {"version": VERSION, "iniciativa": iniciativa, "actualizado": ahora_iso()}
    n = limpia_nombre(nombre)
    if n:
        d["nombre"] = n
    escribe_json(datos, PERSONA, d)
    return d


def guarda_marca(datos, saltada=False, cerebro=None):
    d = {"version": VERSION, "hecha": ahora_iso(), "saltada": bool(saltada)}
    if isinstance(cerebro, str) and ID_CEREBRO.match(cerebro):
        d["cerebro"] = cerebro
    escribe_json(datos, MARCA, d)
    return d


def marca(datos):
    """La marca si es válida, o None (entonces la bienvenida vuelve a salir)."""
    d = lee_json(os.path.join(datos, MARCA))
    return d if d and d.get("version") == VERSION and isinstance(d.get("hecha"), str) else None


# --- cerebros ----------------------------------------------------------------------

def programa_cerebro():
    """pocketalfred-cerebro junto al puente: en el repositorio y en la instalación
    (~/.local/lib/pocketalfred/nucleo/cerebros/) está en el mismo sitio relativo."""
    return os.path.join(os.path.dirname(os.path.realpath(__file__)), "cerebros", "pocketalfred-cerebro")


def cerebros_simulados(ruta_lista=None, actual=None):
    """Datos falsos a partir de cerebros.json: los de openai-codex con sesión, el resto sin."""
    ruta = ruta_lista or os.path.join(os.path.dirname(programa_cerebro()), "cerebros.json")
    d = lee_json(ruta) or {}
    salida = []
    for c in d.get("cerebros") or []:
        if not isinstance(c, dict) or c.get("tipo") != "hermes" or not c.get("id"):
            continue
        salida.append({
            "id": c["id"], "nombre": c.get("nombre") or c["id"], "proveedor": c.get("proveedor", ""),
            "modelo": c.get("modelo", ""), "papeles": c.get("papeles", []),
            "sesion": "con" if c.get("proveedor") in SIMULADO_CON_SESION else "sin",
            "orden_sesion": c.get("sesion") or "hermes model",
            "actual": False,
        })
    if actual is None:
        actual = next((c["id"] for c in salida if c["sesion"] == "con"), None)
    for c in salida:
        c["actual"] = c["id"] == actual
    return salida


def valida_lista(d):
    """La salida de `listar --json`, comprobada campo a campo (es lo que verá el shell)."""
    if not isinstance(d, dict) or not isinstance(d.get("cerebros"), list):
        raise ValueError("forma inesperada")
    salida = []
    for c in d["cerebros"]:
        if not isinstance(c, dict) or not isinstance(c.get("id"), str) or not ID_CEREBRO.match(c["id"]):
            continue
        salida.append({
            "id": c["id"],
            "nombre": str(c.get("nombre") or c["id"])[:60],
            "proveedor": str(c.get("proveedor") or "")[:40],
            "modelo": str(c.get("modelo") or "")[:60],
            "papeles": [str(p)[:20] for p in c.get("papeles") or [] if isinstance(p, str)][:4],
            "sesion": c.get("sesion") if c.get("sesion") in ("con", "sin", "desconocida") else "desconocida",
            "orden_sesion": str(c.get("orden_sesion") or "hermes model")[:120],
            "actual": c.get("actual") is True,
        })
    return salida


class Bienvenida:
    """Atiende las acciones de la bienvenida que manda el shell por acciones/.

    cerebros       consulta el estado de los cerebros (en un hilo: tarda segundos)
    usar_cerebro   {cerebro}: lo pone como principal (en un hilo)
    onboarding     {nombre, iniciativa, saltada, cerebro}: guarda persona.json y la marca
    """

    def __init__(self, cola, datos, simulado=False, al_guardar=None, programa=None):
        self.cola = cola
        self.datos = datos
        self.simulado = simulado
        self.al_guardar = al_guardar
        self.programa = programa or programa_cerebro()
        self.lock = threading.Lock()
        self.estado = {"version": VERSION, "simulado": simulado, "consulta": 0, "cerebros_estado": "sin consultar",
                       "cerebros": [], "uso": None}
        self.ocupado = False
        self.actual_simulado = None

    def _publica(self, **cambios):
        with self.lock:
            self.estado.update(cambios)
            escribe_json(self.cola, ESTADO, self.estado)

    def atiende(self, p, en_hilo=True):
        accion = p.get("accion")
        if accion == "onboarding":
            return self.guarda(p)
        if accion not in ("cerebros", "usar_cerebro"):
            return "acción desconocida"
        if accion == "usar_cerebro":
            ident = p.get("cerebro")
            if not isinstance(ident, str) or not ID_CEREBRO.match(ident):
                return "cerebro no válido"
        with self.lock:
            if self.ocupado:
                return "ocupado"
            self.ocupado = True
        trabajo = self._consulta if accion == "cerebros" else (lambda: self._usa(p["cerebro"]))
        if en_hilo:
            threading.Thread(target=self._envuelve, args=(trabajo,), daemon=True).start()
            return "en marcha"
        self._envuelve(trabajo)
        return "hecho"

    def _envuelve(self, trabajo):
        try:
            trabajo()
        finally:
            with self.lock:
                self.ocupado = False

    def _ejecuta(self, args, plazo):
        return subprocess.run([sys.executable, "-I", self.programa] + args, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True, timeout=plazo)

    def _consulta(self):
        n = self.estado["consulta"] + 1
        self._publica(consulta=n, cerebros_estado="consultando")
        if self.simulado:
            self._publica(cerebros_estado="listo", cerebros=cerebros_simulados(actual=self.actual_simulado))
            return
        try:
            r = self._ejecuta(["listar", "--json"], T_LISTAR)
            if r.returncode != 0:
                # Sin hermes en el PATH, sin config...: el texto de error del script no lleva
                # credenciales, pero al shell solo va el tipo.
                self._publica(cerebros_estado="error", error="sin_hermes" if "hermes" in r.stderr else "otro")
                return
            lista = valida_lista(json.loads(r.stdout.strip().splitlines()[-1]))
        except subprocess.TimeoutExpired:
            self._publica(cerebros_estado="error", error="tiempo")
            return
        except (OSError, ValueError, IndexError):
            self._publica(cerebros_estado="error", error="otro")
            return
        self._publica(cerebros_estado="listo", cerebros=lista, error=None)

    def _usa(self, ident):
        self._publica(uso={"cerebro": ident, "estado": "cambiando"})
        if self.simulado:
            lista = cerebros_simulados(actual=self.actual_simulado)
            c = next((x for x in lista if x["id"] == ident), None)
            if c is None:
                self._publica(uso={"cerebro": ident, "estado": "error", "codigo": 2})
            elif c["sesion"] != "con":
                self._publica(uso={"cerebro": ident, "estado": "sin_sesion", "codigo": 3})
            else:
                self.actual_simulado = ident
                self._publica(uso={"cerebro": ident, "estado": "hecho", "codigo": 0},
                              cerebros=cerebros_simulados(actual=ident))
            return
        try:
            r = self._ejecuta(["usar", ident], T_USAR)
            codigo = r.returncode
        except subprocess.TimeoutExpired:
            codigo = -1
        except OSError:
            codigo = 1
        estado = {0: "hecho", 3: "sin_sesion"}.get(codigo, "error")
        self._publica(uso={"cerebro": ident, "estado": estado, "codigo": codigo})
        if codigo == 0:
            self._consulta()

    def guarda(self, p):
        saltada = p.get("saltada") is True
        cerebro = p.get("cerebro") if isinstance(p.get("cerebro"), str) else None
        if not saltada:
            iniciativa = p.get("iniciativa") if p.get("iniciativa") in NIVELES else "equilibrada"
            guarda_persona(self.datos, p.get("nombre"), iniciativa)
        guarda_marca(self.datos, saltada, cerebro)
        if self.al_guardar and not saltada:
            self.al_guardar()
        return "saltada" if saltada else "guardada"


def main(argv=None):
    ap = argparse.ArgumentParser(description="Marca de la bienvenida de pocketAlfred.")
    ap.add_argument("orden", choices=("marca", "olvidar"))
    ap.add_argument("--datos", help="carpeta de datos (por defecto $XDG_DATA_HOME/pocketalfred)")
    a = ap.parse_args(argv)
    datos = carpeta_datos(a.datos)
    if a.orden == "marca":
        m = marca(datos)
        print("hecha" + (" (saltada)" if m and m.get("saltada") else "") if m else "pendiente")
        return 0
    try:
        os.unlink(os.path.join(datos, MARCA))
        print("La bienvenida volverá a salir la próxima vez que arranque el shell.")
    except FileNotFoundError:
        print("No había marca: la bienvenida ya sale al arrancar.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
