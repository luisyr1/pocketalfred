"""Adaptadores de fuentes de pocketAlfred: traen el contenido ajeno por código, sin modelo.

Un adaptador sabe sacar elementos (un correo, un mensaje, una página) de un sitio y nada más:
no resume, no decide y no habla con Alfred. Lo que devuelve va al lector (nucleo/lector/leer.py)
y solo el resultado del lector sale del servidor de fuentes. Formato y garantías en
docs/FUENTES.md.

Interfaz (lo que el servidor usa de cada adaptador):

    a = Clase(fuente, datos, opciones)   fuente: nombre validado; datos: carpeta de datos de
                                         pocketAlfred; opciones: dict de fuentes.json (o {})
    a.comprueba()   -> None si se puede usar, o un motivo corto ("no_existe", "no_disponible"...)
    a.listar(limite) -> [Ref], de la más reciente a la más antigua, como mucho `limite`
    a.obtener(ref)   -> Contenido, o lanza Ilegible(motivo)

Reglas para quien escriba uno nuevo:
- `Ref.ref` es interno: nunca sale del servidor (los ids que ve Alfred son un hash).
- Nada de texto original en excepciones, avisos ni registros: Ilegible lleva solo un motivo de
  la lista MOTIVOS.
- Sin credenciales en el código ni en el repositorio; sin red en las pruebas.
- Tamaño acotado: leer como mucho lo que se va a usar.
"""

MOTIVOS = ("demasiado_grande", "binario", "formato", "vacio", "no_es_fichero", "no_disponible")


class Ilegible(Exception):
    """El elemento no se puede pasar al lector. Solo lleva un motivo de MOTIVOS."""

    def __init__(self, motivo):
        super().__init__(motivo if motivo in MOTIVOS else "formato")
        self.motivo = motivo if motivo in MOTIVOS else "formato"


class Ref:
    """Un elemento listado: referencia interna, fecha aproximada (epoch) y tamaño en bytes."""
    __slots__ = ("ref", "mtime", "tamano")

    def __init__(self, ref, mtime, tamano):
        self.ref, self.mtime, self.tamano = ref, mtime, tamano


class Contenido:
    """Lo que se le pasa al lector y los metadatos que se sacan por código (sin modelo).

    esquema   correo, mensaje o web (nucleo/lector/esquemas/)
    texto     texto para el lector (ya recortado a lo que admite)
    fecha     datetime con zona, o None
    dominio   dominio del remitente si se pudo sacar de forma determinista, o None
    adjuntos  lista de tipos MIME validados (sin nombres de fichero)
    tamano    bytes del elemento original
    recortado True si el texto se recortó
    """
    __slots__ = ("esquema", "texto", "fecha", "dominio", "adjuntos", "tamano", "recortado")

    def __init__(self, esquema, texto, fecha=None, dominio=None, adjuntos=(), tamano=0, recortado=False):
        self.esquema, self.texto, self.fecha, self.dominio = esquema, texto, fecha, dominio
        self.adjuntos, self.tamano, self.recortado = list(adjuntos), tamano, recortado


class Adaptador:
    nombre = ""
    disponible = False

    def __init__(self, fuente, datos, opciones=None):
        self.fuente, self.datos, self.opciones = fuente, datos, opciones or {}

    def comprueba(self):
        return None if self.disponible else "no_disponible"

    def listar(self, limite):
        raise Ilegible("no_disponible")

    def obtener(self, ref):
        raise Ilegible("no_disponible")


def registro():
    """Nombre -> clase. Importado aquí para que cada adaptador sea un módulo aparte."""
    from . import carpeta, imap, teams
    return {"carpeta": carpeta.Carpeta, "imap": imap.Imap, "teams": teams.Teams}
