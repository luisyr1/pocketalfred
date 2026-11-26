#!/usr/bin/env python3
"""Ajustes del shell: lo que atiende el puente (solo biblioteca estándar). Ver docs/AJUSTES.md.

El shell no escribe ficheros ni ejecuta nada: deja acciones en la cola del puente
(acciones/*.json) y el puente las atiende aquí. Lo de la sesión (sesion.conf, bloqueo,
brillo) no es de aquí: el puente lo pasa al buzón del ayudante (ordenes/), que es quien
escribe sesion.conf.

    ajustes            {}: publica ajustes.json (cuántos datos hay, versiones)
    persona            {nombre, iniciativa}: cómo te llama Alfred y cuánta iniciativa toma
                       (persona.json, como la bienvenida; rehace preferencias.md)
    vaciar_archivo     {confirmado: true}: borra las tarjetas archivadas (archivo/*.json)
    olvidar_aprendido  {confirmado: true}: borra las señales (senales.jsonl y su rotada) y
                       el resumen aprendido (preferencias.json/.md); preferencias.md se
                       rehace solo con lo que dijo la persona (persona.json)

Borra solo datos de pocketAlfred del usuario, dentro de la carpeta de datos: nunca sigue
enlaces simbólicos ni toca otra cosa. Las tarjetas vivas, Tu día, persona.json y la
marca de la bienvenida no se tocan.

En la cola del puente ($XDG_RUNTIME_DIR/pocketalfred, se borra al salir):

    ajustes.json   {"version", "datos": {...}, "acerca": {...}, "ultimo": {...}}

La versión de Hermes sale de `hermes --version` (una vez por ejecución del puente, en un
hilo; nunca con --simulado). Nada de esto lee credenciales.
"""
import json
import os
import re
import stat
import subprocess
import threading

import onboarding

VERSION = "0.1"
ACCIONES = ("ajustes", "persona", "vaciar_archivo", "olvidar_aprendido")
ESTADO = "ajustes.json"
SENALES = ("senales.jsonl", "senales.jsonl.1")
APRENDIDO = ("preferencias.json", "preferencias.md")
T_HERMES = 40
HEX = re.compile(r"^[0-9a-f]{7,40}$")


def version_pocketalfred(aqui=None):
    """"0.1 · f4edcf3": la versión y el commit corto. En lo instalado, de nucleo/VERSION
    (lo escribe instalar/desde-ordenador.sh); en el repositorio, de .git (leyendo
    ficheros, sin ejecutar git)."""
    aqui = aqui or os.path.dirname(os.path.realpath(__file__))
    try:
        with open(os.path.join(aqui, "VERSION"), encoding="utf-8") as f:
            v = f.read(200).strip().splitlines()[0]
        if HEX.match(v):
            return f"{VERSION} · {v[:7]}"
        if re.match(r"^[0-9A-Za-z .·+_-]{1,60}$", v):
            return v
    except (OSError, IndexError):
        pass
    git = os.path.join(os.path.dirname(aqui), ".git")
    try:
        with open(os.path.join(git, "HEAD"), encoding="utf-8") as f:
            cabeza = f.read(200).strip()
        if cabeza.startswith("ref: "):
            ref = cabeza[5:]
            ruta = os.path.join(git, ref)
            if os.path.isfile(ruta):
                with open(ruta, encoding="utf-8") as f:
                    cabeza = f.read(100).strip()
            else:
                cabeza = ""
                with open(os.path.join(git, "packed-refs"), encoding="utf-8") as f:
                    for linea in f:
                        partes = linea.split()
                        if len(partes) == 2 and partes[1] == ref:
                            cabeza = partes[0]
        if HEX.match(cabeza):
            return f"{VERSION} · {cabeza[:7]}"
    except OSError:
        pass
    return VERSION


def cuenta_json(carpeta):
    try:
        return sum(1 for n in os.listdir(carpeta) if n.endswith(".json") and not n.startswith("."))
    except OSError:
        return 0


def cuenta_lineas(ruta):
    try:
        with open(ruta, "rb") as f:
            return sum(1 for linea in f if linea.strip())
    except OSError:
        return 0


def borra_fichero(carpeta, nombre):
    """Borra carpeta/nombre si es un fichero normal (no un enlace). True si lo borró."""
    ruta = os.path.join(carpeta, nombre)
    try:
        st = os.lstat(ruta)
    except FileNotFoundError:
        return False
    if not stat.S_ISREG(st.st_mode):
        return False
    os.unlink(ruta)
    return True


class Ajustes:
    def __init__(self, cola, datos, simulado=False, al_guardar=None, hermes=None):
        self.cola = cola
        self.datos = datos
        self.simulado = simulado
        self.al_guardar = al_guardar
        self.hermes = hermes
        self.lock = threading.Lock()
        self.version_hermes = "simulado (no se consulta)" if simulado else None
        self.consultando = False
        self.ultimo = None

    # --- lo que se enseña ---------------------------------------------------------
    def resumen_datos(self):
        d = self.datos
        return {
            "tarjetas": cuenta_json(os.path.join(d, "tarjetas")),
            "archivadas": cuenta_json(os.path.join(d, "archivo")),
            "dia": cuenta_json(os.path.join(d, "dia")),
            "senales": sum(cuenta_lineas(os.path.join(d, n)) for n in SENALES),
            "aprendido": any(os.path.isfile(os.path.join(d, n)) for n in APRENDIDO),
        }

    def acerca(self):
        return {"pocketalfred": version_pocketalfred(), "hermes": self.version_hermes or "consultando…",
                "kernel": os.uname().release[:60], "licencia": "MIT"}

    def publica(self):
        with self.lock:
            onboarding.escribe_json(self.cola, ESTADO, {"version": 1, "datos": self.resumen_datos(),
                                                        "acerca": self.acerca(), "ultimo": self.ultimo})

    def _consulta_hermes(self):
        v = "no disponible"
        try:
            r = subprocess.run([self.hermes, "--version"], stdin=subprocess.DEVNULL, capture_output=True,
                               text=True, timeout=T_HERMES)
            m = re.search(r"v?(\d+\.\d+\.\d+)", (r.stdout or "").splitlines()[0] if r.stdout else "")
            if r.returncode == 0 and m:
                v = m.group(1)
        except (OSError, subprocess.SubprocessError, IndexError):
            pass
        self.version_hermes = v
        self.consultando = False
        self.publica()

    # --- acciones -----------------------------------------------------------------
    def atiende(self, p):
        accion = p.get("accion")
        if accion not in ACCIONES:
            return "acción desconocida"
        peticion = p.get("peticion") if isinstance(p.get("peticion"), str) and len(p["peticion"]) <= 40 else ""
        if accion == "ajustes":
            if self.version_hermes is None and not self.consultando and self.hermes:
                self.consultando = True
                threading.Thread(target=self._consulta_hermes, daemon=True).start()
            elif self.version_hermes is None and not self.hermes:
                self.version_hermes = "no disponible"
            self.publica()
            return "publicados"
        if accion == "persona":
            iniciativa = p.get("iniciativa")
            if iniciativa not in onboarding.NIVELES:
                return self._fin(peticion, accion, "no_valido")
            onboarding.guarda_persona(self.datos, p.get("nombre"), iniciativa)
            if self.al_guardar:
                self.al_guardar()
            return self._fin(peticion, accion, "hecho")
        if p.get("confirmado") is not True:
            return self._fin(peticion, accion, "sin_confirmar")
        if accion == "vaciar_archivo":
            n = self.vacia_archivo()
            return self._fin(peticion, accion, "hecho", n)
        n = self.olvida_aprendido()
        if self.al_guardar:
            self.al_guardar()
        return self._fin(peticion, accion, "hecho", n)

    def _fin(self, peticion, accion, resultado, n=None):
        self.ultimo = {"id": peticion, "accion": accion, "resultado": resultado}
        if n is not None:
            self.ultimo["n"] = n
        self.publica()
        return resultado if n is None else f"{resultado} ({n})"

    def vacia_archivo(self):
        carpeta = os.path.join(self.datos, "archivo")
        n = 0
        try:
            nombres = os.listdir(carpeta)
        except OSError:
            return 0
        for nombre in nombres:
            if nombre.endswith(".json") and not nombre.startswith(".") and borra_fichero(carpeta, nombre):
                n += 1
        return n

    def olvida_aprendido(self):
        n = sum(cuenta_lineas(os.path.join(self.datos, s)) for s in SENALES)
        for nombre in SENALES + APRENDIDO:
            borra_fichero(self.datos, nombre)
        return n
