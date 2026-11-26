# Apps, ventanas y vuelta a Alfred

pocketAlfred no es un lanzador de apps: casi todo se pide a Alfred. Pero las
apps clásicas (calculadora, ajustes, mapas...) y las que construye Alfred
tienen que poder abrirse, verse y cerrarse sin pasar por el agente. Esto es lo
mínimo para eso, con la misma estética tipográfica que el resto del shell.

Solo funciona con pocketAlfred como sesión (`docs/SESION.md`): el catálogo, las
ventanas y la franja del borde inferior son del ayudante de la sesión
(`sesion/ayudante.py`). En el ordenador, o dentro de Phosh, el shell no los
encuentra y lo dice con calma ("Sin catálogo · falta el ayudante de la
sesión"); no hay rejilla vacía ni errores.

## Qué ve la persona

- **Cajón de apps**, a la izquierda de Inicio (simétrico a Petición, que está a
  la derecha): se abre deslizando desde el borde izquierdo de Inicio y se
  cierra deslizando hacia la izquierda o con "Inicio ›". Arriba, un buscador
  que filtra al escribir (con el teclado en pantalla; cuenta también la palabra
  que el teclado aún compone). Debajo, una lista tipográfica, no una rejilla:
  1. "N apps abiertas · Ver ›", si hay alguna;
  2. **Creaciones de Alfred** (con quién la creó a la derecha);
  3. **Recientes** (las 4 más usadas últimamente);
  4. **Todas**, por orden alfabético.

  Cada fila: icono pequeño (o monograma si no hay icono barato de resolver),
  nombre en español y descripción. Intro en el buscador abre el primer
  resultado. Si nada coincide, "Pedírselo a Alfred ›" manda el texto a
  Petición. Solo un toque quieto abre una app: un arrastre que acaba encima
  de una fila (por ejemplo, al cerrar el cajón deslizando) no lanza nada.
- **Sugerencia inmediata en el campo principal**: escribir "calcu" o "abre la
  calcu" muestra encima del campo la píldora "Abrir Calculadora · APP ›". Es
  local (no pasa por Hermes ni gasta cuota): quita verbos como "abre" o
  "abrir" y artículos, pide al menos 3 letras, como mucho 3 palabras y una
  coincidencia clara con el nombre o las palabras clave de la app.
- **Ventanas abiertas**: carrusel horizontal de tarjetas tipográficas (icono,
  app, título de la ventana, "delante" o "en segundo plano"). Tocar una la trae
  al frente (si no es la del centro, primero la centra); deslizarla hacia
  arriba la cierra (pide el cierre a la app: si tiene cambios sin guardar,
  puede preguntar). Sin miniaturas (ver Pendiente).
- **En Inicio**, bajo Tu día, una pista discreta "● 2 apps abiertas ›" que
  abre el carrusel. Sin apps abiertas no ocupa sitio.
- **Franja del borde inferior** (la "píldora"): con una app delante, una franja
  de 18 px lógicos a lo ancho del borde inferior, con una píldora tenue en el
  centro. La app se coloca encima (zona exclusiva), así que la franja no tapa
  sus controles; el teclado en pantalla también queda por encima de ella.
  - Deslizamiento corto hacia arriba (≥ 28 px): vuelve a Alfred (Inicio).
  - Deslizamiento largo (≥ 240 px): vuelve a Alfred y abre el carrusel.
  - Con el shell delante, la franja es invisible y no hace nada salvo el
    deslizamiento hacia arriba si hay apps abiertas (abre el carrusel).
  - Un toque sin desplazamiento no hace nada: no roba toques normales fuera de
    sus 18 px, y dentro de ellos solo reacciona a un deslizamiento.

## Por qué este esquema

- **Cajón como lista y a un lado**: el cajón es una puerta de servicio, no la
  pantalla principal. Una lista tipográfica se lee igual que el resto del shell
  y escala a 25 o a 200 apps; una rejilla de iconos sería otra estética y
  pediría iconos para todo. Va a la izquierda porque la derecha ya es Petición,
  y así el gesto es simétrico.
- **Franja de layer-shell en vez de gesto dentro del shell**: con una app
  delante, el shell no recibe toques. La única forma de tener un gesto global
  sin tocar phoc es una superficie `zwlr_layer_shell_v1` en la capa overlay. La
  crea el ayudante hablando Wayland crudo (sin `layer-shell-qt`, que no está),
  con su propio búfer en memoria compartida.

## Formatos

Todo en `$XDG_RUNTIME_DIR/pocketalfred/` (en memoria, carpeta 700, ficheros
600). El ayudante los escribe de forma atómica y solo cuando cambian.

### `apps.json` (catálogo)

```json
{"version": 1,
 "apps": [
   {"id": "org.gnome.Calculator", "tipo": "app", "nombre": "Calculadora",
    "descripcion": "Realice cálculos aritméticos, científicos o financieros",
    "claves": ["calculation", "arithmetic", "..."],
    "icono": "/usr/share/icons/hicolor/scalable/apps/org.gnome.Calculator.svg",
    "veces": 3, "ultima": "2026-01-15T20:00:00+00:00"},
   {"id": "creacion:contador-de-vasos", "tipo": "creacion", "nombre": "Contador de vasos",
    "descripcion": "Cuenta los vasos de agua del día.", "claves": [], "icono": "",
    "creadoPor": "Alfred", "creada": "2026-01-15T20:00:00+00:00", "veces": 0, "ultima": ""}
 ]}
```

- **Apps instaladas**: los `.desktop` del sistema y del usuario
  (`XDG_DATA_DIRS`, `~/.local/share/applications`) por Gio, que aplica
  `NoDisplay`, `Hidden`, `OnlyShowIn`/`NotShowIn` frente a
  `XDG_CURRENT_DESKTOP=pocketAlfred`. Nombre, descripción y
  palabras clave en español si el `.desktop` las trae (`Name[es]`...); si no,
  las originales. `id` es el del `.desktop` sin `.desktop`.
- **Icono**: ruta a un fichero solo si es barato de resolver (ruta absoluta en
  el `.desktop`, o el nombre en `hicolor` en tamaños de 48 a 512 o `scalable`, o en
  `pixmaps`). Si no, vacío: el shell pinta un monograma.
- **Textos de `.desktop` y manifiestos**: datos no fiables. Se quitan
  caracteres de control y de dirección (bidi), y se recortan (nombre 60,
  descripción 140, como mucho 12 palabras clave de 40 y 400 apps).
- **Uso** (`veces`, `ultima`): en `~/.local/share/pocketalfred/apps-uso.json`
  (600). Es dato personal: nunca va al repositorio ni a los registros.
- Se actualiza al momento, nunca por sondeo: `Gio.AppInfoMonitor` para los
  `.desktop` y monitores de ficheros (inotify) sobre la carpeta de creaciones
  y cada creación.

### `ventanas.json` (ventanas abiertas)

```json
{"version": 1, "delante": "app",
 "ventanas": [
   {"id": "v3", "app": "org.gnome.Calculator", "titulo": "Calculadora",
    "nombre": "Calculadora", "icono": "/usr/share/icons/...", "catalogo": "org.gnome.Calculator",
    "activa": true}],
 "orden": {"n": 2, "vista": "ventanas"}}
```

- De los eventos de `zwlr_foreign_toplevel_manager_v1` (título, app_id,
  estado, cerrada), sin sondeo. La ventana del propio shell no aparece.
- `id` (`v<n>`) es del ayudante y solo vale mientras dura la ventana. `nombre`
  e `icono` salen del catálogo (por app_id o, para las creaciones, por título).
- `delante`: `"shell"` o `"app"`, según la última ventana activada.
- `orden`: petición del ayudante al shell (la franja): cuando `n` sube, el shell
  va a `vista` (`"inicio"` o `"ventanas"`).
- Los títulos son datos personales y no fiables: se sanean igual que los
  `.desktop` (120 caracteres), solo están en memoria y no se registran.

### Acciones

Van por la cola de acciones del shell (`acciones/`, `docs/TARJETAS.md`) al
puente, que las reenvía saneadas al buzón del ayudante
(`$XDG_RUNTIME_DIR/pocketalfred/ordenes/`, 700):

| Acción | Campos | Qué hace |
|---|---|---|
| `lanzar_app` | `app`: id del catálogo | Abre la app; si ya tiene ventana, la trae al frente |
| `activar_ventana` | `ventana`: `v<n>` | Trae esa ventana al frente |
| `cerrar_ventana` | `ventana`: `v<n>` | Pide a la app que cierre esa ventana |
| `volver_a_alfred` | — | Trae el shell al frente |

El buzón se vigila con inotify; cada orden se lee (4 KB como mucho) y se borra.
Nunca se ejecuta un texto que llegue por la cola: `app` tiene que ser un id
que esté en el catálogo, con forma `^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$` o
`creacion:<nombre>`.

**Cómo se lanza**: una app instalada, con `Gio.DesktopAppInfo` (lo que diga su
`.desktop`, incluida la activación por D-Bus), sin shell, con el entorno de la
sesión y la entrada y salidas a `/dev/null`; GLib cierra cualquier otro
descriptor heredado. Una creación, con `GLib.spawn_async_with_fds` y la misma
política, en su carpeta y con el `argv` ya validado del manifiesto.

## Creaciones de Alfred

Cada creación vive en `~/.local/share/pocketalfred/apps/<nombre>/`
(`<nombre>`: minúsculas, cifras y guiones, hasta 48), carpeta 700, con
`manifiesto.json` (600):

```json
{
  "version": 1,
  "nombre": "Contador de vasos",
  "tipo": "app",
  "comando": ["qml", "main.qml"],
  "descripcion": "Cuenta los vasos de agua del día.",
  "creadoPor": "Alfred",
  "creada": "2026-01-15T20:00:00+01:00",
  "icono": "./icono.svg"
}
```

| Campo | Obligatorio | Qué es |
|---|---|---|
| `version` | sí | `1` |
| `nombre` | sí | Lo que se ve en el cajón (60 caracteres) |
| `comando` | sí | Lista de 1 a 16 textos. El primero es un intérprete admitido (`qml`, `qml6`, `qmlscene`, `python3`) o un ejecutable de la propia carpeta (`./algo`); el resto, argumentos. Sin shell: nada de `sh -c`, tuberías ni variables |
| `descripcion` | no | Una frase (140) |
| `creadoPor` | no | Quién la hizo; por defecto `Alfred` |
| `creada` | no | Fecha ISO 8601 |
| `tipo` | no | `app` (por defecto). Los `widget` no van al cajón |
| `icono` | no | SVG o PNG dentro de la carpeta |

Para que una app QML se reconozca en el carrusel, el título de su ventana debe
ser el `nombre` del manifiesto (`title: "Contador de vasos"`).

El formato provisional anterior (`"entrada": "main.qml"`) se sigue aceptando y
equivale a `"comando": ["qml", "main.qml"]`.

Se descarta (y se anota solo el motivo, sin rutas ni contenido) un manifiesto
que no es un fichero normal, pasa de 16 KB, no es JSON válido, es de otro
usuario o escribible por otros (carpeta o fichero), o cuyo comando sale de la
carpeta (`..`, enlaces simbólicos hacia fuera) o nombra un intérprete que no
está.

## Herramientas MCP

El servidor `telefono` (`nucleo/servidor_mcp.py`) añade dos herramientas:

- `listar_apps` (sin argumentos): `{"apps": [{"id", "nombre"}], "creaciones":
  [{"id", "nombre"}]}`. Solo nombres e identificadores: ni descripciones, ni
  uso, ni rutas, ni ventanas abiertas.
- `abrir_app` (`{"id": "<id del catálogo>"}`, sin más campos): deja una orden
  `lanzar_app` en el buzón del ayudante. El id tiene que estar en `apps.json`;
  nunca acepta un comando. Sin sesión pocketAlfred (sin buzón ni catálogo)
  responde con un error claro.

Hermes pasa a sus servidores MCP las variables `XDG_*` (además de las básicas),
así que el servidor encuentra `$XDG_RUNTIME_DIR/pocketalfred/`. Se habilitan en
`tools.include` del servidor `telefono` (`nucleo/hermes-mcp.yaml`). Cuándo
abrir una app en vez de construir algo: skill `sistema`.

## Cómo se ha probado

En el teléfono, en la sesión de prueba sin pantalla (`sesion/probar-sesion.sh`)
con toques simulados (`sesion/pruebas/tocar.py`, puntero virtual) y capturas
con `grim`; en el ordenador, `QT_QPA_PLATFORM=offscreen` con `--simulado`, con y
sin ayudante (`--pantalla=apps`, `--buscar=`, `--escribir=`). Medido en el
teléfono:

- Transiciones del cajón y del carrusel: unos 58 fps, peor fotograma 20-22 ms.
- En reposo: shell a 0,2 fotogramas/s; ayudante 4-5 cambios de contexto por
  minuto (con catálogo, ventanas, buzón y franja); puente 1 por minuto.

## Pendiente

- **Miniaturas en el carrusel**: phoc solo ofrece copiar la pantalla entera
  (`wlr-screencopy`); la miniatura de una ventana concreta
  (`phosh_private.get_thumbnail`) está por probar. De momento, tarjetas
  tipográficas.
- **Franja con el dedo de verdad**: probada con el puntero virtual. phoc no
  entrega el botón soltado a una superficie que ha crecido durante el gesto (da
  `leave`), y la franja termina el gesto en ese `leave`; con el táctil (que
  también está implementado: `wl_touch` down, motion, up, cancel) falta la
  prueba con alguien delante.
- **Apps con el mismo app_id que el shell**: las creaciones QML salen como
  `org.qt-project.qmlscene` (o `qml`), igual que el shell. Se distinguen por el
  título (`pocketAlfred` es el shell); mejor un `app_id` propio por creación.
- **Iconos por tema**: solo `hicolor` y `pixmaps`; un icono que solo esté en
  otro tema (Adwaita...) sale como monograma.
- **Cerrar desde el carrusel** pide el cierre a la app (`close`); si la app
  pregunta antes de cerrar, la tarjeta se queda en "cerrando…" hasta que se
  contesta.
