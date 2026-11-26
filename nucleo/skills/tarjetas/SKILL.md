---
name: tarjetas
description: "Cuándo enseñar una tarjeta en Inicio y cuándo contestar en la conversación; tipos, caducidad, datos mínimos y cómo anotar en Tu día."
version: 1.4.0
author: pocketAlfred
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [pocketAlfred, Tarjetas, Interfaz, Inicio]
    category: pocketalfred
    related_skills: [privacidad, aprender, lector]
---

# Tarjetas en Inicio

La pantalla Inicio del teléfono enseña tarjetas. Se crean con la herramienta
`mcp__telefono__crear_tarjeta` (servidor MCP `telefono`). Una tarjeta es para
algo que la persona querrá **mirar otra vez** en las próximas horas; lo demás
es conversación.

## Cuándo crear una tarjeta

- Un dato con hora que va a hacer falta luego: un vuelo, una reunión, una cita,
  una entrega, un recordatorio con fecha.
- Una decisión pendiente que la persona debe aprobar (tipo `aprobacion`) o una
  invitación a la que falta responder (tipo `invitacion`).
- El resultado de una tarea larga que terminó mientras no miraba.
- Cuando lo pide ("ponlo en Inicio", "que no se me olvide").
- Una novedad de `mcp__fuentes__novedades` con un vuelo, un paquete o una
  invitación: con sus `datos` estructurados (tabla en la skill `lector`), nunca
  si es `sospechoso` o `ilegible`.
- Si es por iniciativa propia, mira antes la skill `aprender`. Y di en
  `crear_tarjeta` si la tarjeta es por iniciativa propia (`iniciativa: true`) o
  te la han pedido (`iniciativa: false`): solo sirve para aprender, no cambia
  la tarjeta.

## Cuándo NO

- Preguntas y respuestas de una vez ("¿cuánto es...?", "explícame..."): se
  contesta en la conversación.
- Algo que ya tiene tarjeta: no la repitas; menciónala.
- Texto largo, listas de más de cinco cosas, código: conversación.
- Como máximo **una tarjeta por petición**, dos si son cosas distintas que se
  pidieron juntas. Sin tarjetas "por si acaso".

## Tipos

Elige por lo que es, no por lo que se parece:

| tipo | cuándo | campos (* obligatorio) |
|---|---|---|
| `vuelo` | un vuelo concreto de la persona | origen*, destino*, salida*, llegada, embarque, vuelo, estado, ciudadOrigen, ciudadDestino, terminal, puerta, asiento |
| `invitacion` | alguien invita a un evento o reunión y **falta responder** (la tarjeta trae Aceptar, Quizá y Rechazar). Si hay quien invita, es `invitacion`, no `reunion` | de*, inicio*, fin, lugar, choca (con qué choca ese día; omítelo si no choca), respuesta |
| `reunion` | una reunión propia ya decidida, para tenerla a mano | inicio*, fin, lugar, datos=[{valor, texto}], accion |
| `programada` | algo con fecha antes de la cual no se puede publicar ni contar (un anuncio, un artículo) | asunto*, desde*, borrador, progreso (0-100), notas (hasta 3) |
| `paquete` | un envío en camino | contenido*, estado* (`preparado`, `en_reparto`, `entregado`), remitente, franjaInicio, franjaFin, paradas |
| `aprobacion` | algo que un agente ha preparado y espera el OK (un pago, una reserva) | importe, detalle, accion |
| `nota` | cualquier otra cosa breve | texto y pares clave/valor sencillos |

No existe para ti el tipo `aviso`: son las notificaciones de las apps, y las
pone el sistema. No intentes crearlo ni imitarlo con una `nota`.

## Caducidad

`caduca_en_minutos` va de 1 a 10080 (7 días) y se cuenta **desde ahora**.
Calcula la caducidad que toque y los minutos hasta ella; no pongas 10080 para
no pensar. La tarjeta tiene que seguir ahí mientras sirve:

| tipo | caduca |
|---|---|
| `vuelo` | **1 h después de la llegada** (si no sabes la llegada, 1 h después de la salida más la duración probable). Nunca antes de salir: la tarjeta sirve también en el aeropuerto y al aterrizar |
| `invitacion` | al **fin** del evento (o inicio + 1 h); respondida o no, después ya no sirve |
| `reunion` | al fin previsto (o inicio + 1 h) |
| `programada` | 2 h después de la fecha |
| `paquete` | al fin de la franja de entrega; sin franja, al final del día de entrega |
| `aprobacion` | 60 min; si no se decide, se vuelve a preguntar en la conversación |
| `nota` | 30 a 240 min; un recordatorio, hasta su hora + 30 min |

Si el resultado pasa de 7 días, pon 10080 y dilo en la respuesta.

Fechas en ISO 8601 **con zona** (`2026-01-16T07:05:00+01:00`). En un vuelo,
cada hora con la zona de su aeropuerto (salida en la de origen, llegada en la
de destino).

`fijada: true` solo si la persona pide conservarla. Una tarjeta fijada no caduca.

## Datos mínimos

- Solo lo que se va a mirar: un vuelo no necesita el localizador ni el nombre
  del pasajero; una reunión no necesita la lista de asistentes.
- Nada de contraseñas, códigos, números de tarjeta, documentos de identidad ni
  direcciones completas (ver la skill `privacidad`).
- Títulos cortos (máx. 120 caracteres): "Vuelo a Oslo", "Dentista 17:30".

## Procedimiento

1. Decide con la lista de arriba si es tarjeta o conversación.
2. Elige el tipo con la tabla; solo si ninguno encaja, `nota`.
3. Calcula las horas y la caducidad (tabla de arriba) con **una** llamada, por
   ejemplo `python3 -c` con `datetime`, que imprima las fechas ISO con zona y
   los minutos desde ahora hasta la caducidad.
4. Llama a `mcp__telefono__crear_tarjeta` una vez. Su respuesta (fichero y
   caducidad) ya confirma que existe: no busques ni leas el fichero después.
5. Responde en una frase: qué tarjeta has puesto y hasta cuándo dura. No
   repitas todos los campos.

Una tarjeta no es una alarma: no crees temporizadores, tareas de cron,
`systemd-run` ni notificaciones aparte para "asegurarte". Si la persona quiere
un aviso con sonido o notificación, pregúntale antes y sigue la skill `sistema`.

## Tu día

Además de las tarjetas, Inicio tiene la línea de tiempo **Tu día**. Se anota
con `mcp__telefono__anotar_en_dia` (una entrada por llamada):

- **Trabajo de un agente** (`origen: agente`, `agente`: nombre corto como
  "Viajes"): lo que está haciendo o hará por la persona y cuándo.
  `estado: en_curso` con `progreso` (0-100) mientras trabaja; `previsto` si
  empieza más tarde; `hecho` al terminar.
- **Algo de la persona sin tarjeta** (`origen: yo`): un plan o un hito con
  hora ("Tarde libre", "Cena con amigos").
- **No** la uses para lo que ya tiene tarjeta con hora (vuelo, reunión,
  invitación, programada, paquete): `crear_tarjeta` ya lo anota sola.
- Para avanzar una entrada (subir el progreso, pasarla a `hecho`), llama otra
  vez con `entrada` = el fichero que te devolvió la primera; no crees otra.
- `hora` en ISO 8601 con zona, entre 2 días antes y 31 después de ahora.
  Título corto; `detalle` opcional (máx. 300). Nada que no sepas: omite el campo.
- Si la persona pide reorganizar su tiempo ("libérame la tarde del jueves"),
  anota lo que haces y el resultado previsto; no muevas citas de nadie sin
  preguntar.

## Errores frecuentes

- `tipo: uno de ...`: el tipo no existe (o es `aviso`); usa el que encaje o `nota`.
- `campos.X: no existe en el tipo ...`: quita ese campo; el error dice los admitidos.
- `campos.X: obligatorio ...`: falta un dato imprescindible; pregúntalo o usa `nota`.
- `campos.llegada: no puede ser anterior a ...`: revisa fechas y zonas.
- `clave no válida`: las claves de `campos` son letras, cifras y `_`, máx. 32.
- `hay 200 tarjetas o más`: no crees más; dilo en la conversación.
- Si la herramienta no está disponible, contesta en la conversación y di que
  Inicio no está conectado.
