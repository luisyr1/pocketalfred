#!/usr/bin/env python3
"""Ayudante de la sesión pocketAlfred (Python con py3-dbus y py3-gobject3).

Hace, dentro de la sesión propia sobre phoc, lo que en Phosh hace Phosh
además de pintar:

1. Escudo y teclas (Wayland, protocolo crudo, sin libwayland):
   - Vigila las ventanas con zwlr_foreign_toplevel_manager_v1. Cuando aparece
     la ventana del shell (título "pocketAlfred"), se presenta a phoc por
     phosh_private y envía set_shell_state(up): phoc baja el escudo de espera
     (solo existe con "phoc -S"). Cuando la ventana se cierra (el shell murió),
     corta esa conexión y phoc vuelve a subir el escudo y a bloquear la
     entrada. Si el shell vuelve, se repite.
   - Con la misma conexión captura el botón de encendido y el volumen
     (phosh_private.get_keyboard_event). Encendido: apaga o enciende la
     pantalla (zwlr_output_power_v1). Volumen: solo se anota (el audio no es
     cosa de este ayudante).
   - Apaga la pantalla tras --apagar-tras segundos sin tocarla
     (ext_idle_notifier_v1) y la enciende al volver a tocarla.
2. Estado del sistema en $XDG_RUNTIME_DIR/pocketalfred/sistema.json, al día
   por señales D-Bus (PropertiesChanged), nunca por sondeo: batería (UPower),
   red (NetworkManager: tipo, conectada, intensidad en 0-4), Bluetooth (BlueZ:
   encendido y cuántos conectados) y zona horaria (timedate1). Nunca se leen
   ni se guardan nombres de redes ni de dispositivos.
3. Servidor de notificaciones (org.freedesktop.Notifications en el bus de
   sesión): cada notificación es una tarjeta "aviso" en
   $XDG_DATA_HOME/pocketalfred/tarjetas/. Caduca sola; al caducar o cerrarse
   la tarjeta se cierra la notificación (señal NotificationClosed). Las
   respuestas del shell (cerrar, una acción) llegan como ficheros JSON en
   $XDG_RUNTIME_DIR/pocketalfred/avisos/. No suena ni vibra nada.
4. Apps (docs/APPS.md):
   - Catálogo: los .desktop visibles y las creaciones de Alfred
     (~/.local/share/pocketalfred/apps/<nombre>/manifiesto.json), en
     $XDG_RUNTIME_DIR/pocketalfred/apps.json, al día por inotify.
   - Ventanas abiertas (sin el shell), cuál está delante y órdenes para el
     shell, en ventanas.json, al día por foreign-toplevel.
   - Órdenes en el buzón ordenes/ (las dejan el puente y el servidor MCP):
     lanzar una app del catálogo por su id, activar o cerrar una ventana y
     volver a Alfred. Nunca un comando que venga de fuera.
   - Franja de gesto en el borde inferior (capa de layer-shell, a mano):
     deslizar hacia arriba desde una app trae el shell; un deslizamiento
     largo abre además la vista de ventanas.

Privacidad: el contenido de las notificaciones solo va a la tarjeta (700/600).
El registro (stderr) dice id, urgencia y tiempos; la app y el resumen solo con
--registrar-contenido.

    ayudante.py                       todo (dentro de la sesión)
    ayudante.py --estado              imprime el estado del sistema y sale
    ayudante.py --sin-escudo --sin-avisos ...   partes sueltas

Todo es por eventos: el bucle de GLib duerme hasta que llega una señal D-Bus,
un mensaje Wayland, un fichero o una caducidad.
"""
import argparse
import datetime as dt
import json
import os
import re
import secrets
import signal
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import time
import warnings

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
import gi

gi.require_version("GLib", "2.0")
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import sesionconf  # noqa: E402  (sesion/sesionconf.py, junto al ayudante)

VERSION = "0.1.0"
NOMBRE = "ayudante"

opciones = None


def anota(*partes):
    print(f"{NOMBRE}:", *partes, file=sys.stderr, flush=True)


def ahora_local():
    return dt.datetime.now().astimezone().replace(microsecond=0)


def escribe_atomico(ruta, datos):
    """Escribe bytes en ruta de forma atómica (temporal oculto + rename), 600."""
    carpeta = os.path.dirname(ruta)
    fd, tmp = tempfile.mkstemp(dir=carpeta, prefix=".", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(datos)
        os.replace(tmp, ruta)
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise


def carpeta_privada(ruta):
    os.makedirs(ruta, mode=0o700, exist_ok=True)
    os.chmod(ruta, 0o700)
    return ruta


def dir_ejecucion():
    run = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return os.path.join(run, "pocketalfred")


def dir_tarjetas():
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred", "tarjetas")


# ---------------------------------------------------------------------------
# Wayland a pelo: lo justo para unos pocos protocolos.
# ---------------------------------------------------------------------------

def w_uint(*v):
    return struct.pack("<%dI" % len(v), *v)


def w_str(t):
    b = t.encode() + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * ((4 - len(b) % 4) % 4)


def r_str(b, pos=0):
    """Lee un string Wayland en b[pos:]; devuelve (texto, posición siguiente)."""
    n = struct.unpack_from("<I", b, pos)[0]
    texto = b[pos + 4:pos + 4 + max(0, n - 1)].decode(errors="replace")
    return texto, pos + 4 + ((n + 3) & ~3)


def r_array_uint(b, pos=0):
    n = struct.unpack_from("<I", b, pos)[0]
    return list(struct.unpack_from("<%dI" % (n // 4), b, pos + 4))


class Wayland:
    """Conexión Wayland mínima integrada en el bucle de GLib.

    Los ids de objeto se reparten en orden y nunca se reutilizan (phoc corta la
    conexión si un id nuevo se salta alguno). Los eventos de objetos sin
    manejador se ignoran: el tamaño va en la cabecera.
    """

    def __init__(self, nombre, al_cerrar=None):
        self.nombre = nombre
        self.al_cerrar = al_cerrar
        self.siguiente = 2
        self.manejadores = {}
        self.globales = {}       # nombre numérico -> (interfaz, versión)
        self.buf = b""
        self.cerrada = False
        run = os.environ.get("XDG_RUNTIME_DIR", "")
        disp = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
        ruta = disp if disp.startswith("/") else os.path.join(run, disp)
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(ruta)
        self.s.setblocking(False)
        self.fuente = GLib.io_add_watch(self.s.fileno(), GLib.PRIORITY_DEFAULT,
                                        GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self._legible)
        self.manejadores[1] = self._display
        self.registro = self.nuevo(self._registro)
        self.envia(1, 1, w_uint(self.registro))            # wl_display.get_registry

    def nuevo(self, manejador=None):
        oid = self.siguiente
        self.siguiente += 1
        if manejador:
            self.manejadores[oid] = manejador
        return oid

    def envia(self, obj, op, carga=b""):
        if self.cerrada:
            return
        try:
            self.s.sendall(struct.pack("<IHH", obj, op, 8 + len(carga)) + carga)
        except (BlockingIOError, OSError) as e:
            anota(f"wayland {self.nombre}: no se pudo enviar ({e})")
            self.cierra()

    def envia_fd(self, obj, op, carga, fd):
        """Como envia, con un descriptor adjunto (SCM_RIGHTS): wl_shm.create_pool."""
        if self.cerrada:
            return
        datos = struct.pack("<IHH", obj, op, 8 + len(carga)) + carga
        try:
            self.s.sendmsg([datos], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, struct.pack("i", fd))])
        except (BlockingIOError, OSError) as e:
            anota(f"wayland {self.nombre}: no se pudo enviar ({e})")
            self.cierra()

    def sync(self, hecho):
        cb = self.nuevo(lambda op, cuerpo: hecho())
        self.envia(1, 0, w_uint(cb))                         # wl_display.sync

    def bind(self, interfaz, version, manejador=None):
        for nombre, (iface, ver) in self.globales.items():
            if iface == interfaz:
                v = min(version, ver)
                oid = self.nuevo(manejador)
                self.envia(self.registro, 0, w_uint(nombre) + w_str(interfaz) + w_uint(v, oid))
                return oid, v
        return None, 0

    def todos(self, interfaz):
        return [(n, v) for n, (i, v) in self.globales.items() if i == interfaz]

    def bind_nombre(self, nombre, interfaz, version, manejador=None):
        oid = self.nuevo(manejador)
        self.envia(self.registro, 0, w_uint(nombre) + w_str(interfaz) + w_uint(version, oid))
        return oid

    def _display(self, op, cuerpo):
        if op == 0:                                           # error
            oid, codigo = struct.unpack_from("<II", cuerpo)
            msg, _ = r_str(cuerpo, 8)
            anota(f"wayland {self.nombre}: error de protocolo en el objeto {oid} ({codigo}): {msg}")
            self.cierra()

    def _registro(self, op, cuerpo):
        if op == 0:                                           # global
            nombre = struct.unpack_from("<I", cuerpo)[0]
            iface, pos = r_str(cuerpo, 4)
            ver = struct.unpack_from("<I", cuerpo, pos)[0]
            self.globales[nombre] = (iface, ver)
        elif op == 1:                                         # global_remove
            self.globales.pop(struct.unpack_from("<I", cuerpo)[0], None)

    def _legible(self, fd, condicion):
        try:
            datos = self.s.recv(65536)
        except BlockingIOError:
            return True
        except OSError:
            datos = b""
        if not datos:
            self.cierra()
            return False
        self.buf += datos
        while len(self.buf) >= 8 and not self.cerrada:
            obj, op, tam = struct.unpack_from("<IHH", self.buf)
            if tam < 8 or len(self.buf) < tam:
                break
            cuerpo, self.buf = self.buf[8:tam], self.buf[tam:]
            m = self.manejadores.get(obj)
            if m:
                try:
                    m(op, cuerpo)
                except Exception as e:   # un evento raro no debe tirar el ayudante
                    anota(f"wayland {self.nombre}: evento {obj}/{op} ignorado ({e.__class__.__name__})")
        return not self.cerrada

    def cierra(self):
        if self.cerrada:
            return
        self.cerrada = True
        try:
            GLib.source_remove(self.fuente)
        except Exception:
            pass
        try:
            self.s.close()
        except OSError:
            pass
        if self.al_cerrar:
            self.al_cerrar(self)


# Códigos de los protocolos (phoc 0.59).
SHELL_STATE_UNKNOWN, SHELL_STATE_UP = 0, 1   # phosh_private.shell_state
OUT_OFF, OUT_ON = 0, 1        # zwlr_output_power_v1.mode
TECLAS = ("XF86PowerOff", "XF86AudioRaiseVolume", "XF86AudioLowerVolume")


class Escudo:
    """Cliente phosh_private: existe solo mientras vive la ventana del shell.

    Con la conexión abierta, el estado que se manda decide el escudo de phoc:
    "up" lo baja; "unknown" lo vuelve a subir sin soltar la captura de las
    teclas (así el botón de encendido sigue funcionando con la pantalla
    bloqueada). Si la conexión se cierra, o el ayudante muere, phoc lo sube."""

    def __init__(self, pantalla):
        self.pantalla = pantalla
        self.w = None
        self.oid = None
        self.cubierto = False
        self.acciones = {}      # action_id -> tecla
        self.abajo = False
        self.no_disponible = False
        self.fallos = 0

    def baja(self):
        if self.w or self.no_disponible:
            return
        try:
            self.w = Wayland("escudo", al_cerrar=self._cerrada)
        except OSError as e:
            anota(f"escudo: no hay compositor ({e})")
            return
        self.w.sync(self._con_globales)

    def _con_globales(self):
        w = self.w
        oid, v = w.bind("phosh_private", 7)
        if not oid or v < 7:
            anota("escudo: el compositor no ofrece phosh_private v7 (¿phoc sin -S o sin él?); sigo sin escudo")
            self.no_disponible = True
            w.cierra()
            return
        self.oid = oid
        self.cubierto = bloqueo is not None and not bloqueo.deja_bajar()
        # set_shell_state: up baja el escudo; con la pantalla bloqueada y aún sin
        # pintar, unknown (sigue subido, pero las teclas ya se capturan).
        w.envia(oid, 5, w_uint(SHELL_STATE_UNKNOWN if self.cubierto else SHELL_STATE_UP))
        teclado = w.nuevo(self._tecla)
        w.envia(oid, 3, w_uint(teclado))                     # get_keyboard_event
        for t in TECLAS:
            w.envia(teclado, 0, w_str(t))                    # grab_accelerator_request
        w.sync(self._confirmado)

    def _confirmado(self):
        if self.w and not self.w.cerrada:
            self.abajo = True
            self.fallos = 0
            if self.cubierto:
                anota("escudo: conectado, pero sigue subido hasta que se pinte la pantalla de bloqueo")
            else:
                anota("escudo: bajado (shell listo)")
            estado.cambia(escudo="subido" if self.cubierto else "bajado")

    def aplica(self):
        """Sube o baja el escudo según el bloqueo, sin cerrar la conexión."""
        cubierto = bloqueo is not None and not bloqueo.deja_bajar()
        if not self.w or self.w.cerrada or not self.oid:
            if not cubierto and vigia.shell_presente:
                self.baja()
            return
        if cubierto == self.cubierto:
            return
        self.cubierto = cubierto
        self.w.envia(self.oid, 5, w_uint(SHELL_STATE_UNKNOWN if cubierto else SHELL_STATE_UP))
        anota("escudo: " + ("subido (bloqueo sin pintar)" if cubierto else "bajado (pantalla de bloqueo pintada)"
                            if bloqueo is not None and bloqueo.bloqueada else "bajado"))
        estado.cambia(escudo="subido" if cubierto else "bajado")

    def _tecla(self, op, cuerpo):
        if op == 2:                                          # grab_success(accel, action_id)
            t, pos = r_str(cuerpo)
            self.acciones[struct.unpack_from("<I", cuerpo, pos)[0]] = t
            anota(f"teclas: captura de {t} aceptada")
        elif op == 1:                                        # grab_failed(accel, error)
            t, _ = r_str(cuerpo)
            anota(f"teclas: captura de {t} rechazada")
        elif op == 0:                                        # accelerator_activated(action_id, time)
            t = self.acciones.get(struct.unpack_from("<I", cuerpo)[0], "?")
            anota(f"teclas: {t} pulsada")
            if t == "XF86PowerOff":
                self.pantalla.boton()
            # Volumen: sin acción. El audio (PipeWire) no es cosa del ayudante.

    def _cerrada(self, w):
        if w is not self.w:
            return
        self.w = None
        self.oid = None
        self.acciones = {}
        if self.abajo:
            anota("escudo: subido (sin cliente phosh_private)")
        self.abajo = False
        estado.cambia(escudo="subido")
        # Si se cayó con el shell vivo (no por quitarlo nosotros), reintento;
        # tras tres fallos seguidos (p. ej. otro cliente ya tiene phosh_private,
        # como Phosh), se deja.
        self.fallos += 1
        if self.fallos >= 3:
            anota("escudo: phosh_private falla una y otra vez; sigo sin escudo")
            self.no_disponible = True
        if vigia.shell_presente and not self.no_disponible:
            GLib.timeout_add_seconds(2, lambda: (vigia.shell_presente and self.baja()) and False)

    def sube(self):
        if self.w:
            w, self.w = self.w, None
            self.oid = None
            w.cierra()
            self._cerrada_manual()

    def _cerrada_manual(self):
        self.acciones = {}
        if self.abajo:
            anota("escudo: subido (el shell se ha ido)")
        self.abajo = False
        estado.cambia(escudo="subido")


class Pantalla:
    """Encendido de la pantalla con zwlr_output_power_v1 (en la conexión del vigía)."""

    def __init__(self):
        self.w = None
        self.salidas = []        # ids de zwlr_output_power_v1
        self.encendida = True

    def prepara(self, w):
        self.w = w
        man, _ = w.bind("zwlr_output_power_manager_v1", 1)
        if not man:
            anota("pantalla: el compositor no ofrece zwlr_output_power_manager_v1")
            return
        for nombre, v in w.todos("wl_output"):
            salida = w.bind_nombre(nombre, "wl_output", 1)
            pot = w.nuevo(self._evento)
            w.envia(man, 0, w_uint(pot, salida))               # get_output_power
            self.salidas.append(pot)

    def _evento(self, op, cuerpo):
        if op == 1:
            anota("pantalla: el compositor no deja cambiar el encendido de una salida")

    def pon(self, encendida, motivo):
        if not self.w or encendida == self.encendida:
            return
        self.encendida = encendida
        if bloqueo is not None:
            bloqueo.pantalla(encendida)
        for pot in self.salidas:
            self.w.envia(pot, 0, w_uint(OUT_ON if encendida else OUT_OFF))   # set_mode
        anota(f"pantalla: {'encendida' if encendida else 'apagada'} ({motivo})")
        estado.cambia(pantalla="encendida" if encendida else "apagada")

    def alterna(self):
        self.pon(not self.encendida, "botón de encendido")

    def boton(self):
        """Pulsación corta del botón: con la pantalla encendida, bloquea (si el
        bloqueo está activado) y la apaga; apagada, la enciende (y se ve el bloqueo)."""
        if self.encendida and bloqueo is not None:
            bloqueo.bloquea("botón de encendido")
        self.alterna()


TOPLEVEL_ACTIVADA = 2         # zwlr_foreign_toplevel_handle_v1.state
ID_VENTANA = re.compile(r"^v[0-9]{1,9}$")
# Títulos de ventana: datos no fiables. Fuera los caracteres de control y los
# de dirección (U+202A-202E, U+2066-2069), que permiten disfrazar un texto.
RARO = re.compile(r"[\x00-\x1f\x7f-\x9f​-‏‪-‮⁦-⁩﻿]")
MAX_VENTANAS = 40


def dato(t, maximo):
    """Texto no fiable (título, nombre de un .desktop) para un JSON del shell."""
    return " ".join(RARO.sub(" ", str(t or "")).split())[:maximo]


class Vigia:
    """Conexión principal: ventanas, inactividad y pantalla.

    Con zwlr_foreign_toplevel_manager_v1 sabe si el shell vive (escudo), qué
    ventanas hay abiertas y cuál está delante. Publica la lista (sin la del
    shell) en ventanas.json, solo cuando cambia, y las activa o cierra cuando
    se le pide (órdenes del buzón, franja de gesto).
    """

    def __init__(self, titulo, escudo, pantalla, apagar_tras, ruta_ventanas=None):
        self.titulo = titulo
        self.escudo = escudo
        self.pantalla = pantalla
        self.apagar_tras = apagar_tras
        self.ventanas = {}       # handle -> {"id", "title", "app_id", "activa", "vez"}
        self.shell_presente = False
        self.w = None
        self.asiento = None
        self.n = 0               # ids "v<n>" para el shell (no se reutilizan)
        self.reloj = 0           # orden de activación: la última activa, primero
        self.delante = "shell"   # "shell" o "app"
        self.ruta = ruta_ventanas
        self.orden = {"n": 0, "vista": ""}   # órdenes para el shell (abrir la vista de ventanas)
        self.escrito = None
        self.pendiente = False
        self.oyentes = []        # funciones(delante) cuando cambia lo que está delante
        self.catalogo = None
        self.noti = None         # ext_idle_notifier_v1
        self.idle = None         # su notificación (apagar_tras)

    def arranca(self):
        try:
            self.w = Wayland("vigía", al_cerrar=self._cerrada)
        except OSError as e:
            anota(f"vigía: no hay compositor Wayland ({e}); sigo solo con D-Bus")
            return
        self.w.sync(self._con_globales)

    def _con_globales(self):
        w = self.w
        man, _ = w.bind("zwlr_foreign_toplevel_manager_v1", 3, self._gestor)
        if not man:
            anota("vigía: sin zwlr_foreign_toplevel_manager_v1; no puedo saber si el shell vive")
        # El asiento hace falta para activar ventanas (y para la inactividad).
        self.asiento, _ = w.bind("wl_seat", 1)
        self.noti, _ = w.bind("ext_idle_notifier_v1", 1)
        self.pon_apagar_tras(self.apagar_tras)
        self.pantalla.prepara(w)

    def pon_apagar_tras(self, segundos):
        """Inactividad antes de apagar la pantalla (0: nunca). Se puede cambiar en
        caliente (Ajustes): se retira la notificación de inactividad y se pide otra."""
        self.apagar_tras = segundos
        w = self.w
        if not w or w.cerrada:
            return
        if self.idle:
            w.envia(self.idle, 0)                            # ext_idle_notification_v1.destroy
            w.manejadores.pop(self.idle, None)
            self.idle = None
        if segundos <= 0:
            return
        if self.asiento and self.noti:
            self.idle = w.nuevo(self._inactividad)
            w.envia(self.noti, 1, w_uint(self.idle, int(segundos * 1000), self.asiento))
        else:
            anota("vigía: sin ext_idle_notifier_v1; la pantalla no se apagará sola")

    def _gestor(self, op, cuerpo):
        if op == 0:                                          # toplevel(new_id)
            h = struct.unpack_from("<I", cuerpo)[0]
            self.n += 1
            self.ventanas[h] = {"id": f"v{self.n}", "title": "", "app_id": "", "activa": False, "vez": 0}
            self.w.manejadores[h] = lambda o, c, h=h: self._ventana(h, o, c)
        elif op == 1:
            anota("vigía: el compositor cerró el gestor de ventanas")

    def _ventana(self, h, op, cuerpo):
        v = self.ventanas.get(h)
        if v is None:
            return
        if op == 0:
            v["title"] = r_str(cuerpo)[0]
        elif op == 1:
            v["app_id"] = r_str(cuerpo)[0]
        elif op == 4:                                        # state(array)
            activa = TOPLEVEL_ACTIVADA in r_array_uint(cuerpo)
            if activa and not v["activa"]:
                self.reloj += 1
                v["vez"] = self.reloj
            v["activa"] = activa
        elif op == 5:                                        # done
            self._evalua()
        elif op == 6:                                        # closed
            self.ventanas.pop(h, None)
            self.w.manejadores.pop(h, None)
            self.w.envia(h, 7)                               # destroy
            self._evalua()

    def es_shell(self, v):
        return v.get("title") == self.titulo

    def _evalua(self):
        presente = any(self.es_shell(v) for v in self.ventanas.values())
        if presente != self.shell_presente:
            self.shell_presente = presente
            anota("vigía: ventana del shell", "abierta" if presente else "cerrada")
            estado.cambia(shell=presente)
            if presente:
                self.escudo.baja()
            else:
                self.escudo.sube()
        # Delante está la última activada (phoc la sube encima de todo). Si no
        # queda ninguna activa (se cerró la de delante), la siguiente que vuelva
        # a activarse lo dirá; mientras, la más reciente de las que quedan.
        vivas = sorted(self.ventanas.values(), key=lambda v: v["vez"], reverse=True)
        delante = "shell"
        if vivas and not self.es_shell(vivas[0]):
            delante = "app"
        if delante != self.delante:
            self.delante = delante
            anota(f"vigía: delante, {'una app' if delante == 'app' else 'el shell'}")
            for f in self.oyentes:
                f(delante)
        self.publica()

    # --- lista para el shell -------------------------------------------------

    def lista(self):
        nombres = self.catalogo.nombres() if self.catalogo else {}
        filas = []
        for v in sorted(self.ventanas.values(), key=lambda v: v["vez"], reverse=True):
            if self.es_shell(v):
                continue
            app = dato(v["app_id"], 128)
            # Las creaciones QML salen con el app_id del intérprete (qmlscene):
            # se reconocen por el título de su ventana, que es su nombre.
            info = nombres.get(app) or nombres.get(app.lower()) \
                or (self.catalogo.por_titulo(v["title"]) if self.catalogo else None) or {}
            filas.append({"id": v["id"], "app": app, "titulo": dato(v["title"], 120),
                          "nombre": info.get("nombre") or app.split(".")[-1] or "App",
                          "icono": info.get("icono", ""), "catalogo": info.get("id", ""),
                          "activa": v["activa"]})
        return filas[:MAX_VENTANAS]

    def publica(self):
        if self.ruta and not self.pendiente:
            self.pendiente = True
            GLib.idle_add(self._escribe)

    def _escribe(self):
        self.pendiente = False
        d = {"version": 1, "delante": self.delante, "ventanas": self.lista(), "orden": self.orden}
        cuerpo = json.dumps(d, ensure_ascii=False, sort_keys=True)
        if cuerpo == self.escrito:
            return False
        self.escrito = cuerpo
        try:
            escribe_atomico(self.ruta, (json.dumps(d, ensure_ascii=False, indent=1) + "\n").encode())
        except OSError as e:
            anota(f"ventanas: no pude escribir ventanas.json ({e})")
        return False

    def pide_vista(self, vista):
        """Orden para el shell (p. ej. abrir la vista de ventanas): va en ventanas.json."""
        self.orden = {"n": self.orden["n"] + 1, "vista": vista}
        self.publica()

    # --- acciones ------------------------------------------------------------

    def _handle(self, vid):
        for h, v in self.ventanas.items():
            if v["id"] == vid and not self.es_shell(v):
                return h
        return None

    def activa(self, h):
        if self.w and self.asiento and h in self.ventanas:
            self.w.envia(h, 4, w_uint(self.asiento))         # activate(seat)
            return True
        return False

    def activa_id(self, vid):
        return self.activa(self._handle(vid))

    def cierra_id(self, vid):
        h = self._handle(vid)
        if self.w and h:
            self.w.envia(h, 5)                               # close
            return True
        return False

    def vuelve_al_shell(self):
        for h, v in self.ventanas.items():
            if self.es_shell(v):
                return self.activa(h)
        return False

    def de_app(self, app_id):
        """Handle de la ventana más reciente de esa app (por app_id), o None."""
        mejor = None
        for h, v in self.ventanas.items():
            if not self.es_shell(v) and v["app_id"] and v["app_id"].lower() == app_id.lower():
                if mejor is None or v["vez"] > self.ventanas[mejor]["vez"]:
                    mejor = h
        return mejor

    def de_titulo(self, titulo):
        for h, v in self.ventanas.items():
            if not self.es_shell(v) and dato(v["title"], 60) == titulo:
                return h
        return None

    def apps_abiertas(self):
        return sum(1 for v in self.ventanas.values() if not self.es_shell(v))

    def _inactividad(self, op, cuerpo):
        if op == 0:
            if bloqueo is not None:
                bloqueo.bloquea("inactividad")
            self.pantalla.pon(False, f"{self.apagar_tras:g} s sin tocarla")
        elif op == 1:
            # Con toque_enciende = no (sesion.conf), solo el botón enciende la pantalla.
            if preferencias.get("toque_enciende"):
                self.pantalla.pon(True, "actividad")
            else:
                anota("pantalla: actividad con la pantalla apagada; solo la enciende el botón")

    def _cerrada(self, w):
        anota("vigía: el compositor se ha ido; salgo")
        bucle.quit()


# ---------------------------------------------------------------------------
# Franja de gesto: volver a Alfred desde una app
# ---------------------------------------------------------------------------

def depura(*partes):
    if opciones is not None and getattr(opciones, "depurar", False):
        anota(*partes)


def fijo(v):
    """wl_fixed (24.8 con signo) a float."""
    return struct.unpack("<i", struct.pack("<I", v))[0] / 256.0


class Franja:
    """Superficie de zwlr_layer_shell_v1 pegada al borde inferior, de lado a lado.

    Sin layer-shell-qt: se crea a mano con wl_compositor, wl_shm (imágenes ya
    pintadas en un memfd) y el layer-shell de phoc. Reserva su propia altura
    como zona exclusiva (ALTO px lógicos): las apps maximizadas acaban justo
    encima y la franja nunca tapa sus controles; el teclado en pantalla
    (stevia, otra capa con zona exclusiva) se apila con ella sin solaparse.
    Con el shell delante no pinta nada (el mismo fondo que el shell); con una
    app delante, una pastilla pequeña.

    Gesto: al pulsar en la franja, la superficie crece (transparente) hasta
    el alto de la pantalla mientras dure el gesto, para seguir recibiendo el
    dedo aunque suba por encima de la app (phoc no retiene el puntero en una
    capa al salir de ella). Al soltar vuelve a su alto. Deslizar hacia arriba
    más de CORTO px trae el shell al frente; más de LARGO px, además abre la
    vista de ventanas (la pastilla se vuelve lima al pasar el umbral). Un
    toque quieto no hace nada. Vale con el dedo (wl_touch) y con un puntero
    (wl_pointer, que es lo que simulan las pruebas; phoc no le entrega el
    botón soltado a la capa crecida, así que su final es el leave). Solo se redibuja al
    empezar y acabar un gesto y al cruzar el umbral: en reposo, nada.
    """
    ALTO = 18          # px lógicos
    CORTO = 28
    LARGO = 240
    CAPA_OVERLAY = 3
    ANCLA = 2 | 4 | 8  # abajo, izquierda, derecha
    FONDO = (0x07, 0x08, 0x0A)
    PASTILLA = {"tenue": ((0x8A, 0x90, 0x99), 0.55), "pulsada": ((0xF2, 0xF4, 0xF5), 0.9),
                "larga": ((0xC6, 0xFF, 0x3D), 1.0)}

    def __init__(self, vigia):
        self.vigia = vigia
        self.w = None
        self.escala = 1
        self.alto_salida = 0     # px lógicos de la pantalla (del modo de wl_output)
        self.ancho = 0
        self.alto = self.ALTO    # alto actual de la superficie (crece durante el gesto)
        self.superficie = None
        self.capa = None
        self.buffers = {}
        self.visible = False
        self.actual = None
        self.pulsada = None      # distancia al borde inferior al pulsar, o None
        self.d = 0.0             # distancia actual al borde inferior
        self.larga = False
        self.puntero = self.tactil = None
        self.seguro = None
        self.salida = None
        self.vigia.oyentes.append(self._delante)

    def arranca(self):
        try:
            self.w = Wayland("franja", al_cerrar=lambda w: anota("franja: conexión cerrada"))
        except OSError as e:
            anota(f"franja: no hay compositor ({e})")
            return
        self.w.sync(self._globales)

    def _globales(self):
        w = self.w
        self.comp, self.vc = w.bind("wl_compositor", 4)
        self.shm, _ = w.bind("wl_shm", 1)
        self.ls, _ = w.bind("zwlr_layer_shell_v1", 4)
        if not (self.comp and self.shm and self.ls) or self.vc < 3:
            anota("franja: el compositor no ofrece wl_compositor v3+, wl_shm o zwlr_layer_shell_v1; sin franja")
            w.cierra()
            return
        self.seat, _ = w.bind("wl_seat", 5, self._asiento)
        salidas = w.todos("wl_output")
        if salidas:
            nombre, v = salidas[0]
            w.bind_nombre(nombre, "wl_output", min(v, 2), self._salida)
        w.sync(self._crea)

    def _salida(self, op, cuerpo):
        if op == 1:                                          # mode(flags, w, h, refresh)
            flags, _, alto, _ = struct.unpack_from("<Iiii", cuerpo)
            if flags & 1:                                    # el modo actual
                self.modo_alto = alto
        elif op == 3:                                        # scale(factor)
            self.escala = max(1, struct.unpack_from("<i", cuerpo)[0])
        if getattr(self, "modo_alto", 0):
            self.alto_salida = self.modo_alto // self.escala

    def _asiento(self, op, cuerpo):
        if op != 0:                                          # capabilities
            return
        cap = struct.unpack_from("<I", cuerpo)[0]
        if cap & 1 and not self.puntero:
            self.puntero = self.w.nuevo(self._ev_puntero)
            self.w.envia(self.seat, 0, w_uint(self.puntero))  # get_pointer
        elif not cap & 1 and self.puntero:
            self.w.envia(self.puntero, 1)                     # wl_pointer.release (v3+)
            self.w.manejadores.pop(self.puntero, None)
            self.puntero = None
        if cap & 4 and not self.tactil:
            self.tactil = self.w.nuevo(self._ev_tactil)
            self.w.envia(self.seat, 2, w_uint(self.tactil))   # get_touch
        elif not cap & 4 and self.tactil:
            self.w.envia(self.tactil, 0)                      # wl_touch.release (v3+)
            self.w.manejadores.pop(self.tactil, None)
            self.tactil = None

    def _crea(self):
        w = self.w
        self.superficie = w.nuevo()
        w.envia(self.comp, 0, w_uint(self.superficie))       # create_surface
        self.capa = w.nuevo(self._ev_capa)
        w.envia(self.ls, 0, w_uint(self.capa, self.superficie, 0, self.CAPA_OVERLAY)
                + w_str("pocketalfred-franja"))              # get_layer_surface
        w.envia(self.capa, 0, w_uint(0, self.ALTO))          # set_size (ancho del borde)
        w.envia(self.capa, 1, w_uint(self.ANCLA))            # set_anchor
        w.envia(self.capa, 2, struct.pack("<i", self.ALTO))  # set_exclusive_zone
        w.envia(self.capa, 4, w_uint(0))                     # set_keyboard_interactivity(none)
        w.envia(self.superficie, 6)                          # commit (sin buffer: pide configure)

    def _ev_capa(self, op, cuerpo):
        if op == 0:                                          # configure(serial, w, h)
            serie, ancho, alto = struct.unpack_from("<III", cuerpo)
            self.w.envia(self.capa, 6, w_uint(serie))        # ack_configure
            if ancho and ancho != self.ancho:
                self.ancho = ancho
                self._pinta_buffers()
                anota(f"franja: lista ({ancho}x{self.ALTO} px lógicos, escala {self.escala}, "
                      f"zona exclusiva {self.ALTO})")
            if alto:
                self.alto = alto
            depura(f"franja: configure {ancho}x{alto}")
            self._muestra(forzar=True)
        elif op == 1:                                        # closed
            anota("franja: el compositor la cerró")

    def _imagen(self, W, H, alto_banda, s, cual):
        """Bytes ARGB8888 (premultiplicado): arriba transparente y abajo la banda con la pastilla."""
        fondo = bytes((self.FONDO[2], self.FONDO[1], self.FONDO[0], 255))
        banda = alto_banda * s
        filas = bytearray(4 * W * (H - banda)) + bytearray(fondo * (W * banda))
        if cual == "vacia":
            return bytes(filas)
        (cr, cg, cb), alfa = self.PASTILLA[cual]
        pw, ph = 108 * s, 4 * s                              # pastilla: 108x4 px lógicos
        x0, y0 = (W - pw) / 2, (H - banda) + (banda - ph) / 2
        r = ph / 2
        for yy in range(int(y0) - 1, int(y0 + ph) + 2):
            if not 0 <= yy < H:
                continue
            for xx in range(int(x0) - 1, int(x0 + pw) + 2):
                # Cobertura de una cápsula (borde suavizado de 1 px).
                cx = min(max(xx + 0.5, x0 + r), x0 + pw - r)
                d = ((xx + 0.5 - cx) ** 2 + (yy + 0.5 - (y0 + r)) ** 2) ** 0.5
                k = max(0.0, min(1.0, r - d + 0.5)) * alfa
                if k > 0:
                    o = (yy * W + xx) * 4
                    filas[o] = int(self.FONDO[2] * (1 - k) + cb * k)
                    filas[o + 1] = int(self.FONDO[1] * (1 - k) + cg * k)
                    filas[o + 2] = int(self.FONDO[0] * (1 - k) + cr * k)
        return bytes(filas)

    def _pinta_buffers(self):
        """Imágenes en un memfd: la franja (fondo solo, pastilla tenue, pulsada y
        larga) a la escala de la pantalla, y la superficie crecida del gesto
        (pulsada y larga) a escala 1: casi toda transparente, no hace falta más."""
        s = self.escala
        W, H = self.ancho * s, self.ALTO * s
        planes = [(n, W, H, s) for n in ("vacia", "tenue", "pulsada", "larga")]
        if self.alto_salida > self.ALTO:
            planes += [(n + "_alta", self.ancho, self.alto_salida, 1) for n in ("pulsada", "larga")]
        trozos, pos = [], 0
        fd = os.memfd_create("pocketalfred-franja", os.MFD_CLOEXEC)
        try:
            for n, w_, h_, s_ in planes:
                datos = self._imagen(w_, h_, self.ALTO, s_, n.replace("_alta", ""))
                os.pwrite(fd, datos, pos)
                trozos.append((n, pos, w_, h_, s_))
                pos += len(datos)
            pool = self.w.nuevo()
            self.w.envia_fd(self.shm, 0, w_uint(pool) + w_uint(pos), fd)   # create_pool
        finally:
            os.close(fd)                                     # el compositor tiene su copia
        for b, _ in self.buffers.values():
            self.w.envia(b, 0)                               # wl_buffer.destroy
        self.buffers = {}
        for n, off, w_, h_, s_ in trozos:
            b = self.w.nuevo()
            self.w.envia(pool, 0, w_uint(b, off, w_, h_, w_ * 4, 0))   # create_buffer ARGB8888
            self.buffers[n] = (b, s_)
        self.w.envia(pool, 1)                                # el pool ya no hace falta
        self.actual = None

    def _pon(self, cual):
        if self.alto > self.ALTO and cual + "_alta" in self.buffers:
            cual += "_alta"
        if not self.buffers or cual == self.actual or not self.w or self.w.cerrada or cual not in self.buffers:
            return
        self.actual = cual
        b, s = self.buffers[cual]
        self.w.envia(self.superficie, 8, struct.pack("<i", s))           # set_buffer_scale
        self.w.envia(self.superficie, 1, w_uint(b, 0, 0))                 # attach
        if self.vc >= 4:
            self.w.envia(self.superficie, 9, w_uint(0, 0, 0x7fffffff, 0x7fffffff))  # damage_buffer
        else:
            self.w.envia(self.superficie, 2, w_uint(0, 0, 0x7fffffff, 0x7fffffff))  # damage
        self.w.envia(self.superficie, 6)                     # commit

    def _muestra(self, forzar=False):
        if forzar:
            self.actual = None
        if self.pulsada is not None:
            self._pon("larga" if self.larga else "pulsada")
        else:
            self._pon("tenue" if self.visible else "vacia")

    def _delante(self, delante):
        self.visible = delante == "app"
        self._muestra()

    def _tamano(self, alto):
        """Pide otro alto (el compositor responde con configure)."""
        if self.capa and self.w and not self.w.cerrada:
            self.w.envia(self.capa, 0, w_uint(0, alto))      # set_size
            self.w.envia(self.superficie, 6)                 # commit

    # --- gesto ---------------------------------------------------------------

    def _distancia(self, y):
        return self.alto - y

    def _empieza(self, y):
        if bloqueo is not None and bloqueo.bloqueada:
            depura("franja: bloqueada, no hace nada")
            return
        self.pulsada = self.d = self._distancia(y)
        self.larga = False
        self._muestra()
        if self.alto_salida > self.ALTO:
            self._tamano(self.alto_salida)
        # Por si el compositor nunca entrega el final (otro cliente se lo queda).
        if self.seguro:
            GLib.source_remove(self.seguro)
        self.seguro = GLib.timeout_add_seconds(6, self._caduca)

    def _caduca(self):
        self.seguro = None
        if self.pulsada is not None:
            anota("franja: gesto sin final; se descarta")
            self._acaba(cancelado=True)
        return False

    def _sigue(self, y):
        if self.pulsada is None:
            return
        self.d = self._distancia(y)
        larga = self.d - self.pulsada >= self.LARGO
        if larga != self.larga:
            self.larga = larga
            self._muestra()

    def _acaba(self, cancelado=False):
        if self.pulsada is None:
            return
        dy = self.d - self.pulsada
        self.pulsada = None
        self.larga = False
        if self.seguro:
            GLib.source_remove(self.seguro)
            self.seguro = None
        if self.alto != self.ALTO:
            self._tamano(self.ALTO)
        self._muestra()
        if cancelado:
            return
        if bloqueo is not None and bloqueo.bloqueada:
            anota("franja: gesto ignorado (pantalla bloqueada)")
            return
        hay_apps = self.vigia.apps_abiertas() > 0
        if dy >= self.LARGO and hay_apps:
            anota(f"franja: gesto largo ({dy:.0f} px): shell y vista de ventanas")
            self.vigia.vuelve_al_shell()
            self.vigia.pide_vista("ventanas")
        elif dy >= self.CORTO and self.vigia.delante == "app":
            anota(f"franja: gesto corto ({dy:.0f} px): vuelta a Alfred")
            self.vigia.vuelve_al_shell()
            self.vigia.pide_vista("inicio")
        elif dy >= self.CORTO and hay_apps:
            anota(f"franja: gesto ({dy:.0f} px) con el shell delante: vista de ventanas")
            self.vigia.pide_vista("ventanas")

    def _ev_puntero(self, op, cuerpo):
        depura(f"franja: puntero op {op} (alto {self.alto}, pulsada {self.pulsada}, d {self.d:.0f})")
        if op == 1:                                          # leave
            # phoc no entrega el botón soltado a una capa que ha crecido
            # durante el gesto: manda leave. Un leave con el gesto en marcha
            # es su final, salvo que llegue un enter enseguida (el que manda
            # al cambiar de tamaño la superficie).
            if self.pulsada is not None and not self.salida:
                self.salida = GLib.timeout_add(120, self._fin_por_salida)
            return
        if self.salida and op in (0, 2, 3):                  # enter, motion o botón: sigue dentro
            GLib.source_remove(self.salida)
            self.salida = None
        if op == 0:                                          # enter(serial, surface, x, y)
            y = fijo(struct.unpack_from("<I", cuerpo, 12)[0])
            if self.pulsada is None:
                self.d = self._distancia(y)
            else:
                self._sigue(y)
        elif op == 2:                                        # motion(time, x, y)
            y = fijo(struct.unpack_from("<I", cuerpo, 8)[0])
            if self.pulsada is None:
                self.d = self._distancia(y)
            else:
                self._sigue(y)
        elif op == 3:                                        # button(serial, time, button, state)
            if struct.unpack_from("<I", cuerpo, 12)[0] == 1:
                self._empieza(self.alto - self.d)
            else:
                self._acaba()

    def _fin_por_salida(self):
        self.salida = None
        self._acaba()
        return False

    def _ev_tactil(self, op, cuerpo):
        if op == 0:                                          # down(serial, time, surface, id, x, y)
            self._empieza(fijo(struct.unpack_from("<I", cuerpo, 20)[0]))
        elif op == 2:                                        # motion(time, id, x, y)
            self._sigue(fijo(struct.unpack_from("<I", cuerpo, 12)[0]))
        elif op == 1:                                        # up
            self._acaba()
        elif op == 4:                                        # cancel
            self._acaba(cancelado=True)


# ---------------------------------------------------------------------------
# Catálogo de apps (.desktop y creaciones de Alfred) -> apps.json
# ---------------------------------------------------------------------------

ID_APP = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$")
ID_CREACION = re.compile(r"^creacion:[a-z0-9][a-z0-9-]{0,47}$")
NOMBRE_CREACION = re.compile(r"^[a-z0-9][a-z0-9-]{0,47}$")
RELATIVA = re.compile(r"^\./[A-Za-z0-9._/-]{1,200}$")
# Intérpretes que puede nombrar una creación (lo demás, un ejecutable de su carpeta).
INTERPRETES = {"qml": ("qml6", "qml", "/usr/lib/qt6/bin/qml", "/usr/lib/qt6/bin/qmlscene"),
               "qml6": ("qml6", "qml", "/usr/lib/qt6/bin/qml", "/usr/lib/qt6/bin/qmlscene"),
               "qmlscene": ("/usr/lib/qt6/bin/qmlscene", "qmlscene", "qml6"),
               "python3": ("python3",)}
MAX_MANIFIESTO = 16 * 1024
MAX_APPS = 400
EXT_ICONO = (".svg", ".png")
TAMANOS_ICONO = ("scalable", "128x128", "256x256", "96x96", "64x64", "192x192", "48x48", "512x512")


def dirs_datos():
    casa = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    resto = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    return [d for d in [casa] + resto if d and os.path.isabs(d)]


def dir_datos_pa():
    base = os.environ.get("XDG_DATA_HOME") or ""
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/share")
    return os.path.join(base, "pocketalfred")


class Catalogo:
    """Lee las apps instaladas y las creaciones, y publica apps.json (600).

    - .desktop de XDG_DATA_DIRS y ~/.local/share/applications, con las reglas
      de GLib (should_show: NoDisplay, Hidden, OnlyShowIn/NotShowIn frente a
      XDG_CURRENT_DESKTOP). Nombre, descripción y palabras clave en español si
      el .desktop las trae (Name[es]...). Icono resuelto a un fichero del tema
      hicolor o de pixmaps, si lo hay (si no, el shell pinta un monograma).
    - Creaciones de Alfred: ~/.local/share/pocketalfred/apps/<nombre>/manifiesto.json
      (formato en docs/APPS.md).
    - Uso reciente (veces y última vez, solo de lanzamientos desde pocketAlfred)
      en ~/.local/share/pocketalfred/apps-uso.json (600). Nunca sale del teléfono
      salvo lo que pida el agente con listar_apps (solo nombres e ids).

    Sin sondeo: Gio.AppInfoMonitor (inotify sobre los directorios de .desktop)
    y monitores de Gio sobre la carpeta de creaciones; los cambios se juntan
    en una relectura a los 500 ms.
    """

    def __init__(self, ruta_json, carpeta_creaciones, ruta_uso):
        self.ruta = ruta_json
        self.creaciones = carpeta_privada(carpeta_creaciones)
        self.ruta_uso = ruta_uso
        self.apps = {}           # id -> fila publicada (+ "_lanzar": info interna)
        self.uso = self._lee_uso()
        self.escrito = None
        self.programada = None
        self.monitores = {}
        self.iconos = {}
        self.vigia = None
        self.mon_apps = Gio.AppInfoMonitor.get()
        self.mon_apps.connect("changed", lambda *_: self.programa())
        self._vigila(self.creaciones)
        self.lee()

    # --- vigilancia ----------------------------------------------------------

    def _vigila(self, carpeta):
        if carpeta in self.monitores:
            return
        try:
            m = Gio.File.new_for_path(carpeta).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
        except GLib.Error:
            return
        m.connect("changed", lambda *_: self.programa())
        self.monitores[carpeta] = m

    def programa(self):
        if self.programada:
            GLib.source_remove(self.programada)
        self.programada = GLib.timeout_add(500, self._relee)

    def _relee(self):
        self.programada = None
        self.iconos = {}
        self.lee()
        return False

    # --- lectura -------------------------------------------------------------

    def lee(self):
        apps = {}
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            todas = Gio.AppInfo.get_all()
        for info in todas:
            try:
                fila = self._de_desktop(info)
            except (GLib.Error, ValueError, OSError):
                fila = None
            if fila and fila["id"] not in apps:
                apps[fila["id"]] = fila
            if len(apps) >= MAX_APPS:
                break
        for fila in self._creaciones():
            apps[fila["id"]] = fila
        # Las pantallas propias del shell que se pueden abrir como una app (desde
        # el cajón, la sugerencia del campo o abrir_app de Alfred): no lanzan nada,
        # piden la vista al shell (ventanas.json, "orden").
        for fila in VISTAS_SHELL:
            apps[fila["id"]] = dict(fila)
        self.apps = apps
        self.publica()
        if self.vigia:
            self.vigia.publica()     # los nombres de las ventanas salen del catálogo

    def _de_desktop(self, info):
        if not info.should_show():
            return None
        did = info.get_id() or ""
        aid = did[:-8] if did.endswith(".desktop") else did
        if not ID_APP.match(aid):
            return None
        kf = GLib.KeyFile()
        kf.load_from_file(info.get_filename(), GLib.KeyFileFlags.KEEP_TRANSLATIONS)
        g = "Desktop Entry"

        def local(clave):
            try:
                return kf.get_locale_string(g, clave, "es_ES")
            except GLib.Error:
                return ""
        nombre = dato(local("Name") or info.get_name(), 60)
        if not nombre:
            return None
        claves = [dato(k, 40) for k in local("Keywords").split(";") if k.strip()][:12]
        generico = dato(local("GenericName"), 60)
        if generico and generico not in claves:
            claves.append(generico)
        icono = ""
        try:
            icono = self._icono(kf.get_string(g, "Icon"))
        except GLib.Error:
            pass
        return {"id": aid, "tipo": "app", "nombre": nombre, "descripcion": dato(local("Comment"), 140),
                "claves": claves, "icono": icono, "_desktop": did}

    def _icono(self, nombre):
        nombre = (nombre or "").strip()
        if not nombre or len(nombre) > 200:
            return ""
        if nombre in self.iconos:
            return self.iconos[nombre]
        r = ""
        if nombre.startswith("/"):
            if nombre.endswith(EXT_ICONO) and os.path.isfile(nombre):
                r = nombre
        elif "/" not in nombre:
            for base in dirs_datos():
                for t in TAMANOS_ICONO:
                    for e in EXT_ICONO:
                        c = os.path.join(base, "icons", "hicolor", t, "apps", nombre + e)
                        if os.path.isfile(c):
                            r = c
                            break
                    if r:
                        break
                if not r:
                    for e in EXT_ICONO:
                        c = os.path.join(base, "pixmaps", nombre + e)
                        if os.path.isfile(c):
                            r = c
                            break
                if r:
                    break
        self.iconos[nombre] = r
        return r

    def _creaciones(self):
        try:
            nombres = sorted(os.listdir(self.creaciones))
        except OSError:
            return []
        filas = []
        for n in nombres[:100]:
            carpeta = os.path.join(self.creaciones, n)
            if not NOMBRE_CREACION.match(n) or not os.path.isdir(carpeta) or os.path.islink(carpeta):
                continue
            self._vigila(carpeta)    # para enterarse de un manifiesto nuevo o cambiado
            try:
                fila = lee_manifiesto(carpeta, n)
            except (OSError, ValueError) as e:
                anota(f"catálogo: creación {n} ignorada ({e})")
                continue
            filas.append(fila)
        return filas

    # --- uso reciente --------------------------------------------------------

    def _lee_uso(self):
        try:
            with open(self.ruta_uso, "rb") as f:
                d = json.loads(f.read(256 * 1024))
            return {k: v for k, v in d.get("apps", {}).items()
                    if isinstance(v, dict) and (ID_APP.match(k) or ID_CREACION.match(k))}
        except (OSError, ValueError, AttributeError):
            return {}

    def anota_uso(self, aid):
        u = self.uso.setdefault(aid, {"veces": 0})
        u["veces"] = int(u.get("veces", 0)) + 1
        u["ultima"] = ahora_local().isoformat()
        if len(self.uso) > MAX_APPS:   # fuera las más antiguas
            for k in sorted(self.uso, key=lambda k: self.uso[k].get("ultima", ""))[:len(self.uso) - MAX_APPS]:
                self.uso.pop(k)
        try:
            escribe_atomico(self.ruta_uso, json.dumps({"version": 1, "apps": self.uso}, ensure_ascii=False).encode())
        except OSError as e:
            anota(f"catálogo: no pude guardar el uso ({e})")
        self.publica()

    # --- publicación ---------------------------------------------------------

    def nombres(self):
        """app_id (o id del catálogo) -> {id, nombre, icono}: para poner nombre a las ventanas."""
        r = {}
        for a in self.apps.values():
            r[a["id"]] = r[a["id"].lower()] = {"id": a["id"], "nombre": a["nombre"], "icono": a["icono"]}
        return r

    def por_titulo(self, titulo):
        t = dato(titulo, 60)
        for a in self.apps.values():
            if a["tipo"] == "creacion" and a["nombre"] == t:
                return {"id": a["id"], "nombre": a["nombre"], "icono": a["icono"]}
        return None

    def publica(self):
        filas = []
        for a in self.apps.values():
            f = {k: v for k, v in a.items() if not k.startswith("_")}
            u = self.uso.get(a["id"], {})
            f["veces"] = int(u.get("veces", 0))
            f["ultima"] = u.get("ultima")
            filas.append(f)
        filas.sort(key=lambda f: f["nombre"].lower())
        d = {"version": 1, "apps": filas}
        cuerpo = json.dumps(d, ensure_ascii=False, sort_keys=True)
        if cuerpo == self.escrito:
            return
        self.escrito = cuerpo
        try:
            escribe_atomico(self.ruta, (json.dumps(d, ensure_ascii=False, indent=1) + "\n").encode())
        except OSError as e:
            anota(f"catálogo: no pude escribir apps.json ({e})")
            return
        n = sum(1 for f in filas if f["tipo"] == "creacion")
        anota(f"catálogo: {len(filas) - n} apps y {n} creaciones")

    # --- lanzar --------------------------------------------------------------

    def lanza(self, aid):
        """Abre una app del catálogo por su id. Nunca un comando que venga de fuera."""
        a = self.apps.get(aid)
        if not a:
            anota("lanzar: id que no está en el catálogo; no se hace nada")
            return False
        if a["tipo"] == "sistema":
            if not self.vigia:
                return False
            self.vigia.vuelve_al_shell()
            self.vigia.pide_vista(a["_vista"])
            anota(f"lanzar: vista {a['_vista']} del shell")
            return True
        nulo = os.open(os.devnull, os.O_RDWR | os.O_CLOEXEC)
        try:
            if a["tipo"] == "app":
                with warnings.catch_warnings():
                    warnings.simplefilter("ignore")
                    info = Gio.DesktopAppInfo.new(a["_desktop"])
                    if info is None:
                        anota("lanzar: el .desktop ya no existe")
                        return False
                    ctx = Gio.AppLaunchContext()
                    # Sin SEARCH_PATH_FROM_ENVP ni LEAVE_DESCRIPTORS_OPEN: GLib
                    # cierra todo descriptor salvo 0-2, que van a /dev/null (ni
                    # la salida de la app ni sus datos acaban en el registro).
                    info.launch_uris_as_manager_with_fds(
                        [], ctx, GLib.SpawnFlags.SEARCH_PATH, None, None, None, None, nulo, nulo, nulo)
            else:
                argv, carpeta = a["_lanzar"]
                # Sin shell; argv validado al leer el manifiesto; mismos
                # descriptores que arriba (0-2 a /dev/null, el resto cerrados).
                GLib.spawn_async_with_fds(carpeta, argv, None, GLib.SpawnFlags.SEARCH_PATH,
                                          None, None, nulo, nulo, nulo)
        except GLib.Error as e:
            anota(f"lanzar: falló ({e.domain}:{e.code})")
            return False
        finally:
            os.close(nulo)
        anota(f"lanzar: {a['tipo']} abierta")
        self.anota_uso(aid)
        return True


VISTAS_SHELL = (
    {"id": "pocketalfred.ajustes", "tipo": "sistema", "nombre": "Ajustes",
     "descripcion": "De pocketAlfred: bloqueo, cerebro, pantalla y datos",
     "claves": ["ajustes", "configuración", "preferencias", "bloqueo", "pin", "brillo", "teclado"],
     "icono": "", "creadoPor": "", "vista": "ajustes", "_vista": "ajustes"},
)


def lee_manifiesto(carpeta, nombre):
    """Valida una creación (docs/APPS.md). Devuelve la fila del catálogo o ValueError."""
    ruta = os.path.join(carpeta, "manifiesto.json")
    st_c, st = os.lstat(carpeta), os.lstat(ruta)
    if not stat.S_ISREG(st.st_mode):
        raise ValueError("manifiesto.json no es un fichero normal")
    for s in (st_c, st):
        if s.st_uid != os.getuid() or s.st_mode & 0o022:
            raise ValueError("carpeta o manifiesto de otro usuario o escribible por otros")
    if st.st_size > MAX_MANIFIESTO:
        raise ValueError("manifiesto demasiado grande")
    with open(ruta, "rb") as f:
        m = json.loads(f.read(MAX_MANIFIESTO))
    if not isinstance(m, dict) or m.get("version") != 1:
        raise ValueError("falta version 1")
    if m.get("tipo", "app") != "app":
        raise ValueError("no es una app (los widgets no van al cajón)")
    titulo = dato(m.get("nombre"), 60)
    if not titulo:
        raise ValueError("falta nombre")
    comando = m.get("comando")
    if comando is None and isinstance(m.get("entrada"), str) and m["entrada"].endswith(".qml"):
        comando = ["qml", m["entrada"]]          # formato provisional anterior
    if not isinstance(comando, list) or not 1 <= len(comando) <= 16 \
            or not all(isinstance(c, str) and 0 < len(c) <= 200 and not RARO.search(c) for c in comando):
        raise ValueError("comando: lista de 1 a 16 textos")
    real = os.path.realpath(carpeta)

    def dentro(rel):
        if not RELATIVA.match(rel) or ".." in rel.split("/"):
            return None
        p = os.path.realpath(os.path.join(carpeta, rel))
        return p if p.startswith(real + "/") and os.path.isfile(p) else None
    prog = comando[0]
    if prog in INTERPRETES:
        exe = next((c for c in INTERPRETES[prog]
                    if (os.path.isabs(c) and os.access(c, os.X_OK)) or GLib.find_program_in_path(c)), None)
        if not exe:
            raise ValueError(f"no está {prog}")
        argv = [exe] + comando[1:]
    else:
        exe = dentro(prog)
        if not exe or not os.access(exe, os.X_OK):
            raise ValueError("comando[0]: un intérprete admitido o ./ejecutable de su carpeta")
        argv = [exe] + comando[1:]
    icono = ""
    if isinstance(m.get("icono"), str):
        p = dentro(m["icono"] if m["icono"].startswith("./") else "./" + m["icono"])
        icono = p if p and p.endswith(EXT_ICONO) else ""
    return {"id": "creacion:" + nombre, "tipo": "creacion", "nombre": titulo,
            "descripcion": dato(m.get("descripcion"), 140), "claves": [], "icono": icono,
            "creadoPor": dato(m.get("creadoPor"), 40) or "Alfred", "creada": dato(m.get("creada"), 40),
            "_lanzar": (argv, carpeta)}


# ---------------------------------------------------------------------------
# Órdenes (del puente y del servidor MCP): buzón ordenes/
# ---------------------------------------------------------------------------

ORDENES = ("lanzar_app", "activar_ventana", "cerrar_ventana", "volver_a_alfred", "bloquear",
           "ajuste", "confirmar_bloqueo", "brillo")
ID_PETICION = re.compile(r"^[A-Za-z0-9_-]{1,40}$")


class Ordenes:
    """Buzón $XDG_RUNTIME_DIR/pocketalfred/ordenes/ (700): un JSON por orden.

    {"accion": "lanzar_app", "app": "<id del catálogo>"}
    {"accion": "activar_ventana" | "cerrar_ventana", "ventana": "v3"}
    {"accion": "volver_a_alfred"}
    {"accion": "bloquear"}            (bloquea la pantalla, si el bloqueo está activado)
    {"accion": "ajuste", "clave", "valor", "peticion"}   (Ajustes: cambia sesion.conf)
    {"accion": "confirmar_bloqueo", "activar": bool, "peticion"}   (pide la clave y
                                      después activa o quita el bloqueo)
    {"accion": "brillo", "porcentaje"}   (brillo en vivo, sin guardarlo)

    Con la pantalla bloqueada solo se atiende "bloquear": ni se abren apps ni
    se traen ventanas al frente. Lo escriben el puente (acciones del shell) y el servidor MCP (abrir_app).
    Se valida otra vez aquí: solo ids del catálogo o de ventanas vivas; nada
    se interpreta como comando ni pasa por un shell.
    """

    def __init__(self, carpeta, catalogo, vigia):
        self.carpeta = carpeta_privada(carpeta)
        self.catalogo = catalogo
        self.vigia = vigia
        self.mon = Gio.File.new_for_path(self.carpeta).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.mon.connect("changed", self._cambio)
        for n in sorted(os.listdir(self.carpeta)):
            self._lee(os.path.join(self.carpeta, n))

    def _cambio(self, mon, f, otro, evento):
        if evento in (Gio.FileMonitorEvent.CHANGES_DONE_HINT, Gio.FileMonitorEvent.MOVED_IN):
            self._lee(f.get_path())
        elif evento == Gio.FileMonitorEvent.RENAMED and otro is not None:
            self._lee(otro.get_path())

    def _lee(self, ruta):
        if not ruta or not ruta.endswith(".json") or os.path.basename(ruta).startswith("."):
            return
        try:
            with open(ruta, "rb") as fh:
                datos = fh.read(4096)
            os.unlink(ruta)
            o = json.loads(datos)
        except (OSError, ValueError):
            return
        if isinstance(o, dict):
            anota(f"orden {str(o.get('accion'))[:20]}: {self.atiende(o)}")

    def atiende(self, o):
        accion = o.get("accion")
        if accion not in ORDENES:
            return "desconocida"
        if accion == "bloquear":
            if bloqueo is None or not bloqueo.activado:
                return "el bloqueo está desactivado"
            bloqueo.bloquea("orden")
            return "hecha"
        if bloqueo is not None and bloqueo.bloqueada:
            return "pantalla bloqueada: no se atiende"
        peticion = o.get("peticion") if isinstance(o.get("peticion"), str) and ID_PETICION.match(o["peticion"]) else ""
        if accion == "ajuste":
            if ajustes is None:
                return "sin ajustes"
            clave, valor = o.get("clave"), o.get("valor")
            if not isinstance(clave, str) or not (valor is None or isinstance(valor, (bool, int, float))
                                                  or (isinstance(valor, str) and len(valor) <= 32)):
                return "ajuste no válido"
            return ajustes.ajusta(clave, valor, peticion)
        if accion == "confirmar_bloqueo":
            if ajustes is None or not isinstance(o.get("activar"), bool):
                return "no válida"
            return ajustes.confirma_bloqueo(o["activar"], peticion)
        if accion == "brillo":
            p = o.get("porcentaje")
            if brillo is None or not brillo.disponible or isinstance(p, bool) or not isinstance(p, (int, float)):
                return "sin brillo"
            return "hecho" if brillo.pon(p) else "no válido"
        if accion == "volver_a_alfred":
            return "hecha" if self.vigia.vuelve_al_shell() else "sin shell"
        if accion == "lanzar_app":
            aid = o.get("app")
            if not isinstance(aid, str) or not (ID_APP.match(aid) or ID_CREACION.match(aid)):
                return "id no válido"
            if not self.catalogo or aid not in self.catalogo.apps:
                return "no está en el catálogo"
            # Si ya hay una ventana de esa app, se trae en vez de abrir otra.
            if self.catalogo.apps[aid]["tipo"] == "sistema":
                return "vista pedida al shell" if self.catalogo.lanza(aid) else "sin shell"
            if aid.startswith("creacion:"):
                h = self.vigia.de_titulo(self.catalogo.apps[aid]["nombre"])
            else:
                h = self.vigia.de_app(aid)
            if h:
                self.vigia.activa(h)
                self.catalogo.anota_uso(aid)
                return "ya abierta: traída al frente"
            return "lanzada" if self.catalogo.lanza(aid) else "falló"
        vid = o.get("ventana")
        if not isinstance(vid, str) or not ID_VENTANA.match(vid):
            return "ventana no válida"
        if accion == "activar_ventana":
            return "hecha" if self.vigia.activa_id(vid) else "no existe"
        return "pedida" if self.vigia.cierra_id(vid) else "no existe"


# ---------------------------------------------------------------------------
# Estado del sistema (D-Bus de sistema) -> sistema.json
# ---------------------------------------------------------------------------

PROPS = "org.freedesktop.DBus.Properties"


class Estado:
    def __init__(self, ruta):
        self.ruta = ruta
        self.d = {
            "version": 1,
            "bateria": None,
            "red": None,
            "bluetooth": None,
            "zona": None,
            "desfase": None,
            "pantalla": "encendida",
            "escudo": "subido",
            "shell": False,
            "avisos": 0,
            "bloqueo": "desactivado",
        }
        self.escrito = None
        self.pendiente = False

    def cambia(self, **kw):
        for k, v in kw.items():
            self.d[k] = v
        if self.ruta and not self.pendiente:
            # Varias señales seguidas se juntan en una sola escritura.
            self.pendiente = True
            GLib.idle_add(self._publica)

    def _publica(self):
        self.pendiente = False
        if bloqueo is not None and bloqueo.bloqueada:
            bloqueo.publica()          # batería al día en la pantalla de bloqueo
        cuerpo = json.dumps(self.d, ensure_ascii=False, sort_keys=True)
        if cuerpo == self.escrito:
            return False
        self.escrito = cuerpo
        d = dict(self.d)
        d["actualizado"] = ahora_local().isoformat()
        try:
            escribe_atomico(self.ruta, (json.dumps(d, ensure_ascii=False, indent=1) + "\n").encode())
        except OSError as e:
            anota(f"estado: no pude escribir sistema.json ({e})")
        return False


def lee_props(bus, servicio, ruta, iface, claves=None):
    """Lee propiedades (todas, o solo 'claves' con Get, para no tocar las demás)."""
    o = bus.get_object(servicio, ruta, introspect=False)
    p = dbus.Interface(o, PROPS)
    if claves is None:
        return dict(p.GetAll(iface))
    r = {}
    for c in claves:
        try:
            r[c] = p.Get(iface, c)
        except dbus.DBusException:
            pass
    return r


class Bateria:
    S = "org.freedesktop.UPower"
    R = "/org/freedesktop/UPower/devices/DisplayDevice"
    I = "org.freedesktop.UPower.Device"
    ESTADOS = {1: "cargando", 2: "descargando", 3: "vacia", 4: "llena", 5: "pendiente", 6: "pendiente"}
    CLAVES = ("IsPresent", "Percentage", "State", "TimeToEmpty", "TimeToFull")

    def __init__(self, bus):
        self.bus = bus
        self.p = {}
        bus.add_signal_receiver(self._cambio, "PropertiesChanged", PROPS, self.S, self.R)
        bus.watch_name_owner(self.S, lambda dueno: self.lee() if dueno else estado.cambia(bateria=None))

    def lee(self):
        try:
            self.p = lee_props(self.bus, self.S, self.R, self.I, self.CLAVES)
        except dbus.DBusException:
            self.p = {}
        self.publica()

    def _cambio(self, iface, cambios, invalidadas):
        if iface != self.I:
            return
        for k in self.CLAVES:
            if k in cambios:
                self.p[k] = cambios[k]
        self.publica()

    def publica(self):
        p = self.p
        if not p or not p.get("IsPresent", False):
            estado.cambia(bateria={"presente": False} if p else None)
            return
        e = self.ESTADOS.get(int(p.get("State", 0)), "desconocido")
        clave = {"cargando": "TimeToFull", "descargando": "TimeToEmpty"}.get(e)
        seg = int(p.get(clave, 0) or 0) if clave else 0
        estado.cambia(bateria={
            "presente": True,
            "porcentaje": int(round(float(p.get("Percentage", 0)))),
            "estado": e,
            "cargando": e in ("cargando", "llena", "pendiente"),
            "minutos": seg // 60 if seg > 0 else None,
        })


class Red:
    S = "org.freedesktop.NetworkManager"
    R = "/org/freedesktop/NetworkManager"
    I = "org.freedesktop.NetworkManager"
    TIPOS = {"802-11-wireless": "wifi", "gsm": "movil", "cdma": "movil", "802-3-ethernet": "cable",
             "vpn": "vpn", "wireguard": "vpn", "bluetooth": "bluetooth", "": "ninguna"}
    INTERNET = {4: "total", 3: "limitada", 2: "portal", 1: "ninguna"}

    def __init__(self, bus):
        self.bus = bus
        self.p = {}
        self.intensidad = None
        self.ap = None           # ruta del punto de acceso activo (solo se lee Strength)
        self.disp = None
        self.receptores = []
        bus.add_signal_receiver(self._cambio, "PropertiesChanged", PROPS, self.S, self.R)
        bus.watch_name_owner(self.S, lambda dueno: self.lee() if dueno else estado.cambia(red=None))

    def lee(self):
        try:
            self.p = lee_props(self.bus, self.S, self.R, self.I,
                               ("State", "Connectivity", "PrimaryConnection", "PrimaryConnectionType",
                                "WirelessEnabled"))
        except dbus.DBusException:
            self.p = {}
        self.sigue_primaria()
        self.publica()

    def _cambio(self, iface, cambios, invalidadas):
        if iface != self.I:
            return
        otra = "PrimaryConnection" in cambios and cambios["PrimaryConnection"] != self.p.get("PrimaryConnection")
        for k in ("State", "Connectivity", "PrimaryConnection", "PrimaryConnectionType", "WirelessEnabled"):
            if k in cambios:
                self.p[k] = cambios[k]
        if otra:
            self.sigue_primaria()
        self.publica()

    def suelta(self):
        for r in self.receptores:
            r.remove()
        self.receptores = []
        self.ap = self.disp = None
        self.intensidad = None

    def sigue_primaria(self):
        """Si la conexión principal es Wi-Fi, sigue la intensidad de su punto de acceso."""
        self.suelta()
        prim = str(self.p.get("PrimaryConnection", "/"))
        if prim == "/" or self.p.get("PrimaryConnectionType") != "802-11-wireless":
            return
        try:
            act = lee_props(self.bus, self.S, prim, "org.freedesktop.NetworkManager.Connection.Active",
                            ("Devices",))
            disps = list(act.get("Devices", []))
        except dbus.DBusException:
            return
        if not disps:
            return
        self.disp = str(disps[0])
        self.receptores.append(self.bus.add_signal_receiver(
            self._cambio_disp, "PropertiesChanged", PROPS, self.S, self.disp))
        self.lee_ap()

    def lee_ap(self):
        try:
            d = lee_props(self.bus, self.S, self.disp, "org.freedesktop.NetworkManager.Device.Wireless",
                          ("ActiveAccessPoint",))
        except dbus.DBusException:
            return
        ap = str(d.get("ActiveAccessPoint", "/"))
        if ap == self.ap:
            return
        if len(self.receptores) > 1:
            self.receptores.pop().remove()
        self.ap = ap if ap != "/" else None
        self.intensidad = None
        if self.ap:
            self.receptores.append(self.bus.add_signal_receiver(
                self._cambio_ap, "PropertiesChanged", PROPS, self.S, self.ap))
            try:
                fuerza = lee_props(self.bus, self.S, self.ap, "org.freedesktop.NetworkManager.AccessPoint",
                                   ("Strength",)).get("Strength")
            except dbus.DBusException:
                fuerza = None
            self.pon_fuerza(fuerza)

    def _cambio_disp(self, iface, cambios, invalidadas):
        if iface == "org.freedesktop.NetworkManager.Device.Wireless" and "ActiveAccessPoint" in cambios:
            self.lee_ap()
            self.publica()

    def _cambio_ap(self, iface, cambios, invalidadas):
        # Solo se mira Strength; el resto de la señal (nombre de la red...) se descarta.
        if iface == "org.freedesktop.NetworkManager.AccessPoint" and "Strength" in cambios:
            if self.pon_fuerza(cambios["Strength"]):
                self.publica()

    def pon_fuerza(self, fuerza):
        """Intensidad en rayas 0-4: solo cambia el fichero cuando cambia la raya."""
        rayas = None if fuerza is None else min(4, int(fuerza) // 20)
        if rayas == self.intensidad:
            return False
        self.intensidad = rayas
        return True

    def publica(self):
        p = self.p
        if not p:
            estado.cambia(red=None)
            return
        st = int(p.get("State", 0))
        estado.cambia(red={
            "tipo": self.TIPOS.get(str(p.get("PrimaryConnectionType", "")), "otra"),
            "conectada": st >= 60,
            "internet": self.INTERNET.get(int(p.get("Connectivity", 0)), "desconocida"),
            "intensidad": self.intensidad,
            "wifiEncendida": bool(p.get("WirelessEnabled", False)),
        })


class Bluetooth:
    S = "org.bluez"

    def __init__(self, bus):
        self.bus = bus
        self.adaptadores = {}    # ruta -> encendido
        self.conectados = set()  # rutas de dispositivos conectados (solo en memoria)
        bus.add_signal_receiver(self._cambio, "PropertiesChanged", PROPS, self.S, path_keyword="ruta")
        bus.add_signal_receiver(self._nuevas, "InterfacesAdded", "org.freedesktop.DBus.ObjectManager", self.S)
        bus.add_signal_receiver(self._quitadas, "InterfacesRemoved", "org.freedesktop.DBus.ObjectManager", self.S)
        bus.watch_name_owner(self.S, lambda dueno: self.lee() if dueno else self.vacia())

    def vacia(self):
        self.adaptadores, self.conectados = {}, set()
        self.publica()

    def lee(self):
        self.adaptadores, self.conectados = {}, set()
        try:
            om = dbus.Interface(self.bus.get_object(self.S, "/", introspect=False),
                                "org.freedesktop.DBus.ObjectManager")
            objetos = om.GetManagedObjects()
        except dbus.DBusException:
            objetos = {}
        for ruta, ifaces in objetos.items():
            self._nuevas(ruta, ifaces)
        self.publica()

    def _nuevas(self, ruta, ifaces):
        ruta = str(ruta)
        if "org.bluez.Adapter1" in ifaces:
            self.adaptadores[ruta] = bool(ifaces["org.bluez.Adapter1"].get("Powered", False))
        if "org.bluez.Device1" in ifaces and ifaces["org.bluez.Device1"].get("Connected", False):
            self.conectados.add(ruta)
        self.publica()

    def _quitadas(self, ruta, ifaces):
        ruta = str(ruta)
        if "org.bluez.Adapter1" in ifaces:
            self.adaptadores.pop(ruta, None)
        if "org.bluez.Device1" in ifaces:
            self.conectados.discard(ruta)
        self.publica()

    def _cambio(self, iface, cambios, invalidadas, ruta=None):
        ruta = str(ruta)
        if iface == "org.bluez.Adapter1" and "Powered" in cambios:
            self.adaptadores[ruta] = bool(cambios["Powered"])
        elif iface == "org.bluez.Device1" and "Connected" in cambios:
            (self.conectados.add if cambios["Connected"] else self.conectados.discard)(ruta)
        else:
            return
        self.publica()

    def publica(self):
        estado.cambia(bluetooth={
            "presente": bool(self.adaptadores),
            "encendido": any(self.adaptadores.values()),
            "conectados": len(self.conectados),
        })


class Zona:
    S = "org.freedesktop.timedate1"
    R = "/org/freedesktop/timedate1"

    def __init__(self, bus):
        self.bus = bus
        bus.add_signal_receiver(self._cambio, "PropertiesChanged", PROPS, self.S, self.R)

    def lee(self):
        zona = None
        try:   # timedated se activa por D-Bus al leerlo y se cierra solo
            zona = str(lee_props(self.bus, self.S, self.R, self.S, ("Timezone",)).get("Timezone", "")) or None
        except dbus.DBusException:
            pass
        if not zona:
            try:
                zona = os.path.realpath("/etc/localtime").split("/zoneinfo/", 1)[1]
            except (IndexError, OSError):
                zona = None
        self.publica(zona)

    def _cambio(self, iface, cambios, invalidadas):
        if "Timezone" in cambios:
            self.publica(str(cambios["Timezone"]))

    def publica(self, zona):
        desfase = None
        try:
            from zoneinfo import ZoneInfo
            desfase = dt.datetime.now(ZoneInfo(zona)).strftime("%z") if zona else None
        except Exception:
            desfase = dt.datetime.now().astimezone().strftime("%z")
        if desfase:
            desfase = desfase[:3] + ":" + desfase[3:]
        estado.cambia(zona=zona, desfase=desfase)


# ---------------------------------------------------------------------------
# Notificaciones -> tarjetas "aviso"
# ---------------------------------------------------------------------------

NOTI = "org.freedesktop.Notifications"
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f  ]")
ETIQUETA = re.compile(r"<[^>]{0,200}>")
URGENCIAS = {0: "baja", 1: "normal", 2: "critica"}
# Caducidad cuando la app no dice nada (expire_timeout -1), en minutos.
CADUCA_POR_URGENCIA = {"baja": 60, "normal": 6 * 60, "critica": 24 * 60}
CADUCA_MAX = 7 * 24 * 60      # expire_timeout 0 ("no caduca"): una semana, como crear_tarjeta
MAX_AVISOS = 30
CERRADA_CADUCADA, CERRADA_DESCARTADA, CERRADA_POR_APP = 1, 2, 3


def limpio(t, maximo):
    t = ETIQUETA.sub("", CONTROL.sub(" ", str(t))).replace("&amp;", "&").replace("&lt;", "<") \
        .replace("&gt;", ">").replace("&quot;", '"').replace("&apos;", "'").strip()
    return t[:maximo]


def decide_respuesta(r, acciones):
    """Qué hacer con una respuesta del shell a un aviso. Devuelve "cerrar", "accion",
    "sin_confirmar" o "ignorar".

    Reglas (un aviso puede traer acciones con efecto real: el de «modo USB» de
    postmarketOS cambia la red USB con «Tethering», «Charging» o «MTP»):
    - "cerrar" (deslizar, el botón Cerrar, descartar) SOLO cierra la notificación: nunca
      invoca una acción, ni la de por defecto, aunque la app tenga una llamada "cerrar".
    - Una acción se invoca solo si es una de las que ofreció la app y el shell la manda con
      "confirmada": true (la persona ha confirmado en la tarjeta). Sin eso, no se hace nada.
    """
    if not isinstance(r, dict):
        return "ignorar"
    accion = str(r.get("accion", ""))[:64]
    if accion == "cerrar":
        return "cerrar"
    if accion not in acciones:
        return "ignorar"
    if r.get("confirmada") is not True:
        return "sin_confirmar"
    return "accion"


class Avisos(dbus.service.Object):
    def __init__(self, bus, carpeta, buzon):
        self.carpeta = carpeta_privada(carpeta)
        self.buzon = carpeta_privada(buzon)
        self.n = 0
        self.vivos = {}          # id -> {"fichero", "acciones", "tiempo", "resident"}
        self.limpia_restos()
        self.nombre = dbus.service.BusName(NOTI, bus, do_not_queue=True)
        super().__init__(self.nombre, "/org/freedesktop/Notifications")
        # Respuestas del shell y tarjetas borradas por otros: inotify vía Gio.
        self.mon_buzon = Gio.File.new_for_path(self.buzon).monitor_directory(Gio.FileMonitorFlags.NONE, None)
        self.mon_buzon.connect("changed", self._buzon)
        self.mon_tarjetas = Gio.File.new_for_path(self.carpeta).monitor_directory(
            Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.mon_tarjetas.connect("changed", self._tarjetas)
        for n in os.listdir(self.buzon):
            self._lee_respuesta(os.path.join(self.buzon, n))

    def limpia_restos(self):
        """Avisos de una sesión anterior: su notificación ya no existe."""
        for n in os.listdir(self.carpeta):
            if "-aviso-" in n and n.endswith(".json"):
                try:
                    os.unlink(os.path.join(self.carpeta, n))
                except OSError:
                    pass

    # --- interfaz org.freedesktop.Notifications 1.2 ---

    @dbus.service.method(NOTI, in_signature="", out_signature="as")
    def GetCapabilities(self):
        return ["body", "actions", "persistence"]

    @dbus.service.method(NOTI, in_signature="", out_signature="ssss")
    def GetServerInformation(self):
        return ("pocketAlfred", "pocketAlfred", VERSION, "1.2")

    @dbus.service.method(NOTI, in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app, reemplaza, icono, resumen, cuerpo, acciones, pistas, caduca_ms):
        reemplaza = int(reemplaza)
        if reemplaza and reemplaza in self.vivos:
            nid = reemplaza
        else:
            self.n += 1
            nid = self.n
        urg = URGENCIAS.get(int(pistas.get("urgency", 1)) if "urgency" in pistas else 1, "normal")
        app = limpio(app or pistas.get("desktop-entry", "") or "", 60)
        resumen = limpio(resumen, 120)
        cuerpo = limpio(cuerpo, 500)
        pares = []
        lista = [str(a) for a in acciones]
        for i in range(0, len(lista) - 1, 2):
            clave, texto = limpio(lista[i], 64), limpio(lista[i + 1], 40)
            if clave and (texto or clave == "default"):
                pares.append({"clave": clave, "texto": texto})
        caduca_ms = int(caduca_ms)
        if caduca_ms > 0:
            minutos = max(5000, caduca_ms) / 60000
        elif caduca_ms == 0:
            minutos = CADUCA_MAX
        else:
            minutos = CADUCA_POR_URGENCIA[urg]
        if bool(pistas.get("transient", False)):
            minutos = min(minutos, 5)
        self.escribe(nid, app, resumen, cuerpo, urg, pares, minutos, bool(pistas.get("resident", False)))
        if opciones.registrar_contenido:
            anota(f"aviso {nid} de {app!r}: {resumen!r} ({urg}, {len(pares)} acciones, {minutos:g} min)")
        else:
            anota(f"aviso {nid}: urgencia {urg}, {len(pares)} acciones, caduca en {minutos:g} min")
        return dbus.UInt32(nid)

    @dbus.service.method(NOTI, in_signature="u", out_signature="")
    def CloseNotification(self, nid):
        self.cierra(int(nid), CERRADA_POR_APP)

    @dbus.service.signal(NOTI, signature="uu")
    def NotificationClosed(self, nid, motivo):
        pass

    @dbus.service.signal(NOTI, signature="us")
    def ActionInvoked(self, nid, clave):
        pass

    # --- tarjetas ---

    def escribe(self, nid, app, resumen, cuerpo, urg, acciones, minutos, residente):
        previo = self.vivos.get(nid)
        if previo:
            fichero = previo["fichero"]
            if previo["tiempo"]:
                GLib.source_remove(previo["tiempo"])
        else:
            fichero = "%s-aviso-%d-%s.json" % (dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ"),
                                               nid, secrets.token_hex(3))
        ahora = ahora_local()
        campos = {"id": nid, "app": app, "cuerpo": cuerpo, "urgencia": urg,
                  "acciones": [a for a in acciones if a["clave"] != "default"][:3],
                  "tocar": any(a["clave"] == "default" for a in acciones)}
        tarjeta = {
            "version": 1,
            "tipo": "aviso",
            "titulo": resumen or app or "Aviso",
            "creada": ahora.isoformat(),
            "caduca": (ahora + dt.timedelta(minutes=minutos)).isoformat(timespec="seconds"),
            "fijada": False,
            "campos": {k: v for k, v in campos.items() if v not in ("", None, [])},
        }
        self.vivos[nid] = {"fichero": fichero, "acciones": {a["clave"] for a in acciones},
                           "residente": residente, "tiempo": None}
        try:
            escribe_atomico(os.path.join(self.carpeta, fichero),
                            json.dumps(tarjeta, ensure_ascii=False, indent=1).encode())
        except OSError as e:
            anota(f"aviso {nid}: no pude escribir la tarjeta ({e})")
        self.vivos[nid]["tiempo"] = GLib.timeout_add(int(minutos * 60000), self._caduca, nid)
        self.recorta()
        estado.cambia(avisos=len(self.vivos))

    def recorta(self):
        while len(self.vivos) > MAX_AVISOS:
            self.cierra(min(self.vivos), CERRADA_CADUCADA)

    def _caduca(self, nid):
        if nid in self.vivos:
            self.vivos[nid]["tiempo"] = None
            anota(f"aviso {nid}: caducado")
            self.cierra(nid, CERRADA_CADUCADA)
        return False

    def cierra(self, nid, motivo, borrar=True):
        v = self.vivos.pop(nid, None)
        if not v:
            return
        if v["tiempo"]:
            GLib.source_remove(v["tiempo"])
        if borrar:
            try:
                os.unlink(os.path.join(self.carpeta, v["fichero"]))
            except FileNotFoundError:
                pass
        self.NotificationClosed(dbus.UInt32(nid), dbus.UInt32(motivo))
        anota(f"aviso {nid}: cerrado ({ {1: 'caducado', 2: 'descartado', 3: 'por la app'}[motivo] })")
        estado.cambia(avisos=len(self.vivos))

    def cierra_todos(self):
        for nid in list(self.vivos):
            self.cierra(nid, CERRADA_CADUCADA)

    def _tarjetas(self, mon, f, otro, evento):
        # Alguien (el núcleo, la persona) borró la tarjeta: la notificación se descarta.
        if evento not in (Gio.FileMonitorEvent.DELETED, Gio.FileMonitorEvent.MOVED_OUT,
                          Gio.FileMonitorEvent.RENAMED):
            return
        nombre = f.get_basename()
        for nid, v in list(self.vivos.items()):
            if v["fichero"] == nombre:
                self.cierra(nid, CERRADA_DESCARTADA, borrar=evento != Gio.FileMonitorEvent.DELETED)

    def _buzon(self, mon, f, otro, evento):
        if evento in (Gio.FileMonitorEvent.CHANGES_DONE_HINT, Gio.FileMonitorEvent.MOVED_IN):
            self._lee_respuesta(f.get_path())
        elif evento == Gio.FileMonitorEvent.RENAMED and otro is not None:
            self._lee_respuesta(otro.get_path())

    def _lee_respuesta(self, ruta):
        """Respuesta del shell: {"id": 3, "accion": "cerrar"} o
        {"id": 3, "accion": <clave>, "confirmada": true} (ver decide_respuesta)."""
        if not ruta or not ruta.endswith(".json") or os.path.basename(ruta).startswith("."):
            return
        try:
            with open(ruta, "rb") as fh:
                datos = fh.read(4096)
            os.unlink(ruta)
            r = json.loads(datos)
            nid, accion = int(r["id"]), str(r["accion"])[:64]
        except (OSError, ValueError, KeyError, TypeError):
            return
        v = self.vivos.get(nid)
        if not v:
            return
        que = decide_respuesta(r, v["acciones"])
        if que == "cerrar":
            anota(f"aviso {nid}: cerrado desde el shell (sin invocar ninguna acción)")
            self.cierra(nid, CERRADA_DESCARTADA)
        elif que == "accion":
            anota(f"aviso {nid}: acción confirmada en el shell")
            self.ActionInvoked(dbus.UInt32(nid), accion)
            if not v["residente"]:
                self.cierra(nid, CERRADA_DESCARTADA)
        elif que == "sin_confirmar":
            anota(f"aviso {nid}: acción sin confirmar; no se invoca")


# ---------------------------------------------------------------------------
# Preferencias de la sesión: ~/.config/pocketalfred/sesion.conf
# ---------------------------------------------------------------------------

# Lectura, validación y escritura en sesionconf.py (sin D-Bus: lo prueba
# sesion/probar_sesionconf.py). El ayudante es quien escribe sesion.conf: las
# pantallas de Ajustes le dejan órdenes "ajuste" (docs/AJUSTES.md).
PREFERENCIAS = sesionconf.PREFERENCIAS


def ruta_preferencias():
    return sesionconf.ruta_conf()


def lee_preferencias(ruta):
    """{clave: valor} con los valores por defecto donde falte algo o no valga."""
    return sesionconf.lee(ruta, anota)


# ---------------------------------------------------------------------------
# Capa de sistema (shell/capa.qml): bloqueo y diálogo de contraseña
# ---------------------------------------------------------------------------

def busca_capa():
    aqui = os.path.dirname(os.path.realpath(__file__))
    for c in (os.environ.get("POCKETALFRED_CAPA", ""),
              os.path.join(os.path.dirname(os.environ.get("POCKETALFRED_SHELL", "")), "capa.qml")
              if os.environ.get("POCKETALFRED_SHELL") else "",
              os.path.join(aqui, "..", "shell", "capa.qml"),
              os.path.expanduser("~/pocketalfred-proto/capa.qml")):
        if c and os.path.isfile(c):
            return os.path.realpath(c)
    return None


def busca_qml():
    for c in ("/usr/lib/qt6/bin/qmlscene", "qml6", "qml"):
        r = c if os.path.isabs(c) else None
        if r is None:
            for d in os.environ.get("PATH", "/usr/bin:/bin").split(":"):
                if os.access(os.path.join(d, c), os.X_OK):
                    r = os.path.join(d, c)
                    break
        if r and os.access(r, os.X_OK):
            return r
    return None


def capa_disponible():
    """Lo que hace falta para pintar la capa: capa.qml, el runtime de QML y layer-shell-qt."""
    falta = []
    if not busca_capa():
        falta.append("capa.qml")
    if not busca_qml():
        falta.append("qmlscene")
    if not any(os.path.isfile(os.path.join(d, "qt6", "plugins", "wayland-shell-integration", "liblayer-shell.so"))
               for d in ("/usr/lib", "/usr/lib64", "/usr/local/lib")):
        falta.append("layer-shell-qt")
    return falta


def _muere_con_el_padre():
    # Si el ayudante muere, la capa también (PR_SET_PDEATHSIG): phoc sube el escudo
    # por la conexión phosh_private perdida y el ayudante nuevo pinta otra.
    try:
        import ctypes
        ctypes.CDLL(None).prctl(1, signal.SIGKILL)
    except Exception:
        pass


class Capa:
    """Un proceso de capa.qml con su tubo de mensajes (capa -> ayudante).

    El tubo es memoria del núcleo: por él llegan el PIN y las contraseñas, que
    nunca pasan por un fichero, la línea de órdenes ni el registro. La capa lo
    recibe heredado (pass_fds) y escribe en /proc/self/fd/N. En sentido
    contrario, el ayudante escribe un JSON sin secretos (estado) que la capa relee.
    """

    def __init__(self, modo, ruta_estado, al_mensaje, al_morir):
        self.modo = modo
        self.ruta_estado = ruta_estado
        self.al_mensaje = al_mensaje
        self.al_morir = al_morir
        self.p = None
        self.r = None
        self.pidfd = None
        self.fuentes = []
        self.buf = b""

    def arranca(self):
        capa, qml = busca_capa(), busca_qml()
        if not capa or not qml:
            anota(f"capa: falta {'capa.qml' if not capa else 'qmlscene'}")
            return False
        r, w = os.pipe()
        env = dict(os.environ)
        env.update(QT_WAYLAND_SHELL_INTEGRATION="layer-shell", QT_QPA_PLATFORM="wayland",
                   QML_XHR_ALLOW_FILE_READ="1", QML_XHR_ALLOW_FILE_WRITE="1", QT_FORCE_STDERR_LOGGING="1",
                   QT_WAYLAND_DISABLE_WINDOWDECORATION="1")
        try:
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", DeprecationWarning)   # fork con hilos de GLib
                self.p = subprocess.Popen(
                    [qml, capa, "--", f"--modo={self.modo}", f"--canal=/proc/self/fd/{w}",
                     f"--estado={self.ruta_estado}"],
                    pass_fds=(w,), stdin=subprocess.DEVNULL, env=env, cwd=os.path.dirname(capa),
                    preexec_fn=_muere_con_el_padre)
        except OSError as e:
            os.close(r)
            os.close(w)
            anota(f"capa: no pude arrancarla ({e.__class__.__name__})")
            return False
        os.close(w)
        os.set_blocking(r, False)
        self.r = r
        self.fuentes.append(GLib.io_add_watch(r, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
                                              self._legible))
        self.pidfd = os.pidfd_open(self.p.pid)
        self.fuentes.append(GLib.io_add_watch(self.pidfd, GLib.PRIORITY_DEFAULT, GLib.IO_IN, self._muerta))
        anota(f"capa {self.modo}: en marcha (pid {self.p.pid})")
        return True

    def _legible(self, fd, cond):
        try:
            while True:
                datos = os.read(fd, 4096)
                if not datos:
                    return False                              # la capa cerró: lo dirá el pidfd
                self.buf += datos
                if len(self.buf) > 8192 and b"\n" not in self.buf:
                    self.buf = b""                            # nada legítimo es tan largo
        except BlockingIOError:
            pass
        except OSError:
            return False
        while b"\n" in self.buf:
            linea, self.buf = self.buf.split(b"\n", 1)
            try:
                m = json.loads(linea)
            except ValueError:
                continue
            finally:
                linea = None
            if isinstance(m, dict):
                self.al_mensaje(m)
        return True

    def _muerta(self, fd, cond):
        codigo = self.p.wait()
        self._suelta()
        anota(f"capa {self.modo}: cerrada (código {codigo})")
        self.al_morir(self)
        return False

    def _suelta(self):
        for f in self.fuentes:
            try:
                GLib.source_remove(f)
            except Exception:
                pass
        self.fuentes = []
        for fd in (self.r, self.pidfd):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass
        self.r = self.pidfd = None
        self.buf = b""

    def para(self):
        """Cierra la capa sin avisar a al_morir (cierre pedido, no un fallo)."""
        if self.p and self.p.poll() is None:
            self.p.terminate()
            try:
                self.p.wait(2)
            except subprocess.TimeoutExpired:
                self.p.kill()
                self.p.wait()
        self._suelta()


# Espera tras el 1.º, 2.º, 3.º... intento fallido (s): los dos primeros, solo el
# retraso de PAM (unos 2 s); desde el tercero, cada vez más. Cuentan igual los
# fallos en la pantalla de bloqueo y al confirmar un cambio del bloqueo en Ajustes.
ESPERAS = (0, 0, 5, 15, 30, 60, 120, 300)


def ruta_verificador():
    return os.path.join(os.path.dirname(os.path.realpath(__file__)), "verificar.py")


def comprueba(clave, prueba, al_acabar):
    """Comprueba una clave con PAM (verificar.py, por su entrada estándar) o, en la sesión
    de prueba, contra el PIN simulado. al_acabar(código) llega por el bucle de GLib: 0
    correcta, 1 incorrecta, 2 PAM no pudo. La clave no se guarda ni se anota. Devuelve lo
    que el llamante guarda en "verificando" (no None)."""
    if prueba is not None:
        bien = secrets.compare_digest(clave.encode(), prueba.encode())
        GLib.timeout_add(700, lambda: al_acabar(0 if bien else 1) or False)
        return True
    try:
        p = subprocess.Popen([sys.executable, "-I", ruta_verificador()], stdin=subprocess.PIPE,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, close_fds=True)
        p.stdin.write(clave.encode())
        p.stdin.close()
    except OSError as e:
        anota(f"bloqueo: no pude comprobar la contraseña ({e.__class__.__name__})")
        GLib.idle_add(lambda: al_acabar(2) or False)
        return True
    fd = os.pidfd_open(p.pid)

    def hecho(fd_, cond):
        codigo = p.wait()
        os.close(fd_)
        al_acabar(codigo)
        return False
    GLib.io_add_watch(fd, GLib.PRIORITY_DEFAULT, GLib.IO_IN, hecho)
    return p


def guarda_forma(forma):
    """Tras un acierto, con pin_auto: cuántos caracteres tiene la clave y si es numérica
    (sesionconf.guarda_forma; nunca la clave ni un hash). No se anota la longitud."""
    if not preferencias.get("pin_auto") or not forma:
        return
    if forma == sesionconf.lee_forma():
        return
    try:
        sesionconf.guarda_forma(forma)
    except OSError as e:
        anota(f"bloqueo: no pude guardar la forma del PIN ({e.__class__.__name__})")


def forma_pin():
    """La forma guardada, para la pantalla de bloqueo (solo con pin_auto)."""
    return sesionconf.lee_forma() if preferencias.get("pin_auto") else None


class Bloqueo:
    """Pantalla de bloqueo: una capa overlay a pantalla completa con el teclado en
    exclusiva (phoc no tiene ext-session-lock). Ver docs/SESION.md.

    - Se bloquea al apagarse la pantalla por inactividad y con el botón.
    - Mientras la capa no está pintada (al bloquear, o si su proceso muere), el
      escudo de phoc sigue subido: pantalla negra y ninguna entrada para nadie.
      Si muere el ayudante, phoc sube el escudo él solo, y el ayudante nuevo
      arranca bloqueado (marca "bloqueada" en el directorio de ejecución).
    - La contraseña se comprueba con PAM (verificar.py, por un tubo). Tras
      cada fallo, una espera creciente (ESPERAS).
    - Se puede activar y quitar en caliente desde Ajustes (Confirmacion), si no
      falta nada (falta: piezas que no están, ver capa_disponible).
    """

    def __init__(self, run, activado, prueba=None, falta=None):
        self.activado = activado
        self.falta = list(falta or [])
        self.run = run
        self.ruta = os.path.join(run, "bloqueo.json")
        self.marca = os.path.join(run, "bloqueada")
        self.prueba = prueba             # PIN del verificador simulado (solo pruebas)
        self.bloqueada = False
        self.listo = False
        self.capa = None
        self.intentos = 0
        self.espera_hasta = 0.0
        self.verificando = None          # Popen del verificador, o True con el simulado
        self.atendida = 0
        self.n_actual = 0
        self.forma_intento = None
        self.resultado = ""
        self.encendida = True
        self.muertes = []
        self.reintento = None

    def arranca(self):
        if os.path.exists(self.marca):
            if self.activado:
                self.bloquea("seguía bloqueada (el ayudante se ha reiniciado)")
            else:
                os.unlink(self.marca)
        if self.activado:
            anota("bloqueo: activado" + (" (VERIFICADOR SIMULADO DE PRUEBA)" if self.prueba is not None else ""))

    def deja_bajar(self):
        return not self.bloqueada or self.listo

    def fallo(self):
        """Un intento fallido más (bloqueo o confirmación): devuelve la espera en s."""
        self.intentos += 1
        espera = ESPERAS[min(self.intentos - 1, len(ESPERAS) - 1)]
        self.espera_hasta = time.time() + espera
        return espera

    def bloquea(self, motivo):
        if not self.activado:
            return
        if confirmacion is not None and confirmacion.abierta():
            confirmacion.acaba("cancelado")
        if self.bloqueada:
            if self.capa is None and not self.reintento:
                self._lanza()
            return
        self.bloqueada = True
        self.listo = False
        self.resultado = ""
        try:
            with open(self.marca, "w"):
                pass
        except OSError:
            pass
        anota(f"bloqueo: bloqueada ({motivo})")
        estado.cambia(bloqueo="bloqueada")
        # Sin entrada hasta que la pantalla de bloqueo esté pintada encima de todo.
        vigia.escudo.aplica()
        self.publica()
        self._lanza()

    def _lanza(self):
        self.reintento = None
        c = Capa("bloqueo", self.ruta, self._mensaje, self._muerta)
        if c.arranca():
            self.capa = c
        else:
            self.capa = None
            anota("bloqueo: sin pantalla de bloqueo; el escudo sigue subido. Reintento en 5 s")
            self.reintento = GLib.timeout_add_seconds(5, self._reintenta)
        return False

    def _reintenta(self):
        self.reintento = None
        if self.bloqueada and self.capa is None:
            self._lanza()
        return False

    def _mensaje(self, m):
        if m.get("listo") is True:
            if not self.listo and self.bloqueada:
                self.listo = True
                anota("bloqueo: pantalla de bloqueo pintada")
                vigia.escudo.aplica()
            return
        if "clave" in m:
            self._intento(m.get("clave"), m.get("n"))

    def _intento(self, clave, n):
        if not self.bloqueada or not isinstance(clave, str) or not 0 < len(clave) <= 1024:
            return
        n = n if isinstance(n, int) and not isinstance(n, bool) else self.atendida + 1
        if self.verificando is not None:
            return
        if time.time() < self.espera_hasta:
            self.atendida = n
            self.publica()
            return
        self.n_actual = n
        self.forma_intento = sesionconf.forma_de(clave)
        self.verificando = comprueba(clave, self.prueba, self._resultado)
        clave = None
        self.publica()

    def _resultado(self, codigo):
        self.verificando = None
        self.atendida = self.n_actual
        forma, self.forma_intento = self.forma_intento, None
        if codigo == 0 and self.bloqueada:
            anota("bloqueo: contraseña correcta")
            guarda_forma(forma)
            self.desbloquea()
            return
        if codigo not in (0, 1):
            anota("bloqueo: PAM no pudo comprobarla (cuenta como intento)")
        espera = self.fallo()
        self.resultado = "mal"
        anota(f"bloqueo: intento fallido {self.intentos}" + (f"; espera {espera} s" if espera else ""))
        self.publica()

    def desbloquea(self):
        self.bloqueada = False
        self.listo = False
        self.intentos = 0
        self.espera_hasta = 0.0
        self.resultado = ""
        try:
            os.unlink(self.marca)
        except FileNotFoundError:
            pass
        c, self.capa = self.capa, None
        if c:
            c.para()
        try:
            os.unlink(self.ruta)
        except FileNotFoundError:
            pass
        estado.cambia(bloqueo="desbloqueada")
        anota("bloqueo: desbloqueada")
        vigia.escudo.aplica()

    def _muerta(self, capa):
        if capa is not self.capa:
            return
        self.capa = None
        self.listo = False
        if not self.bloqueada:
            return
        anota("bloqueo: la pantalla de bloqueo ha muerto con la pantalla bloqueada; escudo arriba")
        vigia.escudo.aplica()
        ahora = time.monotonic()
        self.muertes = [t for t in self.muertes if ahora - t < 30] + [ahora]
        demora = 500 if len(self.muertes) < 3 else 5000
        self.reintento = GLib.timeout_add(demora, self._reintenta)

    def pantalla(self, encendida):
        self.encendida = encendida
        if self.bloqueada:
            self.publica()
        if confirmacion is not None and confirmacion.abierta():
            confirmacion.publica()

    def tarjetas(self):
        try:
            return sum(1 for n in os.listdir(dir_tarjetas()) if n.endswith(".json") and not n.startswith("."))
        except OSError:
            return 0

    def publica(self):
        """bloqueo.json para la capa: sin secretos ni contenido (solo cuántas tarjetas y,
        con pin_auto, la forma de la clave: cuántos dígitos tiene, para pintar los círculos)."""
        if not self.bloqueada:
            return
        bat = estado.d.get("bateria") or {}
        d = {"version": 1, "bloqueada": True,
             "estado": "comprobando" if self.verificando is not None
             else "espera" if time.time() < self.espera_hasta else "pide",
             "intentos": self.intentos, "esperaHasta": int(self.espera_hasta * 1000),
             "atendida": self.atendida, "resultado": self.resultado, "tarjetas": self.tarjetas(),
             "pantalla": "encendida" if self.encendida else "apagada",
             "forma": forma_pin(),
             "bateria": {"porcentaje": bat["porcentaje"], "cargando": bat.get("cargando", False)}
             if bat.get("presente") else None}
        try:
            escribe_atomico(self.ruta, (json.dumps(d) + "\n").encode())
        except OSError as e:
            anota(f"bloqueo: no pude escribir bloqueo.json ({e.__class__.__name__})")


class Confirmacion:
    """Antes de activar o quitar el bloqueo desde Ajustes, la clave actual: así nadie se
    queda fuera con una clave que no sabe (y quien coge el teléfono desbloqueado no
    puede quitarlo). La pide la misma capa de sistema (capa.qml --modo=confirmar), con
    el teclado del bloqueo; la clave va por el tubo y se comprueba como en el bloqueo
    (comprueba), con las mismas esperas tras los fallos. Nunca pasa por ficheros,
    la línea de órdenes ni el registro. A los PLAZO s sin terminar, se cancela."""
    PLAZO = 120

    def __init__(self, run, al_confirmar):
        self.ruta = os.path.join(run, "confirmar.json")
        self.al_confirmar = al_confirmar
        self.capa = None
        self.activar = None
        self.peticion = ""
        self.verificando = None
        self.atendida = 0
        self.n_actual = 0
        self.resultado = ""
        self.forma_intento = None
        self.plazo = None
        self.ronda = 0

    def abierta(self):
        return self.capa is not None

    def pide(self, activar, peticion):
        if bloqueo.bloqueada:
            return "pantalla bloqueada"
        if self.capa is not None:
            return "ya hay una confirmación abierta"
        self.ronda += 1
        self.activar = activar
        self.peticion = peticion
        self.atendida = self.n_actual = 0
        self.resultado = ""
        self.verificando = None
        self.publica()
        c = Capa("confirmar", self.ruta, self._mensaje, self._muerta)
        if not c.arranca():
            self.acaba("no_disponible")
            return "sin capa"
        self.capa = c
        self.plazo = GLib.timeout_add_seconds(self.PLAZO, self._caduca)
        anota("ajustes: pido la clave para " + ("activar" if activar else "quitar") + " el bloqueo")
        return "pedida"

    def _caduca(self):
        self.plazo = None
        anota("ajustes: confirmación sin terminar; se cancela")
        self.acaba("cancelado")
        return False

    def _mensaje(self, m):
        if m.get("cancelar") is True:
            self.acaba("cancelado")
        elif "clave" in m:
            self._intento(m.get("clave"), m.get("n"))

    def _intento(self, clave, n):
        if self.capa is None or not isinstance(clave, str) or not 0 < len(clave) <= 1024:
            return
        n = n if isinstance(n, int) and not isinstance(n, bool) else self.atendida + 1
        if self.verificando is not None:
            return
        if time.time() < bloqueo.espera_hasta:
            self.atendida = n
            self.publica()
            return
        self.n_actual = n
        self.forma_intento = sesionconf.forma_de(clave)
        ronda = self.ronda
        self.verificando = comprueba(clave, bloqueo.prueba, lambda c: self._resultado(c, ronda))
        clave = None
        self.publica()

    def _resultado(self, codigo, ronda):
        if ronda != self.ronda or self.capa is None:
            return                       # cancelada mientras se comprobaba
        self.verificando = None
        self.atendida = self.n_actual
        forma, self.forma_intento = self.forma_intento, None
        if codigo == 0:
            anota("ajustes: clave correcta")
            bloqueo.intentos = 0
            bloqueo.espera_hasta = 0.0
            guarda_forma(forma)
            self.acaba("hecho")
            return
        espera = bloqueo.fallo()
        self.resultado = "mal"
        anota(f"ajustes: clave incorrecta al confirmar (intento {bloqueo.intentos})"
              + (f"; espera {espera} s" if espera else ""))
        self.publica()

    def acaba(self, resultado):
        if self.plazo:
            GLib.source_remove(self.plazo)
            self.plazo = None
        c, self.capa = self.capa, None
        self.ronda += 1
        self.verificando = None
        if c:
            c.para()
        try:
            os.unlink(self.ruta)
        except FileNotFoundError:
            pass
        if resultado == "hecho":
            resultado = self.al_confirmar(self.activar)
        if ajustes is not None:
            ajustes.termina(self.peticion, "bloqueo", resultado)

    def _muerta(self, capa):
        if capa is self.capa:
            self.capa = None
            self.acaba("cancelado")

    def publica(self):
        """confirmar.json para la capa: sin secretos (la forma, como en bloqueo.json)."""
        d = {"version": 1, "confirmar": True, "activar": bool(self.activar),
             "estado": "comprobando" if self.verificando is not None
             else "espera" if time.time() < bloqueo.espera_hasta else "pide",
             "intentos": bloqueo.intentos, "esperaHasta": int(bloqueo.espera_hasta * 1000),
             "atendida": self.atendida, "resultado": self.resultado,
             "pantalla": "encendida" if bloqueo.encendida else "apagada",
             "forma": forma_pin()}
        try:
            escribe_atomico(self.ruta, (json.dumps(d) + "\n").encode())
        except OSError as e:
            anota(f"ajustes: no pude escribir confirmar.json ({e.__class__.__name__})")


# ---------------------------------------------------------------------------
# Brillo (logind: org.freedesktop.login1.Session.SetBrightness)
# ---------------------------------------------------------------------------

class Brillo:
    """Brillo de la pantalla sin root: /sys/class/backlight/* es de root, pero logind
    deja al dueño de una sesión con asiento cambiarlo (SetBrightness, «backlight»).
    Se usa la sesión gráfica del usuario (con asiento, la activa si hay varias). Nunca
    por debajo de BRILLO_MIN % (ni 0: la pantalla parecería apagada)."""
    BASE = "/sys/class/backlight"

    def __init__(self, sistema):
        self.bus = sistema
        self.dispositivo = None
        self.maximo = 0
        self.sesion = None
        self.ultimo = None
        try:
            nombres = sorted(os.listdir(self.BASE))
        except OSError:
            nombres = []
        for n in nombres:
            try:
                with open(os.path.join(self.BASE, n, "max_brightness")) as f:
                    m = int(f.read().strip())
            except (OSError, ValueError):
                continue
            if m > 0:
                self.dispositivo, self.maximo = n, m
                break
        if self.dispositivo:
            self.sesion = self._sesion()

    def _sesion(self):
        try:
            man = dbus.Interface(self.bus.get_object("org.freedesktop.login1", "/org/freedesktop/login1",
                                                     introspect=False), "org.freedesktop.login1.Manager")
            mejor = None
            for _sid, uid, _usuario, asiento, ruta in man.ListSessions():
                if int(uid) != os.getuid() or not str(asiento):
                    continue
                activa = bool(lee_props(self.bus, "org.freedesktop.login1", ruta,
                                        "org.freedesktop.login1.Session", ["Active"]).get("Active", False))
                if mejor is None or activa:
                    mejor = str(ruta)
                if activa:
                    break
            return mejor
        except dbus.DBusException as e:
            anota(f"brillo: no encuentro la sesión de logind ({e.get_dbus_name()})")
            return None

    @property
    def disponible(self):
        return bool(self.dispositivo and self.sesion)

    def porcentaje(self):
        if self.ultimo is not None:
            return self.ultimo
        try:
            with open(os.path.join(self.BASE, self.dispositivo, "brightness")) as f:
                return max(0, min(100, round(int(f.read().strip()) * 100 / self.maximo)))
        except (OSError, ValueError, TypeError, ZeroDivisionError):
            return None

    def pon(self, porcentaje):
        if not self.disponible or not isinstance(porcentaje, (int, float)) or porcentaje != porcentaje:
            return False
        p = max(sesionconf.BRILLO_MIN, min(100, int(round(porcentaje))))
        valor = max(1, round(self.maximo * p / 100))
        try:
            s = dbus.Interface(self.bus.get_object("org.freedesktop.login1", self.sesion, introspect=False),
                               "org.freedesktop.login1.Session")
            s.SetBrightness("backlight", self.dispositivo, dbus.UInt32(valor),
                            reply_handler=lambda: None,
                            error_handler=lambda e: anota(f"brillo: logind no lo cambia ({e.get_dbus_name()})"))
        except dbus.DBusException as e:
            anota(f"brillo: logind no lo cambia ({e.get_dbus_name()})")
            return False
        self.ultimo = p
        if ajustes is not None:
            ajustes.publica()
        return True


# ---------------------------------------------------------------------------
# Ajustes: lo que cambian las pantallas de Ajustes del shell (docs/AJUSTES.md)
# ---------------------------------------------------------------------------

class Ajustes:
    """Órdenes "ajuste" y "confirmar_bloqueo" (las pasa el puente desde el shell).

    Escribe sesion.conf con sesionconf.escribe (conserva comentarios, valida) y aplica en
    caliente lo que se puede; lo que no, queda como pendiente hasta volver a entrar en la
    sesión (el shell lo dice). El estado va en sistema.json, clave "sesion", sin secretos.
    """
    EN_CALIENTE = ("apagar_tras", "toque_enciende", "pin_auto", "franja", "brillo")
    AL_ENTRAR = ("teclado", "agente_red", "agente_polkit")
    PERMITIDAS = EN_CALIENTE + ("teclado", "agente_red")

    def __init__(self, ruta, inicial):
        self.ruta = ruta
        self.inicial = dict(inicial)
        self.ultimo = None

    def ajusta(self, clave, valor, peticion):
        if clave == "bloqueo":
            return "el bloqueo se cambia con confirmar_bloqueo"
        if clave not in self.PERMITIDAS:
            return "clave no permitida"
        try:
            v = sesionconf.escribe(self.ruta, clave, valor)
        except ValueError:
            self.termina(peticion, clave, "no_valido")
            return "valor no válido"
        except OSError as e:
            self.termina(peticion, clave, "error")
            return f"no pude escribir sesion.conf ({e.__class__.__name__})"
        preferencias[clave] = v
        self.aplica(clave, v)
        self.termina(peticion, clave, "hecho")
        return f"{clave}: hecho" + ("" if clave in self.EN_CALIENTE else " (al volver a entrar)")

    def aplica(self, clave, v):
        if clave == "apagar_tras":
            opciones.apagar_tras = v * 60
            vigia.pon_apagar_tras(v * 60)
        elif clave == "pin_auto":
            if not v:
                sesionconf.olvida_forma()
            bloqueo.publica()
        elif clave == "franja":
            pon_franja(v)
        elif clave == "brillo" and v is not None and brillo is not None:
            brillo.pon(v)

    def confirma_bloqueo(self, activar, peticion):
        if activar == bloqueo.activado:
            self.termina(peticion, "bloqueo", "hecho")
            return "ya estaba así"
        if activar and bloqueo.falta:
            anota("ajustes: no se puede activar el bloqueo; falta " + ", ".join(bloqueo.falta))
            self.termina(peticion, "bloqueo", "no_disponible")
            return "falta " + ", ".join(bloqueo.falta)
        return confirmacion.pide(activar, peticion)

    def cambia_bloqueo(self, activar):
        """Con la clave ya comprobada: escribe sesion.conf y activa o quita el bloqueo."""
        try:
            sesionconf.escribe(self.ruta, "bloqueo", activar)
        except (OSError, ValueError) as e:
            anota(f"ajustes: no pude escribir sesion.conf ({e.__class__.__name__}); el bloqueo no cambia")
            return "error"
        preferencias["bloqueo"] = activar
        bloqueo.activado = activar
        if not activar:
            sesionconf.olvida_forma()
        estado.cambia(bloqueo="desbloqueada" if activar else "desactivado")
        anota("bloqueo: " + ("activado" if activar else "desactivado") + " desde Ajustes")
        return "hecho"

    def pendientes(self):
        return [k for k in self.AL_ENTRAR if preferencias.get(k) != self.inicial.get(k)]

    def termina(self, peticion, clave, resultado):
        self.ultimo = {"id": peticion, "clave": clave, "resultado": resultado}
        self.publica()

    def publica(self):
        conf = {k: preferencias.get(k) for k in PREFERENCIAS}
        estado.cambia(sesion={
            "conf": conf,
            "pendientes": self.pendientes(),
            "bloqueoPosible": not bloqueo.falta,
            "falta": bloqueo.falta,
            "confirmando": confirmacion is not None and confirmacion.abierta(),
            "brillo": {"disponible": brillo is not None and brillo.disponible,
                       "porcentaje": brillo.porcentaje() if brillo is not None and brillo.disponible else None},
            "ultimo": self.ultimo,
        })


franja = None


def pon_franja(si, motivo="desde Ajustes"):
    """Franja de gesto en caliente: se crea o se cierra su conexión (lo que cierra la
    superficie y su zona exclusiva)."""
    global franja
    if si and franja is None and vigia is not None and vigia.w and not opciones.sin_franja:
        franja = Franja(vigia)
        franja.arranca()
        anota(f"franja: activada {motivo}")
    elif not si and franja is not None:
        if franja._delante in vigia.oyentes:
            vigia.oyentes.remove(franja._delante)
        if franja.w:
            franja.w.cierra()
        franja = None
        anota("franja: quitada desde Ajustes")


# ---------------------------------------------------------------------------
# Agente de secretos de NetworkManager: contraseña de una Wi-Fi nueva
# ---------------------------------------------------------------------------

NM_AGENTE = "org.freedesktop.NetworkManager.SecretAgent"
NM_ERR = "org.freedesktop.NetworkManager.SecretAgent."
PIDE_INTERACCION = 0x1
PSK = re.compile(r"^([\x20-\x7e]{8,63}|[0-9A-Fa-f]{64})$")


class ErrorAgente(dbus.DBusException):
    def __init__(self, nombre, texto):
        super().__init__(texto)
        self._dbus_error_name = NM_ERR + nombre


class AgenteRed(dbus.service.Object):
    """org.freedesktop.NetworkManager.SecretAgent mínimo: solo la contraseña de
    una red Wi-Fi WPA/WPA2/WPA3 personal, pedida en un diálogo de la capa de
    sistema (capa.qml, modo "clave"). La contraseña va de la capa al ayudante
    por el tubo y del ayudante a NetworkManager por D-Bus: no se guarda ni se
    anota (la guarda NetworkManager en la conexión, como con Phosh). El nombre
    de la red solo se enseña en el diálogo (dialogo.json, en memoria)."""
    SUPPORTS_MULTIPLE_CONNECTIONS = True
    RUTA = "/org/freedesktop/NetworkManager/SecretAgent"

    def __init__(self, run):
        super().__init__()
        self.ruta_dialogo = os.path.join(run, "dialogo.json")
        self.pendiente = None

    def registra(self, sistema):
        self.add_to_connection(sistema, self.RUTA)
        self.sistema = sistema
        sistema.watch_name_owner("org.freedesktop.NetworkManager", self._nm)

    def _nm(self, dueno):
        if not dueno:
            return
        try:
            am = dbus.Interface(self.sistema.get_object("org.freedesktop.NetworkManager",
                                                        "/org/freedesktop/NetworkManager/AgentManager",
                                                        introspect=False),
                                "org.freedesktop.NetworkManager.AgentManager")
            am.Register("org.pocketalfred.ayudante")
            anota("red: agente de secretos registrado en NetworkManager")
        except dbus.DBusException as e:
            anota(f"red: no pude registrar el agente de secretos ({e.get_dbus_name()})")

    def desregistra(self):
        try:
            am = dbus.Interface(self.sistema.get_object("org.freedesktop.NetworkManager",
                                                        "/org/freedesktop/NetworkManager/AgentManager",
                                                        introspect=False),
                                "org.freedesktop.NetworkManager.AgentManager")
            am.Unregister()
        except (dbus.DBusException, AttributeError):
            pass

    @dbus.service.method(NM_AGENTE, in_signature="a{sa{sv}}osasu", out_signature="a{sa{sv}}",
                         async_callbacks=("ok", "error"))
    def GetSecrets(self, conexion, ruta, ajuste, pistas, flags, ok, error):
        ajuste = str(ajuste)
        seg = conexion.get("802-11-wireless-security", {})
        if ajuste != "802-11-wireless-security" or str(seg.get("key-mgmt", "")) not in ("wpa-psk", "sae"):
            anota("red: piden un secreto que este agente no sabe pedir")
            return error(ErrorAgente("NoSecrets", "solo contraseñas de Wi-Fi personal"))
        if not int(flags) & PIDE_INTERACCION:
            return error(ErrorAgente("NoSecrets", "sin interacción"))
        if bloqueo is not None and bloqueo.bloqueada:
            anota("red: piden una contraseña con la pantalla bloqueada; se cancela")
            return error(ErrorAgente("UserCanceled", "pantalla bloqueada"))
        if self.pendiente:
            return error(ErrorAgente("UserCanceled", "ya hay una petición abierta"))
        ssid = bytes(conexion.get("802-11-wireless", {}).get("ssid", b"")).decode("utf-8", "replace")
        d = {"titulo": "Contraseña de la red", "red": dato(ssid, 64) or "Red Wi-Fi",
             "detalle": "La pide el sistema para conectarse. Se guarda en la conexión, como siempre."}
        try:
            escribe_atomico(self.ruta_dialogo, json.dumps(d, ensure_ascii=False).encode())
        except OSError:
            return error(ErrorAgente("NoSecrets", "sin dónde enseñar el diálogo"))
        pend = {"ok": ok, "error": error, "ajuste": ajuste, "ruta": str(ruta)}
        pend["capa"] = Capa("clave", self.ruta_dialogo, lambda m: self._mensaje(pend, m),
                            lambda c: self._cierra(pend, None))
        pend["tiempo"] = GLib.timeout_add_seconds(180, lambda: self._cierra(pend, None) or False)
        self.pendiente = pend
        anota("red: pido una contraseña de Wi-Fi en pantalla")
        if not pend["capa"].arranca():
            self._cierra(pend, None)

    def _mensaje(self, pend, m):
        if m.get("cancelar") is True:
            anota("red: cancelado en pantalla")
            self._cierra(pend, None)
        elif isinstance(m.get("secreto"), str):
            s = m["secreto"]
            if PSK.match(s):
                self._cierra(pend, s)
            else:
                anota("red: contraseña con forma no válida; se cancela")
                self._cierra(pend, None)

    def _cierra(self, pend, secreto):
        if self.pendiente is not pend:
            return
        self.pendiente = None
        GLib.source_remove(pend["tiempo"]) if pend.get("tiempo") else None
        c = pend.pop("capa", None)
        if c:
            c.para()
        try:
            os.unlink(self.ruta_dialogo)
        except FileNotFoundError:
            pass
        if secreto is None:
            pend["error"](ErrorAgente("UserCanceled", "cancelado"))
        else:
            anota("red: contraseña entregada a NetworkManager")
            pend["ok"](dbus.Dictionary({pend["ajuste"]: dbus.Dictionary({"psk": secreto}, signature="sv")},
                                       signature="sa{sv}"))

    @dbus.service.method(NM_AGENTE, in_signature="os", out_signature="")
    def CancelGetSecrets(self, ruta, ajuste):
        if self.pendiente and self.pendiente["ruta"] == str(ruta):
            anota("red: NetworkManager retira la petición")
            self._cierra(self.pendiente, None)

    @dbus.service.method(NM_AGENTE, in_signature="a{sa{sv}}o", out_signature="")
    def SaveSecrets(self, conexion, ruta):
        pass            # este agente no guarda nada: lo guarda NetworkManager

    @dbus.service.method(NM_AGENTE, in_signature="a{sa{sv}}o", out_signature="")
    def DeleteSecrets(self, conexion, ruta):
        pass


# ---------------------------------------------------------------------------

def es_sesion_de_prueba():
    """La sesión de prueba (sesion/probar-sesion.sh) vive en /tmp/pa-sesion*."""
    return os.environ.get("XDG_RUNTIME_DIR", "").startswith("/tmp/pa-sesion")


def main():
    global opciones, estado, vigia, bucle, bloqueo, preferencias, confirmacion, ajustes, brillo
    ap = argparse.ArgumentParser(description="Ayudante de la sesión pocketAlfred.")
    ap.add_argument("--estado", action="store_true", help="imprime el estado del sistema y sale")
    ap.add_argument("--sin-escudo", action="store_true", help="no usa Wayland (escudo, teclas, pantalla)")
    ap.add_argument("--sin-avisos", action="store_true", help="no hace de servidor de notificaciones")
    ap.add_argument("--apagar-tras", type=float, default=None,
                    help="segundos sin tocar la pantalla antes de apagarla (0: nunca); "
                         "por defecto, apagar_tras de sesion.conf (2 min)")
    ap.add_argument("--config", default=None, help="sesion.conf (por defecto ~/.config/pocketalfred/sesion.conf)")
    ap.add_argument("--verificador-de-prueba", metavar="PIN", default=None,
                    help="PRUEBAS: el bloqueo acepta este PIN en vez de preguntar a PAM. "
                         "Solo funciona en la sesión de prueba (XDG_RUNTIME_DIR en /tmp/pa-sesion*)")
    ap.add_argument("--agente-red-de-prueba", action="store_true",
                    help="PRUEBAS: el agente de secretos de red se publica en el bus de sesión, "
                         "sin registrarse en NetworkManager")
    ap.add_argument("--sin-apps", action="store_true", help="no publica el catálogo de apps")
    ap.add_argument("--brillo-de-prueba", action="store_true",
                    help="en la sesión de prueba, deja cambiar el brillo (es la pantalla DE VERDAD: "
                         "logind cambia la de la sesión con asiento)")
    ap.add_argument("--sin-franja", action="store_true", help="sin franja de gesto en el borde inferior")
    ap.add_argument("--depurar", action="store_true", help="DEPURACIÓN: anota los eventos de la franja")
    ap.add_argument("--titulo-shell", default="pocketAlfred", help="título de la ventana del shell")
    ap.add_argument("--registrar-contenido", action="store_true",
                    help="DEPURACIÓN: anota la app y el resumen de cada notificación")
    opciones = ap.parse_args()
    os.umask(0o077)
    if opciones.verificador_de_prueba is not None and not es_sesion_de_prueba():
        print("ayudante: --verificador-de-prueba solo vale en la sesión de prueba", file=sys.stderr)
        return 2
    if opciones.verificador_de_prueba is not None and not 0 < len(opciones.verificador_de_prueba) <= 64:
        print("ayudante: --verificador-de-prueba necesita un PIN", file=sys.stderr)
        return 2

    DBusGMainLoop(set_as_default=True)
    run = carpeta_privada(dir_ejecucion()) if not opciones.estado else None
    estado = Estado(os.path.join(run, "sistema.json") if run else None)
    bucle = GLib.MainLoop()

    sistema = dbus.SystemBus()
    partes = [Bateria(sistema), Red(sistema), Bluetooth(sistema), Zona(sistema)]
    for p in partes:
        p.lee()

    if not opciones.estado:
        ruta_conf = opciones.config or ruta_preferencias()
        preferencias = lee_preferencias(ruta_conf)
        anota("preferencias: " + ", ".join(f"{k}={'si' if v is True else 'no' if v is False else v}"
                                           for k, v in sorted(preferencias.items())))
    if opciones.apagar_tras is None:
        opciones.apagar_tras = preferencias["apagar_tras"] * 60

    if opciones.estado:
        d = dict(estado.d)
        for k in ("pantalla", "escudo", "shell", "avisos", "bloqueo"):
            d.pop(k)
        print(json.dumps(d, ensure_ascii=False, indent=1))
        return 0

    avisos = None
    if not opciones.sin_avisos:
        try:
            avisos = Avisos(dbus.SessionBus(), dir_tarjetas(), os.path.join(run, "avisos"))
            anota("avisos: soy org.freedesktop.Notifications")
        except dbus.exceptions.NameExistsException:
            anota("avisos: org.freedesktop.Notifications ya tiene dueño; sigo sin avisos")
        except dbus.DBusException as e:
            anota(f"avisos: sin bus de sesión ({e.get_dbus_name()}); sigo sin avisos")

    falta = capa_disponible() + ([] if os.path.isfile(ruta_verificador())
                                 or opciones.verificador_de_prueba else ["verificar.py"])
    if opciones.sin_escudo:
        falta.append("el escudo (--sin-escudo)")
    if preferencias["bloqueo"] and falta:
        anota("bloqueo: activado en sesion.conf, pero falta " + ", ".join(falta) + "; queda DESACTIVADO")
    bloqueo = Bloqueo(run, preferencias["bloqueo"] and not falta, opciones.verificador_de_prueba, falta)
    if bloqueo.activado:
        estado.d["bloqueo"] = "desbloqueada"
    ajustes = Ajustes(ruta_conf, preferencias)
    confirmacion = Confirmacion(run, ajustes.cambia_bloqueo)
    brillo = Brillo(sistema)
    if brillo.disponible and es_sesion_de_prueba() and not opciones.brillo_de_prueba:
        # La sesión de prueba no tiene pantalla propia: logind cambiaría la de verdad.
        brillo.sesion = None
        anota("brillo: desactivado en la sesión de prueba (--brillo-de-prueba para probarlo)")
    elif brillo.disponible:
        anota("brillo: por logind" + ("" if preferencias["brillo"] is None else "; el de sesion.conf"))
        if preferencias["brillo"] is not None:
            brillo.pon(preferencias["brillo"])
    else:
        anota("brillo: sin control (ni pantalla con brillo ni sesión de logind con asiento)")

    agente = None
    if es_sesion_de_prueba() and preferencias["agente_red"] and not opciones.agente_red_de_prueba:
        # Nunca en NetworkManager desde la sesión de prueba: podría quedarse con
        # una petición de contraseña de la sesión de verdad.
        anota("red: sesión de prueba: el agente de secretos va al bus de sesión, no a NetworkManager")
        opciones.agente_red_de_prueba = True
    if preferencias["agente_red"] or opciones.agente_red_de_prueba:
        try:
            agente = AgenteRed(run)
            if opciones.agente_red_de_prueba:
                agente.add_to_connection(dbus.SessionBus(), AgenteRed.RUTA)
                anota("red: agente de secretos DE PRUEBA en el bus de sesión (no habla con NetworkManager)")
            else:
                agente.registra(sistema)
        except dbus.DBusException as e:
            anota(f"red: sin agente de secretos ({e.get_dbus_name()})")
            agente = None

    pantalla = Pantalla()
    vigia = Vigia(opciones.titulo_shell, Escudo(pantalla), pantalla, opciones.apagar_tras,
                  os.path.join(run, "ventanas.json"))
    catalogo = None
    if not opciones.sin_apps:
        datos_pa = carpeta_privada(dir_datos_pa())
        catalogo = Catalogo(os.path.join(run, "apps.json"), os.path.join(datos_pa, "apps"),
                            os.path.join(datos_pa, "apps-uso.json"))
        vigia.catalogo = catalogo
        catalogo.vigia = vigia
    if not opciones.sin_escudo:
        vigia.arranca()
        # Referencias vivas hasta el final: sin ellas, Python libera los
        # monitores de Gio y el buzón deja de oír.
        vivos = [Ordenes(os.path.join(run, "ordenes"), catalogo, vigia)]
        if not opciones.sin_franja and preferencias["franja"]:
            pon_franja(True, "(sesion.conf)")

    def termina(*_):
        bucle.quit()
    try:   # GLib 2.86+: GLibUnix; antes, GLib.unix_signal_add
        gi.require_version("GLibUnix", "2.0")
        from gi.repository import GLibUnix
        senal = GLibUnix.signal_add
    except (ImportError, ValueError):
        senal = GLib.unix_signal_add
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        senal(GLib.PRIORITY_HIGH, s, termina)
    ajustes.publica()
    bloqueo.arranca()
    anota(f"en marcha (pid {os.getpid()})")
    bucle.run()
    if agente and not opciones.agente_red_de_prueba:
        agente.desregistra()
    if agente and agente.pendiente:
        agente._cierra(agente.pendiente, None)
    if confirmacion.abierta():
        confirmacion.acaba("cancelado")
    if bloqueo.capa:
        # Salida pedida (SIGTERM): la capa se cierra; la marca "bloqueada" se
        # queda, y el próximo ayudante arranca con la pantalla bloqueada.
        bloqueo.capa.para()
    if avisos:
        avisos.cierra_todos()
    for r in (estado.ruta, os.path.join(run, "ventanas.json"), os.path.join(run, "apps.json")):
        try:
            if r:
                os.unlink(r)
        except FileNotFoundError:
            pass
    anota("fuera")
    return 0


estado = Estado(None)
vigia = None
bucle = None
bloqueo = None
confirmacion = None
ajustes = None
brillo = None
preferencias = {k: v for k, (_, v) in PREFERENCIAS.items()}

if __name__ == "__main__":
    sys.exit(main())
