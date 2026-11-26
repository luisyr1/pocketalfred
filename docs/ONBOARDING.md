# Bienvenida (onboarding)

Lo primero que ve quien instala pocketAlfred al abrir el shell: siete pantallas cortas, una idea
en cada una, sin formularios. Se avanza con **Seguir** o deslizando hacia la izquierda, se vuelve
deslizando hacia la derecha o con **‹ Atrás**, y **Saltar** la cierra entera. Nada es obligatorio.

Marcas: **[ordenador]** = comprobado en el ordenador con Qt 6, plataforma `offscreen` y el puente
en modo simulado, el 2026-11-26. **[teléfono]** = en el teléfono, en la sesión de prueba sin
pantalla (`sesion/probar-sesion.sh`: phoc headless con la GPU real, stevia, toques con puntero
virtual), el 2026-11-26.

## Pasos

| # | Pantalla | Qué pasa |
|---|---|---|
| 1 | Bienvenida | Quién es Alfred y qué es este teléfono, en dos frases. Orbe animado |
| 2 | Nombre | «¿Cómo te llamo?»: nombre o apodo, opcional. Único paso con teclado en pantalla |
| 3 | Cerebro | Los cerebros de Hermes de `cerebros.json` con su sesión real; tocar uno con sesión lo pone por defecto |
| 4 | Iniciativa | Tres niveles con un ejemplo cada uno; lo que sale, cuesta o borra se pregunta siempre |
| 5 | Privacidad | Qué se queda en el teléfono, qué viaja al proveedor del cerebro elegido y el lector aislado |
| 6 | Voz | Marcado «Pronto». No toca el audio |
| 7 | Listo | Primera petición propuesta («Mañana vuelo a Oslo a las 7:05»); tocarla la envía |

### El cerebro

- El estado lo da `pocketalfred-cerebro listar --json` (solo los cerebros de Hermes: los CLI no son
  cerebro principal y comprobarlos ejecutaría otros programas). La sesión sale de
  `hermes auth status <proveedor>`, la orden de estado del propio Hermes. Nada lee ficheros de
  credenciales.
- Tocar un cerebro con sesión ejecuta `pocketalfred-cerebro usar <id>` (guarda el anterior; se
  deshace con `pocketalfred-cerebro volver`, ver [CEREBROS.md](CEREBROS.md)).
- Tocar uno sin sesión despliega la orden que la persona ejecuta **ella misma** en un terminal del
  teléfono (la de `cerebros.json`, p. ej. `hermes auth add anthropic --type oauth`) y un
  **Comprobar de nuevo**. La bienvenida nunca pide, recibe ni guarda contraseñas, claves o tokens.
- La consulta empieza al abrir la bienvenida (en el teléfono, cada `hermes auth status` tarda), y
  va en un hilo del puente: no bloquea las peticiones ni las tarjetas.

### La iniciativa

| Nivel (`iniciativa`) | Ejemplo en pantalla | Qué le dice a Alfred |
|---|---|---|
| `pregunta` | Ve un vuelo en un correo y pregunta «¿Te lo dejo en Inicio?» | Preguntar también antes de tarjetas por iniciativa propia y de construir o instalar |
| `equilibrada` (por defecto, recomendado) | Deja el vuelo en Inicio solo; para contestar, enseña el borrador y espera el sí | La tabla de autonomía de [DISENO.md](DISENO.md#6-permisos-y-seguridad) |
| `autonoma` | Además prepara la respuesta, ordena el día y hace una cuenta atrás, con punto de restauración | Preparar más por su cuenta y contarlo después |

Con cualquier nivel, lo que sale del teléfono, cuesta dinero o borra se pregunta siempre: lo dice
la pantalla, lo dice `preferencias.md` y lo dice `SOUL.md`.

## Dónde se guarda

Todo en la carpeta de datos, `~/.local/share/pocketalfred/` (`$XDG_DATA_HOME`), 700/600, como
el resto de datos de pocketAlfred. El shell no escribe ficheros: deja acciones al puente
(`acciones/*.json`, como las tarjetas) y el puente las atiende con
[`nucleo/onboarding.py`](../nucleo/onboarding.py).

| Fichero | Contenido | Quién lo lee |
|---|---|---|
| `persona.json` | `{"version", "nombre"?, "iniciativa", "actualizado"}` | `aprendizaje/resumir.py`, que lo pone al principio de `preferencias.md` |
| `onboarding.json` | La marca: `{"version", "hecha", "saltada", "cerebro"?}` | El shell al arrancar: sin marca válida, sale la bienvenida |
| `$XDG_RUNTIME_DIR/pocketalfred/bienvenida.json` | Estado de los cerebros y del último cambio | El shell, mientras la bienvenida está abierta. Se borra al cerrar el puente |

- Saltar escribe solo la marca (`"saltada": true`); no toca `persona.json`.
- El nombre se limpia antes de guardarlo (una línea, sin caracteres de control ni comillas, 40
  caracteres como mucho) y `resumir.py` lo vuelve a validar al leerlo: un `persona.json` escrito
  a mano no puede colar líneas en `preferencias.md`.
- El cerebro no se guarda aparte: es el de Hermes (`model.provider`/`model.default`), cambiado por
  el mecanismo de siempre. La marca solo anota cuál era al terminar.

### Cómo llega a Alfred

Al guardar, el puente rehace `preferencias.md` (`resumir.py --no-rotar`). Queda así:

```
Lo que la persona eligió en la bienvenida (lo ha dicho ella: vale como lo que pida en la conversación):
- Quiere que la llames «Alex».
- Iniciativa: pregunta casi todo. Antes de crear una tarjeta por iniciativa propia, construir o instalar algo, pregunta. Lo que pida explícitamente, hazlo.
- Con cualquier nivel, lo que sale del teléfono, cuesta dinero o borra se pregunta siempre.

Preferencias observadas en las tarjetas (...)
```

La herramienta `mcp__preferencias__preferencias` lo devuelve; si `persona.json` es más nuevo que
`preferencias.md`, lo calcula en memoria sin escribir. `SOUL.md` y la skill `aprender` piden
consultarla una vez al empezar cada conversación. Para que llegue al teléfono hay que reinstalar
`SOUL.md` y la skill (`instalar/05-skills.sh`, `instalar/09-aprendizaje.sh`) y el núcleo
(`instalar/04-nucleo.sh`, que ahora copia también `onboarding.py`).

## Repetirla

- Desde el shell: **Apps › Bienvenida** (al final del cajón; sin catálogo de apps, el botón
  «Repetir la bienvenida»). Abre con el nombre y la iniciativa guardados.
- Desde un terminal: `python3 -I ~/.local/lib/pocketalfred/nucleo/onboarding.py olvidar` borra la
  marca y sale en el siguiente arranque (`marca` dice si está hecha).
- Para probarla sin tocar la marca: `shell/lanzar.sh --onboarding`.

## Opciones de `lanzar.sh`

| Opción | Qué hace |
|---|---|
| `--onboarding` | Abre la bienvenida aunque ya se hiciera |
| `--onboarding-paso N` | La abre en el paso N (1 a 7), para capturas. Con `--escribir texto`, el texto va al nombre |
| `--onboarding-guion a,b,...` | La recorre sin tacto, una orden cada 0,7 s: `seguir`, `atras`, `nombre:<texto>`, `iniciativa:<nivel>`, `cerebro:<id>`, `saltar`, `terminar`, `pedir` |

## Probado

```
$ python3 -I nucleo/probar_onboarding.py
onboarding: 77 bien, 0 mal
```

En directorios temporales, con `HOME` y `XDG_*` apuntando a ellos: limpieza del nombre; persona y
marca (600/700, forma, sin nombre, iniciativa no válida, marca corrupta o de otra versión,
`olvidar`); su paso a `preferencias.md` con `resumir.py` y el servidor MCP (persona escrita a mano
con saltos de línea, persona más nueva que el resumen); `listar --json` y las acciones con un
`hermes` falso (`HERMES_BIN`; sin sesión sale con código 3 y no cambia nada; sin hermes, error);
el modo simulado; y el puente de verdad con `--simulado`, por ficheros, de punta a punta (el
registro no lleva el nombre).

**[ordenador]** con `QT_QPA_PLATFORM=offscreen shell/lanzar.sh --ventana --simulado` y `HOME` y
`XDG_DATA_HOME`/`XDG_CONFIG_HOME`/`XDG_RUNTIME_DIR` en un directorio temporal:

- Capturas de los 7 pasos (`--onboarding-paso N`) y del paso 3 con un cerebro sin sesión
  desplegado: nada cortado ni solapado a 448×998; la lista de cerebros se desplaza si no cabe.
- Recorrido entero con `--onboarding-guion` (nombre, cambio de cerebro, iniciativa, `pedir`):
  `persona.json` y `onboarding.json` con 600, `preferencias.md` con el nombre y la iniciativa,
  la petición propuesta enviada al agente simulado. Al relanzar, no sale.
- El cajón con y sin catálogo (un `apps.json` falso) enseña la entrada para repetirla.
- Sin avisos de QML en el registro.

**[teléfono]** `sesion/pruebas/guion-bienvenida.sh` (`probar-sesion.sh --bienvenida`, puente
`--simulado`): la bienvenida sale sola sin marca; Seguir; en el paso 2 el teclado sale solo y se
teclea «Ana» con las teclas de stevia (en español); al pasar al 3 el teclado se esconde; otro
cerebro elegido (simulado) y uno sin sesión desplegado con su orden; iniciativa «Pregunto casi
todo»; pasos 5 a 7 deslizando; la petición propuesta llega al agente simulado. Quedan
`persona.json` y `onboarding.json` con 600 y `preferencias.md` con el nombre. Después, en Inicio,
un toque en el borde del campo saca el teclado a la primera.

- Fluidez **[teléfono]**: 16 deslizamientos seguidos entre los pasos 2 y 3 (con el teclado
  saliendo y entrando): 58,1-58,5 fps en ventanas de 5 s, peor fotograma 21-56 ms. En los pasos
  con orbe animado, 56-58 fps. Las ventanas con capturas de grim de por medio bajan a 43-56 fps
  con picos de hasta 750 ms (grim, como ya se había visto en otras pruebas).
- Cerebros reales **[teléfono]**: `pocketalfred-cerebro listar --json` tarda 7,6 s y da ChatGPT
  (por defecto) y ChatGPT Astra con sesión, y Claude, Grok, Gemini y OpenRouter sin ella;
  `config.yaml` no cambia (misma suma antes y después).

## Sin hacer

- Con el dedo: el tacto real del deslizamiento y el teclado en la pantalla de verdad.
- La bienvenida con el puente real en la sesión real (tocar un cerebro con sesión ejecuta
  `usar` de verdad: no se ha hecho para no cambiar el cerebro por defecto).
- Si la primera línea de `hermes auth status` cambiase de forma, saldría «¿Sesión?»
  (desconocida), sin romper nada.
- El idioma: todo en español. DISENO.md preveía un paso de idioma y el inicio de sesión con un
  código QR desde otro dispositivo; no están (el inicio de sesión lo hace la persona en un
  terminal, y no hay más idiomas en el shell).
- Las cuentas que conectar (correo, mensajería): siguen en [FUENTES.md](FUENTES.md).
- Sin puente (`--sin-puente`), la bienvenida se ve pero no puede guardar: volverá a salir.
