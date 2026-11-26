---
name: privacidad
description: "Dónde viven los datos de la persona, qué no sale nunca del teléfono y por qué nada personal entra en un repositorio."
version: 1.0.0
author: pocketAlfred
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [pocketAlfred, Privacidad, Datos, Git]
    category: pocketalfred
    related_skills: [construir, lector, tarjetas]
---

# Privacidad

El teléfono es personal y el código de pocketAlfred es público. Lo que entra
en un repositorio se da por publicado.

## Dónde viven los datos

| Qué | Dónde |
|---|---|
| Memoria, skills aprendidas, sesiones y credenciales de Hermes | `~/.hermes/` |
| Tarjetas, línea de tiempo, conversaciones, apps creadas | `~/.local/share/pocketalfred/` |
| Configuración personal de pocketAlfred | `~/.config/pocketalfred/` |

Directorios 700, ficheros 600. Nunca escribas datos de la persona en otro
sitio, y menos dentro de un repositorio.

## Qué no sale nunca del teléfono

- Credenciales: `~/.hermes/.env`, `auth.json`, `mcp-tokens/`, `~/.claude`,
  `~/.ssh`, claves, tokens y códigos de un solo uso. No los leas salvo que la
  tarea lo exija, no los muestres y no los copies.
- Memoria, sesiones, conversaciones, tarjetas y registros.
- Identificadores del aparato y de la red: IMEI, números de serie, MAC, UUID,
  nombres de redes Wi-Fi, IPs.

Enviar algo fuera (correo, mensaje, subir un fichero, una petición a un
servicio con datos de la persona) siempre pide confirmación, diciendo qué sale
y a quién.

## Repositorios

- Nunca metas en un commit nombres, correos, teléfonos, direcciones, usuario
  del sistema, hostname, rutas reales de `/home` (usa `~` o `/home/user`),
  redes, IPs ni claves. En ejemplos: `persona@example.com`, `192.0.2.x`.
- Nunca `git push`, ni remotos, ni `--no-verify`.
- En el repositorio de pocketAlfred, antes de cada commit:
  `sh herramientas/comprobar-privacidad.sh --preparado`.

## Skills aprendidas

Una skill que Hermes crea o modifica por su cuenta es **dato personal** hasta
que una persona la revisa: puede llevar nombres, horarios o rutas. No la copies
a ningún repositorio; si parece útil para todos, dilo y que la persona decida.

## Mínimo necesario

Para cada tarea, usa solo los datos que hacen falta (ver también la skill
`tarjetas`). Si no sabes si algo es personal, trátalo como personal.
