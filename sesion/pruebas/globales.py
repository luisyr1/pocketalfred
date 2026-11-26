# Lista los globales de un compositor Wayland sin libwayland (protocolo crudo).
import os, socket, struct, sys
path = os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ.get("WAYLAND_DISPLAY", "wayland-0"))
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.connect(path)
def msg(obj, op, payload): s.sendall(struct.pack("<IHH", obj, op, 8 + len(payload)) + payload)
msg(1, 1, struct.pack("<I", 2))  # wl_display.get_registry -> 2
msg(1, 0, struct.pack("<I", 3))  # wl_display.sync -> 3
buf = b""; out = []
while True:
    buf += s.recv(65536)
    while len(buf) >= 8:
        obj, op, size = struct.unpack("<IHH", buf[:8])
        if len(buf) < size: break
        body, buf = buf[8:size], buf[size:]
        if obj == 2 and op == 0:
            name, ln = struct.unpack("<II", body[:8])
            iface = body[8:8 + ln - 1].decode()
            pad = (ln + 3) & ~3
            ver = struct.unpack("<I", body[8 + pad:12 + pad])[0]
            out.append(f"{iface} v{ver}")
        elif obj == 3:
            print("\n".join(sorted(out))); sys.exit(0)
