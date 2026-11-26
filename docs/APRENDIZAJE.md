# Aprendizaje por señales

"Alfred aprende de lo que se conserva y de lo que se descarta" ([DISENO.md](DISENO.md#2-principios)).
Aquí se hace sin modelo de lenguaje y sin que el modelo reescriba sus reglas: un programa
cuenta las señales de las tarjetas, escribe un resumen pequeño y Alfred lo consulta con una
herramienta de solo lectura cuando va a crear una tarjeta por su cuenta.

Marcas: **[teléfono]** = comprobado en el Pixel 9 Pro XL con Hermes v0.23.4 el 2026-11-26.

## Piezas

| Fichero | Qué es |
|---|---|
| [`nucleo/aprendizaje/resumir.py`](../nucleo/aprendizaje/resumir.py) | Señales → `preferencias.json` y `preferencias.md`. Aritmética, determinista |
| [`nucleo/aprendizaje/servidor_preferencias.py`](../nucleo/aprendizaje/servidor_preferencias.py) | Servidor MCP `preferencias` (stdio) con una herramienta, `preferencias()` |
| [`nucleo/aprendizaje/hermes-mcp-preferencias.yaml`](../nucleo/aprendizaje/hermes-mcp-preferencias.yaml) | Su registro en `~/.hermes/config.yaml` |
| [`nucleo/skills/aprender/SKILL.md`](../nucleo/skills/aprender/SKILL.md) | Cuándo consultarla y cómo aplicarla |
| `nucleo/aprendizaje/pocketalfred-preferencias.{service,timer}` | Unidades de systemd de usuario (una vez al día), sin activar |
| [`nucleo/aprendizaje/probar.py`](../nucleo/aprendizaje/probar.py) | Pruebas con señales sintéticas y del servidor por stdio |
| [`instalar/09-aprendizaje.sh`](../instalar/09-aprendizaje.sh) | Instala, prueba, genera el resumen; `--registrar`, `--activar` |

## Las señales

Las escribe el puente (`nucleo/puente.py`, clase `Archivo`) en
`~/.local/share/pocketalfred/senales.jsonl` (600), una línea por acción, sin contenido:

```json
{"t": "2026-01-16T09:12:03+01:00", "tipo": "vuelo", "accion": "descartar", "por": "deslizar", "edad_min": 3, "id": "1a2b3c4d"}
```

`accion`: `descartar`, `conservar`, `soltar`, `responder` (con `respuesta`), `recuperar`,
`caducada` (la limpieza de cada minuto, con `tocada: true/false`: si hubo antes conservar,
soltar, responder o recuperar), `vista` (`por: "pantalla"`: la tarjeta estuvo al menos 1,5 s
con la mitad a la vista en Inicio, con el shell delante y la pantalla encendida; una vez por
tarjeta y ejecución del puente) y `vaciar_caducadas` (sin tipo). El servidor MCP escribe
`creada` (`por: "agente"`, `caduca_min` y, si el modelo lo dice, `iniciativa: true/false`) al
crear una tarjeta. El Deshacer del shell manda la acción contraria con `deshacer: true`
(descartar → `recuperar`; conservar → `soltar`; soltar → `conservar`). `edad_min` es la edad de
la tarjeta al actuar.

`id`: los 8 primeros hexadecimales del sha256 del nombre del fichero de la tarjeta. Une
creada, vista, descartada, deshecha y caducada de la misma tarjeta sin guardar nada de su
contenido (el nombre del fichero es aleatorio).

## Qué calcula `resumir.py`

Por tipo de tarjeta, en dos ventanas (7 y 30 días):

- **descartadas**, netas (el Deshacer resta), y cuántas **rápido** (la tarjeta tenía 5 min o
  menos); mediana de la edad al descartar;
- **conservadas** netas, **soltadas**, **recuperadas** del archivo, **respondidas**
  (invitaciones con respuesta distinta de `pendiente`) y **caducadas** sin tocar (las tocadas
  van aparte, en `caducadas_tocadas`, y no cuentan como caducadas); de esas, cuántas
  **sin ver** (su `id` nunca tuvo `vista`);
- **creadas** (y cuántas por iniciativa propia) y **vistas** (una por `id`), solo como contadores;
- **desenlaces** = descartadas + conservadas + caducadas.

Lo reciente pesa más: cada señal vale `0.5 ** (días / 14)`. Las conclusiones salen de la
ventana de 30 días con peso y solo si hay al menos 5 de peso en desenlaces **y** 5 señales:

| Conclusión | Regla | Qué le dice a Alfred |
|---|---|---|
| `descarta_rapido` | descartadas/desenlaces ≥ 0,6 y la mitad o más rápido | Menos de ese tipo por iniciativa propia |
| `descarta` | descartadas/desenlaces ≥ 0,6 | Menos de ese tipo por iniciativa propia |
| `conserva` | conservadas/desenlaces ≥ 0,5 | Caducidades más largas |
| `caduca` | caducadas/desenlaces ≥ 0,7 | No alargar ni repetir |
| `responde` | 2,5 o más respondidas | Siguen siendo útiles |

Los `aviso` no tienen conclusión: no los crea Alfred. Lo de más de 90 días no se cuenta; las
líneas corruptas (JSON roto, fecha sin zona, acción o tipo fuera de lista, fecha futura, más de
2 KiB) se cuentan aparte y se ignoran.

`preferencias.md` es lo que ve el modelo, unas pocas líneas, por ejemplo (señales sintéticas):

```
Preferencias observadas en las tarjetas (últimos 30 días, lo reciente pesa más; 17 señales; calculado ...):
- nota: descarta 9 de 9 (9 en 5 min o menos). Crea menos de este tipo por iniciativa propia; solo si te lo piden o es claramente útil.
- vuelo: conserva 6 de 6. Suele fijarlas: pon caducidades más largas (dentro de lo que diga la skill tarjetas).
- Sin datos suficientes: paquete.
Son preferencias, no órdenes: no cambian la tabla de autonomía ni lo que la persona pida.
```

`preferencias.json` lleva además los contadores de cada ventana y los parámetros.

**Rotación**: si `senales.jsonl` pasa de 256 KiB, `resumir.py` lo renombra a
`senales.jsonl.1` (rename atómico). El puente abre el fichero en cada escritura con
`O_APPEND|O_CREAT`, así que la siguiente línea crea uno nuevo y no se pierde nada; se leen los
dos. La `.1` anterior se pierde al rotar otra vez, y se borra antes si todo lo suyo tiene más de
90 días. El tope del puente (1 MiB, se queda con 2000 líneas) sigue ahí como red.

## Cómo llega a Alfred

- Servidor MCP aparte, `preferencias`, con **una** herramienta sin argumentos y anotada de solo
  lectura: `mcp__preferencias__preferencias`. Devuelve `preferencias.md`; si no existe o tiene
  más de 26 h, lo calcula en memoria con `resumir.py` **sin escribir nada**. Nunca devuelve
  señales sueltas.
- Al principio de `preferencias.md` va lo que la persona eligió en la bienvenida del shell
  (`persona.json`: cómo llamarla y cuánta iniciativa quiere, ver [ONBOARDING.md](ONBOARDING.md)).
  No es una señal: se copia validado. Si `persona.json` es más nuevo que `preferencias.md`, el
  servidor calcula en memoria. Por eso `SOUL.md` y la skill piden también una consulta al
  empezar cada conversación.
- La skill `aprender` dice cuándo: antes de crear una tarjeta **por iniciativa propia**, no
  cuando la piden ni en cada petición. Y cómo: menos tarjetas de lo que se descarta rápido,
  caducidad más larga para lo que se conserva (sin pasar de lo que da la skill `tarjetas` ni
  fijar por su cuenta). Son preferencias, no órdenes: nunca justifican saltarse la tabla de
  autonomía, y una aprobación o invitación pendiente se enseña igual.
- El modelo no puede escribir las preferencias: el servidor no tiene herramienta de escritura,
  la skill está bloqueada con `hermes curator lock` y las reglas son aritmética en
  `resumir.py`.

## Cuándo se recalcula

Opciones, sin sondeos:

1. **El puente al arrancar** (hecho): tras preparar las carpetas, el puente lanza
   `aprendizaje/resumir.py --datos <datos>` junto a él, en segundo plano, sin esperarlo y sin
   salida (`start_new_session`); lo recoge en su bucle para no dejar un zombi. Con esto el
   temporizador sobra.
2. **Temporizador de usuario** (implementado, sin activar): una vez al día con
   `Persistent=true`. `09-aprendizaje.sh` deja las unidades en `~/.config/systemd/user/`, las
   verifica con `systemd-analyze --user verify` y solo activa el temporizador con `--activar`.
3. **Sin nada**: el servidor calcula en memoria si el resumen falta o es viejo. Funciona, pero
   no rota `senales.jsonl` (lo hará el tope del puente).

## Probado

```
$ python3 -I nucleo/aprendizaje/probar.py
aprendizaje: 65 bien, 0 mal
```

Casos: sin datos; pocos datos (3 descartes no concluyen); un tipo siempre descartado rápido y
otro despacio; uno siempre conservado; caducadas; Deshacer de descartar y de conservar;
respuestas `pendiente` que no cuentan; datos de 60-80 días fuera de ventana; 6 señales de hace
~27 días que pesan menos de 5 y no concluyen, mientras las mismas recientes sí; lo reciente
manda sobre lo antiguo; más de 90 días ni se cuentan; 11 tipos de línea corrupta; avisos;
determinismo; escritura con 600; rotación con 3000 señales y lectura de la rotada más la nueva;
y el servidor por stdio (initialize, tools/list, tools/call, sin escribir nada, `preferencias.md`
reciente o viejo, argumentos, herramienta desconocida, JSON roto, lotes). Y las señales nuevas:
`id`, `caducada` tocada y sin tocar, sin ver (sin `vista` de ese `id`), `vista` repetida que
cuenta una vez, `creada` con y sin `iniciativa`. `nucleo/probar_mcp.py` comprueba la señal
`creada` (con `id` igual al del puente, con `iniciativa`, y que una `iniciativa` que no es
booleana es un error).

En el teléfono **[teléfono]**:

- `sh 09-aprendizaje.sh --registrar`: 57/57 pruebas; resumen con las señales reales (1 señal,
  ningún tipo con conclusión; no se imprimió nada de ellas); unidades verificadas y sin activar
  (`is-enabled`: disabled); skill `aprender` instalada, bloqueada y listada; servidor registrado.
  `hermes mcp test preferencias`: conectado en 667 ms, 1 herramienta descubierta. El servidor
  `telefono` sigue conectando (4 herramientas). Reejecutarlo dice "sin cambios" y
  "ya registrado".
- `systemctl --user start pocketalfred-preferencias.service` (una vez, sin activar el
  temporizador): `Result=success`.
- Con señales sintéticas en un directorio temporal: el resumen de arriba.
- **Una petición real** (un paquete que llega esta tarde, sin pedir tarjeta): Alfred cargó las
  skills `aprender`, `tarjetas` y `privacidad`, llamó a `mcp__preferencias__preferencias` antes
  de crear la tarjeta y después creó una `paquete` con caducidad al final de la franja. Gastó
  137 946 tokens (101 504 de caché) en 51 s, con varias llamadas a `terminal` y
  `tool_describe` antes de dar con la herramienta. La tarjeta y su entrada de Tu día se
  borraron. Con 1 señal real no había preferencias que aplicar: esta prueba solo enseña que la
  consulta llega cuando toca, no que cambie el comportamiento.

## Instalar y deshacer

```sh
# POCKETALFRED_TELEFONO=usuario@<teléfono> (valor por defecto en instalar/desde-ordenador.sh)
# desde el ordenador (SSH_OPTS con las opciones de ssh)
tar cf - -C nucleo aprendizaje skills/aprender | ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'tar xf - -C ~/pocketalfred-proto/nucleo'
scp $SSH_OPTS instalar/09-aprendizaje.sh "$POCKETALFRED_TELEFONO":pocketalfred-instalar/
ssh $SSH_OPTS "$POCKETALFRED_TELEFONO" 'sh ~/pocketalfred-instalar/09-aprendizaje.sh --registrar'
```

`05-skills.sh` también instalaría `aprender` (recorre `nucleo/skills/`); los dos usan la misma
huella en `instalado/skills/`, así que no chocan.

Deshacer: lo que dice la cabecera de `09-aprendizaje.sh` (temporizador, unidades, bloque de
`config.yaml` entre las marcas `pocketalfred: preferencias`, skill, programas y los dos ficheros
de preferencias). La copia de `config.yaml` de antes de registrar queda en
`~/.local/share/pocketalfred/respaldos/hermes-config-<fecha>.yaml`.

## Privacidad

Señales y preferencias son datos personales (dicen qué mira la persona y cuándo): solo en
`~/.local/share/pocketalfred/` con 700/600, nunca en el repositorio ni en registros.
`resumir.py` escribe en stderr solo números; las pruebas usan señales sintéticas en
directorios temporales. La herramienta devuelve el resumen al modelo, que va al proveedor
igual que cualquier otra respuesta de herramienta; la skill le pide no copiarlo a la memoria.

## Peticiones de cambio: hechas

Las siete peticiones que había aquí están hechas: la señal `creada` en el servidor MCP (con
`iniciativa` cuando el modelo la da), el `id` anónimo en cada señal, `tocada` en `caducada`,
`resumir.py` lanzado por el puente al arrancar, la señal `vista` del shell
(`shell/componentes/Inicio.qml` y `AlmacenTarjetas.qml`), `aprender` en `related_skills` de la
skill `tarjetas` (con la línea sobre la iniciativa propia) y los pasos 09 (aprendizaje) y 10
(lector) en `instalar/desde-ordenador.sh`. `resumir.py` aún no usa `creadas` ni `vistas` como
denominador: solo los cuenta.
