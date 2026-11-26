# Privacidad: modelo de amenaza y reglas

pocketAlfred pone un agente con memoria, credenciales y acceso al sistema en un teléfono personal,
y ese mismo agente programa y hace commits en este repositorio. El repositorio es público. El
riesgo principal no es un atacante externo, sino que un dato personal acabe en un commit por
descuido, sea de una persona o de un agente.

## Qué no puede salir nunca

Memoria del agente, skills aprendidas, tokens y credenciales, conversaciones, tarjetas y línea de
tiempo de la persona, nombre de usuario del sistema, hostname, rutas reales de `/home`, correos,
teléfonos, direcciones MAC, IMEI, números de serie, UUID de particiones o dispositivos, nombres de
redes Wi-Fi e IPs. Una vez publicado en git, hay que darlo por filtrado aunque se borre.

## Dónde viven los datos

Siempre fuera del árbol del repositorio:

| Datos | Ruta | Permisos |
|---|---|---|
| Memoria, skills aprendidas, credenciales y sesiones de Hermes | `~/.hermes` (o lo que fije `HERMES_HOME`) | 700 / 600 |
| Datos de pocketAlfred: tarjetas, línea de tiempo, conversaciones, archivo de descartadas, lo elegido en la bienvenida (`persona.json`, `onboarding.json`) | `~/.local/share/pocketalfred/` | 700 / 600 |
| Configuración personal de pocketAlfred | `~/.config/pocketalfred/` | 700 / 600 |
| Lista personal de palabras prohibidas | `~/.config/pocketalfred/prohibidas.txt` | 600 |

Directorios en 700 y ficheros en 600: solo los lee el usuario que ejecuta el núcleo.

Reglas para el código:

- El código nunca escribe dentro de su propio árbol. Las rutas de datos salen de
  `$XDG_DATA_HOME`/`$XDG_CONFIG_HOME` (con los valores por defecto de arriba), nunca de la
  carpeta del programa.
- El checkout del repositorio en el teléfono nunca contiene datos de ejecución. Si un programa
  necesita un fichero de ejemplo, va con valores de ejemplo: `/home/user` (el usuario por
  defecto de postmarketOS), `persona@example.com`, IPs de documentación (`192.0.2.x`).
- Los registros (`*.log`) y las capturas de pantalla también son datos personales.

## El teléfono no publica

- El teléfono no tiene credenciales de escritura en GitHub. Los agentes hacen commits locales y
  **nunca** `git push`.
- Publicar se hace desde el ordenador de la persona mantenedora, con dos remotos:
  - `privado`: el repositorio privado de desarrollo (`pocketalfred-dev`; su URL termina en
    `-dev`). Ahí va el trabajo diario: `git push privado main`. El gancho pasa la comprobación
    completa, pero no pide auditoría.
  - `publico`: el repositorio público (`pocketalfred`). Solo recibe lo que ha pasado una
    auditoría humana: `POCKETALFRED_AUDITADO=1 git push publico main`.
  Ante la duda, el gancho trata un remoto como público: lo es si se llama `publico` o si su URL
  no termina en `-dev`.
- Una skill, tarjeta, widget o app generada por el agente es un dato personal hasta que una
  persona la revisa: puede llevar dentro nombres, horarios o rutas. Pasarla al repositorio es un
  paso manual, con su propio commit y su revisión.

## Las barreras

1. **`.gitignore`**: ignora carpetas y ficheros de datos (`.hermes/`, `memoria/`, `memories/`,
   `sessions/`, `conversaciones/`, `datos/`, `capturas/`), credenciales (`.env*`, `*.env`,
   `auth.json`, `credentials*`, `*.pem`, `*.key`), bases de datos, registros y binarios.
   No se ignora `*token*` entero porque taparía código legítimo (`tokens.py`,
   `ContadorTokens.qml`); se ignoran los ficheros de datos con «token» en el nombre (`*.token`,
   `token`, `tokens`, `.token*`, `*token*.json`, `*token*.txt`, `*token*.yaml`, `*token*.yml`).
2. **Gancho `pre-commit`** (`.githooks/pre-commit`): rechaza las mismas rutas de datos aunque se
   añadan con `git add -f`, rechaza ficheros de más de 1 MB y ejecuta
   `herramientas/comprobar-privacidad.sh --preparado` sobre todo lo que hay en el índice y sobre
   la identidad del autor. El gancho `commit-msg` revisa además el mensaje del commit.
3. **Gancho `pre-push`** (`.githooks/pre-push`): siempre ejecuta `comprobar-privacidad.sh
   --todo` sobre el árbol y **todo** el historial (contenido, rutas, autores, fechas, mensajes y
   referencias), también al remoto privado. Al remoto público se niega a empujar salvo que se
   defina `POCKETALFRED_AUDITADO=1`. La variable es un freno deliberado: obliga a que una
   persona revise lo que se va a publicar antes de cada push al público. Un agente no debe
   definirla nunca.
4. **Lista personal de palabras prohibidas**, fuera del repositorio
   (`~/.config/pocketalfred/prohibidas.txt`, o la que indique `POCKETALFRED_PROHIBIDAS`): una
   palabra o frase por línea, sin distinguir mayúsculas ni tildes. Contiene el usuario del sistema, el
   hostname, correos, nombre real, nombres de redes Wi-Fi, direcciones... Nunca se publica y no
   admite excepciones. Sin ella, `--todo` se niega a dar el repositorio por auditado.

Los ganchos se activan en cada clon con `git config core.hooksPath .githooks`.
Saltárselos con `--no-verify` está prohibido.

## Qué comprueba `comprobar-privacidad.sh`

Además de la lista personal, reglas genéricas:

| Regla | Qué busca | Se permite siempre |
|---|---|---|
| `clave-anthropic`, `clave-sk`, `clave-xai`, `clave-google` | Claves de API con sus prefijos habituales | |
| `token-github`, `token-slack`, `jwt` | Tokens de GitHub, Slack y JWT | |
| `clave-privada` | Bloques de clave privada (PEM, OpenSSH, PGP) | |
| `campo-secreto` | Campos JSON como `"access_token"`, `"refresh_token"`, `"api_key"` con valor | |
| `correo` | Direcciones de correo | el noreply de GitHub **de la identidad configurada** en el repo (`git config user.email`; ningún otro `@users.noreply.github.com`), `noreply@anthropic.com`, dominios `example.*` y los TLD reservados `.example`, `.invalid`, `.test`, `.localhost` |
| `ruta-home` | `/home/<usuario>` | `/home/user` |
| `run-user` | `/run/user/<número>` (revela el uid) | (usa `/run/user/$(id -u)`) |
| `mac` | Direcciones MAC | todo ceros, todo `ff` |
| `ipv4` | Direcciones IPv4 | `127.x.x.x`, `0.0.0.0`, `172.16.42.1` (dirección USB por defecto de postmarketOS), `192.0.2.x`, `198.51.100.x`, `203.0.113.x`, máscaras `255.255.255.x` |
| `ipv6` | Direcciones IPv6 globales | `::1`, `::`, enlace local `fe80::/10`, ULA `fc00::/7`, documentación `2001:db8::/32`, multidifusión `ff00::/8`; horas (`10:30:00`) y MAC no cuentan |
| `telefono` | Teléfonos españoles de 9 cifras (empiezan por 6, 7, 8 o 9), juntas o en grupos con espacios, puntos o guiones, con o sin `+34`/`0034` | |
| `telefono-int` | Teléfonos con `+` y prefijo internacional, de 8 a 15 cifras | |
| `imei` | 15 cifras seguidas | |
| `serie` | Un código de 6 o más tras `serial`, `serialno`, `número de serie`, `S/N` | de relleno: `XXXX…`, `0000…`, `0123456789…` |
| `uuid` | UUID | el nulo y los de la base Bluetooth (`…-0000-1000-8000-00805f9b34fb`) |
| `binario`, `imagen` | Cualquier fichero binario (lo que git no da por texto) o imagen (`png`, `jpg`, `svg`, `webp`...), en el árbol y en el historial | solo con una excepción `binario:<ruta>` |
| `zona-horaria` | Commits con fecha fuera de UTC | |

Los hallazgos salen como `lugar:regla:valor`, con el valor enmascarado (dos caracteres y la
longitud) para que la salida no repita el secreto. `gitleaks` se ejecuta también (sin respetar
los comentarios `gitleaks:allow`). Con `--todo` es **obligatorio**: si no está o falla, la
comprobación sale con error y no da el repositorio por auditado. Saltarlo a propósito
(`POCKETALFRED_SIN_GITLEAKS=1`, lo usan las pruebas) deja un aviso bien visible; no lo hagas
antes de publicar.

Los commits se hacen con `TZ=UTC git commit ...` para no revelar la zona horaria; la comprobación
rechaza los que no.

### Excepciones

Un valor legítimo que dispara una regla (un UUID estándar, un correo de un proyecto ajeno) se
añade, exacto y con un comentario que lo justifique, a `herramientas/privacidad-permitido.txt`.
Un binario o una imagen que deba estar en el repositorio se añade como `binario:<ruta>`.
Ese fichero está versionado y cualquier cambio en él se revisa a mano antes de publicar: es la
forma más fácil de colar un dato.

### Falsos positivos conocidos

- Números de versión de cuatro componentes que parecen IPs: si todos los números son menores
  de 256, salta `ipv4`.
- Identificadores de 15 cifras que no son IMEI.
- Correos de proyectos ajenos en avisos de copyright o en documentación, y direcciones SSH de
  git con forma de correo (usuario `git` en el servidor de GitHub).
- Valores de ejemplo en JSON con forma de secreto: un texto de relleno de ocho o más letras
  como valor de `"api_key"` salta. Usa `"<clave>"` o `"..."`.
- Una palabra corta de la lista personal puede aparecer dentro de otras palabras.
- Tres números de tres cifras seguidos (coordenadas de toques en los guiones de prueba) pueden
  parecer un teléfono con espacios: `672 700 600`.
- Las excepciones de `privacidad-permitido.txt` incluyen valores que ya no usa el árbol
  actual pero sí versiones anteriores, como una dirección USB de otra subred.

## Si algo se filtra

1. **Primero, rotar**: revoca el token o la clave en el servicio y crea uno nuevo. Un secreto
   publicado se da por comprometido aunque se borre en minutos (hay copias y bots que rastrean
   GitHub en segundos).
2. Si es un dato personal que no se puede rotar (nombre, red Wi-Fi, IMEI), asúmelo como público.
3. Después, reescribir el historial para quitarlo (`git filter-repo` con `--replace-text` o
   `--invert-paths`), comprobar con `comprobar-privacidad.sh --todo`, y empujar con
   `--force` tras la auditoría. Avisa a quien tenga clones.
4. Si el repositorio está en GitHub, pide además la purga de cachés y de vistas de commits
   antiguos según su guía de eliminación de datos sensibles.
5. Añade a la lista personal o a las reglas lo que habría hecho falta para pararlo.
