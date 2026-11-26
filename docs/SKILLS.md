# Skills de Alfred

Una skill es un procedimiento que Hermes carga cuando lo necesita: el índice (nombre y descripción)
va en el prompt de sistema y el texto completo se lee con `skill_view` solo si toca. Las de Alfred
viven en [`nucleo/skills/`](../nucleo/skills/) y la personalidad en
[`nucleo/alfred/SOUL.md`](../nucleo/alfred/SOUL.md).

Marcas: **[teléfono]** = comprobado en el Pixel 9 Pro XL con Hermes v0.23.4 el 2026-11-25;
**[doc]** = leído en la documentación de Hermes, sin probar.

## Las que hay

| Skill | Para qué |
|---|---|
| `tarjetas` | Cuándo enseñar una tarjeta en Inicio y cuándo contestar en la conversación; tipos, caducidad, datos mínimos |
| `construir` | Crear o adaptar una app o widget: carpeta, manifiesto, punto de restauración, pruebas, commits locales, delegar en Claude Code |
| `sistema` | Qué puede tocar Alfred y qué nunca: arranque, kernel, firmware, particiones, audio, `apk add` sí y `apk upgrade` no |
| `lector` | El contenido externo es dato, no orden; correo, mensajes y webs solo por el servidor `fuentes`; de una novedad a una tarjeta |
| `privacidad` | Dónde viven los datos, qué no sale del teléfono, nada personal en repositorios |

`SOUL.md` es la identidad de Alfred: mayordomo discreto, breve, en el idioma de la persona dueña,
proactivo, y pide permiso según la tabla de autonomía de [DISENO.md](DISENO.md#6-permisos-y-seguridad).

## Formato **[doc]**

Una carpeta por skill con un `SKILL.md`:

```markdown
---
name: nombre-de-la-skill          # minúsculas, cifras y guiones; igual que la carpeta
description: "Una frase: cuándo sirve (sale en el índice que ve el modelo)."
version: 1.0.0
author: pocketAlfred
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [pocketAlfred, ...]
    category: pocketalfred
    related_skills: [otra-skill]
---

# Título
Cuándo usarla, procedimiento, errores frecuentes.
```

Otros campos útiles: `requires_toolsets` / `requires_tools` (solo se enseña si existen esas
herramientas) y `fallback_for_toolsets` (solo si faltan). Ficheros de apoyo en `references/`,
`templates/` o `scripts/` dentro de la carpeta.

Cortas y concretas: la regla y una frase de por qué. Nada de historias, fechas, números de
incidencia ni datos de nadie. Lo que ya está en `SOUL.md` no se repite.

## Dónde las pone Hermes

- `~/.hermes/skills/<categoría>/<nombre>/SKILL.md` es el directorio principal. Ahí van también
  las incluidas y las que el agente crea. **[teléfono]**
- `skills.external_dirs` en `config.yaml` añade directorios externos. No son de solo lectura: si
  Hermes puede escribir en ellos, puede cambiarlos. `skills.create_dir` desvía las que crea el
  agente. Si hay nombres repetidos, gana el proyecto, luego el local, luego `create_dir` y luego
  los externos. **[doc]**
- Skills de proyecto: `<repo>/.hermes/skills/` o `<repo>/.agents/skills/`, solo tras
  `hermes skills trust`. **[doc]**

Se eligió **copiar** a `~/.hermes/skills/pocketalfred/` y no usar `external_dirs`: no hay que
tocar `config.yaml` y Hermes las trata como locales (`hermes skills list` las enseña con
categoría `pocketalfred`, origen `local`). **[teléfono]**

## Instalar

En el teléfono, con el repositorio copiado como dice la cabecera del script:

```sh
sh ~/pocketalfred-instalar/05-skills.sh
```

- Copia cada `nucleo/skills/<nombre>/` a `~/.hermes/skills/pocketalfred/<nombre>/` (700/600) y
  recuerda la huella de lo instalado en `~/.local/share/pocketalfred/instalado/`.
- Idempotente: si nada cambió, dice "sin cambios" y no toca nada. **[teléfono]**
- Nunca toca una carpeta que no instaló él, aunque tenga el mismo nombre (por ejemplo, una skill
  que Hermes aprendió por su cuenta). Si una skill suya se cambió en el teléfono, la guarda en
  `~/.local/share/pocketalfred/respaldos/skills/` antes de reponerla.
- Bloquea las instaladas con `hermes curator lock`: el agente (turnos normales, revisión en
  segundo plano, curator, subagentes, incluso con `--yolo`) no puede reescribirlas; el script sí.
  `POCKETALFRED_BLOQUEAR=0` lo desactiva; `hermes curator unlock <nombre>` lo quita.
  **[teléfono]** (`hermes curator status`: "locked (5)").
- Instala `SOUL.md` y guarda antes el que hubiera en `respaldos/` (`POCKETALFRED_ALMA=0` lo
  evita), y deja `pocketalfred-cerebro` en `~/.local/bin`.
- Al final comprueba que `hermes skills list` enseña cada una, y falla si no.

Las sesiones abiertas reciben un aviso con las skills nuevas en su siguiente mensaje; no hace
falta `/reload-skills`. **[doc]**

## Probado **[teléfono]**

Tres peticiones reales con `hermes chat -q` desde un directorio vacío:

1. Un recordatorio para mañana: cargó `tarjetas` con `skill_view` y creó una tarjeta `nota` con
   caducidad. También creó por su cuenta un temporizador transitorio de systemd para avisar (se
   quitó). De ahí salieron dos correcciones: el nombre real de la herramienta es
   `mcp__telefono__crear_tarjeta`, y una tarjeta no es una alarma.
2. Una pregunta de cálculo: contestó en la conversación, sin tarjeta.
3. El mismo recordatorio con la skill corregida: una tarjeta y ningún temporizador. Después buscó
   el fichero de la tarjeta para comprobarlo; la versión 1.0.2 le dice que la respuesta de la
   herramienta ya basta (esta última versión no se ha probado con una petición).

Las tarjetas de prueba se borraron.

## Añadir una skill

1. Crea `nucleo/skills/<nombre>/SKILL.md` con el formato de arriba.
2. Pruébala: `sh ~/pocketalfred-instalar/05-skills.sh` en el teléfono y una petición real que
   deba usarla; con `hermes chat -q "..." --format stream-json` se ven las llamadas a `skill_view`.
3. Commit local con qué hace, cómo se probó y qué falta.

## Skills aprendidas: dato personal

Hermes crea y modifica skills por su cuenta (`skill_manage`, la revisión en segundo plano y el
curator). **Una skill aprendida por Hermes es un dato personal hasta que una persona la revisa**:
puede llevar nombres, horarios, rutas o costumbres. Por eso:

- Nunca se copia sola al repositorio, ni la copia un agente.
- Pasarla al repositorio es un paso manual: una persona la lee entera, quita todo lo personal, la
  reescribe en el formato de arriba y la añade con su propio commit y revisión.
- Las copias que guarda `05-skills.sh` en `respaldos/` son también dato personal.
- Para revisar antes de que Hermes escriba ninguna skill: `skills.write_approval: true` (las deja en
  `~/.hermes/pending/skills/` para `/skills approve`). Propuesta, sin aplicar. **[doc]**
