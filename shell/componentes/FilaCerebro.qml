import QtQuick

// Un cerebro (de bienvenida.json): nombre, proveedor y modelo, sesión. La usan
// la Bienvenida (paso 3) y Ajustes › Cerebro.
// - Sin sesión, al elegirlo se despliega la orden que la persona ejecuta ella
//   misma en un terminal (aquí nunca se piden contraseñas ni claves).
// - Con "pideConfirmar" (Ajustes), elegir uno con sesión despliega un botón
//   para confirmarlo de un toque; en la Bienvenida se usa al tocarlo.
Rectangle {
    id: fc
    property var c: ({})
    property bool elegido: false          // tocado (o el actual si no se ha tocado nada)
    property bool cambiando: false
    property bool pideConfirmar: false
    signal tocada()
    signal confirmada()
    signal comprobar()

    readonly property bool conSesion: c.sesion === "con"
    readonly property bool abierto: elegido && !c.actual && (!conSesion || pideConfirmar) && !cambiando
    height: 64 + (abierto ? ayuda.implicitHeight + 16 : 0)
    Behavior on height { NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } }
    clip: true
    radius: Tema.radioCelda + 2
    color: c.actual ? Tema.tarjetaAlta : (zonaFc.pressed ? Tema.tarjeta : "transparent")
    border.color: c.actual ? Tema.acento : (elegido ? Tema.bordeFuerte : Tema.borde)
    border.width: c.actual ? 1.5 : 1
    Rectangle {
        x: 18; y: 28
        width: 8; height: 8; radius: 4
        color: fc.conSesion ? Tema.acento : "transparent"
        border.color: fc.conSesion ? Tema.acento : Tema.textoTenue; border.width: 1.5
    }
    Column {
        x: 40; y: 13
        width: fc.width - 40 - estado.width - 30
        spacing: 3
        Text {
            width: parent.width; elide: Text.ElideRight
            text: fc.c.nombre || fc.c.id || ""
            font.family: Tema.fuenteTitulos; font.pixelSize: 16
            color: Tema.texto
        }
        Text {
            width: parent.width; elide: Text.ElideRight
            text: (fc.c.proveedor || "") + " · " + (fc.c.modelo || "")
            font.family: Tema.fuenteMono; font.pixelSize: 11
            color: Tema.textoTenue
        }
    }
    Etiqueta {
        id: estado
        anchors.right: parent.right; anchors.rightMargin: 16
        y: 25
        font.pixelSize: 10
        text: fc.cambiando ? "cambiando…" : fc.c.actual ? "Por defecto" : fc.conSesion ? "Usar" : fc.c.sesion === "sin" ? "Sin sesión" : "¿Sesión?"
        color: fc.c.actual || fc.cambiando ? Tema.acento : fc.conSesion ? Tema.texto : Tema.textoTenue
    }
    MouseArea { id: zonaFc; width: parent.width; height: 64; onClicked: fc.tocada() }
    Column {
        id: ayuda
        x: 18; y: 66
        width: fc.width - 36
        spacing: 10
        // Con sesión (Ajustes): confirmar el cambio.
        Text {
            visible: fc.conSesion
            width: parent.width; wrapMode: Text.Wrap
            text: "Será el cerebro de por defecto para todo lo que me pidas desde ahora."
            font.family: Tema.fuenteTitulos; font.pixelSize: 14; lineHeight: 1.2
            color: Tema.textoSuave
        }
        Boton {
            visible: fc.conSesion
            texto: "Usar " + (fc.c.nombre || "este")
            implicitHeight: 40
            colorFondo: Tema.acento; colorTexto: Tema.sobreClaro
            onPulsado: fc.confirmada()
        }
        // Sin sesión: la orden para iniciarla.
        Text {
            visible: !fc.conSesion
            width: parent.width; wrapMode: Text.Wrap
            text: "Sin sesión. Iníciala tú en un terminal del teléfono (aquí nunca te pediré contraseñas ni claves):"
            font.family: Tema.fuenteTitulos; font.pixelSize: 14; lineHeight: 1.2
            color: Tema.textoSuave
        }
        Rectangle {
            visible: !fc.conSesion
            width: parent.width; height: orden.implicitHeight + 20
            radius: 10
            color: Tema.fondo
            border.color: Tema.borde
            Text {
                id: orden
                x: 12; y: 10; width: parent.width - 24
                wrapMode: Text.WrapAnywhere
                text: "$ " + (fc.c.orden_sesion || "hermes model")
                font.family: Tema.fuenteMono; font.pixelSize: 13
                color: Tema.acento
            }
        }
        Boton {
            visible: !fc.conSesion
            texto: "Comprobar de nuevo"
            implicitHeight: 38
            colorFondo: "transparent"; border.color: Tema.bordeFuerte
            onPulsado: fc.comprobar()
        }
    }
}
