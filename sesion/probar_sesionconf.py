#!/usr/bin/env python3
"""Pruebas de sesionconf.py: leer, validar y escribir sesion.conf, y la forma del PIN.

    python3 -I sesion/probar_sesionconf.py

Solo biblioteca estándar, sin D-Bus ni Wayland, en un directorio temporal con HOME,
XDG_CONFIG_HOME y XDG_STATE_HOME apuntando a él: nunca toca el sesion.conf real.
"""
import os
import shutil
import stat
import sys
import tempfile

AQUI = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, AQUI)
TMP = tempfile.mkdtemp(prefix="pa-sesionconf-")
for var, sub in (("HOME", "casa"), ("XDG_CONFIG_HOME", "casa/.config"), ("XDG_STATE_HOME", "casa/.local/state")):
    os.environ[var] = os.path.join(TMP, sub)
    os.makedirs(os.environ[var], mode=0o700, exist_ok=True)
import sesionconf as sc  # noqa: E402

ok = mal = 0


def caso(nombre, cond):
    global ok, mal
    if cond:
        ok += 1
    else:
        mal += 1
        print(f"FALLA: {nombre}")


def lee(ruta):
    with open(ruta, encoding="utf-8") as f:
        return f.read()


def pon(ruta, texto):
    with open(ruta, "w", encoding="utf-8") as f:
        f.write(texto)


def falla(f, *a):
    try:
        f(*a)
    except (ValueError, OSError):
        return True
    return False


def pruebas_validacion():
    v = sc.valida
    caso("si_no con bool", v("bloqueo", True) == ("si", True) and v("franja", False) == ("no", False))
    caso("si_no con texto", v("bloqueo", "Sí") == ("si", True) and v("franja", "off") == ("no", False))
    caso("si_no raro", falla(v, "bloqueo", "quizá") and falla(v, "bloqueo", 1.5))
    caso("minutos", v("apagar_tras", 5) == ("5", 5.0) and v("apagar_tras", "2,5") == ("2.5", 2.5))
    caso("minutos 0", v("apagar_tras", 0) == ("0", 0.0))
    caso("minutos fuera", falla(v, "apagar_tras", 241) and falla(v, "apagar_tras", -1)
         and falla(v, "apagar_tras", "nan") and falla(v, "apagar_tras", True))
    caso("teclado", v("teclado", "us") == ("us", "us") and v("teclado", "es+cat") == ("es+cat", "es+cat"))
    caso("teclado vacío", v("teclado", "") == ('""', ""))
    caso("teclado raro", falla(v, "teclado", "es; rm -rf") and falla(v, "teclado", "ES")
         and falla(v, "teclado", 3))
    caso("brillo", v("brillo", 40) == ("40", 40) and v("brillo", "55.4") == ("55", 55))
    caso("brillo vacío", v("brillo", None) == ('""', None) and v("brillo", "") == ('""', None))
    caso("brillo fuera (nunca 0)", falla(v, "brillo", 0) and falla(v, "brillo", 1) and falla(v, "brillo", 101))
    caso("clave desconocida", falla(v, "otra", "si"))


EJEMPLO = """# cabecera
# otra línea de comentario

# Bloqueo
bloqueo = no

apagar_tras = 2   # minutos
teclado = es
  franja = si
agente_red = no
"""


def pruebas_escritura():
    d = os.path.join(TMP, "conf1")
    os.makedirs(d)
    r = os.path.join(d, "sesion.conf")
    pon(r, EJEMPLO)
    caso("escribe devuelve el valor", sc.escribe(r, "bloqueo", True) is True)
    t = lee(r)
    caso("cambia solo esa línea", t == EJEMPLO.replace("bloqueo = no", "bloqueo = si"))
    caso("600", stat.S_IMODE(os.stat(r).st_mode) == 0o600)
    sc.escribe(r, "apagar_tras", 5)
    caso("conserva el comentario de la línea", "apagar_tras = 5   # minutos\n" in lee(r))
    sc.escribe(r, "franja", False)
    caso("conserva la sangría", "\n  franja = no\n" in lee(r))
    sc.escribe(r, "teclado", "")
    caso("teclado vacío entre comillas", '\nteclado = ""\n' in lee(r))
    caso("y se lee vacío", sc.lee(r)["teclado"] == "")
    sc.escribe(r, "pin_auto", False)
    t = lee(r)
    caso("clave nueva al final con comentario",
         t.endswith("\n# " + sc.COMENTARIOS["pin_auto"] + "\npin_auto = no\n"))
    caso("agente_red intacto", "agente_red = no\n" in t)
    p = sc.lee(r)
    caso("se relee igual", p["bloqueo"] is True and p["apagar_tras"] == 5.0 and p["franja"] is False
         and p["pin_auto"] is False and p["agente_red"] is False and p["toque_enciende"] is True)
    caso("sin temporales", sorted(os.listdir(d)) == ["sesion.conf"])

    # Duplicadas: cuenta la última, y es la que se cambia.
    pon(r, "bloqueo = si\n# bloqueo = si\nbloqueo = no\n")
    sc.escribe(r, "bloqueo", True)
    caso("cambia la última de las repetidas", lee(r) == "bloqueo = si\n# bloqueo = si\nbloqueo = si\n")
    # Comentada solo: se añade una nueva.
    pon(r, "# bloqueo = si")
    sc.escribe(r, "bloqueo", False)
    caso("comentada no cuenta; sin salto final", lee(r) == "# bloqueo = si\n\n# "
         + sc.COMENTARIOS["bloqueo"] + "\nbloqueo = no\n")
    # Valor no válido: el fichero no cambia.
    antes = lee(r)
    caso("valor no válido no escribe", falla(sc.escribe, r, "apagar_tras", "mucho") and lee(r) == antes)
    caso("clave no válida no escribe", falla(sc.escribe, r, "rm", "si") and lee(r) == antes)
    # Sin fichero: lo crea (700/600).
    r2 = os.path.join(TMP, "nueva", "pocketalfred", "sesion.conf")
    sc.escribe(r2, "brillo", 40)
    caso("crea fichero y carpeta", sc.lee(r2)["brillo"] == 40
         and stat.S_IMODE(os.stat(os.path.dirname(r2)).st_mode) == 0o700
         and stat.S_IMODE(os.stat(r2).st_mode) == 0o600)
    sc.escribe(r2, "brillo", None)
    caso("brillo vacío: no se toca", sc.lee(r2)["brillo"] is None and 'brillo = ""' in lee(r2))
    # Enlace simbólico: no se sigue.
    destino = os.path.join(TMP, "otro.conf")
    pon(destino, "bloqueo = no\n")
    enl = os.path.join(d, "enlace.conf")
    os.symlink(destino, enl)
    caso("no sigue enlaces", falla(sc.escribe, enl, "bloqueo", True) and lee(destino) == "bloqueo = no\n")
    # Demasiado grande: no se toca.
    grande = os.path.join(d, "grande.conf")
    pon(grande, "# x\n" * 5000)
    caso("demasiado grande", falla(sc.escribe, grande, "bloqueo", True))
    # Lectura: líneas raras se ignoran y se anotan sin el valor.
    notas = []
    pon(r, "bloqueo = quizá\nfoo = 1\nteclado = us\n")
    p = sc.lee(r, notas.append)
    caso("lee con líneas raras", p["bloqueo"] is False and p["teclado"] == "us")
    caso("anota sin el valor", len(notas) == 2 and not any("quizá" in n for n in notas))


def pruebas_forma():
    r = sc.ruta_forma()
    caso("ruta en XDG_STATE_HOME", r == os.path.join(os.environ["XDG_STATE_HOME"], "pocketalfred", "pin.json"))
    caso("sin forma", sc.lee_forma() is None)
    caso("forma de un PIN", sc.forma_de("2468") == {"longitud": 4, "numerica": True})
    caso("forma de una contraseña", sc.forma_de("abc12") == {"longitud": 5, "numerica": False})
    caso("dígitos no ASCII no son PIN", sc.forma_de("١٢٣٤")["numerica"] is False)
    caso("vacía o larguísima", sc.forma_de("") is None and sc.forma_de("1" * 65) is None)
    sc.guarda_forma(sc.forma_de("246813"))
    t = lee(r)
    caso("guarda solo la forma", sc.lee_forma() == {"longitud": 6, "numerica": True}
         and "246813" not in t and set(__import__("json").loads(t)) == {"version", "longitud", "numerica"})
    caso("600/700", stat.S_IMODE(os.stat(r).st_mode) == 0o600
         and stat.S_IMODE(os.stat(os.path.dirname(r)).st_mode) == 0o700)
    pon(r, '{"version": 1, "longitud": 0, "numerica": true}')
    caso("forma rara no vale", sc.lee_forma() is None)
    pon(r, '{"version": 1, "longitud": true}')
    caso("longitud booleana no vale", sc.lee_forma() is None)
    caso("olvida", sc.olvida_forma() is True and not os.path.exists(r) and sc.olvida_forma() is False)


def main():
    try:
        pruebas_validacion()
        pruebas_escritura()
        pruebas_forma()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"sesionconf: {ok} bien, {mal} mal")
    return 1 if mal else 0


if __name__ == "__main__":
    sys.exit(main())
