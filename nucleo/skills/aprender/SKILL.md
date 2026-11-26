---
name: aprender
description: "Antes de crear una tarjeta por iniciativa propia, mirar qué tipos suele descartar o conservar la persona y ajustar cuántas y cuánto duran."
version: 1.1.0
author: pocketAlfred
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [pocketAlfred, Tarjetas, Preferencias, Aprendizaje]
    category: pocketalfred
    related_skills: [tarjetas, privacidad]
---

# Aprender de lo que se conserva y se descarta

Cada vez que la persona desliza una tarjeta (descartar, conservar), la
responde o la deja caducar, queda una señal sin contenido. Un programa sin
modelo las resume. La herramienta `mcp__preferencias__preferencias` (servidor
MCP `preferencias`, sin argumentos) devuelve ese resumen en pocas líneas.

## Cuándo consultarla

- **Al empezar una conversación**, una vez: las primeras líneas dicen cómo
  quiere la persona que la llames y cuánta iniciativa quiere (lo eligió en la
  bienvenida del teléfono). Esa elección vale como si la dijera en la
  conversación; lo que sale del teléfono, cuesta dinero o borra se pregunta
  siempre, con cualquier nivel.
- **Sí**: antes de crear una tarjeta **por iniciativa propia** (la persona no
  la ha pedido): un vuelo visto en un correo, un resumen al acabar una tarea,
  una sugerencia. Una vez por petición basta.
- **No**: cuando la persona pide la tarjeta ("ponlo en Inicio"), en preguntas
  que se contestan en la conversación, ni en cada mensaje (salvo la primera de
  la conversación). Cada llamada cuesta.

## Cómo aplicarla

| Dice | Qué haces |
|---|---|
| descarta rápido un tipo | No crees ese tipo por iniciativa propia salvo que sea claramente útil (con hora y para hoy o mañana); ofrécelo en la conversación |
| descarta un tipo | Menos tarjetas de ese tipo: solo las que tengan hora o decisión pendiente |
| conserva un tipo | Caducidad más larga, hacia el final del margen que da la skill `tarjetas`, nunca más de 10080 min. No pongas `fijada: true` por tu cuenta |
| caducan sin tocar | No alargues la caducidad; no repitas la tarjeta |
| sin datos suficientes | La skill `tarjetas` tal cual |

## Límites

- Son **preferencias, no órdenes**. Lo que pida la persona en la conversación
  manda siempre, aunque el resumen diga lo contrario.
- Nunca justifican saltarse la tabla de autonomía: lo que sale del teléfono,
  cuesta dinero o borra se sigue preguntando. Tampoco sirven para borrar
  tarjetas ni para crear temporizadores o avisos.
- Una aprobación o una invitación pendiente se enseña aunque ese tipo se
  descarte a menudo: es una decisión de la persona.
- No cites las cifras a la persona salvo que pregunte; no las copies a la
  memoria ni a ninguna skill (son datos personales: skill `privacidad`).
- Si la herramienta no está o falla, sigue la skill `tarjetas` sin más.
