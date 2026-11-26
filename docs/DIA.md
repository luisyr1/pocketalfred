# Tu día: línea de tiempo, navegación y gestos

"Tu día" es la línea de tiempo del día: lo que la persona tiene (con o sin
tarjeta) y lo que hacen los agentes por ella. Se ve resumida en Inicio y
entera en la pantalla Tu día. Los ejemplos de este documento y de
`shell/ejemplos/dia/` son ficticios.

## Entradas (versión 1)

Cada entrada es un fichero JSON en `~/.local/share/pocketalfred/dia/`
(`$XDG_DATA_HOME/pocketalfred/dia/`, directorio 700, ficheros 600). Son datos
personales: no salen de ese directorio, ni a registros ni al repositorio.

```json
{
  "version": 1,
  "hora": "2026-01-15T14:20:00+01:00",
  "titulo": "Comparar hoteles en Valparaíso",
  "detalle": "Tres opciones cerca del centro",
  "origen": "agente",
  "agente": "Viajes",
  "estado": "en_curso",
  "progreso": 40,
  "creada": "2026-01-15T15:00:00+01:00"
}
```

| Clave | Obl. | Qué es |
|---|---|---|
| `version` | sí | Siempre 1 (la pone el servidor) |
| `hora` | sí | ISO 8601 con zona; entre 2 días antes y 31 días después de ahora |
| `titulo` | sí | 1 a 120 caracteres |
| `origen` | sí | `yo` (la persona) o `agente` |
| `detalle` | | Hasta 300 caracteres |
| `agente` | | Nombre corto del agente (hasta 24), solo con `origen: agente` |
| `estado` | | `hecho`, `en_curso` o `previsto`; por defecto `previsto` si la hora es futura y `hecho` si no |
| `progreso` | | 0 a 100, solo con `en_curso` |
| `tarjeta` | | Fichero de una tarjeta relacionada (nombre, sin ruta) |
| `creada` | | La pone el servidor |

El nombre del fichero lo genera el servidor (`<fecha UTC>-dia-<azar>.json`),
la escritura es atómica y hay un máximo de 300 entradas en el directorio.

### Quién escribe

- **`anotar_en_dia`**, herramienta del servidor MCP (`nucleo/servidor_mcp.py`),
  para el trabajo de un agente y para cosas de la persona sin tarjeta. Valida
  todo lo de la tabla (claves desconocidas, fechas sin zona, `progreso` sin
  `en_curso`, `agente` con `origen: yo`, caracteres de control...) y devuelve
  `fichero`, `hora`, `estado` y `actualizada`. Con `entrada` (el fichero que
  devolvió antes) actualiza esa entrada en lugar de crear otra: así un agente
  sube el progreso de lo que ya anotó. Hermes solo la ve si está en
  `tools.include` del servidor `telefono` en `~/.hermes/config.yaml` (el
  fragmento de `nucleo/hermes-mcp.yaml` solo lista `crear_tarjeta`); después,
  `hermes mcp test telefono`.
- **`crear_tarjeta`** anota sola una entrada `origen: yo` cuando la tarjeta
  tiene hora propia: `vuelo` (salida), `reunion` e `invitacion` (inicio),
  `programada` (desde cuándo se puede publicar) y `paquete` (inicio de la franja). Si la hora
  cae fuera de la ventana de días, no anota nada y la tarjeta se crea igual.
  El resultado lleva `dia` con el fichero de la entrada.
- El **shell** no escribe entradas. Si una tarjeta con hora no tiene entrada
  (por ejemplo, la creó una versión anterior), `AlmacenDia.qml` la deriva al
  vuelo para que aparezca igual.
- El **puente** borra las entradas de hace más de 7 días (ver
  `docs/TARJETAS.md`, "Deslizar, archivo y señales").

## En Inicio

Un bloque "Tu día" (`TuDia.qml`) con la raya del día: puntos de la persona,
rombos lima de los agentes, la marca "ahora" y hasta tres etiquetas que no se
pisan. Sin nada anotado dice "Nada anotado para hoy" sin inventar una línea
vacía. Tocarlo abre Tu día.

## Pantalla Tu día

`PantallaDia.qml` y `EntradaDia.qml`:

- arriba, "‹ Ahora" (vuelve a Inicio) y el rango de días que se ve;
- título grande y selector Todo / Yo / Agentes;
- la línea de tiempo: hora en mono a la izquierda; lo pasado, atenuado; rombo
  lima en lo de agentes, y a la derecha el agente o la barra con el %;
- la raya lima **AHORA** con su punto y la hora, que se mueve una vez por
  minuto (un temporizador alineado al minuto; nada se redibuja entre medias);
- lo siguiente, destacado en tarjeta clara con "Ver tarjeta" (si tiene) o
  "Prepáramelo";
- lo previsto de agentes, con borde discontinuo;
- separador al cambiar de día;
- abajo, el pie común con el campo («Libérame la tarde del jueves») y el orbe
  pequeño.

Al abrir, la lista se coloca con AHORA arriba.

## Navegación

Tres pantallas hermanas sobre el mismo pie (campo y orbe), que no se mueve y
cambia de forma con la transición:

```
            Tu día
              ↑↓
           Inicio  ⇄  Petición
```

- **Tu día está encima de Inicio.** Se abre tirando hacia abajo con Inicio
  arriba del todo (la lista deja de rebotar en ese borde para que el tirón sea
  de la pantalla) o tocando el bloque Tu día. Se cierra empujando hacia arriba
  desde la cabecera o desde el final de la lista, o con "‹ Ahora".
- **Petición está a la derecha** cuando hay conversación: se entra deslizando
  desde el borde derecho, se vuelve desde el borde izquierdo o con "‹ Inicio".
  Enviar algo lleva a Petición.
- **El archivo** se abre desde "N descartadas ›" al final de Inicio y se
  cierra con "‹ Inicio".

La pantalla sigue al dedo durante el gesto y al soltar termina o vuelve según
lo recorrido (un cuarto) o la velocidad. El gesto se decide en los primeros
10 px: vertical para Tu día (con margen, para no robar el desplazamiento de la
lista), horizontal desde las franjas de los bordes (24 px) para Petición. Las
tarjetas solo se deslizan si el dedo empieza dentro de ellas y fuera de esas
franjas, así que deslizar una tarjeta nunca cambia de pantalla ni al revés.
Arriba, un indicador mínimo de puntos dice dónde se está. Al cambiar de
pantalla (salvo a Petición) se suelta el foco del campo y se esconde el
teclado.

## Probar

```sh
cd shell
python3 -I ejemplos/poner_ejemplo.py ejemplos/dia/*.json ejemplos/reunion.json
./lanzar.sh --ventana --simulado
./lanzar.sh --ventana --simulado --pantalla dia --captura dia.png --salir-tras 4
./lanzar.sh --ventana --simulado --transicion dia:0.45 --captura mitad.png --salir-tras 4
./lanzar.sh --ventana --simulado --deslizar-tarjeta 0:-140 --captura desliza.png --salir-tras 4
./lanzar.sh --ventana --simulado --pantalla archivo
```

`poner_ejemplo.py` desplaza las horas de los ejemplos a hoy. Con `--simulado`,
pedir algo como «Libérame la tarde del jueves» hace que el agente simulado del
puente llame a `anotar_en_dia` (dos entradas de agente) sin Hermes.

En el teléfono, `sesion/probar-sesion.sh` carga también las entradas de
ejemplo (`--sin-dia` para no hacerlo) y `sesion/pruebas/tocar.py` hace
arrastres reales con pasos intermedios (`--mantener` para capturar a mitad de
gesto). `python3 -I nucleo/probar_mcp.py` prueba la herramienta.
