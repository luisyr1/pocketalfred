"""Adaptador "carpeta": elementos sueltos en $XDG_DATA_HOME/pocketalfred/fuentes/<fuente>/.

Lee dos formatos:

    *.eml    un correo (RFC 5322, como lo guarda cualquier cliente o `fetchmail`). Esquema correo.
    *.json   {"tipo": "mensaje" | "web" | "correo", "de": "...", "fecha": "ISO 8601",
              "titulo": "...", "asunto": "...", "texto": "..."}; solo "texto" es obligatorio.
              Esquema el de "tipo" (por defecto mensaje).

Lo demás (ficheros ocultos, otras extensiones, subcarpetas) no se lista.

Defensas:
- La carpeta de la fuente no puede ser un enlace simbólico y tiene que ser del usuario.
- Los ficheros se abren relativos a la carpeta ya abierta (dir_fd) y con O_NOFOLLOW: un enlace
  simbólico dentro de la carpeta (por ejemplo a ~/.hermes/auth.json) no se sigue ni se lista.
  Solo ficheros normales del mismo usuario.
- Como mucho MAX_FICHERO bytes: lo que pase de ahí es "demasiado_grande" y no se lee.
- Bytes nulos o texto con mucho carácter de control: "binario". No se manda al lector.
- Del correo solo va al lector: De, Fecha, Asunto, los tipos MIME de los adjuntos (no sus
  nombres ni su contenido) y el cuerpo de texto (o el HTML sin etiquetas, sin script ni style).
"""
import datetime as dt
import email
import email.policy
import email.utils
import html.parser
import json
import os
import re
import stat

from . import Adaptador, Contenido, Ilegible, Ref

MAX_FICHERO = 4 * 1024 * 1024
MAX_TEXTO = 30000            # caracteres: lo mismo que admite el lector (leer.MAX_ENTRADA)
MAX_CABECERA = 300
MAX_ADJUNTOS = 10
NOMBRE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._@+ -]{0,200}\.(eml|json)$")
MIME = re.compile(r"^[a-z0-9][a-z0-9.+-]{0,40}/[a-z0-9][a-z0-9.+-]{0,60}$")
DOMINIO = re.compile(r"^(?=.{4,100}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}$")
CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]")
ESQUEMAS_JSON = ("mensaje", "web", "correo")


def limpia(s, maximo=None):
    s = CONTROL.sub("", str(s or "")).replace("\r\n", "\n").replace("\r", "\n")
    return s[:maximo] if maximo else s


def parece_binario(texto):
    """Más de un 2 % de caracteres de control o de sustitución (U+FFFD) en una muestra."""
    muestra = texto[:20000]
    if not muestra:
        return False
    raros = len(CONTROL.findall(muestra)) + muestra.count("�")
    return raros / len(muestra) > 0.02


def dominio_de(remitente):
    _, addr = email.utils.parseaddr(remitente or "")
    if addr.count("@") != 1:
        return None
    d = addr.rsplit("@", 1)[1].strip().lower().rstrip(".")
    return d if DOMINIO.match(d) else None


def fecha_de(valor):
    """Fecha de una cabecera Date (RFC 5322) o de un ISO 8601 con zona; si no, None."""
    if not valor:
        return None
    valor = str(valor).strip()
    d = None
    try:
        d = dt.datetime.fromisoformat(valor.replace("Z", "+00:00"))
    except ValueError:
        try:
            d = email.utils.parsedate_to_datetime(valor)
        except (TypeError, ValueError, IndexError):
            return None
        if d is not None and d.tzinfo is None:
            d = d.replace(tzinfo=dt.timezone.utc)   # "-0000": UTC sin zona local conocida
    if d is None or d.tzinfo is None:
        return None
    return d if 1990 <= d.year <= 2100 else None


class SinEtiquetas(html.parser.HTMLParser):
    """Texto de un HTML: sin etiquetas, sin script/style y sin comentarios (texto oculto)."""

    OCULTOS = ("script", "style", "head", "title", "template", "noscript")

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.partes, self.dentro = [], 0

    def handle_starttag(self, tag, attrs):
        if tag in self.OCULTOS:
            self.dentro += 1
        elif tag in ("br", "p", "div", "li", "tr", "h1", "h2", "h3"):
            self.partes.append("\n")

    def handle_endtag(self, tag):
        if tag in self.OCULTOS and self.dentro:
            self.dentro -= 1

    def handle_data(self, data):
        if not self.dentro:
            self.partes.append(data)


def sin_etiquetas(h):
    p = SinEtiquetas()
    try:
        p.feed(h)
        p.close()
    except Exception:  # noqa: BLE001 - un HTML roto no debe tumbar el servidor
        pass
    return re.sub(r"\n\s*\n+", "\n\n", "".join(p.partes)).strip()


def recorta(texto):
    texto = texto.strip()
    if len(texto) > MAX_TEXTO:
        return texto[:MAX_TEXTO], True
    return texto, False


class Carpeta(Adaptador):
    nombre = "carpeta"
    disponible = True

    def __init__(self, fuente, datos, opciones=None):
        super().__init__(fuente, datos, opciones)
        self.dir = os.path.join(datos, "fuentes", fuente)
        self.ignorados = 0

    # -- carpeta --------------------------------------------------------------------------

    def abre_dir(self):
        """fd de la carpeta de la fuente, o None. No sigue enlaces simbólicos."""
        try:
            st = os.lstat(self.dir)
        except OSError:
            return None
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
            return None
        try:
            return os.open(self.dir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        except OSError:
            return None

    def comprueba(self):
        fd = self.abre_dir()
        if fd is None:
            return "no_existe" if not os.path.lexists(self.dir) else "no_valida"
        os.close(fd)
        return None

    def listar(self, limite):
        fd = self.abre_dir()
        if fd is None:
            return []
        refs = []
        self.ignorados = 0
        try:
            with os.scandir(fd) as it:
                for e in it:
                    if e.name.startswith(".") or not NOMBRE.match(e.name):
                        self.ignorados += 1
                        continue
                    try:
                        st = e.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
                        self.ignorados += 1   # enlaces simbólicos, fifos, ficheros ajenos
                        continue
                    refs.append(Ref(e.name, st.st_mtime, st.st_size))
        finally:
            os.close(fd)
        refs.sort(key=lambda r: (-r.mtime, r.ref))
        return refs[:limite]

    # -- elemento -------------------------------------------------------------------------

    def lee_bytes(self, nombre):
        if not isinstance(nombre, str) or not NOMBRE.match(nombre):
            raise Ilegible("no_es_fichero")
        dfd = self.abre_dir()
        if dfd is None:
            raise Ilegible("no_disponible")
        try:
            try:
                fd = os.open(nombre, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dfd)
            except OSError:
                raise Ilegible("no_es_fichero") from None
        finally:
            os.close(dfd)
        try:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
                raise Ilegible("no_es_fichero")
            if st.st_size > MAX_FICHERO:
                raise Ilegible("demasiado_grande")
            with os.fdopen(fd, "rb") as f:
                fd = None
                datos = f.read(MAX_FICHERO + 1)
        finally:
            if fd is not None:
                os.close(fd)
        if len(datos) > MAX_FICHERO:
            raise Ilegible("demasiado_grande")
        if not datos.strip():
            raise Ilegible("vacio")
        if b"\x00" in datos[:65536]:
            raise Ilegible("binario")
        return datos, st

    def obtener(self, ref):
        datos, st = self.lee_bytes(ref)
        respaldo = dt.datetime.fromtimestamp(st.st_mtime).astimezone()
        if ref.endswith(".eml"):
            return self.correo(datos, respaldo)
        return self.json(datos, respaldo)

    def correo(self, datos, respaldo):
        try:
            msg = email.message_from_bytes(datos, policy=email.policy.default)
        except Exception:  # noqa: BLE001
            raise Ilegible("formato") from None

        def cabecera(n):
            try:
                v = msg.get(n)
            except Exception:  # noqa: BLE001 - cabeceras mal codificadas
                return ""
            return limpia(v, MAX_CABECERA).replace("\n", " ").strip() if v else ""

        de, fecha, asunto = cabecera("From"), cabecera("Date"), cabecera("Subject")
        if not (de or asunto or msg.get_payload()):
            raise Ilegible("formato")
        cuerpo = ""
        try:
            parte = msg.get_body(preferencelist=("plain", "html"))
        except Exception:  # noqa: BLE001
            parte = None
        if parte is not None:
            try:
                cuerpo = parte.get_content()
            except Exception:  # noqa: BLE001 - juego de caracteres desconocido
                carga = parte.get_payload(decode=True) or b""
                cuerpo = carga.decode("utf-8", errors="replace")
            if not isinstance(cuerpo, str):
                cuerpo = ""
            if parte.get_content_subtype() == "html":
                cuerpo = sin_etiquetas(cuerpo)
        cuerpo = cuerpo.replace("\r\n", "\n")
        if parece_binario(cuerpo):
            raise Ilegible("binario")
        cuerpo = limpia(cuerpo)
        adjuntos = []
        try:
            for a in msg.iter_attachments():
                t = (a.get_content_type() or "").lower()
                adjuntos.append(t if MIME.match(t) else "application/octet-stream")
                if len(adjuntos) >= MAX_ADJUNTOS:
                    break
        except Exception:  # noqa: BLE001
            pass
        if not (cuerpo.strip() or asunto):
            raise Ilegible("vacio")
        lineas = [f"De: {de}" if de else "De: (sin remitente)", f"Fecha: {fecha}" if fecha else "",
                  f"Asunto: {asunto}" if asunto else "",
                  f"Adjuntos: {', '.join(adjuntos)}" if adjuntos else ""]
        texto, recortado = recorta("\n".join(x for x in lineas if x) + "\n\n" + cuerpo)
        return Contenido("correo", texto, fecha_de(fecha) or respaldo, dominio_de(de), adjuntos,
                         len(datos), recortado)

    def json(self, datos, respaldo):
        try:
            d = json.loads(datos.decode("utf-8"))
        except (UnicodeDecodeError, ValueError, RecursionError):
            raise Ilegible("formato") from None
        if not isinstance(d, dict):
            raise Ilegible("formato")
        esquema = d.get("tipo", "mensaje")
        if esquema not in ESQUEMAS_JSON:
            raise Ilegible("formato")
        campos = {}
        for k in ("de", "fecha", "titulo", "asunto", "texto"):
            v = d.get(k)
            if v is None:
                continue
            if not isinstance(v, str):
                raise Ilegible("formato")
            campos[k] = v
        cuerpo = limpia(campos.get("texto", "")).strip()
        if not cuerpo:
            raise Ilegible("vacio")
        if parece_binario(cuerpo):
            raise Ilegible("binario")
        cab = []
        for k, etiqueta in (("de", "De"), ("fecha", "Fecha"), ("asunto", "Asunto"), ("titulo", "Título")):
            if campos.get(k):
                cab.append(f"{etiqueta}: {limpia(campos[k], MAX_CABECERA).replace(chr(10), ' ').strip()}")
        texto, recortado = recorta("\n".join(cab) + ("\n\n" if cab else "") + cuerpo)
        return Contenido(esquema, texto, fecha_de(campos.get("fecha")) or respaldo,
                         dominio_de(campos.get("de")), (), len(datos), recortado)
