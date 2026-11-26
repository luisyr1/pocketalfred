# pocketAlfred

[English](README.md) · **Español**

Capa agéntica para teléfonos con postmarketOS. Un agente de IA (Hermes Agent, de Nous Research)
corre en el teléfono como núcleo del sistema. Un shell a pantalla completa en Qt Quick sustituye
a la rejilla de apps: pides las cosas por escrito, y el agente contesta y enseña lo importante
como tarjetas (un vuelo, una reunión, un paquete...) que caducan solas o se pueden conservar. No
es una distribución: se instala encima de postmarketOS, junto a Phosh, sin sustituirlo.

> [!WARNING]
> **Seguridad del audio (Pixel 9 Pro XL).** Con el port actual de postmarketOS, los altavoces
> del Pixel 9 Pro XL no tienen firmware de protección. El port limita el volumen en hardware:
> suena flojo a propósito y no hay que compensarlo (ni subiendo el límite ni amplificando por
> software). En otro port u otro teléfono sin ese límite, reproducir sonido a volumen normal
> puede dañar los altavoces. pocketAlfred no reproduce audio por su cuenta y en su sesión deja
> mudo el teclado en pantalla, pero no controla lo que hagan otras apps.

## Estado

**Prototipo.** Funciona en un teléfono: un Google Pixel 9 Pro XL (`komodo`) con postmarketOS
edge. No se ha probado en ningún otro. Habrá asperezas y cambios que rompen cosas.

Lo que funciona (en ese teléfono, salvo donde se dice):

- El shell: Inicio con tarjetas y el resumen del día, la pantalla de petición con la respuesta
  en streaming, la línea de tiempo (*Tu día*), el archivo de descartadas, el cajón de apps, las
  ventanas abiertas y la hoja de Ajustes. Una tarjeta se desliza para descartarla o conservarla.
- El núcleo: Hermes Agent en postmarketOS (musl, aarch64), un puente entre el shell y Hermes
  (ACP) y un servidor MCP con el que el agente crea tarjetas, anota en el día y abre apps.
- Una sesión propia sobre phoc, elegible en la pantalla de acceso junto a Phosh (que sigue siendo
  la sesión por defecto). Primer arranque en la pantalla real el 2026-11-26: el tacto, los
  deslizamientos y el botón de encendido funcionan. Las notificaciones de las apps salen como
  tarjetas; aplicar una de sus acciones pide una confirmación de un toque (esto último es
  nuevo y solo se ha probado en el ordenador).
- Una bienvenida de siete pasos, la elección del proveedor del modelo («cerebro») entre los que
  admite Hermes, y el aprendizaje de lo que se conserva o descarta (cuentas, sin modelo).
- Un *lector* aparte (un perfil de Hermes sin herramientas) que convierte correos, mensajes o
  webs en datos con forma fija, para que el agente que actúa no vea nunca el texto original. El
  servidor de correo y mensajes que lo usa solo se ha probado en el ordenador, con datos de
  ejemplo; IMAP y Teams están solo esbozados.

Lo que todavía no funciona:

- **La voz.** El reconocimiento y la síntesis se midieron en el teléfono, fichero a fichero
  ([docs/VOZ.md](docs/VOZ.md)), pero no están conectados al shell: se escribe.
- La entrada por cámara o foto, pagos y reservas, y las apps que construye el agente (diseñado,
  sin hacer).
- La pantalla de bloqueo existe, pero va desactivada por defecto y no se ha probado en la
  pantalla real.
- Cualquier teléfono que no sea el Pixel 9 Pro XL (ver [Lo específico del Pixel 9 Pro XL](#lo-específico-del-pixel-9-pro-xl)).

El repositorio no tiene capturas (pueden llevar datos personales). El shell hace las suyas en el
ordenador, con tarjetas ficticias:
`cd shell && ./lanzar.sh --ventana --simulado --captura x.png --salir-tras 6`.

## Requisitos

- Un teléfono con **postmarketOS edge** con **phoc** y **Phosh** (la sesión usa el mismo phoc;
  Phosh queda instalado como respaldo), acceso SSH por USB y un usuario con `sudo`.
- Una cuenta de un **proveedor de IA** que admita Hermes Agent (suscripción de ChatGPT, cuenta de
  Anthropic, xAI, Gemini u OpenRouter...). El modelo no corre en el teléfono. Ver
  [docs/CEREBROS.md](docs/CEREBROS.md).
- **Hermes Agent**, que instala `instalar/02-hermes.sh` (unos 2 GB en `~/.hermes`).
- Un ordenador con `ssh`, `scp`, `tar` y `git` desde el que instalar. Para el shell en el
  ordenador (opcional): Qt 6 con Qt Quick (`qml6` o `qml`).

## Instalación

Todo se hace desde un clon de este repositorio en el ordenador, por SSH. Ningún paso toca el
kernel, las particiones de arranque, el firmware ni Mesa.

1. Conecta el teléfono por USB y comprueba que `ssh user@172.16.42.1` funciona. Es la dirección
   USB por defecto de postmarketOS; algunos ports usan otra subred USB. Si cambia, indícala:

   ```sh
   export POCKETALFRED_TELEFONO=user@<teléfono>   # por defecto: user@172.16.42.1
   export SSH_OPTS="-i ~/.ssh/tu_clave"           # opcional
   ```

2. Lanza la instalación desde el ordenador:

   ```sh
   sh instalar/desde-ordenador.sh            # todo (pide sudo en el teléfono para apk)
   sh instalar/desde-ordenador.sh shell      # después: solo pocketAlfred, sin apk ni Hermes
   ```

   Copia los scripts a `~/pocketalfred-instalar/` en el teléfono y ejecuta, por orden:

   | Script | Qué hace |
   |---|---|
   | `00-comprobar-telefono.sh` | Comprueba el teléfono (sin cambiar nada); para si hay otro `apk` en marcha |
   | `01-paquetes.sh` | `apk add` de Qt 6 y unas pocas herramientas (antes en simulacro; nunca kernel, dispositivo, firmware ni Mesa) |
   | `02-hermes.sh` | Hermes Agent para tu usuario, con su instalador oficial comprobado por sha256 |
   | `03-shell.sh` | Prepara el shell en `~/pocketalfred-proto/` |
   | `04-nucleo.sh` | Servidor MCP «telefono» y puente shell↔Hermes, en `~/.local/lib/pocketalfred/` |
   | `05-skills.sh` | Las skills de Alfred, su personalidad (`SOUL.md`) y el selector de cerebros |
   | `07-endurecer-hermes.sh` | Añade a Hermes reglas que prohíben (reiniciar, paquetes de kernel y firmware...) |
   | `09-aprendizaje.sh` | El aprendizaje por señales (deja su temporizador sin activar) |
   | `10-lector.sh` | El perfil *lector* de Hermes, sin herramientas |
   | `11-fuentes.sh` | El servidor de correo y mensajes a través del lector (sin registrar por defecto) |

3. En el teléfono, inicia sesión en tu proveedor con Hermes (por ejemplo
   `hermes auth add openai-codex`; ver [docs/CEREBROS.md](docs/CEREBROS.md)) y registra el
   servidor MCP «telefono» en `~/.hermes/config.yaml` con el fragmento de
   [`nucleo/hermes-mcp.yaml`](nucleo/hermes-mcp.yaml). Compruébalo con `hermes mcp test telefono`.

4. Pasos opcionales, en el teléfono:

   ```sh
   sh ~/pocketalfred-instalar/06-sesion.sh                    # sesión propia en la pantalla de acceso (sudo, solo /usr/local)
   sh ~/pocketalfred-instalar/09-aprendizaje.sh --registrar   # que Alfred consulte lo aprendido
   sh ~/pocketalfred-instalar/11-fuentes.sh --registrar       # correo y mensajes a través del lector
   sh ~/pocketalfred-instalar/08-voz.sh                       # modelos de voz locales (~760 MB; la interfaz aún no los usa)
   ```

5. Arráncalo: elige «pocketAlfred» en la pantalla de acceso (tras `06-sesion.sh`), o ejecuta
   `~/pocketalfred-proto/lanzar.sh` por SSH con la sesión de Phosh iniciada.

### Deshacer

Cada script dice en su cabecera cómo deshacerlo. En resumen:

- `sh ~/pocketalfred-instalar/06-sesion.sh --quitar` quita la sesión; Phosh no se ha tocado.
- `07`, `09` y `11` añaden bloques entre marcas `# pocketalfred: ...` en `~/.hermes/config.yaml`
  y guardan una copia en `~/.local/share/pocketalfred/respaldos/`: borra esos bloques o repón la
  copia. Quita también la entrada «telefono» que añadiste a mano en el paso 3.
- `hermes profile delete lector --yes` quita el perfil del lector.
- `rm -rf ~/.local/lib/pocketalfred ~/pocketalfred-proto ~/pocketalfred-instalar` quita los
  programas. Tus datos viven en `~/.local/share/pocketalfred/` y `~/.config/pocketalfred/`
  (bórralos solo si quieres perderlos); Hermes y su memoria, en `~/.hermes`.
- `sudo apk del` de los paquetes de `01-paquetes.sh` y `08-voz.sh`, si nada más los usa.

## Estructura del repositorio

| Carpeta | Contenido |
|---|---|
| [`shell/`](shell/) | La interfaz en Qt Quick (QML): `main.qml`, `componentes/` (un fichero por pantalla y tipo de tarjeta), `ejemplos/` (tarjetas ficticias), `lanzar.sh` |
| [`nucleo/`](nucleo/) | El núcleo: servidor MCP (`servidor_mcp.py`), puente shell↔Hermes (`puente.py`), bienvenida (`onboarding.py`), ajustes; `skills/` y `alfred/` (skills y personalidad de Alfred), `cerebros/` (proveedores del modelo), `aprendizaje/`, `lector/` y `fuentes/` (correo y mensajes) |
| [`sesion/`](sesion/) | La sesión propia sobre phoc: el ayudante (`ayudante.py`: escudo, notificaciones, apps, bloqueo), ficheros del sistema, teclado mudo, sesión de prueba sin pantalla y sus guiones |
| [`voz/`](voz/) | Voz a texto y texto a voz locales: motores, medidas, frases de prueba |
| [`instalar/`](instalar/) | Scripts de instalación `00` a `11` y `desde-ordenador.sh` |
| [`herramientas/`](herramientas/) | Comprobación de privacidad (`comprobar-privacidad.sh`) y su lista de excepciones justificadas |
| [`tests/`](tests/) | Pruebas de la comprobación de privacidad y de los ganchos: `sh tests/ejecutar.sh` |
| [`.githooks/`](.githooks/) | Ganchos de privacidad (`pre-commit`, `commit-msg`, `pre-push`) |
| [`docs/`](docs/) | Documentación de diseño y de referencia, con índice abajo |

Pruebas en Python (cada una por su cuenta, sin teléfono ni cuenta de IA), con `python3 -I`:
`nucleo/probar_mcp.py`, `nucleo/probar_onboarding.py`, `nucleo/probar_ajustes.py`,
`nucleo/aprendizaje/probar.py`, `nucleo/lector/probar.py`, `nucleo/fuentes/probar.py`,
`sesion/probar_sesionconf.py`, `sesion/probar_ajustes_ayudante.py` y `sesion/probar_avisos.py`
(las dos últimas necesitan py3-dbus y py3-gobject).

## Documentación

| Documento | Tema |
|---|---|
| [DISENO.md](docs/DISENO.md) | Diseño: principios, arquitectura, pantallas, permisos |
| [SESION.md](docs/SESION.md) | La sesión propia sobre phoc, bloqueo, teclado, recuperación |
| [TARJETAS.md](docs/TARJETAS.md) | Formato y tipos de tarjetas |
| [DIA.md](docs/DIA.md) | La línea de tiempo y la navegación |
| [APPS.md](docs/APPS.md) | Cajón de apps, ventanas y vuelta a Alfred |
| [AJUSTES.md](docs/AJUSTES.md) | La hoja de Ajustes |
| [ONBOARDING.md](docs/ONBOARDING.md) | La bienvenida |
| [CEREBROS.md](docs/CEREBROS.md) | Elegir y añadir proveedores del modelo |
| [SKILLS.md](docs/SKILLS.md) | Las skills de Alfred |
| [APRENDIZAJE.md](docs/APRENDIZAJE.md) | Aprender de lo que se conserva y se descarta |
| [LECTOR.md](docs/LECTOR.md) | El lector: leer contenido ajeno sin poder actuar |
| [FUENTES.md](docs/FUENTES.md) | Correo, mensajes y webs a través del lector |
| [VOZ.md](docs/VOZ.md) | Voz local: medidas y elección |
| [PRIVACIDAD.md](docs/PRIVACIDAD.md) | Modelo de amenaza y reglas de privacidad (léelo antes de contribuir) |
| [AGENTES.md](AGENTES.md) | Reglas para los agentes de IA que trabajan en el repositorio |

## Lo específico del Pixel 9 Pro XL

Casi todo pocketAlfred es genérico (QML, Python, sh POSIX). Lo que depende del Pixel 9 Pro XL
lleva en el código el comentario `DISPOSITIVO (Pixel 9 Pro XL)`; se listan con
`git grep -n "DISPOSITIVO ("`. Para otro teléfono, adapta:

- **El agujero de la cámara**: la zona segura de arriba por defecto
  (`shell/componentes/Tema.qml`; `--recorte=Y0:Y1:ANCHO` o `--recorte=no` en `shell/lanzar.sh`).
- **El tamaño de pantalla**: la sesión de prueba sin pantalla usa una salida de 1344x2992 a
  escala 3 (`sesion/probar-sesion.sh`), y los guiones de `sesion/pruebas/` tocan en coordenadas
  físicas de esa pantalla (`tocar.py`, `guion-*.sh`).
- **Los nombres de paquetes** del kernel y del dispositivo (`linux-google-zumapro`,
  `device-google-komodo`), solo como casos de prueba en `instalar/07-endurecer-hermes.sh`.
- **Los núcleos de la CPU** de las medidas de voz (`voz/medir.sh`, Tensor G4).
- **La dirección USB**: `POCKETALFRED_TELEFONO` (ver Instalación).
- **El audio**: lee el aviso del principio y [docs/SESION.md](docs/SESION.md).

## Privacidad

El agente tiene memoria, credenciales y acceso al sistema, y los agentes también hacen commits en
este repositorio. Los datos personales nunca entran en él: los de ejecución viven en `~/.hermes`,
`~/.local/share/pocketalfred/` y `~/.config/pocketalfred/`, y los ganchos de git pasan
[`herramientas/comprobar-privacidad.sh`](herramientas/comprobar-privacidad.sh) en cada commit y
cada push. Actívalos en cada clon:

```sh
git config core.hooksPath .githooks
```

El desarrollo va en un repositorio privado; a este, público, solo llega lo que ha pasado una
auditoría humana. Detalles en [docs/PRIVACIDAD.md](docs/PRIVACIDAD.md).

## Licencia

El código es [MIT](LICENSE). El módulo de voz importa Piper (GPL-3.0) y, a través de él,
espeak-ng: cuando se ejecuta, el programa combinado queda bajo la GPL-3.0. Los audios de prueba
de terceros (parte, CC BY-NC) no se redistribuyen. Ver [NOTICE](NOTICE).
