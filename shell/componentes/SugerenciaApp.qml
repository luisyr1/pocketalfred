import QtQuick

// Sugerencia inmediata encima del campo principal: al escribir el nombre de
// una app ("calcu", "abre ajustes"), ofrece abrirla sin pasar por Alfred.
// Enviar el texto sigue yendo a Alfred; esto es solo un atajo que se toca.
Rectangle {
    id: s
    property var app: null
    signal abrir(string id)
    readonly property bool hay: app !== null
    implicitHeight: 48
    width: Math.min(parent ? parent.width : 400, fila.implicitWidth + 28)
    radius: height / 2
    color: zona.pressed ? Tema.tarjetaAlta : Tema.tarjeta
    border.color: Qt.rgba(Tema.acento.r, Tema.acento.g, Tema.acento.b, 0.4)
    opacity: hay ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Tema.rapido } }
    transform: Translate { y: s.hay ? 0 : 8; Behavior on y { NumberAnimation { duration: Tema.rapido; easing.type: Easing.OutCubic } } }

    // Mantiene el último contenido mientras se desvanece.
    property var mostrada: null
    onAppChanged: if (app) mostrada = app

    Row {
        id: fila
        x: 8; anchors.verticalCenter: parent.verticalCenter
        spacing: 12
        IconoApp {
            anchors.verticalCenter: parent.verticalCenter
            lado: 32
            icono: s.mostrada ? s.mostrada.icono || "" : ""
            nombre: s.mostrada ? s.mostrada.nombre : ""
            creacion: !!s.mostrada && s.mostrada.tipo === "creacion"
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Abrir " + (s.mostrada ? s.mostrada.nombre : "")
            font.family: Tema.fuenteTitulos; font.pixelSize: 16
            color: Tema.texto
        }
        Etiqueta {
            anchors.verticalCenter: parent.verticalCenter
            text: (s.mostrada && s.mostrada.tipo === "creacion" ? "creación" : "app") + "  ›"
            color: Tema.acento
        }
    }
    MouseArea { id: zona; anchors.fill: parent; enabled: s.hay; onClicked: s.abrir(s.app.id) }
}
