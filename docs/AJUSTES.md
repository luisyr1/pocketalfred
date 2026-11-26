# Ajustes

La pantalla de ajustes **de pocketAlfred**: lo que se configura de la sesión, de
Alfred y de los datos, con el mismo aspecto que el resto (oscuro, tipográfico,
acento lima, una idea por bloque). No sustituye a la app de ajustes del sistema
(redes, Bluetooth, sonido): esa sigue en el cajón.

## Dónde está

Es una hoja encima de Inicio (como el archivo), `shell/componentes/Ajustes.qml`.
Se abre:

- desde el **cajón**: fila «Ajustes» en la sección *pocketAlfred* (y botón
  «Ajustes» cuando no hay catálogo);
- tocando la **línea de estado** de Inicio (red, batería…);
- **pidiéndoselo a Alfred** («abre los ajustes»): el ayudante pone en el
  catálogo una entrada `pocketalfred.ajustes` de tipo `sistema`, así que la
  herramienta `abrir_app` del servidor MCP la abre (el ayudante trae el shell
  delante y le pide la vista), y escribir «ajustes» en el campo de Inicio la
  ofrece al momento. No va en «Todas» del cajón.

Se cierra con «‹ Inicio». Mientras está abierta, el pie (campo y orbe) se
aparta.

## Secciones

| Sección | Qué hay | Dónde se guarda | Cuándo cuenta |
|---|---|---|---|
| Bloqueo | Activar o quitar (pide la clave), apagar la pantalla tras 1/2/5/10 min o nunca, «un toque enciende», «desbloquear al completar el PIN», «Bloquear ahora» | `sesion.conf` | Al momento |
| Alfred | Cómo te llama, nivel de iniciativa, repetir la bienvenida | `persona.json` (como la bienvenida) | Al momento (rehace `preferencias.md`) |
| Cerebro | El de por defecto y la lista (con sesión o no); cambiarlo pide un toque de confirmación | `hermes model`, por el puente (como la bienvenida) | Al momento |
| Pantalla y teclado | Brillo (deslizador), distribución del teclado, franja para volver | `sesion.conf` | Brillo y franja al momento; teclado al volver a entrar |
| Conexiones | Wi-Fi, Bluetooth y batería **solo para leer**; «contraseña de una Wi-Fi nueva» (agente de red) | `sesion.conf` | Al volver a entrar |
| Privacidad y datos | Cuántas tarjetas archivadas y señales aprendidas; vaciar el archivo y olvidar lo aprendido (con confirmación) | — | Al momento |
| Acerca de | Versión de pocketAlfred (con el commit corto), de Hermes, kernel y licencia | — | — |

Lo que solo cuenta al volver a entrar en la sesión lo dice un aviso arriba
(«Se aplica al volver a entrar en la sesión: teclado»). Sin el ayudante de la
sesión (en el ordenador, o dentro de Phosh) lo de la sesión se ve desactivado y
lo dice; lo de Alfred y los datos funciona igual.

Conexiones no conecta ni desconecta nada: no habla con NetworkManager ni con
BlueZ. Para eso, la app de ajustes del sistema.

## Quién hace qué

El shell **no escribe ficheros ni ejecuta nada**. Cada cambio es una acción en
la cola del puente (`acciones/*.json`, como las tarjetas), con un id de
petición para saber cuándo ha terminado:

```
Ajustes.qml ── acciones/ ──> puente.py ──┬─> nucleo/ajustes.py   (persona, datos, versiones)
                                        │      └─> ajustes.json (cola del puente)
                                        └─> ordenes/ ──> ayudante.py   (sesion.conf, bloqueo, brillo)
                                                          └─> sistema.json, clave "sesion"
```

- **Puente** (`nucleo/ajustes.py`): `ajustes` (publica `ajustes.json`: cuántos
  datos hay y las versiones), `persona {nombre, iniciativa}`,
  `vaciar_archivo {confirmado: true}`, `olvidar_aprendido {confirmado: true}`.
  Los cerebros usan las mismas acciones que la bienvenida (`cerebros`,
  `usar_cerebro`, `bienvenida.json`). Sin `confirmado: true` no borra nada.
- **Ayudante** (`sesion/ayudante.py` con `sesion/sesionconf.py`): el puente le
  pasa, validadas, `ajuste {clave, valor}`, `confirmar_bloqueo {activar}`,
  `brillo {porcentaje}` (en vivo, sin guardar) y `bloquear`. El ayudante es
  quien escribe `sesion.conf`: valida el valor, conserva comentarios y orden, y
  escribe de forma atómica (`docs/SESION.md`, «Preferencias»). Publica el
  resultado en `sistema.json`:

```json
"sesion": { "conf": { "bloqueo": false, "apagar_tras": 2.0, "...": "..." },
            "pendientes": ["teclado"], "bloqueoPosible": true, "falta": [],
            "confirmando": false,
            "brillo": { "disponible": true, "porcentaje": 31 },
            "ultimo": { "id": "aj-…", "clave": "teclado", "resultado": "hecho" } }
```

Con la pantalla bloqueada el ayudante no atiende ninguna de estas órdenes (salvo
`bloquear`).

## Activar y quitar el bloqueo

Activarlo y quitarlo piden **la clave actual del usuario** antes de cambiar nada:
así nadie activa un bloqueo con una clave que no sabe, y quien coge el teléfono
desbloqueado no puede quitarlo. La pide la capa de sistema del ayudante
(`capa.qml --modo=confirmar`: la misma pantalla del bloqueo, sin reposo, con
«Cancelar»), y la clave va por el tubo y se comprueba con PAM como al
desbloquear, con las mismas esperas tras los fallos. Nunca pasa por el shell,
los ficheros, la línea de órdenes ni el registro. A los 2 minutos sin terminar
se cancela. Si falta algo para el bloqueo (la capa, `layer-shell-qt`…), el
interruptor lo dice y no se activa.

**Cambiar el PIN no está hecho.** El PIN es la contraseña del usuario del
sistema; la pantalla lo explica y remite a `passwd` en un terminal.

## Desbloquear al completar el PIN

Con `pin_auto = si` (por defecto), tras un desbloqueo correcto el ayudante
guarda la **forma** de la clave (cuántos caracteres y si son todos dígitos) en
`~/.local/state/pocketalfred/pin.json`, nunca la clave. La pantalla de bloqueo
pinta entonces tantos círculos como dígitos y desbloquea al teclear el último;
si ese intento falla, deja seguir tecleando con el botón (por si el PIN cambió
de longitud). Quitarlo en Ajustes borra el fichero. Detalles en
`docs/SESION.md`, «La forma del PIN».

## Brillo

`/sys/class/backlight` es de root. El ayudante usa logind
(`org.freedesktop.login1.Session.SetBrightness("backlight", …)`) sobre la sesión
gráfica del usuario (la que tiene asiento). Nunca baja del 2 %. Mientras se
arrastra se cambia en vivo; al soltar se guarda en `sesion.conf` (`brillo`), y el
ayudante lo pone al entrar en la sesión. Con `brillo = ""` (por defecto) no se
toca. Si no hay pantalla con brillo o sesión de logind con asiento, Ajustes dice
«pronto». En la sesión de prueba está desactivado: no tiene pantalla propia y
logind cambiaría la de verdad.

## La cámara y los márgenes

El agujero de la cámara frontal (centrado, a unos 25-45 px lógicos del borde de
arriba) y las esquinas muy redondas tapaban contenido. `Tema.qml` da:

- `Tema.recorte`: la zona a evitar (`y0`, `y1`, `ancho`, centrada), por defecto
  la del Pixel 9 Pro XL; `--recorte=Y0:Y1:ANCHO` la cambia y `--recorte=no` la
  quita (también por defecto con `--ventana`, en el ordenador);
- `Tema.arriba`: el margen seguro de arriba, donde empiezan las pantallas;
- `Tema.yMarcas`: dónde van las marcas de dónde estás (justo bajo el agujero);
- `Tema.pisaRecorte(x, y, w, h)`: si un rectángulo choca con la zona.

Lo usan Inicio, Bienvenida, Petición, Tu día, el cajón, el archivo, las
ventanas, Ajustes y la pantalla de bloqueo (`capa.qml`, que no recibe
`--ventana`, usa la del teléfono).

## Pruebas

- `python3 -I nucleo/probar_ajustes.py`: datos, borrados (sin seguir enlaces),
  persona, versiones (con un hermes falso), la validación de las órdenes que el
  puente pasa al ayudante y el puente de punta a punta con `--simulado`.
- `python3 -I sesion/probar_sesionconf.py`: leer, validar y escribir
  `sesion.conf` (comentarios, duplicadas, enlaces, tamaño) y la forma del PIN.
- `python3 -I sesion/probar_ajustes_ayudante.py`: la parte del ayudante con
  capa y vigía de mentira y el verificador simulado: ajustes en caliente,
  pendientes, activar y quitar el bloqueo (clave mala, buena, cancelar), PIN de
  4 y de 6, cambio de longitud, contraseña con letras, `pin_auto` y que el
  registro no lleve ni la clave ni su longitud.
- En el teléfono, sin tocar la sesión real:
  `sh sesion/probar-sesion.sh --verificador 2468 --guion sesion/pruebas/guion-ajustes.sh --salida ~/pa-prueba`.
- Capturas en el ordenador: `shell/lanzar.sh --simulado --ventana --recorte 18:52:64 --pantalla ajustes --captura x.png --salir-tras 7`
  (`--ajustes-bajar PX` desplaza la hoja); la capa:
  `qml6 shell/capa.qml -- --modo=confirmar --estado=E.json --captura=x.png --entrando --teclear=2`.

## Pendiente

- Cambiar el PIN (la contraseña del usuario) desde pocketAlfred.
- El deslizador de brillo, sin probar con el dedo en el teléfono.
- Ajustes de Conexiones que hagan algo (conectar, emparejar): por ahora, la app
  del sistema.
