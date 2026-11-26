#!/usr/bin/env python3
"""org.sigxcpu.Feedback que no hace nada: el teclado en pantalla sin sonido.

stevia usa libfeedback, que pide a feedbackd un evento por tecla; el tema por
defecto de feedbackd tiene SONIDO para las teclas (y vibración), y stevia marca
sus eventos como importantes, así que el perfil global «silent» no lo calla. En
esta sesión el teclado va mudo, pero sin nadie que conteste, lfb_init() falla y
stevia aborta en la primera tecla ("You must call lfb_init() before triggering
events"). Este servicio contesta como feedbackd y no hace nada: cada evento se
da por terminado al momento.

Lo arranca un bus D-Bus privado, nunca el de la sesión del usuario:
  - el de stevia en la sesión pocketAlfred (teclado.sh --ejecuta);
  - el de la sesión de prueba (probar-sesion.sh).
Muere con ese bus. Anota en stderr el primer evento y luego uno de cada 200
(solo el nombre del evento, nunca qué tecla).
"""
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

NOMBRE = "org.sigxcpu.Feedback"
RUTA = "/org/sigxcpu/Feedback"
PROPS = "org.freedesktop.DBus.Properties"


class Mudo(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, RUTA)
        self.n = 0
        self.perfil = "silent"

    @dbus.service.method(NOMBRE, in_signature="ssa{sv}i", out_signature="u")
    def TriggerFeedback(self, app_id, evento, pistas, plazo):
        self.n += 1
        n = self.n
        if n == 1 or n % 200 == 0:
            print(f"feedback-mudo: {n} eventos atendidos sin sonido (último: {str(evento)[:40]})",
                  file=sys.stderr, flush=True)
        GLib.idle_add(lambda: self.FeedbackEnded(dbus.UInt32(n), dbus.UInt32(0)) and False)
        return dbus.UInt32(n)

    @dbus.service.method(NOMBRE, in_signature="u", out_signature="")
    def EndFeedback(self, n):
        pass

    @dbus.service.signal(NOMBRE, signature="uu")
    def FeedbackEnded(self, n, motivo):
        pass

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, prop):
        if prop == "Profile":
            return dbus.String(self.perfil)
        raise dbus.exceptions.DBusException("propiedad desconocida",
                                            name="org.freedesktop.DBus.Error.InvalidArgs")

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return dbus.Dictionary({"Profile": dbus.String(self.perfil)}, signature="sv") \
            if iface in (NOMBRE, "") else dbus.Dictionary({}, signature="sv")

    @dbus.service.method(PROPS, in_signature="ssv", out_signature="")
    def Set(self, iface, prop, valor):
        pass   # el perfil no cambia: siempre en silencio


def main():
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    nombre = dbus.service.BusName(NOMBRE, bus, do_not_queue=True)   # noqa: F841 (vivo hasta el final)
    mudo = Mudo(bus)   # noqa: F841
    bucle = GLib.MainLoop()
    # Sin bus, nada que atender: fuera (no quedarse huérfano si el bus muere).
    bus.set_exit_on_disconnect(False)
    bus.call_on_disconnection(lambda _c: bucle.quit())
    bucle.run()
    # Sin pasar por los destructores de dbus-python, que con el bus ya cerrado
    # solo ensucian el registro.
    sys.stderr.flush()
    os._exit(0)


if __name__ == "__main__":
    sys.exit(main())
