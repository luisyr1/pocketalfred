import QtQuick

// Aviso flotante "Descartada · Deshacer" durante unos segundos. Una barra
// fina se vacía mientras dura (solo anima mientras se ve). Una acción nueva
// sustituye a la anterior (la anterior ya no se puede deshacer).
Rectangle {
    id: aviso
    property int duracion: 5000
    property string texto: ""
    property var alDeshacer: null
    readonly property bool abierto: estado.running

    function muestra(t, deshacer) {
        texto = t
        alDeshacer = deshacer
        estado.restart()
    }
    function cierra() { estado.stop() }

    implicitHeight: 48
    radius: height / 2
    color: Tema.tarjetaAlta
    border.color: Tema.bordeFuerte
    opacity: abierto ? 1 : 0
    visible: opacity > 0
    enabled: abierto
    transform: Translate { y: aviso.abierto ? 0 : 16; Behavior on y { NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } } }
    Behavior on opacity { NumberAnimation { duration: Tema.rapido } }

    Timer { id: estado; interval: aviso.duracion }

    Text {
        anchors.left: parent.left; anchors.leftMargin: 20
        anchors.right: boton.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: aviso.texto
        elide: Text.ElideRight
        font.family: Tema.fuenteTitulos; font.pixelSize: 15
        color: Tema.texto
    }
    Boton {
        id: boton
        anchors.right: parent.right; anchors.rightMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: 38
        texto: "Deshacer"
        visible: !!aviso.alDeshacer
        colorFondo: Tema.acento; colorTexto: Tema.sobreClaro
        onPulsado: {
            const f = aviso.alDeshacer
            aviso.cierra()
            if (f) f()
        }
    }
    // Tiempo que queda
    Rectangle {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 3
        x: parent.radius; height: 2; radius: 1
        color: Tema.acento; opacity: 0.6
        width: (parent.width - 2 * parent.radius) * resto
        property real resto: 1
        NumberAnimation on resto {
            running: estado.running
            from: 1; to: 0; duration: aviso.duracion
        }
    }
}
