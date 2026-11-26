#!/usr/bin/env python3
"""Pruebas de Ajustes (nucleo/ajustes.py y lo que el puente pasa al ayudante) sin Hermes ni
modelos (solo biblioteca estándar).

    python3 -I nucleo/probar_ajustes.py

Todo en directorios temporales, con HOME y XDG_* apuntando a ellos: nunca lee ni toca los
datos reales. La versión de Hermes se prueba con un hermes falso, nunca con el de verdad.
Casos: cuentas de datos, vaciar el archivo y olvidar lo aprendido (con y sin confirmar, sin
seguir enlaces, sin tocar el resto), persona, versiones, la validación de las órdenes de
sesión que el puente deja al ayudante, y el puente de punta a punta con --simulado.
"""
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
TMP = tempfile.mkdtemp(prefix="pa-ajustes-")
for var, sub in (("HOME", "casa"), ("XDG_DATA_HOME", "casa/.local/share"),
                 ("XDG_CONFIG_HOME", "casa/.config"), ("XDG_RUNTIME_DIR", "run")):
    os.environ[var] = os.path.join(TMP, sub)
    os.makedirs(os.environ[var], mode=0o700, exist_ok=True)
import ajustes  # noqa: E402
import puente  # noqa: E402

ok = mal = 0


def caso(nombre, cond):
    global ok, mal
    if cond:
        ok += 1
    else:
        mal += 1
        print(f"FALLA: {nombre}")


def nueva(nombre):
    d = os.path.join(TMP, nombre)
    os.makedirs(d, mode=0o700)
    return d


def lee(ruta):
    with open(ruta, encoding="utf-8") as f:
        return json.load(f)


def pon(ruta, texto):
    os.makedirs(os.path.dirname(ruta), mode=0o700, exist_ok=True)
    with open(ruta, "w", encoding="utf-8") as f:
        f.write(texto)


def espera(cond, plazo=10):
    fin = time.monotonic() + plazo
    while time.monotonic() < fin:
        v = cond()
        if v:
            return v
        time.sleep(0.05)
    return None


def datos_de_ejemplo(d):
    for n in ("a", "b"):
        pon(os.path.join(d, "tarjetas", n + ".json"), "{}")
    for n in ("x", "y", "z"):
        pon(os.path.join(d, "archivo", n + ".json"), "{}")
    pon(os.path.join(d, "archivo", ".oculto.json.tmp"), "{}")
    pon(os.path.join(d, "dia", "e.json"), "{}")
    pon(os.path.join(d, "senales.jsonl"), '{"t":1}\n{"t":2}\n\n')
    pon(os.path.join(d, "senales.jsonl.1"), '{"t":0}\n')
    pon(os.path.join(d, "preferencias.json"), "{}")
    pon(os.path.join(d, "preferencias.md"), "x\n")
    pon(os.path.join(d, "persona.json"), '{"version": 1, "iniciativa": "pregunta"}')
    pon(os.path.join(d, "onboarding.json"), '{"version": 1, "hecha": "x"}')


def pruebas_ajustes():
    cola, d = nueva("cola"), nueva("datos")
    datos_de_ejemplo(d)
    # Un enlace en el archivo que apunta fuera: no se sigue ni se borra lo de fuera.
    fuera = os.path.join(TMP, "fuera.json")
    pon(fuera, "{}")
    os.symlink(fuera, os.path.join(d, "archivo", "enlace.json"))
    llamadas = []
    a = ajustes.Ajustes(cola, d, simulado=True, al_guardar=lambda: llamadas.append(1))
    caso("consulta", a.atiende({"accion": "ajustes"}) == "publicados")
    e = lee(os.path.join(cola, ajustes.ESTADO))
    caso("ajustes.json 600", stat.S_IMODE(os.stat(os.path.join(cola, ajustes.ESTADO)).st_mode) == 0o600)
    caso("cuentas", e["datos"] == {"tarjetas": 2, "archivadas": 4, "dia": 1, "senales": 3, "aprendido": True})
    caso("acerca", e["acerca"]["kernel"] == os.uname().release and e["acerca"]["licencia"] == "MIT"
         and e["acerca"]["hermes"].startswith("simulado") and e["acerca"]["pocketalfred"].startswith("0.1"))
    caso("vaciar sin confirmar no borra", a.atiende({"accion": "vaciar_archivo"}) == "sin_confirmar"
         and len(os.listdir(os.path.join(d, "archivo"))) == 5)
    caso("olvidar sin confirmar no borra", a.atiende({"accion": "olvidar_aprendido", "confirmado": "si"})
         == "sin_confirmar" and os.path.exists(os.path.join(d, "senales.jsonl")))
    r = a.atiende({"accion": "vaciar_archivo", "confirmado": True, "peticion": "p1"})
    caso("vaciar", r == "hecho (3)")
    resto = sorted(os.listdir(os.path.join(d, "archivo")))
    caso("vaciar: deja el temporal y el enlace", resto == [".oculto.json.tmp", "enlace.json"])
    caso("vaciar: no sigue el enlace", os.path.exists(fuera))
    caso("vaciar: tarjetas y día intactos", len(os.listdir(os.path.join(d, "tarjetas"))) == 2
         and len(os.listdir(os.path.join(d, "dia"))) == 1)
    e = lee(os.path.join(cola, ajustes.ESTADO))
    caso("vaciar: último", e["ultimo"] == {"id": "p1", "accion": "vaciar_archivo", "resultado": "hecho", "n": 3})
    r = a.atiende({"accion": "olvidar_aprendido", "confirmado": True})
    caso("olvidar", r == "hecho (3)" and llamadas == [1])
    caso("olvidar: fuera señales y resumen", not any(os.path.exists(os.path.join(d, n)) for n in
                                                     ("senales.jsonl", "senales.jsonl.1", "preferencias.json",
                                                      "preferencias.md")))
    caso("olvidar: persona y marca intactas", os.path.exists(os.path.join(d, "persona.json"))
         and os.path.exists(os.path.join(d, "onboarding.json")))
    caso("olvidar: cuentas a cero", lee(os.path.join(cola, ajustes.ESTADO))["datos"]["senales"] == 0)
    caso("olvidar dos veces", a.atiende({"accion": "olvidar_aprendido", "confirmado": True}) == "hecho (0)")
    # persona
    caso("persona", a.atiende({"accion": "persona", "nombre": "  Alex\nNoor ", "iniciativa": "autonoma"}) == "hecho")
    p = lee(os.path.join(d, "persona.json"))
    caso("persona: limpia y guarda", p["nombre"] == "Alex Noor" and p["iniciativa"] == "autonoma"
         and len(llamadas) == 3)
    caso("persona: sin marca nueva", lee(os.path.join(d, "onboarding.json"))["hecha"] == "x")
    caso("persona: iniciativa rara", a.atiende({"accion": "persona", "iniciativa": "total"}) == "no_valido"
         and lee(os.path.join(d, "persona.json"))["iniciativa"] == "autonoma")
    caso("persona: sin nombre lo quita", a.atiende({"accion": "persona", "nombre": "", "iniciativa": "pregunta"})
         == "hecho" and "nombre" not in lee(os.path.join(d, "persona.json")))
    caso("desconocida", a.atiende({"accion": "rm"}) == "acción desconocida")


HERMES_FALSO = """#!/bin/sh
[ "$1" = --version ] && { echo "Hermes Agent v9.8.7 (2026.1.1) · stable"; exit 0; }
exit 9
"""


def pruebas_versiones():
    d = nueva("bin")
    h = os.path.join(d, "hermes")
    pon(h, HERMES_FALSO)
    os.chmod(h, 0o700)
    cola, datos = nueva("cola-h"), nueva("datos-h")
    a = ajustes.Ajustes(cola, datos, simulado=False, hermes=h)
    a.atiende({"accion": "ajustes"})
    caso("hermes: versión", espera(lambda: lee(os.path.join(cola, ajustes.ESTADO))["acerca"]["hermes"] == "9.8.7"))
    a = ajustes.Ajustes(cola, datos, simulado=False, hermes=os.path.join(d, "no-existe"))
    a.atiende({"accion": "ajustes"})
    caso("hermes: no disponible",
         espera(lambda: lee(os.path.join(cola, ajustes.ESTADO))["acerca"]["hermes"] == "no disponible"))
    # Versión de pocketAlfred: VERSION junto al núcleo, o .git del repositorio.
    n = nueva("inst/nucleo")
    pon(os.path.join(n, "VERSION"), "0.1 · abc1234\n")
    caso("versión: fichero", ajustes.version_pocketalfred(n) == "0.1 · abc1234")
    pon(os.path.join(n, "VERSION"), "f4edcf3\n")
    caso("versión: commit en el fichero", ajustes.version_pocketalfred(n) == "0.1 · f4edcf3")
    pon(os.path.join(n, "VERSION"), "0.1; rm -rf /\n")
    caso("versión: fichero raro no se enseña", ajustes.version_pocketalfred(n) == "0.1")
    r = nueva("repo")
    os.makedirs(os.path.join(r, "nucleo"))
    pon(os.path.join(r, ".git", "HEAD"), "ref: refs/heads/main\n")
    pon(os.path.join(r, ".git", "refs", "heads", "main"), "f4edcf3aaaabbbbccccddddeeeeffff00001111\n")
    caso("versión: git", ajustes.version_pocketalfred(os.path.join(r, "nucleo")) == "0.1 · f4edcf3")
    os.unlink(os.path.join(r, ".git", "refs", "heads", "main"))
    pon(os.path.join(r, ".git", "packed-refs"), "# pack\n1234567890abcdef1234567890abcdef12345678 refs/heads/main\n")
    caso("versión: packed-refs", ajustes.version_pocketalfred(os.path.join(r, "nucleo")) == "0.1 · 1234567")


def pruebas_ordenes():
    buzon = nueva("ordenes")
    r = puente.reenvia_orden

    def ultima():
        n = sorted(x for x in os.listdir(buzon) if not x.startswith("."))
        if not n:
            return None
        d = lee(os.path.join(buzon, n[-1]))
        for x in n:
            os.unlink(os.path.join(buzon, x))
        return d
    caso("ajuste", r(buzon, {"accion": "ajuste", "clave": "apagar_tras", "valor": 5, "peticion": "aj-1"}) == "al ayudante"
         and ultima() == {"accion": "ajuste", "clave": "apagar_tras", "valor": 5, "peticion": "aj-1"})
    caso("ajuste: bloqueo no", r(buzon, {"accion": "ajuste", "clave": "bloqueo", "valor": False}) == "clave no válida"
         and ultima() is None)
    caso("ajuste: clave rara", r(buzon, {"accion": "ajuste", "clave": "../x", "valor": 1}) == "clave no válida")
    caso("ajuste: valor raro", r(buzon, {"accion": "ajuste", "clave": "teclado", "valor": ["es"]}) == "valor no válido"
         and r(buzon, {"accion": "ajuste", "clave": "teclado", "valor": "x" * 40}) == "valor no válido")
    caso("ajuste: petición rara fuera", r(buzon, {"accion": "ajuste", "clave": "franja", "valor": True,
                                                  "peticion": "a/b"}) == "al ayudante"
         and "peticion" not in ultima())
    caso("confirmar", r(buzon, {"accion": "confirmar_bloqueo", "activar": True}) == "al ayudante"
         and ultima() == {"accion": "confirmar_bloqueo", "activar": True})
    caso("confirmar: activar raro", r(buzon, {"accion": "confirmar_bloqueo", "activar": "si"}) == "activar no válido")
    caso("confirmar: nunca lleva clave", r(buzon, {"accion": "confirmar_bloqueo", "activar": False, "clave": "1234"})
         == "al ayudante" and "clave" not in ultima())
    caso("bloquear", r(buzon, {"accion": "bloquear"}) == "al ayudante" and ultima() == {"accion": "bloquear"})
    caso("brillo", r(buzon, {"accion": "brillo", "porcentaje": 40}) == "al ayudante"
         and ultima() == {"accion": "brillo", "porcentaje": 40})
    caso("brillo raro", r(buzon, {"accion": "brillo", "porcentaje": 400}) == "porcentaje no válido"
         and r(buzon, {"accion": "brillo", "porcentaje": True}) == "porcentaje no válido")
    caso("sin ayudante", r(os.path.join(TMP, "no-hay"), {"accion": "bloquear"}) == "sin ayudante de la sesión")


def prueba_puente():
    base = nueva("puente")
    cola = os.path.join(base, "cola")
    tarjetas = os.path.join(base, "datos", "tarjetas")
    datos = os.path.dirname(tarjetas)
    datos_de_ejemplo(datos)
    os.makedirs(os.path.join(cola, "ordenes"), mode=0o700)     # como si hubiera ayudante
    p = subprocess.Popen([sys.executable, "-I", os.path.join(AQUI, "puente.py"), "--simulado", "--dir", cola,
                          "--tarjetas", tarjetas], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.PIPE, text=True)
    try:
        caso("puente: arranca", espera(lambda: os.path.isdir(os.path.join(cola, "acciones"))))

        def accion(n, d):
            ruta = os.path.join(cola, "acciones", n + ".json")
            with open(ruta + ".part", "w", encoding="utf-8") as f:
                json.dump(d, f)
            os.replace(ruta + ".part", ruta)
        est = os.path.join(cola, ajustes.ESTADO)
        accion("a1", {"id": "a1", "accion": "ajustes"})
        caso("puente: ajustes.json", espera(lambda: os.path.isfile(est) and lee(est)["datos"]["archivadas"] == 3))
        accion("a2", {"id": "a2", "accion": "vaciar_archivo", "confirmado": True, "peticion": "v1"})
        caso("puente: vacía el archivo", espera(lambda: lee(est)["datos"]["archivadas"] == 0))
        accion("a3", {"id": "a3", "accion": "persona", "nombre": "Luna", "iniciativa": "pregunta"})
        md = os.path.join(datos, "preferencias.md")
        caso("puente: persona en preferencias.md",
             espera(lambda: os.path.isfile(md) and "«Luna»" in open(md, encoding="utf-8").read()))
        accion("a4", {"id": "a4", "accion": "ajuste", "clave": "franja", "valor": False})
        caso("puente: ajuste al buzón del ayudante",
             espera(lambda: [lee(os.path.join(cola, "ordenes", n)) for n in os.listdir(os.path.join(cola, "ordenes"))
                             if n.endswith(".json")] == [{"accion": "ajuste", "clave": "franja", "valor": False}]))
    finally:
        p.send_signal(signal.SIGTERM)
        try:
            _, err = p.communicate(timeout=15)
        except subprocess.TimeoutExpired:
            p.kill()
            _, err = p.communicate()
    caso("puente: sale y limpia ajustes.json", not os.path.exists(os.path.join(cola, ajustes.ESTADO)))
    caso("puente: el registro no lleva el nombre", "Luna" not in err)


def main():
    try:
        pruebas_ajustes()
        pruebas_versiones()
        pruebas_ordenes()
        prueba_puente()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"ajustes: {ok} bien, {mal} mal")
    return 0 if mal == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
