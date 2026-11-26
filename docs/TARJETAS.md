# Tarjetas: formato y tipos

Una tarjeta es un fichero JSON en `~/.local/share/pocketalfred/tarjetas/`
(`$XDG_DATA_HOME/pocketalfred/tarjetas/`, directorio 700, ficheros 600). La crea
el núcleo con la herramienta `crear_tarjeta` del servidor MCP
(`nucleo/servidor_mcp.py`) y el shell la pinta en Inicio con un componente por
tipo (`shell/componentes/Tarjeta*.qml`). El shell no escribe ni borra
tarjetas: lo que la persona hace con ellas (deslizar para descartar o
conservar, responder una invitación) lo pide al puente con un fichero en
`$XDG_RUNTIME_DIR/pocketalfred/acciones/`, y es el puente el que toca el JSON;
ver [Deslizar, archivo y señales](#deslizar-archivo-y-señales). La excepción es
`aviso`, que no la crea el núcleo sino el ayudante de la sesión propia
(`sesion/ayudante.py`) a partir de una notificación; ver [`aviso`](#aviso) y
`docs/SESION.md`.

Una tarjeta con hora propia (vuelo, reunión, invitación, programada, paquete)
aparece también en Tu día; ver `docs/DIA.md`.

Los ejemplos de este documento y de `shell/ejemplos/` son ficticios.

## Sobre común (versión 1)

```json
{
  "version": 1,
  "tipo": "vuelo",
  "titulo": "Vuelo a Oslo",
  "creada": "2026-01-15T20:00:00+01:00",
  "caduca": "2026-01-16T09:30:00+01:00",
  "fijada": false,
  "campos": { }
}
```

| Clave | Quién la pone | Notas |
|---|---|---|
| `version` | servidor | Siempre 1 |
| `tipo` | modelo | Uno de la lista cerrada (abajo) |
| `titulo` | modelo | Texto, 1 a 120 caracteres |
| `creada`, `caduca` | servidor | ISO 8601 con zona; `caduca` sale de `caduca_en_minutos` (1 a 10080) |
| `fijada` | modelo | `true` solo si la persona pide conservarla; no caduca |
| `campos` | modelo | Lista cerrada por tipo, salvo en `nota` |

Reglas del servidor, iguales para todos los tipos:

- El nombre del fichero lo genera el servidor (`<fecha UTC>-<tipo>-<azar>.json`);
  el modelo nunca da rutas. Escritura atómica (temporal oculto y `rename`).
- Textos de hasta 500 caracteres, listas de hasta 10 elementos, 24 claves por
  objeto, tres niveles de anidado, 16 KiB por tarjeta y 200 tarjetas en el
  directorio. Sin caracteres de control.
- Una clave que no es del tipo se rechaza, y el error dice cuáles se admiten.
  Falta un obligatorio: error con lo que se espera.
- Un valor vacío (`""`, `null`, `[]`) cuenta como "sin dato" y no se guarda.
- Fechas: ISO 8601 con fecha, hora **y zona** (`2026-01-16T07:05:00+01:00` o
  `...Z`). Sin zona o sin hora se rechaza. Se guardan normalizadas.
- Pares que deben ir en orden: `inicio`/`fin`, `embarque`/`salida`,
  `salida`/`llegada`, `franjaInicio`/`franjaFin`.

En el shell, una tarjeta no fijada desaparece al llegar `caduca`. Orden, en
tres grupos:

1. las fijadas;
2. las que esperan una decisión de la persona: toda `aprobacion` y la
   `invitacion` sin responder (`respuesta` vacía o `pendiente`, y sin respuesta
   dada en el shell). Al responder una invitación en el shell, baja al grupo 3
   en el momento;
3. el resto.

Dentro de cada grupo, la que antes caduca primero (`AlmacenTarjetas.espera`,
`grupo` y `recoloca`). Un tipo sin
componente propio se pinta con `TarjetaGenerica.qml` (título, `texto` y pares
sencillos).

## Tipos

En las tablas, **sí** marca los obligatorios. "texto" es texto de hasta 500
caracteres y "fecha", fecha ISO 8601 con zona.

### `vuelo`

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `vuelo` | texto | | Código del vuelo (`XX 1234`) |
| `estado` | texto | | `en hora`, `retrasado 20 min`, `embarcando`, `cancelado`... |
| `origen` | texto | sí | Código del aeropuerto de salida (`VIE`) |
| `ciudadOrigen` | texto | | Ciudad de salida |
| `destino` | texto | sí | Código del aeropuerto de llegada (`OSL`) |
| `ciudadDestino` | texto | | Ciudad de llegada |
| `salida` | fecha | sí | Hora de salida |
| `llegada` | fecha | | Hora de llegada |
| `embarque` | fecha | | Hora de embarque |
| `terminal` | texto | | `T4` |
| `puerta` | texto | | `B12` |
| `asiento` | texto | | `14C` |

En pantalla: horas en la zona de cada aeropuerto (la que trae el texto ISO),
día relativo en la cabecera ("mañana"), píldora de estado (ámbar si habla de
retraso, cancelación o desvío; lima si toca embarcar), avance del avión entre
salida y llegada, y celdas solo para los datos que hay. La celda en lima es el
embarque si se sabe; si no, la salida.

Ejemplo: `shell/ejemplos/vuelo.json`.

### `reunion`

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `inicio` | fecha | sí | Inicio |
| `fin` | fecha | | Fin |
| `lugar` | texto | | Sala o enlace corto |
| `datos` | lista de `{valor, texto}` | | Hasta 3 cifras (`{"valor": "3", "texto": "temas abiertos"}`) |
| `accion` | texto | | Texto del botón |

Tarjeta clara (destacada) con la cuenta "en 2 h 30 min". Para una reunión
propia ya decidida; si alguien invita y falta responder, es `invitacion`.
Ejemplo: `shell/ejemplos/reunion.json`.

### `aprobacion`

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `importe` | texto | | Con moneda (`238 €`) |
| `detalle` | texto | | Quién espera y por qué |
| `accion` | texto | | Texto del botón (`Aprobar`) |

Ejemplo: `shell/ejemplos/aprobacion.json`.

### `invitacion`

Alguien invita a la persona a un evento de calendario y falta responder. El
título de la tarjeta es el nombre del evento.

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `de` | texto | sí | Quién invita (nombre de pila) |
| `inicio` | fecha | sí | Inicio del evento |
| `fin` | fecha | | Fin del evento |
| `lugar` | texto | | Sala, sitio o "videollamada" |
| `choca` | texto | | Con qué choca ese día (`Dentista 10:30`); se omite si no choca |
| `respuesta` | opción | | `pendiente` (por defecto), `aceptada`, `quiza`, `rechazada` |

En pantalla: borde y cabecera en ámbar mientras espera respuesta, franja grande
(`10:00–11:00`), día y lugar, aviso ámbar si choca, y tres botones: Aceptar,
Quizá y Rechazar. Al pulsar, la tarjeta cambia a la vista (píldora "Aceptada",
"Quizá" o "Rechazada"; borde lima si se acepta; título tachado si se rechaza),
dice "sin enviar" y ofrece "Cambiar". El shell la muestra al momento
(`AlmacenTarjetas.locales`) y pide al puente la acción `responder`, que la
guarda en el propio JSON (`campos.respuesta`), así que sobrevive a reiniciar el
shell. **No se envía nada fuera del teléfono**: "sin enviar" quiere decir eso.

```json
{
  "version": 1, "tipo": "invitacion", "titulo": "Revisión del plan de lanzamiento",
  "creada": "2026-01-15T09:00:00+01:00", "caduca": "2026-01-17T11:00:00+01:00", "fijada": false,
  "campos": { "de": "Noa", "inicio": "2026-01-17T10:00:00+01:00", "fin": "2026-01-17T11:00:00+01:00",
              "lugar": "Sala 2", "choca": "Dentista 10:30" }
}
```

### `programada`

Algo que no se puede publicar ni contar antes de una fecha: un anuncio, un
artículo, una noticia con fecha de salida.

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `asunto` | texto | sí | Qué se publicará o contará |
| `desde` | fecha | sí | Desde cuándo se puede publicar o contar |
| `borrador` | texto | | Estado del borrador (`borrador al 80 %`) |
| `progreso` | entero 0-100 | | Porcentaje del borrador; si falta, se lee del texto de `borrador` |
| `notas` | lista de textos | | Notas cortas (se ven 3); un texto suelto se guarda como lista de uno |

En pantalla, una cuenta atrás viva con su propio reloj: un tic por minuto,
alineado al minuto que falta, y uno por segundo solo en los últimos 10 minutos
(`09:41`). No redibuja la escena más de lo que cambia el texto. Tres aspectos:

- **lejos** (más de 1 h): oscura, cuenta en lima (`3 h 12 min`);
- **cerca** (1 h o menos): borde, cabecera y cuenta en ámbar;
- **libre**: tarjeta clara, "Ya se puede publicar" y la hora desde la que se
  puede. El reloj se para.

Barra de progreso del borrador y notas con viñeta.

```json
{
  "version": 1, "tipo": "programada", "titulo": "Anuncio del cambio de oficina",
  "creada": "2026-01-15T09:00:00+01:00", "caduca": "2026-01-15T15:00:00+01:00", "fijada": false,
  "campos": { "asunto": "Anuncio del cambio de oficina", "desde": "2026-01-15T13:00:00+01:00",
              "borrador": "borrador al 80 %", "progreso": 80,
              "notas": ["Faltan las fotos del sitio nuevo", "Repasar las fechas de la mudanza"] }
}
```

Compatibilidad: este tipo se llamó antes `embargo`, con los campos `producto` y
`levanta`. El servidor ya no lo crea, pero el shell sigue pintando con este
mismo componente una tarjeta antigua guardada con ese tipo (y la sigue poniendo
en Tu día).

### `paquete`

Un envío en camino.

| Campo | Clase | Obl. | Qué es |
|---|---|---|---|
| `contenido` | texto | sí | Qué es |
| `remitente` | texto | | Quién lo envía |
| `estado` | opción | sí | `preparado`, `en_reparto` o `entregado` (se acepta `en reparto`) |
| `franjaInicio` | fecha | | Inicio de la franja de entrega |
| `franjaFin` | fecha | | Fin de la franja |
| `paradas` | entero 0-999 | | Paradas que faltan antes de la tuya, si se sabe |

En pantalla: franja grande (`10:00–14:00`, "llega hoy"), celda con las paradas
(en lima si quedan dos o menos) y los tres pasos en una línea, con el actual
marcado. Entregado: borde lima y "Entregado".

```json
{
  "version": 1, "tipo": "paquete", "titulo": "Pedido de Tienda Ejemplo",
  "creada": "2026-01-15T09:00:00+01:00", "caduca": "2026-01-15T15:00:00+01:00", "fijada": false,
  "campos": { "contenido": "Funda y cargador para el teléfono", "remitente": "Tienda Ejemplo (tienda.example.com)",
              "estado": "en_reparto", "franjaInicio": "2026-01-15T10:00:00+01:00",
              "franjaFin": "2026-01-15T14:00:00+01:00", "paradas": 4 }
}
```

### `aviso`

Una notificación de una app (`org.freedesktop.Notifications`) convertida en
tarjeta. Solo existe en la sesión propia: la escribe `sesion/ayudante.py`, que
es el servidor de notificaciones de la sesión. El fichero se llama
`<fecha UTC>-aviso-<id>-<azar>.json`.

| Campo | Clase | Qué es |
|---|---|---|
| `id` | entero | Id de la notificación en el bus |
| `app` | texto (60) | Nombre de la app que la manda |
| `cuerpo` | texto (500) | Cuerpo, como texto plano (sin marcado) |
| `urgencia` | opción | `baja`, `normal` o `critica` |
| `acciones` | lista de `{clave, texto}` | Hasta 3 botones (sin la acción `default`) |
| `tocar` | sí/no | La app ofrece acción `default`: tocar el texto la ofrece (con confirmación) |

El título es el resumen de la notificación (o la app). Caducidad:

- si la app da un tiempo, ese (al menos 5 s);
- si deja el de por defecto (-1): `baja` 1 h, `normal` 6 h, `critica` 24 h;
- si pide "no caducar" (0): una semana, el máximo de `crear_tarjeta`;
- con la pista `transient`, 5 min como mucho.

Como mucho 30 avisos a la vez (el más antiguo se cierra). En pantalla:
etiqueta "aviso · app", borde y etiqueta en ámbar si es `critica`, título (2
líneas) y cuerpo (4) en texto plano, los botones de la app (el primero en lima,
o en ámbar si es crítica) y "Cerrar".

El ciclo, sin que el shell escriba tarjetas:

- **Caduca** o la app la cierra (`CloseNotification`): el ayudante borra la
  tarjeta y emite `NotificationClosed` (motivo 1 o 3).
- **Cerrar** (el botón, o deslizar la tarjeta a la izquierda): el shell deja
  `{"id": 3, "accion": "cerrar"}` en `$XDG_RUNTIME_DIR/pocketalfred/avisos/`
  (buzón 700, en memoria); el ayudante borra la tarjeta y emite
  `NotificationClosed` (2). **Cerrar nunca invoca una acción** de la
  notificación, tampoco la de por defecto.
- **Un botón de la app** (o tocar el texto, si tiene acción `default`): la
  tarjeta cambia sus botones por una confirmación de un toque, «¿Aplicar
  «MTP»?» con «Aplicar» y «No» (se retira sola a los 8 s). Solo «Aplicar» deja
  `{"id": 3, "accion": <clave>, "confirmada": true}`; el ayudante emite
  `ActionInvoked`, borra la tarjeta y emite `NotificationClosed` (2). Una
  notificación `resident` sigue tras la acción. El ayudante no invoca ninguna
  acción que no llegue con `"confirmada": true` (`decide_respuesta` en
  `sesion/ayudante.py`; pruebas en `sesion/probar_avisos.py`).
- **Alguien borra la tarjeta** (el núcleo, la persona): cuenta como descartada.
- Al arrancar, el ayudante borra los avisos que quedaran de una sesión anterior
  (sus notificaciones ya no existen); al salir, cierra todas.

Por qué la confirmación: algunas notificaciones del sistema llevan acciones con
efecto real. La de modo USB de postmarketOS («USB Developer mode», con
Tethering, Charging y MTP) cambia la función USB del teléfono; un toque sin
querer al cerrar o deslizar la tarjeta dejó una vez el teléfono sin red USB.

El contenido de una notificación es dato personal: vive en la tarjeta (600) y
en ningún registro. El ayudante anota solo id, urgencia y tiempos, salvo con
`--registrar-contenido` (depuración).

**`crear_tarjeta` no ofrece `aviso`**, y el servidor lo rechaza (caso "aviso
desde el modelo" en `nucleo/probar_mcp.py`). Motivos:

- detrás de un aviso hay una notificación viva en el bus; una tarjeta del
  modelo no tendría ninguna, y sus botones no harían nada;
- el modelo podría hacerse pasar por una app (`app: "Banco"`) con el aspecto de
  un aviso del sistema. Lo que diga el modelo va en sus propios tipos, que se
  ven como suyos;
- para "recuérdame X" o "esto ha pasado" ya están `nota` y los tipos con datos.

### `nota`

El único tipo abierto: `texto` y pares clave/valor sencillos (texto, número o
sí/no; ni listas ni objetos). Claves con letras, cifras y `_`, hasta 32.
Ejemplo: `shell/ejemplos/nota.json`.

## Probar sin núcleo

```sh
cd shell
python3 -I ejemplos/poner_ejemplo.py ejemplos/programada.json   # fechas desplazadas a hoy
python3 -I ejemplos/poner_ejemplo.py ejemplos/invitacion.json --caduca-en 60
./lanzar.sh --ventana --simulado
./lanzar.sh --ventana --simulado --desplazar fin --captura x.png --salir-tras 6
```

`poner_ejemplo.py` desplaza todas las fechas del ejemplo para que `creada` sea
ahora, así que la publicación programada queda libre unas horas después y el paquete llega hoy.

## Deslizar, archivo y señales

En Inicio cada tarjeta sigue al dedo en horizontal (`Deslizable.qml`):

- **a la izquierda, descartar**: fondo coral con aspa; pasado un tercio del
  ancho (o con un gesto rápido) se enciende y al soltar la tarjeta sale volando
  y se pliega. Abajo aparece "Descartada · al archivo" con **Deshacer** durante
  5 segundos.
- **a la derecha, conservar** (o soltar, si ya estaba fijada): fondo lima con
  rombo; la tarjeta vuelve a su sitio y queda `fijada: true` (no caduca).
- En un `aviso` solo hay izquierda, que lo cierra (el ayudante cierra la
  notificación); no va al archivo.

El arrastre solo empieza dentro de la tarjeta, fuera de las franjas de los
bordes de la pantalla, que son para cambiar de pantalla (`docs/DIA.md`).

El shell deja cada acción como `acciones/<id>.json` en
`$XDG_RUNTIME_DIR/pocketalfred/` (`{"id", "accion", "fichero", "por", ...}`),
y el puente (`nucleo/puente.py`, clase `Archivo`) la atiende aunque Hermes no
esté: solo acepta nombres de fichero de tarjeta válidos, sin rutas.

| Acción | Qué hace el puente |
|---|---|
| `descartar` | mueve el JSON a `~/.local/share/pocketalfred/archivo/` (700/600) y le pone `archivada` y `motivo: "descartada"` |
| `conservar` / `soltar` | pone `fijada` a `true` / `false` |
| `responder` | guarda `campos.respuesta` de una invitación |
| `recuperar` | devuelve al directorio de tarjetas una archivada que no ha caducado (`deshacer: true` si viene del Deshacer) |
| `vaciar_caducadas` | borra del archivo las que ya caducaron |
| `vista` | nada con la tarjeta: solo la señal `vista` (`por: "pantalla"`), una vez por tarjeta; el shell la manda cuando ha estado 1,5 s a la vista en Inicio |

Limpieza, cada minuto y al arrancar el puente: las tarjetas no fijadas que han
caducado pasan al archivo con `motivo: "caducada"`; lo archivado hace más de 7
días se borra, igual que las entradas de Tu día de hace más de 7 días.

Al final de Inicio, "N descartadas ›" abre el archivo (`VistaArchivo.qml`):
tipo, título y hace cuánto, con **Recuperar** si no ha caducado; las caducadas
solo se pueden vaciar ("Vaciar caducadas").

Cada acción añade una línea a `~/.local/share/pocketalfred/senales.jsonl`
(600) para aprender qué se descarta y qué se conserva, **sin contenido
personal**: hora, tipo de tarjeta, acción, por dónde (`deslizar`, `boton`,
`sistema`, `pantalla`), edad de la tarjeta en minutos, un `id` anónimo (8
hexadecimales del sha256 del nombre del fichero) y, si aplica, la respuesta,
`deshacer` o, en `caducada`, `tocada`. Detalles en `docs/APRENDIZAJE.md`. Pasado 1 MiB se queda con las últimas 2000 líneas.

## Añadir un tipo nuevo

1. **Servidor** (`nucleo/servidor_mcp.py`): añade el tipo a `TIPOS`, sus campos
   a `ESQUEMAS` (`clase`, obligatorio, ayuda corta), y si hace falta sus
   opciones en `OPCIONES`, sus rangos en `RANGOS` y sus pares de fechas en
   `ORDEN`. Añade una línea a `CUANDO` que diga **cuándo** se usa: es lo que lee
   el modelo para elegir el tipo, y la descripción de la herramienta se genera
   de ahí y de `ESQUEMAS`. Si se parece a otro tipo, di en qué se distingue.
2. **Pruebas** (`nucleo/probar_mcp.py`): un caso válido en `validas` y los
   rechazos que importen en `malas`. `python3 -I nucleo/probar_mcp.py`.
3. **Componente** (`shell/componentes/Tarjeta<Tipo>.qml`): hereda de
   `BaseTarjeta` (cabecera con etiqueta y caducidad, `datos`, `ahora`, `local`,
   señal `accion`), lee `datos.campos` y usa `Tema`, `Etiqueta`, `Dato` y
   `Boton`. Fechas con `Tema.hora`, `Tema.horaDe`, `Tema.dia` y `Tema.franja`.
   Si necesita un reloj más fino que el segundo de `ahora`, que lleve uno propio
   y no redibuje más de lo que cambia (ver `TarjetaProgramada.qml`). Lo que espera
   decisión va en ámbar (`Tema.espera`); lo destacado, en tarjeta clara.
4. **Registro**: el tipo en el mapa `componentes` de `Tarjeta.qml` y el
   fichero en `componentes/qmldir`. Si tiene botones con estado propio, el
   estado va a `AlmacenTarjetas.accion` y `locales`. Si la tarjeta espera una
   decisión de la persona, dilo en `AlmacenTarjetas.espera` para que suba tras
   las fijadas.
   Un tipo que no crea el modelo (como `aviso`) no va en `TIPOS` del servidor:
   déjalo anotado en el comentario junto a `TIPOS` y en este documento.
5. **Ejemplo** ficticio en `shell/ejemplos/<tipo>.json` y su sección en este
   documento.
6. **Skill** `tarjetas` del núcleo (`nucleo/skills/tarjetas/SKILL.md`): añade
   el tipo a su tabla. Si la skill no lo conoce, el modelo puede preferir
   `nota` aunque la herramienta lo ofrezca.
7. **Teléfono**: `instalar/desde-ordenador.sh shell` y `hermes mcp test
   telefono`. Hermes arranca el servidor MCP con cada sesión, así que el tipo
   nuevo está disponible en la siguiente petición.
