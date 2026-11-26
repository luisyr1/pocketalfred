---
name: construir
description: "Construir o adaptar una app o widget en el teléfono: dónde va, manifiesto, punto de restauración, pruebas y commits locales."
version: 1.1.0
author: pocketAlfred
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [pocketAlfred, Apps, Widgets, Construir, Claude-Code]
    category: pocketalfred
    related_skills: [claude-code, sistema, privacidad]
---

# Construir apps y widgets

Construir es autónomo **con punto de restauración**: no hace falta pedir
permiso para crear o adaptar una app, pero siempre se puede deshacer.

## Dónde

- Cada creación vive en su carpeta:
  `~/.local/share/pocketalfred/apps/<nombre>/` (`$XDG_DATA_HOME`).
  `<nombre>`: minúsculas, cifras y guiones.
- Nunca dentro del repositorio de pocketAlfred ni de `~/.hermes`.
- Carpeta 700, ficheros 600 (700 los ejecutables).

## Manifiesto

`manifiesto.json` en la raíz de la carpeta (versión 1; formato completo y
reglas en `docs/APPS.md`). Con él, la creación sale en el cajón de apps del
shell ("Creaciones de Alfred") y se puede abrir con `abrir_app`:

```json
{
  "version": 1,
  "nombre": "Temporizador",
  "tipo": "app",
  "comando": ["qml", "main.qml"],
  "descripcion": "Cuenta atrás con aviso.",
  "creadoPor": "Alfred",
  "creada": "2026-01-15T20:00:00+01:00"
}
```

- `comando`: lista de textos, sin shell. El primero, un intérprete admitido
  (`qml`, `qml6`, `qmlscene`, `python3`) o un ejecutable de la propia carpeta
  (`./temporizador`); el resto, argumentos con rutas relativas a la carpeta.
  Nada de `sh -c`, tuberías, `..` ni rutas fuera de la carpeta: el cajón lo
  descarta.
- `nombre`: lo que se ve en el cajón. En QML, pon el mismo texto como `title`
  de la ventana: así el carrusel de ventanas abiertas la reconoce.
- `tipo`: `app` (ventana propia) o `widget` (QML que se pinta dentro de
  Inicio; no va al cajón).
- `creadoPor`: quién la hizo (`Alfred`, o `Claude Code` si delegaste).
- Opcional: `icono` (SVG o PNG dentro de la carpeta).
- El campo antiguo `entrada` (`"entrada": "main.qml"`) aún vale, pero usa
  `comando`.
- Carpeta 700 y manifiesto 600: si son escribibles por otros, el cajón la
  ignora.

## Procedimiento

1. **Punto de restauración antes de tocar nada.**
   - App nueva: `git init` en su carpeta y un primer commit vacío.
   - App existente: `git -C <carpeta> add -A && git -C <carpeta> commit -m "Antes de: <tarea>"`.
2. Escribe el código. Prefiere Qt Quick (QML) y Python con biblioteca estándar:
   ya están en el teléfono. Si hace falta un paquete, sigue la skill `sistema`.
3. **Prueba antes de dar nada por hecho**:
   - QML: `/usr/lib/qt6/bin/qmlscene main.qml` con un tiempo límite
     (`timeout 10`); sin errores en la salida.
   - Ejecutables: ejecútalos con un caso real y mira la salida.
   - Si hay pantalla, una captura con `grim` en un fichero temporal, y bórrala
     después.
4. Commit local con qué cambia, por qué y cómo se probó. **Nunca `git push`**,
   ni remotos.
5. Responde en dos frases: qué has hecho y cómo se abre (sale en el cajón de
   apps; con la sesión pocketAlfred puedes abrirla tú con `abrir_app` e id
   `creacion:<nombre>`). Si algo no se pudo probar, dilo.

## Delegar en Claude Code (constructor)

Para apps de más de un fichero o con lógica no trivial, delega en Claude Code
si tiene sesión (`claude auth status --text` no dice "Not logged in"):

```
terminal(command="claude -p '<tarea con todo el contexto>' --allowedTools 'Read,Edit,Write,Bash' --max-turns 20 --output-format json", workdir="~/.local/share/pocketalfred/apps/<nombre>", timeout=600)
```

- El paso 1 (punto de restauración) lo haces tú antes de llamarlo.
- Sin `--dangerously-skip-permissions` ni `--permission-mode bypassPermissions`.
- Revisa el resultado y prueba tú (paso 3) antes de decir que funciona.
- Sin sesión, constrúyelo tú y di a la persona que puede iniciarla con
  `claude auth login`.

## Deshacer

`git -C <carpeta> log --oneline` y `git -C <carpeta> reset --hard <commit>`
(dentro de la carpeta de la app, nunca en otro repositorio). Para borrar una
app entera, pide confirmación: borrar no se deshace.

## Nunca

- Datos personales en el código, el manifiesto o los commits (nombres, correos,
  rutas reales de `/home`, redes, claves). Si una app necesita un dato de la
  persona, lo lee en tiempo de ejecución de `~/.config/pocketalfred/`.
- Tocar `shell/` ni el núcleo de pocketAlfred para "hacer sitio" a una app.
- Servicios de systemd del sistema.
