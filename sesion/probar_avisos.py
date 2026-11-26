#!/usr/bin/env python3
"""Pruebas de las respuestas a los avisos (notificaciones) del ayudante (sesion/ayudante.py),
sin bus D-Bus ni sesión:

    python3 -I sesion/probar_avisos.py

Comprueba que cerrar, deslizar o descartar una tarjeta "aviso" NUNCA invoca una acción de la
notificación (solo la cierra) y que una acción solo se invoca si el shell la manda confirmada.
Caso real que lo motivó: el aviso «USB Developer mode» de postmarketOS trae Tethering,
Charging y MTP, y tocar una de ellas sin querer cambia la red USB.

Necesita py3-gobject y py3-dbus (como el ayudante). Todo en un directorio temporal, con HOME
y XDG_* apuntando a él.
"""
import json
import os
import shutil
import sys
import tempfile

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
TMP = tempfile.mkdtemp(prefix="pa-avisos-")
for var, sub in (("HOME", "casa"), ("XDG_CONFIG_HOME", "casa/.config"), ("XDG_STATE_HOME", "casa/.local/state"),
                 ("XDG_DATA_HOME", "casa/.local/share"), ("XDG_RUNTIME_DIR", "run")):
    os.environ[var] = os.path.join(TMP, sub)
    os.makedirs(os.environ[var], mode=0o700, exist_ok=True)
import ayudante as a  # noqa: E402

ok = mal = 0


def caso(nombre, cond):
    global ok, mal
    if cond:
        ok += 1
    else:
        mal += 1
        print(f"FALLA: {nombre}")


USB = {"tethering", "charging", "mtp", "default"}


def pruebas_decision():
    d = a.decide_respuesta
    caso("cerrar solo cierra", d({"id": 1, "accion": "cerrar"}, USB) == "cerrar")
    caso("cerrar confirmado sigue siendo solo cerrar", d({"id": 1, "accion": "cerrar", "confirmada": True}, USB) == "cerrar")
    caso("cerrar aunque la app tenga una acción 'cerrar'", d({"id": 1, "accion": "cerrar"}, USB | {"cerrar"}) == "cerrar")
    caso("acción sin confirmar: no se invoca", d({"id": 1, "accion": "mtp"}, USB) == "sin_confirmar")
    caso("acción con confirmada no booleana: no se invoca", d({"id": 1, "accion": "mtp", "confirmada": "sí"}, USB) == "sin_confirmar")
    caso("acción por defecto sin confirmar: no se invoca", d({"id": 1, "accion": "default"}, USB) == "sin_confirmar")
    caso("acción confirmada: se invoca", d({"id": 1, "accion": "mtp", "confirmada": True}, USB) == "accion")
    caso("acción que la app no ofreció: se ignora", d({"id": 1, "accion": "borrar", "confirmada": True}, USB) == "ignorar")
    caso("respuesta rara: se ignora", d(["mtp"], USB) == "ignorar")


class AvisosFalso:
    """Lo justo de Avisos para _lee_respuesta: sin bus, con la señal y el cierre anotados."""
    _lee_respuesta = a.Avisos._lee_respuesta

    def __init__(self):
        self.vivos = {7: {"fichero": "x-aviso-7.json", "acciones": set(USB), "residente": False, "tiempo": None}}
        self.invocadas, self.cerradas = [], []

    def ActionInvoked(self, nid, clave):
        self.invocadas.append((int(nid), str(clave)))

    def cierra(self, nid, motivo, borrar=True):
        self.cerradas.append((nid, motivo))
        self.vivos.pop(nid, None)


def responde(av, datos):
    ruta = os.path.join(TMP, "run", "r-%d.json" % len(av.cerradas + av.invocadas))
    with open(ruta, "w") as f:
        json.dump(datos, f)
    av._lee_respuesta(ruta)
    return ruta


def pruebas_buzon():
    a.anota = lambda *p: None
    av = AvisosFalso()
    ruta = responde(av, {"id": 7, "accion": "cerrar"})
    caso("buzón: cerrar no invoca nada", av.invocadas == [])
    caso("buzón: cerrar cierra como descartada", av.cerradas == [(7, a.CERRADA_DESCARTADA)])
    caso("buzón: la respuesta se borra", not os.path.exists(ruta))

    av = AvisosFalso()
    responde(av, {"id": 7, "accion": "mtp"})
    caso("buzón: acción sin confirmar no se invoca", av.invocadas == [])
    caso("buzón: ni cierra el aviso", av.cerradas == [] and 7 in av.vivos)
    responde(av, {"id": 7, "accion": "mtp", "confirmada": True})
    caso("buzón: acción confirmada se invoca una vez", av.invocadas == [(7, "mtp")])
    caso("buzón: y cierra el aviso (no residente)", av.cerradas == [(7, a.CERRADA_DESCARTADA)])


def main():
    try:
        pruebas_decision()
        pruebas_buzon()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"avisos: {ok} bien, {mal} mal")
    sys.exit(1 if mal else 0)


if __name__ == "__main__":
    main()
