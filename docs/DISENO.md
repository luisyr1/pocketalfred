# pocketAlfred: documento de diseño

Borrador 1, 2026-11-25. Estado: diseño acordado, prototipo en marcha. Nada de
lo que sigue está verificado en un teléfono salvo donde se dice.

## 1. Qué es

pocketAlfred es una interfaz y un sistema para teléfonos con postmarketOS o
Alpine en los que el agente es el sistema. No hay rejilla de apps: se pide por
voz, texto, toque o foto, y Alfred (el asistente) compone lo que hace falta:
tarjetas, widgets y apps. Además trabaja solo en segundo plano y avisa. Las
apps clásicas existen y son accesibles, pero aparecen solo cuando hacen falta.

No es una distribución: es una capa que se instala encima de postmarketOS o
Alpine. El primer dispositivo es el Google Pixel 9 Pro XL (`komodo`). El
antecedente directo, para teléfonos antiguos, es Fósil.

## 2. Principios

- Intención primero: se pide un resultado, no se abre una app.
- Lo que aparece es efímero por defecto: caduca, o se fija si se quiere conservar.
- Alfred aprende de lo que se conserva y de lo que se descarta.
- El sistema se construye a sí mismo en el teléfono, sin recompilar el kernel.
- Los datos personales nunca entran en el repositorio (ver [PRIVACIDAD.md](PRIVACIDAD.md)).

## 3. Arquitectura

| Capa | Elección | Motivo |
|---|---|---|
| Base | postmarketOS o Alpine con systemd | Ya arranca en `komodo` |
| Compositor | `phoc` al principio | Ya funciona; las apps clásicas se abren a pantalla completa |
| Shell | Qt Quick (QML), cliente a pantalla completa | Todo por GPU, shaders, carga en caliente, camino a un compositor propio |
| Núcleo | Hermes Agent como servicio de usuario | Memoria, skills que se mejoran solas, tareas programadas, subagentes, MCP |
| Constructor | Claude Code, llamado por el núcleo | Programa apps y widgets en el propio teléfono |
| Capacidades del teléfono | Un servidor MCP propio | Cualquier agente lo usa igual |
| Voz | Reconocimiento y síntesis locales en CPU | Pendiente de audio en el kernel de cada dispositivo |

Modelos: la inteligencia viene de suscripciones de terceros, elegibles u
orquestadas (ChatGPT, Claude, Gemini, Grok; más adelante OpenRouter y otros).
El teléfono no ejecuta el modelo de lenguaje principal.

Servidor MCP "teléfono": red, notificaciones, brillo, batería, paquetes,
capturas, crear y retirar tarjetas, registrar apps, línea de tiempo.

Si algún día hace falta que las apps clásicas vivan dentro de la escena, el
shell puede pasar a ser también el compositor (Qt Wayland Compositor) sin
reescribirlo.

## 4. Interfaz

Tres pantallas:

- **Inicio**: hora, resumen del día, tarjetas que aparecen por contexto,
  sugerencias y el orbe de voz.
- **Petición**: la respuesta se compone por pasos, con tarjetas que se van
  creando.
- **Tu día**: línea de tiempo con los eventos de la persona y el trabajo de
  los agentes.

Las tarjetas tienen dos niveles:

- **Declarativas**: Alfred emite datos y el shell los pinta con componentes
  del sistema de diseño (vuelo, opciones, progreso, aprobación).
- **Libres**: QML generado por Alfred cuando ningún componente encaja.

Deslizar sirve para conservar o descartar una tarjeta, y es también la señal
con la que Alfred aprende. Lo descartado va a un archivo recuperable. Lo que
no cabe en una tarjeta es conversación.

Lo que se configura de pocketAlfred (bloqueo, Alfred, cerebro, pantalla y
teclado, datos) está en **Ajustes**, una hoja encima de Inicio que se abre desde
el cajón, tocando la línea de estado o pidiéndoselo a Alfred
(`docs/AJUSTES.md`). El shell no escribe nada: deja acciones al puente.

**La cámara.** En el Pixel 9 Pro XL la cámara frontal es un agujero centrado
arriba (a unos 25-45 px lógicos del borde) y las esquinas de la pantalla son muy
redondas. `Tema.qml` da un margen seguro de arriba (`Tema.arriba`) y una zona
central a evitar (`Tema.recorte`, configurable con `--recorte=Y0:Y1:ANCHO`, o
`--recorte=no`); en el ordenador (`--ventana`) no hay recorte y el margen es
menor. Inicio, Bienvenida, Petición, Tu día, el cajón, Ajustes y la pantalla de
bloqueo empiezan debajo; las marcas de dónde estás van justo bajo el agujero.

## 5. Apps y widgets generados

Cada creación vive en su carpeta con un manifiesto y aparece sola en el cajón.
Alfred puede crear una app nueva o adaptar una existente. Antes de cada tarea
de construcción se guarda un punto de restauración.

## 6. Permisos y seguridad

Autonomía por consecuencia, configurable:

| Tipo de acción | Ejemplo | Por defecto |
|---|---|---|
| Queda dentro y se deshace | Crear una tarjeta, resumir, reordenar el día | Autónomo |
| Construye o instala | Una app, un widget, un paquete | Autónomo, con punto de restauración |
| Sale del teléfono, cuesta dinero o borra | Enviar un correo, reservar, eliminar ficheros | Pide confirmación |

Lectores y actores separados: un modelo de lenguaje no distingue de forma
fiable datos de instrucciones, así que un correo puede intentar dar órdenes.
Los subagentes que leen contenido externo (correo, mensajería, webs) no tienen
herramientas de sistema ni de envío y devuelven datos con forma fija; el que
actúa no ve el texto original.

Prohibidos fuera del prompt: particiones de arranque, slots de respaldo y
particiones de calibración, aplicados por un ayudante con privilegios y no por
instrucciones al modelo.

Recuperación: si el shell falla tres veces seguidas al arrancar, vuelve la
versión estable. El entorno anterior (por ejemplo Phosh) queda instalado como
respaldo.

## 7. Onboarding

Cada instalación empieza con un núcleo nuevo, sin memoria. La primera vez que
se abre el shell sale una bienvenida de siete pantallas cortas: quién es
Alfred, cómo llamar a la persona, el cerebro por defecto (con su sesión real),
cuánta iniciativa toma, qué sale del teléfono y qué no, la voz (pronto) y una
primera petición. Se puede saltar y repetir. Detalles en
[ONBOARDING.md](ONBOARDING.md).

La bienvenida no inicia sesiones ni maneja contraseñas o claves: para un
cerebro sin sesión enseña la orden que la persona ejecuta en un terminal.
Quedan para después el idioma, el inicio de sesión con un código QR desde
otro dispositivo y las cuentas que conectar.

## 8. Pendiente de cada dispositivo

- Audio y micrófono: hasta que existan, el orbe es un campo de texto.
- Cámaras: necesarias para la entrada por foto.
- Pagos y reservas: al principio Alfred prepara y la persona ejecuta.

## 9. Riesgos sin verificar

- Hermes Agent sobre Alpine con musl en ARM64.
- Qt Quick sobre drivers de GPU recientes (Panthor en `komodo`).
- El inicio de sesión de cada suscripción dentro del núcleo.
- Consumo de batería con el núcleo siempre activo.

## 10. Primer prototipo

1. Instalar Hermes Agent en el teléfono e iniciar sesión. Hecho cuando
   responde a un mensaje desde una terminal.
2. Ventana Qt Quick a pantalla completa dentro del entorno actual, con la
   pantalla Inicio. Hecho cuando se ve fluida y responde al toque.
3. Campo de texto conectado al núcleo, con respuesta en streaming.
4. Herramienta `crear_tarjeta` en el servidor MCP, con datos y caducidad.
   Hecho cuando la tarjeta aparece en Inicio y desaparece sola.
5. Demostración: "mañana vuelo a Oslo a las 7:05" crea la tarjeta de vuelo y
   la entrada en Tu día.
6. Deslizar para conservar o descartar, con archivo de descartadas.

Los pasos 1 y 2 validan las dos elecciones de arquitectura con más riesgo, y
por eso van primero.
