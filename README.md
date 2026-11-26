# pocketAlfred

**English** · [Español](README.es.md)

An agentic layer for phones running postmarketOS. An AI agent (Hermes Agent, by Nous Research)
runs on the phone as the core of the system. A full-screen Qt Quick shell replaces the app grid:
you ask for things in text, and the agent answers and shows what matters as cards (a flight, a
meeting, a parcel...) that expire on their own or can be kept. It is not a distribution: it
installs on top of postmarketOS, next to Phosh, without replacing it.

The project is developed in Spanish: the user interface, the documentation in [`docs/`](docs/)
and the code comments are in Spanish.

> [!WARNING]
> **Audio safety (Pixel 9 Pro XL).** With the current postmarketOS port, the speakers of the
> Pixel 9 Pro XL have no protection firmware. The port caps the volume in hardware: sound is
> quiet on purpose, and you must not compensate for it (do not raise the limit, do not amplify
> in software). On another port or another phone without that cap, playing sound at normal
> volume can damage the speakers. pocketAlfred itself plays no audio and mutes the on-screen
> keyboard in its session, but it does not control what other apps do.

## Status

**Prototype.** It works on one phone: a Google Pixel 9 Pro XL (`komodo`) with postmarketOS
edge. It has not been tried on any other device. Expect rough edges, breaking changes and
Spanish-only text.

What works (on that phone, unless noted):

- The shell: Home (*Inicio*) with cards and a summary of the day, the request screen with
  streaming answers, the day timeline (*Tu día*), the archive of dismissed cards, an app drawer,
  open windows and a settings sheet (*Ajustes*). Swipe a card to dismiss or keep it.
- The core: Hermes Agent on postmarketOS (musl, aarch64), a bridge between the shell and Hermes
  (ACP), and an MCP server that lets the agent create cards, write to the timeline and open apps.
- A session of its own on phoc, selectable at the login screen next to Phosh (Phosh stays the
  default). First boot on the real screen on 2026-11-26: touch, swipes and the power button work.
  App notifications become cards; acting on one asks for a one-tap confirmation (this last
  part is new and only tested on a computer).
- A first-run welcome (seven short steps), choosing the model provider ("brain") among those
  Hermes supports, and learning from what you keep or dismiss (simple counting, no model).
- A separate *reader* (a Hermes profile with no tools) that turns email, messages or web pages
  into fixed-shape data, so the agent that acts never sees the original text. The mail/messages
  server that uses it has only been tested on a computer, with example data; real IMAP and Teams
  connectors are only sketched.

What does not work yet:

- **Voice.** Speech-to-text and text-to-speech were measured on the phone, file to file
  ([docs/VOZ.md](docs/VOZ.md)), but they are not connected to the shell: you type.
- Camera or photo input, payments and bookings, apps built by the agent (designed, not done).
- The lock screen exists but is off by default and has not been tested on the real screen.
- Any phone other than the Pixel 9 Pro XL (see [Pixel 9 Pro XL specifics](#pixel-9-pro-xl-specifics)).

There are no screenshots in this repository (screenshots can contain personal data). The shell
can produce its own on your computer, with fictional cards:
`cd shell && ./lanzar.sh --ventana --simulado --captura x.png --salir-tras 6`.

## Requirements

- A phone with **postmarketOS edge** running **phoc** and **Phosh** (the session reuses phoc;
  Phosh stays installed as the fallback), SSH access over USB and a user with `sudo`.
- An account with an **AI provider** that Hermes Agent supports (a ChatGPT subscription, an
  Anthropic, xAI, Gemini or OpenRouter account...). The model does not run on the phone. See
  [docs/CEREBROS.md](docs/CEREBROS.md).
- **Hermes Agent**, installed by `instalar/02-hermes.sh` (about 2 GB under `~/.hermes`).
- A computer with `ssh`, `scp`, `tar` and `git` to install from. To run the shell on the computer
  (optional): Qt 6 with Qt Quick (`qml6` or `qml`).

## Installation

Everything is done from a clone of this repository on your computer, over SSH. No step touches
the kernel, the boot partitions, firmware or Mesa.

1. Connect the phone by USB and check that `ssh user@172.16.42.1` works. That is the default
   postmarketOS USB address; some ports use another USB subnet. Set the target if it differs:

   ```sh
   export POCKETALFRED_TELEFONO=user@<phone>     # default: user@172.16.42.1
   export SSH_OPTS="-i ~/.ssh/your_key"          # optional
   ```

2. Run the installer from the computer:

   ```sh
   sh instalar/desde-ordenador.sh            # everything (asks for sudo on the phone for apk)
   sh instalar/desde-ordenador.sh shell      # later: update only pocketAlfred, no apk, no Hermes
   ```

   It copies the scripts to `~/pocketalfred-instalar/` on the phone and runs, in order:

   | Script | What it does |
   |---|---|
   | `00-comprobar-telefono.sh` | Checks the phone (no changes); stops if another `apk` is running |
   | `01-paquetes.sh` | `apk add` of Qt 6 and a few tools (dry run first; never kernel, device, firmware or Mesa) |
   | `02-hermes.sh` | Hermes Agent for your user, from its official installer, checked by sha256 |
   | `03-shell.sh` | Prepares the shell in `~/pocketalfred-proto/` |
   | `04-nucleo.sh` | MCP server "telefono" and the shell↔Hermes bridge, in `~/.local/lib/pocketalfred/` |
   | `05-skills.sh` | Alfred's skills, personality (`SOUL.md`) and the brain selector |
   | `07-endurecer-hermes.sh` | Adds deny rules to Hermes (reboot, kernel and firmware packages...) |
   | `09-aprendizaje.sh` | Learning from signals (its timer is installed but not enabled) |
   | `10-lector.sh` | The *reader* Hermes profile, with no tools |
   | `11-fuentes.sh` | The mail/messages server through the reader (not registered by default) |

3. On the phone, sign in to your provider through Hermes (for example
   `hermes auth add openai-codex`; see [docs/CEREBROS.md](docs/CEREBROS.md)) and register the
   "telefono" MCP server in `~/.hermes/config.yaml` with the snippet in
   [`nucleo/hermes-mcp.yaml`](nucleo/hermes-mcp.yaml). Check it with `hermes mcp test telefono`.

4. Optional steps, run on the phone:

   ```sh
   sh ~/pocketalfred-instalar/06-sesion.sh                    # own session at the login screen (sudo, /usr/local only)
   sh ~/pocketalfred-instalar/09-aprendizaje.sh --registrar   # let Alfred read what it learned
   sh ~/pocketalfred-instalar/11-fuentes.sh --registrar       # mail/messages through the reader
   sh ~/pocketalfred-instalar/08-voz.sh                       # local voice models (~760 MB; not used by the UI yet)
   ```

5. Start it: choose "pocketAlfred" at the login screen (after `06-sesion.sh`), or run
   `~/pocketalfred-proto/lanzar.sh` from an SSH session while logged in to Phosh.

### Undo

Each script says in its header how to undo it. In short:

- `sh ~/pocketalfred-instalar/06-sesion.sh --quitar` removes the session; Phosh is untouched.
- `07`, `09` and `11` add blocks between `# pocketalfred: ...` markers in `~/.hermes/config.yaml`
  and keep a backup in `~/.local/share/pocketalfred/respaldos/`; delete those blocks or restore
  the backup. Remove the "telefono" entry you added by hand in step 3.
- `hermes profile delete lector --yes` removes the reader profile.
- `rm -rf ~/.local/lib/pocketalfred ~/pocketalfred-proto ~/pocketalfred-instalar` removes the
  programs. Your data lives in `~/.local/share/pocketalfred/` and `~/.config/pocketalfred/`
  (delete them only if you want to lose it); Hermes and its memory live in `~/.hermes`.
- `sudo apk del` the packages from `01-paquetes.sh` and `08-voz.sh`, if nothing else needs them.

## Repository layout

| Folder | Contents |
|---|---|
| [`shell/`](shell/) | The Qt Quick (QML) interface: `main.qml`, `componentes/` (one file per screen and card type), `ejemplos/` (fictional cards), `lanzar.sh` |
| [`nucleo/`](nucleo/) | The core: MCP server (`servidor_mcp.py`), shell↔Hermes bridge (`puente.py`), first run (`onboarding.py`), settings; `skills/` and `alfred/` (Alfred's skills and personality), `cerebros/` (model providers), `aprendizaje/` (learning), `lector/` (the reader), `fuentes/` (mail and messages) |
| [`sesion/`](sesion/) | The own session on phoc: helper (`ayudante.py`: shield, notifications, apps, lock), system files, quiet on-screen keyboard, headless test session and its scripts |
| [`voz/`](voz/) | Local speech-to-text and text-to-speech: engines, measurements, test sentences |
| [`instalar/`](instalar/) | Installation scripts `00` to `11` and `desde-ordenador.sh` |
| [`herramientas/`](herramientas/) | Privacy check (`comprobar-privacidad.sh`) and its list of justified exceptions |
| [`tests/`](tests/) | Tests of the privacy check and the git hooks: `sh tests/ejecutar.sh` |
| [`.githooks/`](.githooks/) | Privacy hooks (`pre-commit`, `commit-msg`, `pre-push`) |
| [`docs/`](docs/) | Design and reference documentation (Spanish), indexed below |

Python tests (each runs on its own, without a phone or an AI account), with `python3 -I`:
`nucleo/probar_mcp.py`, `nucleo/probar_onboarding.py`, `nucleo/probar_ajustes.py`,
`nucleo/aprendizaje/probar.py`, `nucleo/lector/probar.py`, `nucleo/fuentes/probar.py`,
`sesion/probar_sesionconf.py`, `sesion/probar_ajustes_ayudante.py` and `sesion/probar_avisos.py`
(the last two need py3-dbus and py3-gobject).

## Documentation (in Spanish)

| Document | Topic |
|---|---|
| [DISENO.md](docs/DISENO.md) | Design: principles, architecture, screens, permissions |
| [SESION.md](docs/SESION.md) | The own session on phoc, lock screen, keyboard, recovery |
| [TARJETAS.md](docs/TARJETAS.md) | Card format and types |
| [DIA.md](docs/DIA.md) | The day timeline and navigation |
| [APPS.md](docs/APPS.md) | App drawer, windows and getting back to Alfred |
| [AJUSTES.md](docs/AJUSTES.md) | Settings sheet |
| [ONBOARDING.md](docs/ONBOARDING.md) | First-run welcome |
| [CEREBROS.md](docs/CEREBROS.md) | Choosing and adding model providers |
| [SKILLS.md](docs/SKILLS.md) | Alfred's skills |
| [APRENDIZAJE.md](docs/APRENDIZAJE.md) | Learning from kept and dismissed cards |
| [LECTOR.md](docs/LECTOR.md) | The reader: reading external content without being able to act |
| [FUENTES.md](docs/FUENTES.md) | Mail, messages and web through the reader |
| [VOZ.md](docs/VOZ.md) | Local voice: measurements and choices |
| [PRIVACIDAD.md](docs/PRIVACIDAD.md) | Threat model and privacy rules (read before contributing) |
| [AGENTES.md](AGENTES.md) | Rules for AI agents working in this repository |

## Pixel 9 Pro XL specifics

Most of pocketAlfred is generic (QML, Python, POSIX sh). What is tied to the Pixel 9 Pro XL is
marked in the code with the comment `DISPOSITIVO (Pixel 9 Pro XL)`; list it with
`git grep -n "DISPOSITIVO ("`. To use another phone, adapt:

- **Camera cutout**: the default safe area at the top (`shell/componentes/Tema.qml`;
  `--recorte=Y0:Y1:ANCHO` or `--recorte=no` in `shell/lanzar.sh`).
- **Screen size**: the headless test session uses a 1344x2992 output at scale 3
  (`sesion/probar-sesion.sh`), and the test scripts in `sesion/pruebas/` tap at physical
  coordinates of that screen (`tocar.py`, `guion-*.sh`).
- **Package names** of the kernel and device (`linux-google-zumapro`, `device-google-komodo`),
  used only as test cases in `instalar/07-endurecer-hermes.sh`.
- **CPU cores** for the voice measurements (`voz/medir.sh`, Tensor G4).
- **USB address**: `POCKETALFRED_TELEFONO` (see Installation).
- **Audio**: read the warning at the top of this file and [docs/SESION.md](docs/SESION.md).

## Privacy

The agent has memory, credentials and access to the system, and agents also commit to this
repository. Personal data never goes into the repository: runtime data lives in `~/.hermes`,
`~/.local/share/pocketalfred/` and `~/.config/pocketalfred/`, and the git hooks run
[`herramientas/comprobar-privacidad.sh`](herramientas/comprobar-privacidad.sh) on every commit
and push. Enable them in each clone:

```sh
git config core.hooksPath .githooks
```

Development happens in a private repository; this public one only receives what has passed a
human audit. Details in [docs/PRIVACIDAD.md](docs/PRIVACIDAD.md).

## License

The code is under the [MIT License](LICENSE). The voice module imports Piper (GPL-3.0) and,
through it, espeak-ng: when it runs, the combined program is under the GPL-3.0. Third-party test
audio (some of it CC BY-NC) is not redistributed. See [NOTICE](NOTICE).
