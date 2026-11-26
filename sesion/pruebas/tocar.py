#!/usr/bin/env python3
"""Toque o arrastre simulado con zwlr_virtual_pointer_v1 (protocolo Wayland crudo, sin libwayland).

    tocar.py X Y                  toque (pulsar y soltar) en X,Y
    tocar.py X Y X2 Y2 [MS]       arrastre de X,Y a X2,Y2 en MS milisegundos (por defecto 400)
    ... --mantener S              al llegar, se queda quieto S segundos sin soltar
                                  (para hacer una captura a mitad de gesto)
    ... --luego X3 Y3 MS          después sigue arrastrando hasta X3,Y3 (repetible)
    ... --sin-pausa               suelta sin quedarse quieto antes: el gesto lleva
                                  velocidad (un "lanzamiento")

El arrastre va en pasos de ~16 ms, como un dedo: cada paso es un motion_absolute.

Coordenadas en píxeles físicos de la salida (1344x2992 en el Pixel 9 Pro XL a
escala 3: un px lógico de Qt son 3). Es un puntero, no un dedo: phoc no tiene
táctil virtual, pero MouseArea, TapHandler y Flickable de Qt responden igual.
Ojo: los ids de objeto nuevos deben ir seguidos y hay que esperar (sync) a que
el dispositivo exista antes de moverlo, o phoc corta la conexión.
Variables: PA_ANCHO, PA_ALTO (por defecto 1344 y 2992).
DISPOSITIVO (Pixel 9 Pro XL): esos valores por defecto son de esta pantalla; en otro teléfono, PA_ANCHO y
PA_ALTO con los suyos.
"""
import os
import socket
import struct
import sys
import time

# Tramos del arrastre: [x_destino, y_destino, ms, pausa_al_llegar]. "--mantener"
# pone la pausa del último tramo; "--luego" añade uno.
resto = sys.argv[1:]
args, tramos, sin_pausa = [], [], False
while resto:
    a = resto.pop(0)
    if a == "--mantener":
        if not tramos:
            sys.exit("--mantener va después de un arrastre (X Y X2 Y2 [MS])")
        tramos[-1][3] = float(resto.pop(0))
    elif a == "--luego":
        tramos.append([int(resto.pop(0)), int(resto.pop(0)), int(resto.pop(0)), 0.0])
    elif a == "--sin-pausa":
        sin_pausa = True
    else:
        args.append(int(a))
        if len(args) == 4:
            tramos.append([args[2], args[3], 400, 0.0])
        elif len(args) == 5:
            tramos[0][2] = args[4]
if len(args) not in (2, 4, 5) or (len(args) == 2 and tramos):
    sys.exit(__doc__)
W, H = int(os.environ.get("PA_ANCHO", 1344)), int(os.environ.get("PA_ALTO", 2992))
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ.get("WAYLAND_DISPLAY", "wayland-0")))


def msg(obj, op, payload=b""):
    s.sendall(struct.pack("<IHH", obj, op, 8 + len(payload)) + payload)


def wlstr(t):
    b = t.encode() + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * ((4 - len(b) % 4) % 4)


msg(1, 1, struct.pack("<I", 2))   # get_registry -> 2
msg(1, 0, struct.pack("<I", 3))   # sync -> 3
buf = b""
glob = {}
listo = False
while not listo:
    buf += s.recv(65536)
    while len(buf) >= 8:
        obj, op, size = struct.unpack("<IHH", buf[:8])
        if len(buf) < size:
            break
        body, buf = buf[8:size], buf[size:]
        if obj == 2 and op == 0:
            name, ln = struct.unpack("<II", body[:8])
            glob[body[8:8 + ln - 1].decode()] = name
        elif obj == 3:
            listo = True
IF = "zwlr_virtual_pointer_manager_v1"
msg(2, 0, struct.pack("<I", glob[IF]) + wlstr(IF) + struct.pack("<II", 1, 4))   # bind -> 4
msg(4, 0, struct.pack("<II", 0, 5))                                            # create_virtual_pointer -> 5
msg(1, 0, struct.pack("<I", 6))                                                # sync -> 6
s.recv(4096)
time.sleep(0.2)


def t():
    return int(time.monotonic() * 1000) & 0xffffffff


def mueve(x, y):
    msg(5, 1, struct.pack("<IIIII", t(), x, y, W, H))   # motion_absolute
    msg(5, 4)                                          # frame


def boton(pulsado):
    msg(5, 2, struct.pack("<III", t(), 0x110, 1 if pulsado else 0))   # BTN_LEFT
    msg(5, 4)


def arrastra(x, y, x2, y2, ms):
    pasos = max(2, ms // 16)
    for i in range(1, pasos + 1):
        mueve(x + (x2 - x) * i // pasos, y + (y2 - y) * i // pasos)
        time.sleep(ms / 1000 / pasos)


x, y = args[0], args[1]
for _ in range(2):
    mueve(x, y)
    time.sleep(0.05)
boton(True)
if tramos:
    for x2, y2, ms, pausa in tramos:
        arrastra(x, y, x2, y2, ms)
        x, y = x2, y2
        if pausa:
            time.sleep(pausa)
    if not sin_pausa:
        time.sleep(0.1)   # quieto antes de soltar: sin inercia
else:
    time.sleep(0.08)
boton(False)
msg(1, 0, struct.pack("<I", 7))
s.recv(4096)
print("arrastre" if len(args) >= 4 else "toque", *args)
