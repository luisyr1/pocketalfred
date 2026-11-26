import QtQuick
import org.kde.layershell 1.0 as LayerShell
import "componentes"

// Capa de sistema de pocketAlfred: la pantalla de bloqueo y el diálogo de
// contraseña de una red. NO la arranca el shell: la arranca el ayudante de la
// sesión (sesion/ayudante.py), con QT_WAYLAND_SHELL_INTEGRATION=layer-shell,
// como superficie de layer-shell en la capa "overlay", a pantalla completa
// (por encima de las apps, de la franja y de las zonas exclusivas) y con el
// teclado en exclusiva. Ver docs/SESION.md, "Bloqueo de pantalla".
//
//   capa.qml -- --modo=bloqueo|confirmar|clave --canal=/proc/self/fd/N --estado=RUTA
//
// confirmar: la clave del usuario antes de activar o quitar el bloqueo desde
//   Ajustes (la misma pantalla que el bloqueo, sin reposo y con "Cancelar";
//   docs/AJUSTES.md). El estado es confirmar.json.
//
// --canal: el extremo de escritura de un tubo que el ayudante deja heredado.
//   Lo que se escribe ahí (un JSON por línea, con XHR PUT) solo pasa por la
//   memoria del núcleo: el PIN o la contraseña nunca tocan un fichero, la
//   línea de órdenes ni el registro. Esta capa no anota nunca lo que se
//   escribe ni su longitud.
// --estado: JSON que escribe el ayudante (bloqueo.json, confirmar.json o dialogo.json en
//   $XDG_RUNTIME_DIR/pocketalfred/): sin secretos. Se relee con un temporizador.
// --captura=PNG --salir-tras=S: captura de la escena y salida (pruebas y
//   vistas previas en el ordenador, sin layer-shell). Con --entrando, el
//   bloqueo empieza en la entrada del PIN, y --teclear=N deja N puntos
//   tecleados (solo para capturas: no se envía nada).
Window {
    id: capa
    readonly property var args: Qt.application.arguments
    function argumento(nombre) {
        for (let i = 0; i < args.length; i++)
            if (args[i].startsWith(nombre + "="))
                return args[i].slice(nombre.length + 1)
        return ""
    }
    readonly property string modo: argumento("--modo") || "bloqueo"
    readonly property real escala: width > 0 ? width / Tema.anchoDiseno : 1

    width: Tema.anchoDiseno; height: 998
    visible: true
    // El diálogo deja ver (muy oscurecido) lo que hay debajo; el bloqueo no.
    color: modo === "clave" ? "transparent" : Tema.fondo
    title: "pocketAlfred · " + modo

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                               | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
    LayerShell.Window.scope: "pocketalfred-" + modo

    CanalCapa {
        id: canal
        canal: capa.argumento("--canal")
        estado: capa.argumento("--estado")
        rapido: capa.modo === "clave" || (!!cargador.item && cargador.item.entrando === true)
    }

    // Avisa al ayudante cuando la superficie ya se ha pintado una vez: hasta
    // entonces mantiene el escudo de phoc subido (pantalla negra y sin entrada).
    property bool avisado: false
    onFrameSwapped: if (!avisado) { avisado = true; canal.envia({ listo: true }) }

    Item {
        id: lienzo
        width: Tema.anchoDiseno
        height: capa.height / capa.escala
        scale: capa.escala
        transformOrigin: Item.TopLeft

        Loader {
            id: cargador
            anchors.fill: parent
            sourceComponent: capa.modo === "clave" ? dialogo : bloqueo
        }
        Component {
            id: bloqueo
            PantallaBloqueo {
                estado: canal.datos
                confirmar: capa.modo === "confirmar"
                onClave: (texto) => canal.envia({ clave: texto, n: ++canal.enviadas })
                onCancelar: canal.envia({ cancelar: true })
                Component.onCompleted: {
                    if (capa.argumento("--captura") === "") return
                    if (capa.args.indexOf("--entrando") >= 0) entrando = true
                    const n = Number(capa.argumento("--teclear")) || 0
                    if (n > 0) tecleado = "0".repeat(Math.min(12, n))
                }
            }
        }
        Component {
            id: dialogo
            DialogoClave {
                estado: canal.datos
                onSecreto: (texto) => canal.envia({ secreto: texto })
                onCancelado: canal.envia({ cancelar: true })
            }
        }
    }

    Component.onCompleted: {
        const c = argumento("--captura")
        if (c) captura.start()
    }
    Timer {
        id: captura
        interval: (Number(capa.argumento("--salir-tras")) || 3) * 1000
        onTriggered: capa.contentItem.grabToImage(function (r) {
            r.saveToFile(capa.argumento("--captura"))
            Qt.quit()
        })
    }
}
