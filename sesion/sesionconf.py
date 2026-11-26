#!/usr/bin/env python3
"""sesion.conf y la forma del PIN: leer, validar y escribir (solo biblioteca estándar).

Lo usa sesion/ayudante.py (que es quien escribe sesion.conf: las pantallas de Ajustes
le dejan órdenes, docs/AJUSTES.md) y lo prueba sesion/probar_sesionconf.py sin D-Bus
ni Wayland.

    ~/.config/pocketalfred/sesion.conf       preferencias de la sesión (docs/SESION.md)
    ~/.local/state/pocketalfred/pin.json     la FORMA de la clave de desbloqueo: cuántos
                                             caracteres tiene y si es toda numérica. Nunca
                                             la clave ni un hash suyo. Con ella la pantalla
                                             de bloqueo pinta tantos círculos como dígitos
                                             y desbloquea al teclear el último

Escribir sesion.conf conserva el fichero tal cual (comentarios, orden, líneas que no
entiende) y solo cambia la ÚLTIMA línea con esa clave (la que cuenta al leer); si no
hay ninguna, la añade al final con su comentario. Escritura atómica (temporal 600 en
la misma carpeta y rename). No sigue enlaces simbólicos.
"""
import json
import os
import re

# clave: (tipo, por defecto). Formato y significado en docs/SESION.md.
PREFERENCIAS = {
    "bloqueo": ("si_no", False),          # pantalla de bloqueo con PIN o contraseña
    "apagar_tras": ("minutos", 2.0),      # sin tocarla, la pantalla se apaga (0: nunca)
    "toque_enciende": ("si_no", True),    # no: solo el botón enciende la pantalla
    "pin_auto": ("si_no", True),          # desbloquear al completar el PIN (recuerda su longitud)
    "teclado": ("teclado", "es"),         # distribución de stevia en esta sesión ("" = la del usuario)
    "franja": ("si_no", True),            # franja de gesto del borde inferior
    "brillo": ("porcentaje", None),       # brillo de la pantalla al entrar (vacío: no se toca)
    "agente_polkit": ("si_no", True),     # diálogo de contraseña de administrador (mate-polkit)
    "agente_red": ("si_no", True),        # contraseña de una Wi-Fi nueva (agente de secretos de NM)
}
# Comentario que acompaña a una clave que se añade al final del fichero.
COMENTARIOS = {
    "bloqueo": "Pantalla de bloqueo con el PIN o la contraseña del usuario.",
    "apagar_tras": "Minutos sin tocar la pantalla antes de apagarla (0: nunca; admite decimales).",
    "toque_enciende": "Con la pantalla apagada por inactividad, ¿la enciende un toque?",
    "pin_auto": "Desbloquear al teclear el último dígito del PIN (recuerda cuántos dígitos tiene).",
    "teclado": "Distribución del teclado en pantalla en esta sesión (\"es\", \"us\"...).",
    "franja": "Franja de gesto en el borde inferior (volver a pocketAlfred, ventanas).",
    "brillo": "Brillo de la pantalla al entrar en la sesión, en % (vacío: no se toca).",
    "agente_polkit": "Diálogo de contraseña de administrador (polkit, mate-polkit).",
    "agente_red": "Diálogo de contraseña de una red Wi-Fi nueva (agente de secretos del ayudante).",
}
SI = ("si", "sí", "yes", "true", "1", "on")
NO = ("no", "false", "0", "off")
TECLADO = re.compile(r"^([a-z]{2,8}(\+[A-Za-z0-9_-]{1,24})?)?$")
MAX_BYTES = 16384
BRILLO_MIN = 2


def ruta_conf():
    base = os.environ.get("XDG_CONFIG_HOME") or ""
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.config")
    return os.path.join(base, "pocketalfred", "sesion.conf")


def _nada(*_):
    pass


def lee(ruta, anota=_nada):
    """{clave: valor} con los valores por defecto donde falte algo o no valga. Las
    líneas raras se anotan (solo la clave y el número de línea) y se ignoran."""
    p = {k: v for k, (_, v) in PREFERENCIAS.items()}
    try:
        with open(ruta, encoding="utf-8") as f:
            lineas = f.read(MAX_BYTES).splitlines()
    except FileNotFoundError:
        return p
    except (OSError, UnicodeDecodeError) as e:
        anota(f"preferencias: no pude leer sesion.conf ({e.__class__.__name__}); uso las de por defecto")
        return p
    for n, linea in enumerate(lineas, 1):
        linea = linea.split("#", 1)[0].strip()
        if not linea:
            continue
        clave, igual, valor = linea.partition("=")
        clave, valor = clave.strip().lower(), valor.strip().strip('"').strip()
        if clave not in PREFERENCIAS or not igual:
            anota(f"preferencias: línea {n} no reconocida; se ignora")
            continue
        try:
            _, p[clave] = valida(clave, valor)
        except ValueError:
            anota(f"preferencias: {clave} no válido; uso el valor por defecto")
    return p


def valida(clave, valor):
    """(texto para el fichero, valor) o ValueError. Admite lo que escribe una persona
    en el fichero ("si", "2,5", "") y lo que manda el shell (True, 2.5, 40, None)."""
    if clave not in PREFERENCIAS:
        raise ValueError("clave desconocida")
    tipo = PREFERENCIAS[clave][0]
    if tipo == "si_no":
        if isinstance(valor, bool):
            return ("si" if valor else "no"), valor
        if isinstance(valor, str) and valor.strip().lower() in SI + NO:
            v = valor.strip().lower() in SI
            return ("si" if v else "no"), v
        raise ValueError("si o no")
    if tipo == "minutos":
        if isinstance(valor, bool):
            raise ValueError("minutos")
        try:
            v = float(valor.replace(",", ".")) if isinstance(valor, str) else float(valor)
        except (TypeError, ValueError):
            raise ValueError("minutos") from None
        if not 0 <= v <= 240 or v != v:
            raise ValueError("de 0 a 240 minutos")
        return f"{v:g}", v
    if tipo == "teclado":
        if not isinstance(valor, str) or not TECLADO.match(valor.strip()):
            raise ValueError("distribución de xkb")
        v = valor.strip()
        return (v if v else '""'), v
    if tipo == "porcentaje":
        if valor is None or (isinstance(valor, str) and valor.strip() in ("", '""')):
            return '""', None
        if isinstance(valor, bool):
            raise ValueError("porcentaje")
        try:
            v = float(valor.replace(",", ".")) if isinstance(valor, str) else float(valor)
        except (TypeError, ValueError):
            raise ValueError("porcentaje") from None
        if not BRILLO_MIN <= v <= 100:
            raise ValueError(f"de {BRILLO_MIN} a 100")
        return str(int(round(v))), int(round(v))
    raise ValueError("tipo desconocido")


def escribe(ruta, clave, valor):
    """Cambia una clave en sesion.conf conservando el resto. Devuelve el valor validado."""
    texto, v = valida(clave, valor)
    if os.path.islink(ruta):
        raise OSError("sesion.conf es un enlace simbólico: no se toca")
    try:
        with open(ruta, "rb") as f:
            bruto = f.read(MAX_BYTES + 1)
    except FileNotFoundError:
        bruto = ("# ~/.config/pocketalfred/sesion.conf: preferencias de la sesión pocketAlfred.\n"
                 "# Ver docs/SESION.md.\n").encode()
    if len(bruto) > MAX_BYTES:
        raise OSError("sesion.conf es demasiado grande")
    lineas = bruto.decode("utf-8").splitlines(keepends=True)
    ultima = None
    for i, linea in enumerate(lineas):
        dato = linea.split("#", 1)[0]
        k, igual, _ = dato.partition("=")
        if igual and k.strip().lower() == clave:
            ultima = i
    if ultima is not None:
        linea = lineas[ultima]
        fin = "\n" if linea.endswith("\n") else ""
        cuerpo = linea.rstrip("\r\n")
        sangria = cuerpo[:len(cuerpo) - len(cuerpo.lstrip())]
        comentario = ""
        if "#" in cuerpo:
            dato, resto = cuerpo.split("#", 1)
            espacio = dato[len(dato.rstrip()):] or " "
            comentario = espacio + "#" + resto
        lineas[ultima] = f"{sangria}{clave} = {texto}{comentario}{fin}"
    else:
        if lineas and not lineas[-1].endswith("\n"):
            lineas[-1] += "\n"
        if lineas and lineas[-1].strip():
            lineas.append("\n")
        lineas.append(f"# {COMENTARIOS[clave]}\n")
        lineas.append(f"{clave} = {texto}\n")
    _escribe_atomico(ruta, "".join(lineas).encode("utf-8"))
    return v


def _escribe_atomico(ruta, datos):
    carpeta = os.path.dirname(ruta)
    old = os.umask(0o077)
    try:
        os.makedirs(carpeta, mode=0o700, exist_ok=True)
    finally:
        os.umask(old)
    tmp = os.path.join(carpeta, "." + os.path.basename(ruta) + ".%d.tmp" % os.getpid())
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(datos)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, ruta)
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise


# --- forma del PIN -----------------------------------------------------------------

def ruta_forma():
    base = os.environ.get("XDG_STATE_HOME") or ""
    if not os.path.isabs(base):
        base = os.path.expanduser("~/.local/state")
    return os.path.join(base, "pocketalfred", "pin.json")


def forma_de(clave):
    """{"longitud", "numerica"} de una clave (para guardarla tras un acierto). La clave
    no sale de aquí: solo cuántos caracteres tiene y si son todos dígitos ASCII."""
    if not isinstance(clave, str) or not 0 < len(clave) <= 64:
        return None
    return {"longitud": len(clave), "numerica": clave.isascii() and clave.isdigit()}


def guarda_forma(forma, ruta=None):
    if not isinstance(forma, dict) or not isinstance(forma.get("longitud"), int):
        return False
    d = {"version": 1, "longitud": forma["longitud"], "numerica": forma.get("numerica") is True}
    _escribe_atomico(ruta or ruta_forma(), (json.dumps(d) + "\n").encode())
    return True


def lee_forma(ruta=None):
    try:
        with open(ruta or ruta_forma(), encoding="utf-8") as f:
            d = json.loads(f.read(1024))
    except (OSError, ValueError):
        return None
    if not isinstance(d, dict) or d.get("version") != 1:
        return None
    n = d.get("longitud")
    if not isinstance(n, int) or isinstance(n, bool) or not 0 < n <= 64:
        return None
    return {"longitud": n, "numerica": d.get("numerica") is True}


def olvida_forma(ruta=None):
    try:
        os.unlink(ruta or ruta_forma())
        return True
    except FileNotFoundError:
        return False
