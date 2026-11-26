# Sesión propia sobre phoc

pocketAlfred puede ser una sesión entera, elegible en la pantalla de acceso junto a
Phosh, en vez de una ventana dentro de Phosh. El compositor es el mismo phoc del
sistema; lo que cambia es todo lo que corre encima. Phosh sigue instalado, sigue
siendo la sesión por defecto y no se toca.

Estado: prototipo. Probada entera en un phoc sin pantalla en el teléfono
(`sesion/probar-sesion.sh`), con toques y texto simulados. Instalada como opción
de la pantalla de acceso. Primer arranque en la pantalla real el 2026-11-26:
la sesión arranca entera, el tacto y los deslizamientos responden, el teclado
no suena ni vibra y el botón de encendido apaga y enciende la pantalla. El
bloqueo sigue sin probarse en la pantalla real.

## Cómo arranca

```
greetd + phrog (pantalla de acceso)
  └─ /usr/local/bin/pocketalfred-session              (Exec= de pocketalfred.desktop)
       └─ phoc -S -C phoc.ini -E "gnome-session --session=pocketalfred"
            └─ gnome-session (modo systemd) → unidad gnome-session@pocketalfred (target)
                 ├─ org.pocketalfred.Shell.target
                 │    ├─ org.pocketalfred.Shell.service    → pocketalfred-shell → shell/lanzar.sh
                 │    │                                       (qmlscene main.qml + nucleo/puente.py)
                 │    └─ org.pocketalfred.Ayudante.service → sesion/ayudante.py
                 ├─ org.pocketalfred.Teclado.service       (stevia, en su propio bus D-Bus, sin sonido)
                 ├─ org.pocketalfred.Polkit.service        (mate-polkit)
                 └─ gsd: Rfkill, Datetime, Housekeeping, Wwan
```

`-S` es el escudo de phoc: pantalla negra y entrada bloqueada hasta que un
cliente le dice por `phosh_private` que el shell está listo. Si ese cliente se
va, el escudo vuelve. En Phosh ese cliente es Phosh; aquí es el ayudante, que
vigila la ventana del shell (título `pocketAlfred`) y se presenta a phoc solo
mientras existe. Si el shell muere, el escudo tapa lo que quede en pantalla (una
app abierta, por ejemplo) hasta que el shell vuelve.

Ficheros (todos en `sesion/sistema/`, los instala `instalar/06-sesion.sh`):

| Fichero | Va a | Qué es |
|---|---|---|
| `pocketalfred.desktop` | `/usr/local/share/wayland-sessions/` | La opción de la pantalla de acceso. `DesktopNames=pocketAlfred` |
| `pocketalfred-session` | `/usr/local/bin/` | Arranque: phoc + gnome-session, contador de fallos |
| `pocketalfred.session` | `/usr/local/share/gnome-session/sessions/` | Componentes requeridos (calcado del de phrog) |
| `systemd/*` | `/usr/local/lib/systemd/user/` | Unidades del shell y del ayudante, y el drop-in de la unidad `gnome-session@pocketalfred` (`systemd/gnome-session-pocketalfred.target.d/`, que se instala con el nombre que espera systemd) |
| `pocketalfred-portals.conf` | `~/.config/xdg-desktop-portal/` | Portales: gtk, y wlr para capturas |
| `../ayudante.py`, `../pocketalfred-shell` | `~/.local/lib/pocketalfred/sesion/` | Lo que arrancan las unidades |
| `../verificar.py`, `../conf.sh`, `../teclado.sh`, `../feedback-mudo.py` | `~/.local/lib/pocketalfred/sesion/` | PAM para el bloqueo, lector de `sesion.conf`, teclado de stevia y su feedbackd mudo |
| (generado) | `~/.config/autostart/org.gnome.Evolution-alarm-notify.desktop` | Si el sistema la tiene: la misma entrada con `pocketAlfred` en `NotShowIn` (ver «Teclado sin sonido») |
| `../sesion.conf.ejemplo` | `~/.config/pocketalfred/sesion.conf` | Preferencias (solo si no existe; con el bloqueo desactivado) |

`DesktopNames` **no** lleva `GNOME` ni `Phosh`, a propósito: con ellos
arrancarían por autostart gsd-power y gsd-media-keys (que sin Phosh no
funcionan y se quedan con el botón de encendido) y el tour de Phosh.

## Qué sustituye a qué

| En Phosh | En pocketAlfred |
|---|---|
| Phosh (shell en GTK) | `shell/main.qml` en qmlscene, ventana maximizada |
| Phosh baja el escudo de phoc | `ayudante.py` (`phosh_private.set_shell_state`) |
| Botón de encendido (Phosh) | `ayudante.py`: captura `XF86PowerOff` y apaga/enciende la pantalla (`zwlr_output_power_v1`) |
| Apagado por inactividad (gsd-power + Phosh) | `ayudante.py` (`ext_idle_notifier_v1`), a los `apagar_tras` minutos de `sesion.conf`; un toque la enciende salvo con `toque_enciende = no` |
| Bloqueo de pantalla (Phosh) | `shell/capa.qml` (capa overlay de layer-shell) que pinta y vigila `ayudante.py`; PIN o contraseña con PAM (`verificar.py`). Desactivado por defecto: ver «Bloqueo de pantalla» |
| Agente de polkit (Phosh) | mate-polkit (`org.pocketalfred.Polkit.service`) |
| Agente de secretos de NetworkManager (Phosh) | `ayudante.py` (`AgenteRed`), con el diálogo de `shell/capa.qml` |
| Barra de estado (batería, red, hora) | `LineaSistema.qml`, de `$XDG_RUNTIME_DIR/pocketalfred/sistema.json` que escribe el ayudante |
| Servidor de notificaciones (Phosh) | `ayudante.py` (`org.freedesktop.Notifications`) → tarjetas `aviso` (`docs/TARJETAS.md`) |
| Teclado en pantalla | El mismo, stevia, con su unidad propia (`org.pocketalfred.Teclado.service`) y la distribución de `sesion.conf` (español por defecto) |
| Abrir y cerrar apps (cajón, vista de apps abiertas, gesto de inicio) | Cajón de apps y carrusel de ventanas en el shell; catálogo (`apps.json`), ventanas (`ventanas.json`) y lanzamiento en `ayudante.py`; franja de layer-shell en el borde inferior para volver a Alfred (`docs/APPS.md`) |
| Volumen | Las teclas se capturan y solo se anotan: el audio no se toca |

`sistema.json` (en memoria, 600), al día por señales D-Bus y nunca por sondeo:

```json
{"version": 1,
 "bateria": {"presente": true, "porcentaje": 91, "estado": "llena", "cargando": true, "minutos": null},
 "red": {"tipo": "wifi", "conectada": true, "internet": "total", "intensidad": 3, "wifiEncendida": true},
 "bluetooth": {"presente": true, "encendido": true, "conectados": 0},
 "zona": "Atlantic/Reykjavik", "desfase": 0, "pantalla": "encendida", "escudo": "bajado",
 "shell": true, "avisos": 0, "bloqueo": "desactivado", "actualizado": "..."}
```

`bloqueo`: `desactivado`, `bloqueada` o `desbloqueada`. Nunca lleva nombres de redes ni de dispositivos Bluetooth. La intensidad son
rayas (0-4): un cambio de señal que no cambia de raya no reescribe el fichero.
Sin ayudante (en el ordenador, o en Phosh) no hay `sistema.json` y la línea no
ocupa sitio.

En la misma carpeta, el ayudante publica también el catálogo de apps
(`apps.json`) y las ventanas abiertas (`ventanas.json`), y atiende el buzón
`ordenes/` (abrir una app del catálogo, traer o cerrar una ventana, volver al
shell), que llenan el puente y el servidor MCP. Formatos y reglas en
`docs/APPS.md`. Sin ayudante, el cajón y el carrusel lo dicen y no hacen nada.

## Preferencias: `sesion.conf`

`~/.config/pocketalfred/sesion.conf`, texto, una `clave = valor` por línea; `#`
empieza un comentario. Lo que falte o no valga toma el valor por defecto (el
ayudante anota la clave y el número de línea, nunca el valor). Se lee al
arrancar la sesión (el ayudante, `teclado.sh` y la unidad de polkit). Ejemplo
comentado: `sesion/sesion.conf.ejemplo`.

Se puede editar a mano (hay que volver a entrar en la sesión) o desde la
pantalla **Ajustes** del shell (`docs/AJUSTES.md`). En ese caso lo escribe el
**ayudante** (`sesion/sesionconf.py`): valida el valor, cambia solo la última
línea de esa clave conservando comentarios, sangría y orden (si no la hay, la
añade al final con su comentario), escribe de forma atómica con 600 y no sigue
enlaces simbólicos. Desde Ajustes, se aplican **en caliente** `apagar_tras`,
`toque_enciende`, `pin_auto`, `franja` y `brillo`; `teclado` y `agente_red`
cuentan **al volver a entrar** (Ajustes lo dice). `bloqueo` solo cambia
confirmando la clave del usuario; `agente_polkit` no se toca desde Ajustes.

| Clave | Valores | Por defecto | Qué hace |
|---|---|---|---|
| `bloqueo` | `si` / `no` | `no` | Pantalla de bloqueo con el PIN o la contraseña del usuario |
| `apagar_tras` | minutos, de 0 a 240 (admite decimales; 0: nunca) | `2` | Inactividad antes de apagar la pantalla (y bloquear, si `bloqueo = si`) |
| `toque_enciende` | `si` / `no` | `si` | Con `no`, la pantalla apagada por inactividad solo la enciende el botón («solo el botón») |
| `pin_auto` | `si` / `no` | `si` | Desbloquear al teclear el último dígito del PIN (recuerda cuántos dígitos tiene; ver «La forma del PIN») |
| `brillo` | porcentaje de 2 a 100, o `""` | `""` | Brillo de la pantalla al entrar en la sesión; `""` no lo toca |
| `teclado` | una distribución de xkb (`es`, `us`, `es+cat`…) o `""` | `es` | Distribución de stevia en esta sesión; `""` deja la del usuario (la de Phosh) |
| `franja` | `si` / `no` | `si` | Franja de gesto del borde inferior (`docs/APPS.md`) |
| `agente_polkit` | `si` / `no` | `si` | Diálogo de contraseña de administrador (mate-polkit) |
| `agente_red` | `si` / `no` | `si` | Diálogo de contraseña de una Wi-Fi nueva (agente de secretos del ayudante) |

`si` admite también `sí`, `yes`, `true`, `1`; `no`, también `false`, `0`. Las
opciones del ayudante mandan sobre el fichero (`--apagar-tras S`,
`--sin-franja`, `--config OTRO`). Desde el shell: `conf.sh CLAVE DEFECTO`.

## Bloqueo de pantalla

Desactivado por defecto (`bloqueo = no`). Antes de activarlo, lee «Activar el
bloqueo sin quedarse fuera».

**Cómo funciona.** phoc no tiene `ext-session-lock`. El bloqueo es una
superficie de layer-shell en la capa `overlay`, a pantalla completa, con zona de
exclusión -1 y el teclado en exclusiva (`shell/capa.qml`, con
`layer-shell-qt`), que pinta un proceso aparte, hijo del ayudante. Se bloquea:

- al apagarse la pantalla por inactividad (`apagar_tras`);
- con una pulsación corta del botón de encendido con la pantalla encendida;
- con la orden `{"accion": "bloquear"}` en el buzón del ayudante.

Al encender la pantalla se ve el bloqueo. Muestra la hora, la fecha, la batería
y **cuántas** tarjetas hay pendientes, nunca su contenido; las notificaciones
que lleguen mientras tanto se convierten en tarjetas como siempre, y en el
bloqueo solo cambia ese número. Un toque o un deslizamiento pasa a pedir el PIN
(teclado numérico propio) o, con «ABC», la contraseña (stevia, que queda por
encima). A los 20 s sin tocar vuelve a reposo y olvida lo tecleado; con la
pantalla apagada no admite toques.

**La forma del PIN** (`pin_auto = si`, por defecto). Tras un desbloqueo
correcto, el ayudante guarda **solo** cuántos caracteres tiene la clave y si son
todos dígitos, en `~/.local/state/pocketalfred/pin.json` (`$XDG_STATE_HOME`;
carpeta 700, fichero 600): `{"version": 1, "longitud": 6, "numerica": true}`.
Nunca la clave ni un hash suyo, y la longitud no se anota en el registro. Con
ella, la pantalla de bloqueo:

- PIN de longitud conocida: pinta exactamente N círculos y lo envía sola al
  teclear el N-ésimo dígito (sin botón). Si falla, se borra con una sacudida,
  cuenta como intento (las esperas no cambian) y se puede seguir tecleando con
  el botón «Desbloquear», por si la clave ha cambiado de longitud; el siguiente
  acierto guarda la nueva.
- Sin forma (la primera vez, o con `pin_auto = no`): los puntos crecen al
  teclear y se envía con el botón.
- Clave no numérica: se abre directamente la entrada con letras, con envío a
  mano.

Saber la longitud ayuda a quien intente adivinarla (pocas combinaciones menos);
por eso se puede quitar en Ajustes › Bloqueo, y quitarlo borra `pin.json`.
También se borra al quitar el bloqueo.

Mientras está bloqueada: el escudo de phoc está **subido** hasta que la
superficie se ha pintado (el ayudante manda `set_shell_state(unknown)` por su
conexión `phosh_private`, sin soltar la captura del botón), y después la
superficie lo tapa todo y se queda la entrada. El ayudante no atiende órdenes de
abrir o traer apps (solo `bloquear`), la franja ignora los gestos (su asa sigue
dibujada en el borde inferior, por encima) y el agente de red rechaza peticiones
(`UserCanceled`).

**La contraseña.** Va de la capa al ayudante por un tubo heredado (memoria del
núcleo: la capa escribe en `/proc/self/fd/N`) y del ayudante a `verificar.py`
por su entrada estándar. Nunca pasa por un fichero, la línea de órdenes, el
entorno, el registro ni las colas del puente; ni ella ni su longitud se anotan.
`verificar.py` usa PAM (libpam por ctypes) con el servicio `pocketalfred`, que no
tiene fichero en `/etc/pam.d`, así que linux-pam usa `other` (en postmarketOS,
`base-auth`: `pam_unix`, que como usuario normal comprueba con el ayudante setgid
`unix_chkpwd`, más `pam_nologin` y `pam_env`). Es lo mismo que hace el bloqueo de
Phosh con su servicio `phosh`. No se ha tocado `/etc/pam.d`.

**Intentos.** Tras cada fallo, una espera: ninguna tras el 1.º y el 2.º (solo
los ~2 s de `pam_unix`), y 5 s, 15 s, 30 s, 1 min, 2 min y 5 min a partir del
3.º. Durante la espera la pantalla no deja teclear y el ayudante descarta lo que
llegue. El contador vive en la memoria del ayudante: si el ayudante se reinicia,
vuelve a cero (ver límites). `pam_unix` no lleva `pam_faillock`: el sistema no
bloquea la cuenta por fallos.

**Si algo muere.**

- La pantalla de bloqueo (su proceso): el ayudante sube el escudo de phoc
  (negro, sin entrada) y la vuelve a arrancar (a los 0,5 s; 5 s si muere tres
  veces en 30 s). Sigue bloqueada.
- El ayudante: la capa muere con él (`PR_SET_PDEATHSIG`) y phoc sube el escudo
  al perder la conexión `phosh_private`. systemd lo reinicia
  (`Restart=on-failure`), y como queda la marca
  `$XDG_RUNTIME_DIR/pocketalfred/bloqueada`, arranca ya bloqueado.
- Faltan piezas (`layer-shell-qt`, `capa.qml`, `qmlscene`, `verificar.py`) o se
  arranca con `--sin-escudo`: el bloqueo **no se activa** y el ayudante lo dice
  en el registro (`bloqueo: activado en sesion.conf, pero falta ...`).

**Límites (honestos).**

- Es una capa por encima del compositor, no un bloqueo del protocolo
  (`ext-session-lock`): lo que la sostiene es que layer-shell `overlay` está
  encima de todo, que tiene el teclado en exclusiva y, en los huecos, el escudo
  de phoc. No se ha auditado phoc buscando formas de saltárselo (otra capa
  `overlay` creada después, por ejemplo, quedaría por encima: cualquier programa
  del usuario puede crearla).
- Protege frente a quien tiene el teléfono en la mano, **no** frente a código
  que corre como el usuario: por SSH o desde una app se puede matar el
  ayudante y la capa, borrar la marca, quedarse con `phosh_private` o leer la
  pantalla. Por SSH, además, todo sigue accesible igual que con la pantalla
  desbloqueada; el bloqueo no cierra SSH.
- Si phoc muere, se cierra la sesión entera (greetd vuelve a la pantalla de
  acceso, que pide contraseña). No queda nada desbloqueado, pero tampoco se ha
  provocado a propósito en las pruebas.
- Reiniciar el ayudante pone a cero las esperas (solo lo puede hacer quien ya
  tiene acceso como el usuario).
- La captura del botón de encendido real y el bloqueo al pulsarlo no se han
  probado con el dedo: en las pruebas se usa la orden `bloquear`.
- Desde Ajustes se activa y se quita **sin volver a entrar**: antes, la misma
  capa (`capa.qml --modo=confirmar`, con el teclado del bloqueo y «Cancelar»)
  pide la clave actual, que se comprueba igual que al desbloquear (tubo, PAM,
  mismas esperas y el mismo contador de fallos: no sirve para probar claves
  más deprisa). A los 2 min sin terminar se cancela. Con la pantalla bloqueada
  no se puede pedir.
- El verificador simulado (`ayudante.py --verificador-de-prueba PIN`) existe
  para las pruebas y solo funciona con `XDG_RUNTIME_DIR` en `/tmp/pa-sesion*`
  (la sesión de prueba); en la sesión real el ayudante se niega a arrancar con
  él.

### Activar el bloqueo sin quedarse fuera

Prueba primero lo que no puede dejarte fuera, y ten SSH a mano (por USB) para
deshacer:

1. En la sesión de prueba (no toca la real):
   `sh sesion/probar-sesion.sh --bloqueo 2468 --guion sesion/pruebas/guion-bloqueo.sh --salida ~/pa-prueba`
   y mira las capturas `b*.png`.
2. Comprueba por SSH que tu contraseña pasa por PAM como la usará el bloqueo,
   sin escribirla en la línea de órdenes:
   `python3 -I ~/.local/lib/pocketalfred/sesion/verificar.py; echo $?` y
   escríbela (se ve en pantalla: hazlo solo), Intro y Ctrl+D. `0` es correcta;
   `1`, incorrecta (tarda ~2 s); `2`, PAM no pudo comprobarla. Si no sale `0`
   con la buena, **no actives el bloqueo**.
3. Entra en la sesión pocketAlfred con el bloqueo aún desactivado y comprueba
   que el teclado y el botón funcionan.
4. En Ajustes › Bloqueo, activa el interruptor y escribe tu clave (si no es
   correcta, no se activa). O por SSH:
   `echo 'bloqueo = si' >> ~/.config/pocketalfred/sesion.conf` (o cambia la
   línea `bloqueo = no`) y vuelve a entrar en la sesión. El registro
   (`journalctl --user -u org.pocketalfred.Ayudante`) debe decir
   `bloqueo: activado`.
5. Primer bloqueo con el botón y desbloqueo con el PIN, con SSH abierto.
6. Si algo va mal: por SSH, `bloqueo = no` en `sesion.conf` y
   `rm -f $XDG_RUNTIME_DIR/pocketalfred/bloqueada; systemctl --user restart org.pocketalfred.Ayudante`
   (o elige Phosh en la pantalla de acceso, que no usa nada de esto).

## Contraseñas del sistema

- **Administrador (polkit)**: el agente de MATE (paquete `mate-polkit`, 1,8 MiB
  con sus dependencias), arrancado por `org.pocketalfred.Polkit.service` solo en
  esta sesión. Su autostart es `OnlyShowIn=MATE`, así que en Phosh no arranca.
  Se eligió frente a polkit-gnome (su autostart `NotShowIn=KDE` arrancaría
  también en Phosh) y a lxqt-policykit (9 paquetes). El diálogo es GTK, en el
  idioma del sistema, no con el aspecto de pocketAlfred. `agente_polkit = no` lo
  quita.
- **Wi-Fi nueva (NetworkManager)**: un agente de secretos mínimo en el ayudante
  (`org.freedesktop.NetworkManager.SecretAgent` en
  `/org/freedesktop/NetworkManager/SecretAgent` del bus de sistema, registrado
  con `AgentManager.Register`). Solo sabe pedir la contraseña de una Wi-Fi WPA/WPA2/WPA3
  personal (`802-11-wireless-security`, `wpa-psk` o `sae`) y solo si
  NetworkManager permite preguntar; lo demás lo rechaza (`NoSecrets`). El diálogo
  lo pinta `capa.qml --modo=clave` (nombre de la red, contraseña con «Ver»,
  Cancelar/Conectar); la contraseña va por el tubo al ayudante y de ahí a
  NetworkManager por D-Bus, que la guarda en la conexión como hace con Phosh. El
  ayudante no la guarda ni la anota. A los 180 s sin respuesta, cancela.
  `agente_red = no` lo quita. Probado solo con un agente de prueba en el bus
  privado (`--agente-red-de-prueba`): nunca se ha registrado en
  NetworkManager desde la sesión de prueba (el ayudante se niega) ni se ha
  creado o cambiado ninguna conexión.

## Teclado

stevia toma las distribuciones de la clave de GSettings
`org.gnome.desktop.input-sources sources` del dconf del usuario (en Phosh,
`[('xkb', 'us')]`: por eso salía en inglés). En esta sesión, stevia corre con su
unidad propia, `org.pocketalfred.Teclado.service`, que ejecuta
`teclado.sh --ejecuta`: compila con `dconf compile` una base con solo esa clave
(`~/.config/dconf/pocketalfred`) y le da a stevia, y solo a ella, el perfil
`~/.config/pocketalfred/dconf/perfil` (`DCONF_PROFILE`):

```
user-db:pocketalfred
file-db:~/.config/dconf/user
```

Lo que no está en la primera base sale de la del usuario, de solo lectura. La
distribución de Phosh no cambia, no hay nada global y se deshace borrando esos
dos ficheros o con `teclado = ""`. Antes la sesión usaba `mobi.phosh.OSK.target`
(la unidad de Phosh); ahora el drop-in pide la propia, sin tocar la de Phosh.

## Teclado sin sonido

Solo **el teclado en pantalla** va mudo. El resto de la sesión (el shell, el
ayudante, el diálogo de administrador y las apps que se abren desde el cajón)
suena por el servidor de sonido del usuario, como en Phosh.

En el Pixel 9 Pro XL los altavoces no tienen el firmware que los protege. El port
actual lo suple con un **techo de volumen en hardware**: suena flojo a propósito
y no hay que compensarlo (ni subiendo el límite ni con amplificación por
software). En otro port, o en otro teléfono, sin ese límite, cuidado: reproducir
sonido a volumen normal puede dañar los altavoces. pocketAlfred no reproduce
audio por su cuenta, pero no controla lo que hagan otras apps. Nada de esto toca
PipeWire, WirePlumber, PulseAudio, sus configuraciones, reglas udev, módulos ni
la sesión Phosh.

**El teclado (stevia).** stevia manda a feedbackd (`org.sigxcpu.Feedback`, en el
bus de sesión del usuario) un evento por tecla (`key-pressed`, `button-pressed`), y
el tema por defecto de feedbackd (`/usr/share/feedbackd/themes/default.json`; no
hay tema propio para este teléfono) lo convierte en un **sonido** con
gsound/libcanberra. Además, stevia marca esos eventos como importantes
(`lfb_event_set_important`) y está en `allow-important` de feedbackd, así que el
perfil global `silent` **no** lo calla; solo lo haría un perfil por app
(`org.sigxcpu.feedbackd.application`), que valdría también en Phosh. Por eso, en
esta sesión stevia no ve el feedbackd del usuario: `teclado.sh --ejecuta` la
arranca con su propio `dbus-daemon`: un bus de sesión **privado, solo suyo**
(`$XDG_RUNTIME_DIR/pocketalfred-teclado/`), sin los directorios de servicios del
sistema, cuyo único servicio activable es `feedback-mudo.py`: contesta como
feedbackd, da cada evento por terminado al momento y no hace nada más (sin él,
stevia aborta en la primera tecla). Si falta `dbus-daemon`, `feedback-mudo.py`
o `XDG_RUNTIME_DIR`, stevia **no arranca** (mejor sin teclado que con teclado que
suena). En ese bus no hay nada más: el nombre `sm.puri.OSK0` queda ahí (en esta
sesión no lo usa nadie; la unidad es `Type=exec`), stevia no se registra en
gnome-session (solo lo anota) y no escribe en dconf (no hay `dconf-service`).

**Solo la unidad del teclado** (`Teclado`, con `teclado.sh`) lleva además
`PULSE_SERVER` y `PIPEWIRE_REMOTE` a un socket que no existe, `CANBERRA_DRIVER=null`,
`SDL_AUDIODRIVER=dummy` y `PULSE_CLIENTCONFIG` sin autoarranque. Las demás
unidades propias (`Polkit`, `Shell`, `Ayudante`) ya no las llevan: su sonido, y el
de sus hijos (el puente, Hermes y lo que Hermes ejecute, el diálogo de polkit y las
apps que abre el ayudante con Gio), va al servidor del usuario.

**Autoarranque.** gnome-session arranca en esta sesión los `.desktop` de
`/etc/xdg/autostart` que no se limitan a otro escritorio. Los avisos de Evolution
(`org.gnome.Evolution-alarm-notify`, que suenan con libcanberra) son
`NotShowIn=GNOME`: Phosh no los arranca, pero pocketAlfred sí. `06-sesion.sh` deja
en `~/.config/autostart/` la misma entrada con `pocketAlfred` añadido a `NotShowIn`:
en Phosh no cambia nada (sigue sin arrancar) y aquí tampoco arranca. Se rehace en
cada instalación y `--quitar` la borra. Si ya había una tuya, no se toca.

**Qué garantiza.** Que el teclado de esta sesión no puede pedir un sonido (ni una
vibración) a feedbackd: no tiene camino hasta él, y si intentara sonar por
PulseAudio, PipeWire, libcanberra o SDL fallaría sin servidor. Que los avisos de
Evolution no arrancan aquí.

**Qué no garantiza.**

- Que no suene nada: las apps, el shell y lo que ejecute Hermes suenan por el
  servidor del usuario. El límite de volumen es cosa del port (en hardware), no de
  pocketAlfred.
- feedbackd sigue existiendo en el bus del usuario (lo activa quien lo pida) con
  su tema de siempre: una app que use libfeedback (Llamadas, Chatty…) o los
  servicios compartidos con Phosh pueden sonar o vibrar.
- Probado solo en la sesión de prueba (`probar-sesion.sh`, que arranca stevia con el
  mismo `teclado.sh --ejecuta`). En la sesión real, la persona dueña confirmó
  que el teclado no vibra ni suena al escribir.

## Probarla sin pantalla

En el teléfono, como el usuario normal, sin tocar la sesión real:

```sh
cd ~/pocketalfred-proto
sh sesion/probar-sesion.sh --segundos 120              # sesión suelta; órdenes por la FIFO
sh sesion/probar-sesion.sh --guion sesion/pruebas/guion-completo.sh \
    --apagar-tras 20 --salida ~/pa-prueba                 # prueba entera, con capturas
sh sesion/probar-sesion.sh --bloqueo 2468 --apagar-tras 40 \
    --guion sesion/pruebas/guion-completo.sh --salida ~/pa-prueba   # y además el bloqueo
sh sesion/probar-sesion.sh --bloqueo 2468 \
    --guion sesion/pruebas/guion-bloqueo.sh --salida ~/pa-prueba    # solo bloqueo y diálogos
sh sesion/probar-sesion.sh --verificador 2468 \
    --guion sesion/pruebas/guion-ajustes.sh --salida ~/pa-prueba    # Ajustes y PIN automático
sh sesion/probar-sesion.sh --bienvenida --guion sesion/pruebas/guion-bienvenida.sh \
    --salida ~/pa-prueba -- --simulado --fps                         # la bienvenida entera
```

La prueba pone la marca de la bienvenida en sus datos temporales para que Inicio
quede a la vista; `--bienvenida` la quita y la bienvenida sale al arrancar.

phoc propio con `WLR_BACKENDS=headless` y la GPU real, salida de 1344x2992 a
escala 3, bus D-Bus privado y `XDG_RUNTIME_DIR` temporal (700). Tarjetas de
ejemplo en un `XDG_DATA_HOME` temporal salvo con `--tarjetas-reales`. El shell va
con `--simulado` (no gasta cuota de Hermes). Las opciones están en la cabecera de
`probar-sesion.sh`. La prueba usa su propio `sesion.conf` (bloqueo desactivado,
teclado en español, polkit sí, agente de red de prueba): `--conf`, `--bloqueo PIN`
(verificador simulado), `--verificador PIN` (el mismo, con el bloqueo sin
activar) y `--teclado X` lo cambian. La forma del PIN va a `<dir>/estado`
(`XDG_STATE_HOME`), nunca al `~/.local/state` real, y el brillo está desactivado.

**Sin sonido.** Nada de la prueba debe hablar con un servidor de sonido:
`PULSE_SERVER` apunta a un socket que no existe y `PULSE_CLIENTCONFIG` quita el
autoarranque; `SDL_AUDIODRIVER=dummy`, `CANBERRA_DRIVER=null`, `PIPEWIRE_REMOTE`
a un socket que no existe, y lo mismo para lo que arranque el bus
(`dbus-update-activation-environment`). El bus privado arranca con
`--config-file` y un directorio de servicios propio delante, con un
`org.sigxcpu.Feedback` que contesta y no hace nada (`feedback-mudo.py`;
sin él, stevia aborta en la primera tecla): **feedbackd no arranca**. stevia,
además, corre en su propio bus privado, como en la sesión real (ver «Teclado sin sonido»). El `pulse/`
vacío que aparecía en el directorio de la prueba lo creaba, con toda
probabilidad, feedbackd: el bus privado lo arrancaba para stevia, stevia le pide
«tecla pulsada» y su tema por defecto tiene un evento de **sonido**
(`key-pressed`, con gsound/libcanberra); el cliente de PulseAudio, sin servidor
en el `XDG_RUNTIME_DIR` de la prueba, crea `pulse/` y falla. Es una deducción
(qué procesos cargan libpulse y libcanberra, y el tema), no una observación
directa: ver «Pendiente».

`guion-completo.sh` comprueba, con capturas: escudo al arrancar y bajado con el
shell listo; estado real frente a `upower` y `nmcli`; dos notificaciones
(`notify-send` y una crítica con acción por `gdbus`) convertidas en avisos, una
cerrada al caducar (`NotificationClosed`) y otra por su botón: primero sin
confirmar (el ayudante no la invoca) y luego confirmada (`ActionInvoked`);
el teclado sin tapar el campo y texto escrito tocando sus teclas; la calculadora
abierta encima, el escudo tapándola al matar el shell, el shell de vuelta y la
app cerrada; el cajón de apps, una app abierta desde él, la franja del borde
inferior y la vuelta a Alfred con ella, y el carrusel de apps abiertas; consumo en reposo; y la pantalla apagada por inactividad y
encendida con un toque; las señales nuevas en el `senales.jsonl` de la prueba; y,
con `--bloqueo PIN`, todo `guion-bloqueo.sh`: bloqueo pintado, un toque sobre una
app que no le llega, tres PIN incorrectos y la espera, la capa y el ayudante
muertos sin desbloquear, el PIN correcto, el diálogo de polkit (`pkexec true`,
cancelado), el diálogo de red (agente de prueba, cancelado) y el teclado en
español. Las herramientas de `sesion/pruebas/` (`tocar.py`,
`ventanas.py`, `globales.py`) hablan Wayland crudo en Python: no hace falta
instalar nada.

Medido en reposo (60 s sin tocar, pantalla encendida, orbe quieto):

| Proceso | CPU en 60 s | Cambios de contexto |
|---|---|---|
| `ayudante.py` | 0,02 s | 4 |
| shell (qmlscene) | 0,2 s | unos 70 (los relojes de 1 s que ya tenía) |
| `puente.py` (espera con inotify y pidfd) | 0,01 s | 1 (la limpieza del archivo; antes, sondeando cada 50 ms: 1196, y el hilo de turnos cada 0,5 s: 120) |
| phoc | 0,01 s | 2-7 |

En el ordenador, sin ayudante, todo sigue igual:
`QT_QPA_PLATFORM=offscreen shell/lanzar.sh --ventana --simulado ...`.

## Instalarla y volver a Phosh

```sh
sh ~/pocketalfred-instalar/06-sesion.sh            # instala (ver cabecera: cómo copiarlo)
sh ~/pocketalfred-instalar/06-sesion.sh --quitar   # deshace: borra lo que instaló
```

No instala paquetes: todo lo que usa ya viene con Phosh y el prototipo, y si
falta algo lo dice y para. Con sudo solo copia ficheros **nuevos** bajo
`/usr/local`; si alguno ya existe y no es suyo, para sin copiar nada. No elige la
sesión ni toca greetd, phrog, dconf, el phoc del sistema ni Phosh.

Volver a Phosh: en la pantalla de acceso, elegir Phosh. Desde la sesión
pocketAlfred aún no hay botón de salir; por SSH:
`gnome-session-quit --logout --no-prompt` (con el entorno de la sesión) o
`loginctl terminate-session <id>`.

## Recuperación

- **El shell se cae**: systemd lo reinicia (`Restart=on-failure`) y, mientras,
  el escudo de phoc tapa la pantalla y no deja tocar. Las notificaciones siguen:
  el ayudante es otra unidad.
- **Se cae 3 veces en 15 s**: `OnFailure=gnome-session-shutdown.target` cierra la
  sesión; phoc sale y greetd vuelve a la pantalla de acceso.
- **Sesiones que no llegan a 60 s**: `pocketalfred-session` las cuenta en
  `~/.local/state/pocketalfred/fallos`. Con 3 seguidas, la siguiente arranca con
  la versión estable si existe (`~/.local/lib/pocketalfred/estable/lanzar.sh`,
  aún no la crea ningún script) o no arranca: sale enseguida y greetd vuelve a la
  pantalla de acceso. El contador vuelve a cero para que se pueda reintentar.
  Registro: `journalctl -t pocketalfred`.
- **phrog recuerda la última sesión** (en dconf) y la preselecciona. Si
  pocketAlfred falla y vuelve a la pantalla de acceso, la opción marcada seguirá
  siendo pocketAlfred: hay que elegir Phosh a mano. Fijar Phosh como sesión de
  phrog (con un bloqueo de dconf) lo evitaría, pero toca la configuración del
  sistema y **no se ha hecho**: lo decide la persona dueña.

## Pendiente

- **Bloqueo de pantalla**: hecho y desactivado por defecto (ver arriba). Falta
  probarlo con el botón y el dedo de verdad, y con la contraseña real (solo se
  ha comprobado que PAM rechaza una incorrecta). Un `ext-session-lock` en phoc
  sería más sólido que la capa.
- **`pulse/` en la sesión de prueba**: la causa más probable es feedbackd
  (arriba); se dedujo de qué procesos cargan libpulse/libcanberra y del tema de
  feedbackd, sin repetir a propósito la prueba con sonido (ni se repetirá: no
  se hacen pruebas sin las protecciones). Con feedbackd fuera y las variables,
  no ha vuelto a aparecer.
- **Sonido en la sesión real**: el teclado no llega a feedbackd (ver «Teclado sin sonido»
  en la sesión»); las apps sí suenan, por el servidor del usuario, con el techo de
  volumen en hardware del port. Falta comprobar en la pantalla real que las apps
  del cajón suenan y que nada intenta subir ese límite. La protección completa
  llegará con el firmware de los altavoces, no desde aquí.
- **Primer foco y stevia (resuelto)**: no era stevia ni el primer foco. El campo
  de Inicio (y el buscador del cajón) es un óvalo de 50 px lógicos, pero solo
  la línea del texto (unos 22 px, el `TextInput`) recibía el toque: un toque en
  el borde del óvalo no enfocaba nada. Los guiones tocaban a 17 px del centro
  (fuera de esa línea) y el reintento acertaba a veces porque el pie cambia de
  sitio al desplazar. Medido en el teléfono con el código anterior: dos toques
  a 17 px del centro, ninguno saca el teclado; uno a 7 px, sí. Ahora todo el
  óvalo enfoca el campo (`Entrada.qml`, `Cajon.qml`) y `guion-bienvenida.sh`
  comprueba que un toque en el borde lo saca a la primera.
- **Teclas reales**: el botón de encendido funciona en la pantalla real
  (apaga y enciende). Las de volumen, sin probar.
- **Gesto para volver al shell**: hecho con una franja de layer-shell que crea el
  ayudante (`docs/APPS.md`), probado con el puntero virtual; falta probarlo con
  el dedo de verdad.
- **Agente de secretos de NetworkManager**: probado solo en el bus privado; en la
  sesión real falta verlo con una red nueva de verdad. El diálogo de polkit sale
  en el idioma del sistema (inglés, sin `LANG`).
- **Brillo**: desde Ajustes, por logind (`SetBrightness` de la sesión con
  asiento: `/sys/class/backlight` es de root y no se toca). Probado a mano por
  SSH (un cambio pequeño y vuelta al valor exacto); el deslizador, sin probar
  en el teléfono. En la sesión de prueba está desactivado (sería la pantalla de
  verdad) salvo `PA_BRILLO=1` / `--brillo-de-prueba`.
- **Cambiar el PIN**: no se hace desde pocketAlfred. El PIN es la contraseña
  del usuario del sistema (`passwd` en un terminal); Ajustes lo explica.
- **El escudo reconoce el shell por el título de su ventana**: otra app que se
  titule `pocketAlfred` lo bajaría. Mejor por pid o por `app_id` propio.
- **Autostart**: con `DesktopNames=pocketAlfred` arrancan los `.desktop` de
  `/etc/xdg/autostart` que no se limitan a GNOME (por ejemplo, el agente de
  geoclue y las alarmas de Evolution, que llevan `NotShowIn=GNOME`), y no
  arranca lo que pide `OnlyShowIn=GNOME` (el llavero de gnome-keyring). Revisar
  cuáles hacen falta.
- **La respuesta a una invitación** vive en memoria del shell y se pierde si el
  shell se reinicia.
- **Los relojes de 1 s del shell** (cabeceras de tarjetas, `ahora`) son casi todo
  su consumo en reposo; con la pantalla apagada deberían parar.
