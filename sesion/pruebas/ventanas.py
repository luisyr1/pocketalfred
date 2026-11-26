# Lista ventanas (zwlr_foreign_toplevel_manager_v1) y opcionalmente activa o cierra una por app_id.
# Uso: ventanas.py [activar|cerrar APP_ID]   Protocolo Wayland crudo.
import os, socket, struct, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ.get("WAYLAND_DISPLAY", "wayland-0")))
nid = [1]
def new(): nid[0] += 1; return nid[0]
def msg(obj, op, payload=b""): s.sendall(struct.pack("<IHH", obj, op, 8 + len(payload)) + payload)
def wlstr(t):
    b = t.encode() + b"\0"; return struct.pack("<I", len(b)) + b + b"\0" * ((4 - len(b) % 4) % 4)
def rdstr(b):
    n = struct.unpack("<I", b[:4])[0]; return b[4:4 + n - 1].decode(errors="replace")
buf = b""; glob = {}; top = {}
def roundtrip():
    global buf
    cb = new(); msg(1, 0, struct.pack("<I", cb)); done = False
    while not done:
        buf += s.recv(65536)
        while len(buf) >= 8:
            obj, op, size = struct.unpack("<IHH", buf[:8])
            if len(buf) < size: break
            body, buf = buf[8:size], buf[size:]
            if obj == reg and op == 0:
                name, ln = struct.unpack("<II", body[:8]); glob[body[8:8 + ln - 1].decode()] = (name, struct.unpack("<I", body[8 + ((ln + 3) & ~3):][:4])[0])
            elif obj == cb: done = True
            elif obj == man and op == 0: top[struct.unpack("<I", body[:4])[0]] = {}
            elif obj in top and op == 0: top[obj]["title"] = rdstr(body)
            elif obj in top and op == 1: top[obj]["app_id"] = rdstr(body)
            elif obj in top and op == 4:
                n = struct.unpack("<I", body[:4])[0]; top[obj]["state"] = list(struct.unpack("<%dI" % (n // 4), body[4:4 + n]))
            elif obj in top and op == 6: top[obj]["closed"] = True
            elif obj == 1 and op == 0: print("ERROR wayland", body); sys.exit(1)
reg = new(); man = -1; msg(1, 1, struct.pack("<I", reg)); roundtrip()
def bind(iface, ver):
    o = new(); msg(reg, 0, struct.pack("<I", glob[iface][0]) + wlstr(iface) + struct.pack("<II", ver, o)); return o
man = bind("zwlr_foreign_toplevel_manager_v1", 3); seat = bind("wl_seat", 1)
roundtrip(); roundtrip()
for h, d in top.items(): print("ventana", d.get("app_id"), "|", d.get("title"), "| estado", d.get("state"))
if len(sys.argv) > 2:
    for h, d in top.items():
        if d.get("app_id") == sys.argv[2]:
            if sys.argv[1] == "activar": msg(h, 4, struct.pack("<I", seat))
            else: msg(h, 5)
            print(sys.argv[1], sys.argv[2])
    roundtrip(); time.sleep(0.3)
