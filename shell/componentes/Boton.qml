import QtQuick

// Botón en píldora con respuesta al toque.
Rectangle {
    id: boton
    property alias texto: etiqueta.text
    property color colorTexto: Tema.texto
    property color colorFondo: Tema.tarjetaAlta
    signal pulsado()

    implicitHeight: 44
    implicitWidth: etiqueta.implicitWidth + 40
    radius: height / 2
    color: colorFondo
    scale: zona.pressed ? 0.96 : 1
    Behavior on scale { NumberAnimation { duration: 90 } }

    Text {
        id: etiqueta
        anchors.centerIn: parent
        font.family: Tema.fuenteTitulos
        font.pixelSize: 15
        font.weight: Font.DemiBold
        color: boton.colorTexto
    }
    MouseArea { id: zona; anchors.fill: parent; onClicked: boton.pulsado() }
}
