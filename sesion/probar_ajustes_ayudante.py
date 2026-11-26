#!/usr/bin/env python3
"""Pruebas de la parte de Ajustes del ayudante (sesion/ayudante.py) sin Wayland ni la
sesión: Ajustes (escribir sesion.conf, aplicar en caliente, pendientes), Confirmacion
(activar y quitar el bloqueo pidiendo la clave), la forma del PIN tras un acierto y las
órdenes del buzón.

    python3 -I sesion/probar_ajustes_ayudante.py

Necesita py3-gobject y py3-dbus (como el ayudante), pero no habla con ningún bus: la
capa de sistema, el vigía y el escudo son de mentira, y la clave se comprueba con el
VERIFICADOR SIMULADO (nunca PAM). Todo en un directorio temporal, con HOME y XDG_*
apuntando a él: nunca toca el sesion.conf ni el estado reales.
"""
import io
import json
import os
import shutil
import sys
import tempfile
import types

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
TMP = tempfile.mkdtemp(prefix="pa-ajustes-ayudante-")
for var, sub in (("HOME", "casa"), ("XDG_CONFIG_HOME", "casa/.config"), ("XDG_STATE_HOME", "casa/.local/state"),
                 ("XDG_DATA_HOME", "casa/.local/share"), ("XDG_RUNTIME_DIR", "run")):
    os.environ[var] = os.path.join(TMP, sub)
    os.makedirs(os.environ[var], mode=0o700, exist_ok=True)
from gi.repository import GLib  # noqa: E402
import ayudante as a  # noqa: E402
import sesionconf  # noqa: E402

PIN = "2468"
ok = mal = 0
registro = io.StringIO()


def caso(nombre, cond):
    global ok, mal
    if cond:
        ok += 1
    else:
        mal += 1
        print(f"FALLA: {nombre}")


def anota(*partes):
    registro.write(" ".join(str(p) for p in partes) + "\n")


# --- piezas de mentira -------------------------------------------------------------
class CapaFalsa:
    abiertas = []

    def __init__(self, modo, ruta, al_mensaje, al_morir):
        self.modo, self.ruta, self.al_mensaje, self.al_morir = modo, ruta, al_mensaje, al_morir
        self.parada = False

    def arranca(self):
        CapaFalsa.abiertas.append(self)
        return True

    def para(self):
        self.parada = True


class VigiaFalso:
    def __init__(self):
        self.apagar = None
        self.escudo = types.SimpleNamespace(aplica=lambda: None)
        self.w = None
        self.oyentes = []

    def pon_apagar_tras(self, s):
        self.apagar = s


def espera(cond, plazo=3.0):
    """Gira el bucle de GLib hasta que cond() o pase el plazo."""
    ctx = GLib.MainContext.default()
    fin = GLib.get_monotonic_time() + int(plazo * 1e6)
    while not cond() and GLib.get_monotonic_time() < fin:
        ctx.iteration(False)
        GLib.usleep(5000)
    return cond()


def ultima_capa(modo):
    c = [x for x in CapaFalsa.abiertas if x.modo == modo and not x.parada]
    return c[-1] if c else None


def prepara():
    run = os.path.join(os.environ["XDG_RUNTIME_DIR"], "pocketalfred")
    os.makedirs(run, mode=0o700, exist_ok=True)
    conf = sesionconf.ruta_conf()
    os.makedirs(os.path.dirname(conf), mode=0o700, exist_ok=True)
    with open(conf, "w", encoding="utf-8") as f:
        f.write("# Mi sesión\nbloqueo = no   # de momento\n\nteclado = es\nagente_red = no\n")
    a.anota = anota
    a.Capa = CapaFalsa
    a.opciones = types.SimpleNamespace(apagar_tras=120, sin_franja=True)
    a.vigia = VigiaFalso()
    a.estado = a.Estado(os.path.join(run, "sistema.json"))
    a.preferencias.clear()
    a.preferencias.update(sesionconf.lee(conf))
    a.bloqueo = a.Bloqueo(run, False, prueba=PIN, falta=[])
    a.ajustes = a.Ajustes(conf, a.preferencias)
    a.confirmacion = a.Confirmacion(run, a.ajustes.cambia_bloqueo)
    a.brillo = None
    return run, conf


def sesion_publicada(run):
    with open(os.path.join(run, "sistema.json"), encoding="utf-8") as f:
        return json.load(f).get("sesion")


def pruebas(run, conf):
    aj = a.ajustes
    # --- ajustes sencillos ---
    caso("apagar_tras", aj.ajusta("apagar_tras", 5, "aj-1") == "apagar_tras: hecho")
    caso("apagar_tras en caliente", a.vigia.apagar == 300 and a.opciones.apagar_tras == 300)
    caso("apagar_tras en el fichero", "apagar_tras = 5\n" in open(conf).read())
    espera(lambda: os.path.exists(os.path.join(run, "sistema.json")))
    espera(lambda: (sesion_publicada(run) or {}).get("ultimo", {}) == {"id": "aj-1", "clave": "apagar_tras",
                                                                      "resultado": "hecho"})
    s = sesion_publicada(run)
    caso("sistema.json: sesion", s and s["conf"]["apagar_tras"] == 5 and s["bloqueoPosible"] is True
         and s["confirmando"] is False and s["pendientes"] == [])
    caso("bloqueo no va por ajuste", aj.ajusta("bloqueo", True, "") != "bloqueo: hecho"
         and "bloqueo = no" in open(conf).read())
    caso("agente_polkit no se cambia desde aquí", aj.ajusta("agente_polkit", False, "") == "clave no permitida")
    caso("valor raro", aj.ajusta("apagar_tras", "mucho", "aj-2") == "valor no válido"
         and aj.ultimo["resultado"] == "no_valido")
    caso("teclado: al volver a entrar", aj.ajusta("teclado", "us", "aj-3").endswith("(al volver a entrar)")
         and aj.pendientes() == ["teclado"])
    aj.ajusta("teclado", "es", "aj-4")
    caso("teclado de vuelta: sin pendientes", aj.pendientes() == [])
    caso("comentarios intactos", open(conf).read().startswith("# Mi sesión\nbloqueo = no   # de momento\n"))

    # --- activar el bloqueo: pide la clave ---
    caso("pide la clave", aj.confirma_bloqueo(True, "aj-5") == "pedida")
    capa = ultima_capa("confirmar")
    caso("capa de confirmar", capa is not None)
    with open(os.path.join(run, "confirmar.json")) as f:
        d = json.load(f)
    caso("confirmar.json sin forma", d["activar"] is True and d["forma"] is None and d["estado"] == "pide")
    caso("segunda confirmación no", aj.confirma_bloqueo(True, "aj-6") == "ya hay una confirmación abierta")
    capa.al_mensaje({"clave": "1111", "n": 1})
    espera(lambda: a.confirmacion.resultado == "mal")
    caso("clave mala: sigue desactivado", a.bloqueo.activado is False and "bloqueo = no" in open(conf).read()
         and a.bloqueo.intentos == 1)
    capa.al_mensaje({"clave": PIN, "n": 2})
    espera(lambda: not a.confirmacion.abierta())
    caso("clave buena: activado", a.bloqueo.activado is True and capa.parada)
    caso("sesion.conf: bloqueo = si", "bloqueo = si   # de momento\n" in open(conf).read())
    caso("forma guardada (4, numérica)", sesionconf.lee_forma() == {"longitud": 4, "numerica": True})
    caso("último: hecho", aj.ultimo == {"id": "aj-5", "clave": "bloqueo", "resultado": "hecho"})
    caso("sin confirmar.json", not os.path.exists(os.path.join(run, "confirmar.json")))
    caso("intentos a cero", a.bloqueo.intentos == 0)

    # --- bloquear y desbloquear; cambio de longitud ---
    a.bloqueo.bloquea("prueba")
    cb = ultima_capa("bloqueo")
    with open(os.path.join(run, "bloqueo.json")) as f:
        caso("bloqueo.json con la forma", json.load(f)["forma"] == {"longitud": 4, "numerica": True})
    caso("bloqueada: no se atienden ajustes",
         a.Ordenes.atiende(types.SimpleNamespace(catalogo=None, vigia=a.vigia),
                           {"accion": "ajuste", "clave": "franja", "valor": False}) == "pantalla bloqueada: no se atiende")
    caso("bloqueada: confirmar no", a.confirmacion.pide(False, "") == "pantalla bloqueada")
    a.bloqueo.prueba = "246813"          # la persona cambió su contraseña (6 dígitos)
    cb.al_mensaje({"clave": "2468", "n": 1})         # el envío automático, con 4
    espera(lambda: a.bloqueo.resultado == "mal")
    caso("automático con 4: falla", a.bloqueo.bloqueada and a.bloqueo.intentos == 1)
    caso("la forma no cambia con un fallo", sesionconf.lee_forma()["longitud"] == 4)
    cb.al_mensaje({"clave": "246813", "n": 2})
    espera(lambda: not a.bloqueo.bloqueada)
    caso("a mano con 6: desbloquea", not a.bloqueo.bloqueada and cb.parada)
    caso("forma nueva (6)", sesionconf.lee_forma() == {"longitud": 6, "numerica": True})
    a.bloqueo.bloquea("prueba")
    cb = ultima_capa("bloqueo")
    a.bloqueo.prueba = "clave9x"
    cb.al_mensaje({"clave": "clave9x", "n": 1})
    espera(lambda: not a.bloqueo.bloqueada)
    caso("contraseña con letras", sesionconf.lee_forma() == {"longitud": 7, "numerica": False})
    a.bloqueo.prueba = "246813"

    # --- pin_auto ---
    aj.ajusta("pin_auto", False, "aj-7")
    caso("pin_auto no: forma olvidada", sesionconf.lee_forma() is None and not os.path.exists(sesionconf.ruta_forma()))
    a.bloqueo.bloquea("prueba")
    cb = ultima_capa("bloqueo")
    with open(os.path.join(run, "bloqueo.json")) as f:
        caso("sin pin_auto: bloqueo.json sin forma", json.load(f)["forma"] is None)
    cb.al_mensaje({"clave": "246813", "n": 1})
    espera(lambda: not a.bloqueo.bloqueada)
    caso("sin pin_auto: no se guarda la forma", sesionconf.lee_forma() is None)
    aj.ajusta("pin_auto", True, "aj-8")

    # --- quitar el bloqueo: cancelar y luego de verdad ---
    caso("pide para quitar", aj.confirma_bloqueo(False, "aj-9") == "pedida")
    ultima_capa("confirmar").al_mensaje({"cancelar": True})
    caso("cancelada: sigue activado", a.bloqueo.activado is True and aj.ultimo["resultado"] == "cancelado")
    aj.confirma_bloqueo(False, "aj-10")
    ultima_capa("confirmar").al_mensaje({"clave": "246813", "n": 1})
    espera(lambda: not a.confirmacion.abierta())
    caso("quitado", a.bloqueo.activado is False and "bloqueo = no   # de momento\n" in open(conf).read())
    caso("quitar olvida la forma", sesionconf.lee_forma() is None)
    caso("ya estaba así", aj.confirma_bloqueo(False, "aj-11") == "ya estaba así")

    # --- falta algo: no se puede activar ---
    a.bloqueo.falta = ["la capa de sistema"]
    caso("falta: no disponible", aj.confirma_bloqueo(True, "aj-12").startswith("falta")
         and aj.ultimo["resultado"] == "no_disponible" and a.bloqueo.activado is False)
    a.bloqueo.falta = []

    # --- el registro no lleva ni la clave ni su longitud ---
    r = registro.getvalue()
    caso("registro sin claves", not any(x in r for x in ("2468", "246813", "1111", "clave9x")))
    caso("registro sin longitudes", "longitud" not in r and "dígitos" not in r and "6 car" not in r)


def main():
    try:
        run, conf = prepara()
        pruebas(run, conf)
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"ajustes del ayudante: {ok} bien, {mal} mal")
    return 1 if mal else 0


if __name__ == "__main__":
    sys.exit(main())
