#!/usr/bin/env python3
"""Comprueba la contraseña (o PIN) del usuario actual con PAM. Lo usa el bloqueo de
pantalla del ayudante de la sesión (sesion/ayudante.py).

    printf '%s' "$clave" | verificar.py        (en la práctica: el ayudante, por un tubo)

- La contraseña llega SOLO por la entrada estándar (un tubo del ayudante), nunca por la
  línea de órdenes, el entorno ni un fichero. Como mucho 1024 bytes; se quita un salto
  de línea final.
- PAM con el servicio "pocketalfred". Si no hay /etc/pam.d/pocketalfred (no lo instala
  nadie), linux-pam usa "other": en postmarketOS, base-auth (pam_unix, que como usuario
  normal comprueba la contraseña con el ayudante setgid unix_chkpwd). Es lo mismo que
  hace el bloqueo de Phosh, cuyo servicio "phosh" tampoco tiene fichero propio.
- Solo el usuario que ejecuta el programa: unix_chkpwd no deja comprobar la de otro.
- Un fallo tarda unos 2 s (el retraso de pam_unix): no es un error.
- Nada va al registro: ni la contraseña ni su longitud. Sale con 0 (correcta),
  1 (incorrecta) o 2 (no se pudo comprobar: PAM no está, entrada vacía...).

Sin biblioteca externa: libpam por ctypes (python-pam no está en el teléfono).
"""
import ctypes
import ctypes.util
import os
import pwd
import sys

SERVICIO = "pocketalfred"
PAM_SUCCESS = 0
PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_ON = 1, 2
PAM_BUF_ERR, PAM_CONV_ERR = 5, 19
MAX = 1024


class Mensaje(ctypes.Structure):
    _fields_ = [("msg_style", ctypes.c_int), ("msg", ctypes.c_char_p)]


class Respuesta(ctypes.Structure):
    _fields_ = [("resp", ctypes.c_void_p), ("resp_retcode", ctypes.c_int)]


CONV = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(Mensaje)),
                        ctypes.POINTER(ctypes.POINTER(Respuesta)), ctypes.c_void_p)


class Conversacion(ctypes.Structure):
    _fields_ = [("conv", CONV), ("appdata_ptr", ctypes.c_void_p)]


def comprueba(clave):
    libpam = ctypes.CDLL(ctypes.util.find_library("pam") or "libpam.so.0")
    libc = ctypes.CDLL(None)
    libc.calloc.restype = ctypes.c_void_p
    libc.calloc.argtypes = (ctypes.c_size_t, ctypes.c_size_t)
    libc.strdup.restype = ctypes.c_void_p
    libc.strdup.argtypes = (ctypes.c_char_p,)
    libpam.pam_start.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(Conversacion),
                                 ctypes.POINTER(ctypes.c_void_p))
    libpam.pam_authenticate.argtypes = (ctypes.c_void_p, ctypes.c_int)
    libpam.pam_acct_mgmt.argtypes = (ctypes.c_void_p, ctypes.c_int)
    libpam.pam_end.argtypes = (ctypes.c_void_p, ctypes.c_int)
    usuario = pwd.getpwuid(os.getuid()).pw_name.encode()

    @CONV
    def conversa(n, mensajes, respuestas, _datos):
        # PAM libera las respuestas con free(): hay que reservarlas con calloc/strdup.
        r = libc.calloc(n, ctypes.sizeof(Respuesta))
        if not r:
            return PAM_BUF_ERR
        arr = ctypes.cast(r, ctypes.POINTER(Respuesta))
        for i in range(n):
            estilo = mensajes[i].contents.msg_style
            if estilo == PAM_PROMPT_ECHO_OFF:
                arr[i].resp = libc.strdup(clave)
            elif estilo == PAM_PROMPT_ECHO_ON:
                arr[i].resp = libc.strdup(usuario)
            # Avisos e informes de PAM: no se enseñan ni se registran.
        respuestas[0] = arr
        return PAM_SUCCESS

    conv = Conversacion(conversa, None)
    h = ctypes.c_void_p()
    if libpam.pam_start(SERVICIO.encode(), usuario, ctypes.byref(conv), ctypes.byref(h)) != PAM_SUCCESS:
        return 2
    r = libpam.pam_authenticate(h, 0)
    if r == PAM_SUCCESS:
        r = libpam.pam_acct_mgmt(h, 0)
    libpam.pam_end(h, r)
    return 0 if r == PAM_SUCCESS else 1


def main():
    datos = bytearray(os.read(0, MAX + 1))
    while True:   # el resto, si llegó en varios trozos
        mas = os.read(0, MAX + 1)
        if not mas or len(datos) > MAX:
            break
        datos += mas
    if datos.endswith(b"\n"):
        del datos[-1:]
    if not datos or len(datos) > MAX or b"\0" in datos:
        return 2
    try:
        return comprueba(bytes(datos))
    except OSError:
        return 2
    finally:
        for i in range(len(datos)):   # lo poco que se puede borrar en Python
            datos[i] = 0


if __name__ == "__main__":
    sys.exit(main())
