"""Adaptador "imap": ESBOZO, sin implementar. No abre conexiones ni lee credenciales.

Está para fijar la forma; `disponible = False` y todos sus métodos dicen "no_disponible".
Cómo sería (pendiente de decidir con la persona dueña, ver docs/FUENTES.md):

Configuración (~/.config/pocketalfred/fuentes.json, 600):

    {"fuentes": [{"nombre": "correo", "adaptador": "imap",
                  "servidor": "imap.example.com", "puerto": 993, "usuario": "persona@example.com",
                  "buzon": "INBOX", "secreto": "pocketalfred-correo"}]}

- La contraseña (o el token OAuth2) NO va en ese fichero ni en el entorno de Hermes: se pide al
  llavero (Secret Service por D-Bus, `secret-tool lookup servicio <secreto>`) o, si no hay
  llavero, a un fichero 600 fuera de ~/.hermes que solo lee este proceso. Alfred no tiene
  ninguna herramienta que lo lea, y el servidor no lo devuelve nunca.
- `imaplib.IMAP4_SSL` con `ssl.create_default_context()` (verificación de certificado y nombre
  activadas), nunca IMAP sin TLS ni STARTTLS opcional.
- Solo lectura: `EXAMINE` (no `SELECT`), `UID SEARCH SINCE <fecha>` y `UID FETCH <uid>
  (RFC822.SIZE BODY.PEEK[])`: PEEK para no marcar como leído. Nada de STORE, COPY, MOVE,
  EXPUNGE ni APPEND.
- `listar(limite)`: los últimos UID (con UIDVALIDITY en la referencia, para que un buzón
  recreado no mezcle ids), su INTERNALDATE y RFC822.SIZE. `obtener(ref)`: si el tamaño pasa de
  carpeta.MAX_FICHERO, "demasiado_grande" sin descargarlo; si no, los bytes y el mismo análisis
  que el adaptador carpeta (`Carpeta.correo`).
- Tiempo máximo por conexión (`timeout=` del socket) y un solo intento: si falla,
  "no_disponible", sin reintentos en bucle que gasten batería.
- Alternativa más simple y que no mete red en este servidor: un sincronizador aparte
  (mbsync/fetchmail con su propia configuración) que deja los .eml en
  ~/.local/share/pocketalfred/fuentes/correo/, y usar el adaptador carpeta tal cual.
"""
from . import Adaptador


class Imap(Adaptador):
    nombre = "imap"
    disponible = False
