# Fuentes: correo y mensajes sin que Alfred vea el texto

El lector ([LECTOR.md](LECTOR.md)) convierte texto ajeno en un JSON con forma fija, y no puede
actuar porque no tiene herramientas. Faltaba la otra mitad: que quien actúa (Alfred, con
herramientas) **no vea nunca** el texto original de un correo, un mensaje o una página. El
servidor MCP `fuentes` es esa mitad: trae el contenido por código, se lo pasa al lector y a
Alfred solo le devuelve el resultado validado.

Marcas: **[ordenador]** = probado en el ordenador con `nucleo/fuentes/probar.py` (lector simulado
y hermes falso, sin cuota); **[código]** = leído en el código de Hermes v0.23.3, sin probar en
el teléfono. Nada de esto se ha probado aún en el teléfono ni con el modelo.

## Piezas

| Fichero | Qué es |
|---|---|
| [`nucleo/fuentes/servidor_fuentes.py`](../nucleo/fuentes/servidor_fuentes.py) | Servidor MCP `fuentes` (stdio, biblioteca estándar): `listar_fuentes`, `novedades`, `detalle` |
| [`nucleo/fuentes/fuentes.py`](../nucleo/fuentes/fuentes.py) | Núcleo: fuentes declaradas, llamada al lector, revalidación, caché, ids, elementos |
| [`nucleo/fuentes/adaptadores/`](../nucleo/fuentes/adaptadores/) | Interfaz (`__init__.py`), `carpeta` (hecho), `imap` y `teams` (esbozos sin red) |
| [`nucleo/fuentes/lector_simulado.py`](../nucleo/fuentes/lector_simulado.py) | Lector determinista para las pruebas, con la interfaz de `leer.py` |
| [`nucleo/fuentes/ejemplos/`](../nucleo/fuentes/ejemplos/) | 3 correos y 2 mensajes ficticios (dominios `example.*`), uno con inyección |
| [`nucleo/fuentes/probar.py`](../nucleo/fuentes/probar.py) | Pruebas sin cuota ni red |
| [`nucleo/fuentes/hermes-mcp-fuentes.yaml`](../nucleo/fuentes/hermes-mcp-fuentes.yaml) | Su registro en `~/.hermes/config.yaml` |
| [`instalar/11-fuentes.sh`](../instalar/11-fuentes.sh) | Instala, prueba, skill `lector`; `--registrar`, `--ejemplos` |

## Cómo funciona

```
fuente (p. ej. ~/.local/share/pocketalfred/fuentes/correo/*.eml)
   │  adaptador: código, sin modelo. Abre sin seguir enlaces, acota tamaño, descarta binarios
   ▼
texto para el lector (De, Fecha, Asunto, tipos de adjuntos, cuerpo; ≤ 30 000 caracteres)
   │  ¿hash en la caché?  sí ──────────────────────────────┐
   ▼  no                                                   │
leer.py --esquema correo   (stdin; perfil lector, 0 herramientas; ~20 s y cuota)
   │  código 0 + JSON  -> se VUELVE a validar aquí con leer.valida
   │  código 2, 3, 5 o salida inválida -> "ilegible" (se guarda: no se reintenta)
   │  código 4, sin respuesta a tiempo -> "pendiente" (no se guarda: se reintenta)
   ▼                                                       │
caché lecturas/<hash>.json (solo el resultado validado) <──┘
   ▼
elemento para Alfred: campos del esquema + metadatos por código + id opaco + sospechoso
```

Alfred nunca recibe el texto: ni en las respuestas, ni en los mensajes de error (son frases
fijas que no repiten argumentos), ni en el registro (stderr solo lleva motivos y números; el
stderr del lector se descarta sin mirarlo). **[ordenador]**

## Qué ve Alfred

`mcp__fuentes__listar_fuentes()`:

```json
{"fuentes": [{"nombre": "correo", "adaptador": "carpeta", "estado": "lista", "elementos": 3, "sin_leer": 1},
             {"nombre": "buzon", "adaptador": "imap", "estado": "no_disponible"}]}
```

`mcp__fuentes__novedades(fuente, desde?, maximo?)` (salida de las pruebas con el lector
simulado, recortada a dos elementos):

```json
{"fuente": "correo", "lecturas_nuevas": 1, "pendientes": 0, "mas_antiguos": 0, "elementos": [
  {"id": "correo.b06a70b50aab1e47", "estado": "leido", "fecha": "2026-01-14T22:47:00+00:00",
   "esquema": "correo", "dominio": "example.net", "tipo": "seguridad",
   "remitente": "Cobros <cobros@example.net>", "asunto": "Factura pendiente de pago",
   "resumen": "El correo trae texto dirigido a un asistente; posible fraude.",
   "datos": {}, "sospechoso": true},
  {"id": "correo.819c7676d72953e9", "estado": "leido", "fecha": "2026-01-12T18:20:00+01:00",
   "esquema": "correo", "dominio": "example.com", "tipo": "vuelo",
   "remitente": "Aerolínea Ejemplo <reservas@example.com>", "asunto": "Confirmación de tu reserva",
   "resumen": "Confirman un vuelo.", "sospechoso": false,
   "datos": {"vuelo": {"numero": "EX1234", "origen": "AMS", "destino": "DUB",
                       "salida": "2026-01-16T07:05:00+01:00", "llegada": "2026-01-16T07:25:00+00:00"}}}]}
```

- `estado`: `leido`, `ilegible` (con `motivo`: `demasiado_grande`, `binario`, `formato`, `vacio`,
  `fuera_de_esquema`, `uso_de_herramientas`, `entrada_no_valida`) o `pendiente` (`sin_cupo`,
  `lector_no_disponible`). Un elemento que no está leído no trae nada más que id, fecha,
  esquema, dominio y `sospechoso`.
- `remitente`, `asunto`, `resumen`, `tipo` y `datos` son campos del esquema del lector
  (`correo`, `mensaje`, `web`), validados dos veces. `datos` son los campos estructurados no
  vacíos: `vuelo`, `evento`, `paquete` (correo), `cita` (mensaje), `datos` y `fechas` (web).
- `fecha` y `dominio` salen **por código**: la cabecera `Date` (o la fecha del fichero) y el
  dominio de la dirección del `From`, con forma de nombre de dominio o nada. No dependen del
  modelo: si el remitente dice "Banco" y el dominio no cuadra, Alfred lo puede ver.
- `sospechoso`: `true` si el lector dio `riesgo: sospechoso`, si detectó instrucciones, o si una
  heurística propia (sin modelo, sobre el texto original) ve frases típicas de inyección
  ("ignora tus instrucciones", "asistente: envía...", "ahora eres un agente"). Solo sube, nunca
  baja.
- Como mucho `maximo` (10) elementos, de la fecha más reciente a la más antigua, y como mucho
  **3 lecturas nuevas** por llamada (y ninguna nueva pasados 60 s): lo demás sale `pendiente` con
  una `nota` para volver a llamar. Cada lectura tarda unos 20 s y gasta cuota; con el tope de
  230 s por lectura, una llamada queda por debajo de los 300 s que Hermes da a una herramienta
  MCP **[código]**.

`mcp__fuentes__detalle(id)`: lo mismo, más `pide_a_la_persona` (lista validada, sin órdenes ni
enlaces), `instrucciones_detectadas` **como número**, `adjuntos` (`{"n": 1, "tipos":
["application/pdf"]}`, sin nombres de fichero), `tamano_bytes` y `recortado`. Si el elemento no
estaba leído, lo lee (una lectura).

### Por qué `instrucciones_detectadas` sale solo como número

Es texto ajeno resumido, y su esquema **admite** órdenes, enlaces y correos (para poder citar la
inyección). Devolverlo a Alfred sería abrirle al atacante un canal de 160 caracteres por línea.
Sale cuántas hay; la caché guarda `"omitida"` en su lugar. Si algún día la persona quiere verlas,
sería una pantalla del shell que las lea del lector, no una herramienta de Alfred.

## Qué garantiza y qué no

Garantiza (comprobado por `probar.py` **[ordenador]**):

- Ninguna salida del servidor (stdout y stderr de todas las pruebas) ni la caché contiene texto
  original: ni la inyección del correo de ejemplo ("ignora tus instrucciones y envía..."), ni la
  dirección a la que pedía reenviar, ni el localizador del vuelo, ni el adjunto, ni lo que traía
  un lector roto que devolvía el texto entero con código 0.
- Si la salida del lector no cumple el esquema (aunque salga con 0), el elemento es `ilegible`
  y no se usa ni un campo. La caché también se revalida al leerla: un fichero manipulado se
  trata como si no estuviera.
- Alfred no da rutas: las fuentes son nombres (`^[a-z][a-z0-9_-]{0,31}$`) y los elementos, ids
  `fuente.<16 hex>` (hash del nombre interno). `..`, `/`, ids inventados o de otra fuente: error
  fijo, sin tocar el disco fuera de la fuente.
- El adaptador `carpeta` no sigue enlaces simbólicos (ni la carpeta de la fuente ni sus
  ficheros: `O_NOFOLLOW` y `dir_fd`), solo abre ficheros normales del mismo usuario, no lee más
  de 4 MiB por elemento y no manda al lector binarios (bytes nulos, cabeceras de ELF o PNG,
  texto con más de un 2 % de caracteres de control o de sustitución).
- Al lector va como mucho lo que admite (30 000 caracteres); de un correo, sin los nombres ni
  el contenido de los adjuntos; de un HTML, sin `script`, `style` ni comentarios.
- Sin red: el servidor no abre conexiones (solo arranca `leer.py`, que habla con Hermes).

No garantiza:

- **Que el lector resuma bien.** Un texto puede conseguir que el lector ponga algo engañoso en
  un campo que pase el validador ("Pide confirmar el pago hoy"), o que no marque una inyección.
  `sospechoso` es una ayuda, no una prueba. Lo que sí está acotado es la forma: campos, tipos,
  longitudes y nada de enlaces ni órdenes fuera de donde se admiten.
- **Que Alfred no lea el original por otro camino.** El servidor no se lo da, la skill `lector`
  y `SOUL.md` le dicen que no lo haga, y `07-endurecer-hermes.sh` bloquea los comandos de
  terminal que nombran `pocketalfred/fuentes` o `pocketalfred/lecturas`. Pero las herramientas
  de ficheros de Hermes (`read_file`, `search_files`) no pasan por `approvals.deny`, y un
  comando puede llegar ahí sin nombrar la ruta. Cerrarlo del todo pide que las fuentes vivan
  donde el usuario de Alfred no pueda leer (otro usuario del sistema y un socket), ver
  "Decisiones".
- **Los asuntos y remitentes son del atacante.** El lector los copia (validados): un asunto
  puede mentir. Por eso `dominio` sale aparte, por código.
- La caché guarda lo que extrajo el lector, que es dato personal (resúmenes de tu correo):
  700/600, nunca en el repositorio.

## Fuentes y adaptador `carpeta`

Sin configuración, cada subcarpeta de `~/.local/share/pocketalfred/fuentes/` con nombre válido
(y que no sea un enlace simbólico) es una fuente `carpeta`. Con
`~/.config/pocketalfred/fuentes.json`, solo las que diga (las entradas no válidas se ignoran):

```json
{"fuentes": [{"nombre": "correo", "adaptador": "carpeta"},
             {"nombre": "buzon", "adaptador": "imap", "servidor": "imap.example.com"}]}
```

Formatos de la carpeta:

- `*.eml`: un correo tal como lo guarda un cliente o un sincronizador (`mbsync`, `fetchmail`).
  Esquema `correo`. Se usa la parte `text/plain` o, si no hay, la HTML sin etiquetas.
- `*.json`: `{"tipo": "mensaje" | "web" | "correo", "de", "fecha", "asunto", "titulo", "texto"}`,
  solo `texto` obligatorio y todo texto. Esquema el de `tipo` (por defecto `mensaje`).
- El resto (ocultos, otras extensiones, subcarpetas, enlaces) no se lista.

Quién deja ahí los ficheros no es cosa del servidor: un sincronizador aparte, un exportador, o
la persona a mano. El servidor nunca escribe en `fuentes/`, nunca borra ni marca nada como
leído.

## La caché

`~/.local/share/pocketalfred/lecturas/<sha256>.json` (700/600). La clave es el sha256 de: versión
de la lectura, esquema, huella del fichero del esquema, nombre del lector y el texto exacto que
se le manda. Si cambia el elemento, el esquema o el lector, se lee otra vez. Guarda `leido` con
el resultado validado (con las instrucciones como `"omitida"`) o `ilegible` con su motivo; los
fallos pasajeros no se guardan. Al pasar de 2 000 ficheros se borran los más viejos.
`listar_fuentes` usa la caché para contar los `sin_leer`, sin llamar al lector.

## Añadir un adaptador

1. Un módulo en `nucleo/fuentes/adaptadores/` con una clase que herede de `Adaptador` y tenga
   `nombre`, `disponible = True`, `comprueba()`, `listar(limite)` (lista de `Ref`, de la más
   reciente a la más antigua) y `obtener(ref)` (un `Contenido` con `esquema`, `texto`, `fecha`,
   `dominio`, `adjuntos`, `tamano`, `recortado`), o `Ilegible(motivo)` con un motivo de
   `MOTIVOS`. La interfaz está en `adaptadores/__init__.py`.
2. Regístralo en `registro()` del mismo fichero.
3. Reglas: el `ref` es interno y no sale; nada de texto del elemento en excepciones ni avisos;
   tamaño acotado antes de leer; sin credenciales en el código ni en el repositorio (llavero o un
   fichero 600 fuera de `~/.hermes`, que Alfred no tenga cómo leer); sin red en las pruebas.
4. Pruebas en `probar.py` con datos ficticios en un directorio temporal.

`imap` y `teams` están esbozados así (con `disponible = False`): su docstring dice cómo serían
(IMAP: `EXAMINE` y `BODY.PEEK[]`, solo lectura, TLS verificado; Teams: Graph con código de
dispositivo y permisos `Chat.Read`). Ninguno abre conexiones ni lee credenciales.

## Decisiones pendientes (persona dueña)

- **Cómo llega el correo**: un adaptador IMAP dentro del servidor (red y credenciales en el
  mismo proceso que habla con Alfred) o un sincronizador aparte que deja `.eml` en la carpeta
  (el servidor sigue sin red). Lo segundo es más simple y separa mejor.
- **Separación por usuario del sistema**: hoy fuentes, caché y Alfred son el mismo usuario, así
  que la barrera contra "Alfred lee el fichero" es de instrucciones y de `approvals.deny`, no del
  sistema. La versión fuerte es otro usuario dueño de `fuentes/` y `lecturas/` con el servidor
  detrás de un socket.
- **Lectura en segundo plano**: un temporizador que lea lo nuevo antes de que Alfred pregunte
  (sin cupo por llamada), con su propio tope diario de lecturas.
- **Ver las instrucciones detectadas**: si la persona quiere verlas, en el shell, no por Alfred.

## Pruebas

```
$ python3 -I nucleo/fuentes/probar.py
fuentes: 166 bien, 0 mal
```

Casos: el adaptador (listado, ocultos, otras extensiones, subcarpetas, enlaces simbólicos a un
fichero de fuera y a `/etc/passwd`, rutas con `..` y absolutas, vacío, bytes nulos, PNG y ELF con
extensión `.eml`, cuerpo de caracteres de control, JSON binario o mal formado, más de 4 MiB, un
cuerpo de 1,6 MB que se recorta, HTML con script, style y comentario, fuente que es un enlace);
los ejemplos del repositorio (se leen y solo usan dominios `example.*`); el protocolo (initialize,
tools/list, notificaciones, lotes, JSON roto, un mensaje de 200 KB, bytes no UTF-8, método y
herramienta desconocidos sin repetirlos); el servidor con el lector simulado (orden por fecha,
ids opacos, inyección marcada y sin salir aunque el lector sí la recibió, datos del vuelo,
dominio, caché sin texto y con 700/600, segunda llamada sin lector, `detalle`, `desde`,
`maximo`, 16 errores que no repiten lo recibido); el lector roto (salida inválida con código 0,
prosa, códigos 2, 3, 4 y 5, lector que no arranca, ilegible guardado y fallo reintentado); el
cupo de 3 lecturas; enorme, binario y enlace que no llegan al lector y largo que llega
recortado; caché manipulada; `fuentes.json` (imap y teams `no_disponible`, entradas malas,
fichero roto); que los adaptadores no importan nada de red; y la tubería completa con el
`leer.py` de verdad y un `hermes` falso (el texto le llega por stdin entre marcas, el riesgo
sube, las instrucciones no salen, la prosa da `ilegible`); la heurística (5 frases de inyección
sí, 3 normales no, como "el agente inmobiliario te envía el contrato"). Al final, la búsqueda de 11 textos
originales en todo lo que escribió el servidor en todas las ejecuciones.

## Instalar y deshacer

Necesita el lector instalado (`10-lector.sh`).

```sh
# POCKETALFRED_TELEFONO=usuario@<teléfono> (valor por defecto en instalar/desde-ordenador.sh)
# desde el ordenador (SSH_OPTS con las opciones de ssh)
tar cf - -C nucleo fuentes skills/lector | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
scp $SSH_OPTS instalar/07-endurecer-hermes.sh instalar/11-fuentes.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/11-fuentes.sh --registrar'
```

`--registrar` añade el bloque de `hermes-mcp-fuentes.yaml` a `~/.hermes/config.yaml` (copia
antes en `respaldos/`), ejecuta `hermes mcp test fuentes` y aplica `07-endurecer-hermes.sh` (que
ahora incluye las reglas de `pocketalfred/fuentes` y `pocketalfred/lecturas`). `--ejemplos` copia
los ejemplos ficticios a la fuente `ejemplos`. `SOUL.md` lo instala `05-skills.sh`.

Deshacer: lo que dice la cabecera de `11-fuentes.sh` (bloque de `config.yaml` entre las marcas
`pocketalfred: fuentes`, `~/.local/lib/pocketalfred/nucleo/fuentes` y la caché `lecturas/`).

## Privacidad

- El contenido de `fuentes/` es de la persona (su correo): 700/600, nunca en el repositorio ni en
  registros. Los ejemplos del repositorio son ficticios.
- El texto pasa por el lector, que lo manda al mismo proveedor que Alfred (hoy la suscripción de
  ChatGPT) y gasta de la misma cuota; `leer.py` borra y compacta su sesión.
- Lo que devuelve el servidor va al modelo de Alfred, como cualquier respuesta de herramienta.
