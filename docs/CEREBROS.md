# Cerebros: qué modelo piensa por Alfred

Alfred no ejecuta el modelo de lenguaje en el teléfono: lo pone una suscripción o una clave de
terceros, a través de Hermes Agent. Este documento explica cómo se cambia de cerebro, cómo se
añade uno y qué papel cumple cada uno.

Marcas: **[teléfono]** = comprobado en el Pixel 9 Pro XL con Hermes v0.23.4 el 2026-11-25;
**[código]** = leído en el código de Hermes instalado en el teléfono; **[doc]** = leído en la
documentación de Hermes (la que trae la instalación, `website/docs/`) o del fabricante, sin probar.

## Papeles

| Papel | Qué es | Dónde se configura |
|---|---|---|
| principal | El modelo con el que habla Alfred | `model.provider`, `model.default` (y `model.base_url`) en `~/.hermes/config.yaml` |
| respaldo | Se usa si el principal falla (límite, caída, conexión) | `fallback_providers:` (lista de `{provider, model}`) |
| lector | Modelo de los subagentes que leen contenido externo | Un perfil de Hermes propio (ver abajo) |
| constructor | Agente de programación que construye apps y widgets | Un CLI (Claude Code) al que Hermes llama por terminal |

Los cerebros previstos, con su proveedor de Hermes, cómo se inicia sesión y su estado, están en
[`nucleo/cerebros/cerebros.json`](../nucleo/cerebros/cerebros.json).

## Cambiar el cerebro principal

```sh
pocketalfred-cerebro listar          # cerebros, papel y si hay sesión (* = el actual)
pocketalfred-cerebro actual          # proveedor, modelo y base_url de ahora
pocketalfred-cerebro usar claude     # cambia; guarda el anterior
pocketalfred-cerebro volver          # deshace el último cambio
pocketalfred-cerebro listar --json   # solo los de Hermes, en JSON (lo usa la bienvenida del shell)
```

- No inicia sesiones. Si el cerebro no tiene sesión, no cambia nada, sale con código 3 y enseña
  el comando que tiene que ejecutar la persona dueña (por ejemplo
  `hermes auth add anthropic --type oauth`). **[teléfono]**
- Escribe con `hermes config set` y guarda antes una copia de `config.yaml` (las 10 últimas) y
  los valores anteriores en `~/.local/share/pocketalfred/cerebros/` (700/600). **[teléfono]**
- `hermes config set` reescribe `config.yaml` y quita unas 300 líneas de comentarios de
  plantilla; los valores quedan intactos. Por eso `volver` repone el fichero entero de antes del
  cambio cuando sus datos coinciden exactamente con los actuales. **[teléfono]**
- Al cambiar `model.provider`, Hermes borra él solo el `model.base_url` del proveedor anterior.
  **[teléfono]**
- Las sesiones abiertas siguen con el modelo con el que empezaron; las nuevas usan el nuevo. Dentro
  de una sesión, `/model` cambia entre proveedores que ya tienen sesión. **[doc]**
- `--perfil <nombre>` actúa sobre otro perfil de Hermes (`hermes -p`); `--cerebros <fichero>`
  usa otra lista. Una lista personal en `~/.config/pocketalfred/cerebros.json` tiene prioridad
  sobre la del repositorio.

Prueba hecha **[teléfono]**: `listar`, `actual`, `usar claude` (rechazado: sin sesión),
`usar claude-code` (rechazado: es un CLI) y dos veces `usar chatgpt-astra` + `volver`. El cambio duró
unos 16 s. Al acabar, `openai-codex` / `gpt-6.2-sol` / base_url de Codex, y `config.yaml`
idéntico byte a byte al del principio (mismo sha256).

Otras formas de cambiar, sin el script:

- Para una sola ejecución: `hermes -z "..." --provider anthropic -m claude-sonnet-5-5` (también
  `HERMES_INFERENCE_MODEL`). **[doc]**
- A mano: `hermes config set model.provider <id>` y `hermes config set model.default <modelo>`.
  **[teléfono]**
- `hermes model` es el selector interactivo; además es donde se hacen algunos inicios de sesión. **[doc]**

## Añadir un cerebro

1. Inicia sesión (lo hace la persona dueña, en el teléfono):
   `hermes auth add <proveedor>` (`--type oauth` o `--type api-key` según el caso), o `hermes model`.
   Comprueba con `hermes auth status <proveedor>`.
2. Añade una entrada a `cerebros.json` (o a la copia personal): `id`, `tipo: "hermes"`,
   `proveedor` (el id de Hermes), `modelo`, `base_url` si el proveedor lo necesita, `sesion` (el
   comando del paso 1), `papeles` y `estado`.
3. `pocketalfred-cerebro usar <id>`.

OpenRouter u otro proveedor con clave sigue el mismo camino. Para un endpoint propio
compatible con OpenAI, Hermes admite `model.base_url` o una entrada en `providers:`. **[doc]**

## Lo que dice la documentación de cada suscripción **[doc]**

| Suscripción | Proveedor de Hermes | Inicio de sesión | Ojo |
|---|---|---|---|
| ChatGPT | `openai-codex` | `hermes auth add openai-codex` (código de dispositivo) | Cómo cuenta contra el plan: no documentado. **Con sesión [teléfono]** |
| Claude Max | `anthropic` | `hermes auth add anthropic --type oauth` | Solo funciona con créditos de uso extra comprados y solo gasta esos, no la cuota de Max. La cuota de Max se aprovecha con Claude Code como constructor |
| SuperGrok / X Premium+ | `xai-oauth` | `hermes auth add xai-oauth` (navegador) | Un 403 tras el login es una limitación del nivel de la suscripción |
| Gemini (Google AI Pro/Ultra) | `gemini` | Solo clave: `hermes auth add gemini --type api-key` | No hay forma de usar la suscripción de consumo; la clave de AI Studio factura aparte |
| OpenRouter | `openrouter` | `hermes auth add openrouter --type oauth` o clave | Pago por uso |

`auth.adopt_external_logins` está en `false` en el teléfono **[teléfono]**: Hermes no toma
prestados los logins de Claude Code ni de Codex CLI; cada uno inicia sesión por su lado.

## Respaldo y modelos auxiliares **[doc]**

- `hermes fallback add` (el mismo selector que `hermes model`) añade a `fallback_providers:`;
  `hermes fallback check [--live]` comprueba la cadena sin abrir sesión. Hoy la cadena está vacía.
- Tareas auxiliares con su propio proveedor (`auxiliary.<tarea>.provider/model`): `vision`,
  `compression`, `mcp`, `approval` (la que decide en modo `smart`), `title_generation`, `review`,
  `curator`... En `auto` usan el modelo principal y, si falla, la cadena de respaldo; con un
  principal elegido, Hermes no salta a otro proveedor por su cuenta.
- `hermes moa` configura una "mezcla de agentes" (varios modelos que responden y uno que agrega):
  sirve para orquestar varios cerebros en una sola petición.

## Lector: subagentes sin herramientas de sistema **[doc]**

`delegate_task` crea subagentes con `output_schema` (forma fija de la respuesta). Los subagentes
**heredan las herramientas del padre**: el modelo no puede recortárselas. Solo les quita
`delegate_task`, `clarify`, `memory`, `send_message` y `cronjob`. `delegation.model` y
`delegation.provider` fijan el modelo de todos los subagentes.

Para separar de verdad lector y actor hay un **perfil** de Hermes para el lector, `lector`, que
**existe y está probado** en el teléfono (`docs/LECTOR.md`, `instalar/10-lector.sh`): sin ninguna
herramienta (0 en cli, cron, api_server y acp), sin MCP y sin memoria, con el login del perfil
principal (no copia credenciales). Se usa con `pocketalfred-leer` (`nucleo/lector/leer.py`):

```sh
pocketalfred-leer --esquema correo < correo.txt   # JSON validado por stdout, o nada
# por dentro: hermes -p lector chat --query-file - --oneshot --format stream-json
```

El actor solo trabaja con ese JSON. Para que Alfred no vea nunca el texto original, el correo y
los mensajes le llegan por el servidor MCP `fuentes`, que los trae por código, se los pasa al
lector y devuelve solo el resultado validado (`docs/FUENTES.md`).

Con el plugin oficial `advanced-delegation`, `delegation.backend: profile_routes` permite
delegar en ese perfil desde `delegate_task`. Ojo: un perfil enrutado comparte sus credenciales con
quien delega.

## Aprobaciones de comandos **[doc] [código]**

- `approvals.mode`: `smart` (por defecto: un modelo auxiliar aprueba lo de bajo riesgo, deniega lo
  peligroso y pregunta lo dudoso), `manual` u `off` (equivale a `--yolo`).
- Las sesiones sin nadie que conteste siguen `cron_mode`, `single_query_mode` y `unattended_mode`,
  que por defecto son `deny`.
- La ayuda de `hermes -z` dice que las aprobaciones "se saltan", pero el código instalado marca
  `-z`/`-q` como sesión de una sola consulta y aplica `approvals.single_query_mode` (`deny` por
  defecto). **[código]**
- Debajo de todo está una lista fija de comandos catastróficos, que se bloquean siempre, y
  `approvals.deny`, la lista propia, que también vale con `--yolo`.

Propuesta, sin aplicar: añadir a `approvals.deny` los comandos que la skill `sistema` prohíbe
(`reboot*`, `poweroff*`, `*apk upgrade*`, `*apk fix*`, `fastboot*`, `*mkinitfs*`). Es una protección
más, no menos, pero la decide la persona dueña.

## Constructor: Claude Code

**Instalado [teléfono]**: Claude Code 2.1.326, canal `stable`, con el instalador nativo oficial
(`https://claude.ai/install.sh`, leído antes de ejecutarlo). Detecta `linux-arm64-musl`, comprueba el
sha256 del binario y lo deja en `~/.local/share/claude/versions/` (unos 340 MB), con el enlace en
`~/.local/bin/claude`. Sin sudo y sin `apk add`: bash, curl, libgcc y libstdc++ ya estaban. No tocó
`.bashrc` ni `.profile`. `claude --version` arranca. `claude auth status --text` dice
"Not logged in". La instalación nativa se actualiza sola en segundo plano; para impedirlo,
`"env": {"DISABLE_AUTOUPDATER": "1"}` en `~/.claude/settings.json` **[doc]**.

Inicio de sesión (lo hace la persona dueña, en el teléfono, con la suscripción Max):

```sh
claude auth login          # --claudeai es lo predeterminado; abre el navegador o da una URL
claude auth status --text
```

Cómo delega Hermes **[doc]**: con su skill incluida `claude-code` (autonomous-ai-agents), que
recomienda el modo de impresión:

```
terminal(command="claude -p '<tarea>' --allowedTools 'Read,Edit,Write,Bash' --max-turns 20 --output-format json",
         workdir="~/.local/share/pocketalfred/apps/<nombre>", timeout=600)
```

`--output-format json` devuelve `session_id`, `num_turns` y `subtype` (`success`,
`error_max_turns`...). La skill `construir` de Alfred añade lo nuestro: punto de restauración antes,
probar después y nada de `--dangerously-skip-permissions`.

## Otros CLI de programación **[doc]**, sin instalar

| CLI | Instalación en Alpine musl aarch64 | Inicio de sesión con suscripción | Viabilidad |
|---|---|---|---|
| Claude Code | Instalador nativo; binario `linux-arm64-musl` publicado | `claude auth login` (Pro, Max...) | **Instalado y arranca [teléfono]** |
| Codex CLI (OpenAI) | Binario `codex-aarch64-unknown-linux-musl` en sus releases; también npm `@openai/codex` | `codex` → "Sign in with ChatGPT" (Plus, Pro, Business...) | Alta: binario estático para esta plataforma. Redundante mientras Hermes ya use ChatGPT |
| Gemini CLI | npm `@google/gemini-cli` (Node) | Ya no admite Google AI Pro/Ultra: esos planes pasaron a **Antigravity CLI** (`agy`) el 2026-06-18. Gemini CLI queda para clave de API o Code Assist de empresa | Baja con la suscripción de consumo. `agy` tiene skill opcional en Hermes; sin datos de musl aarch64 |
| Grok Build | npm `@xai-official/grok` o instalador de x.ai | `grok login` (SuperGrok o X Premium+) | Media: skill opcional `grok` en Hermes; sin datos de musl aarch64 |

Node no está en el PATH del teléfono: el de Hermes vive en su propio runtime **[teléfono]**. Un CLI
que se instale por npm necesitaría `apk add nodejs npm` o ese Node.

## Coste observado **[teléfono]**

Una petición corta con herramientas gastó entre 40 000 tokens (una pregunta sin tarjeta) y unos
210 000 (crear una tarjeta, con 12 llamadas a herramientas), sobre todo por el prompt de sistema
y los esquemas de herramientas. `hermes prompt-size` lo desglosa. Conviene recortar herramientas
con `hermes tools` antes de usar cerebros de pago por uso.
