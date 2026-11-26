import QtQuick

// Fila de sugerencias en píldora. Tocar una la manda a "elegida".
Row {
    id: sugerencias
    property var textos: []
    signal elegida(string texto)
    spacing: 8

    Repeater {
        model: sugerencias.textos
        delegate: Rectangle {
            required property string modelData
            height: 40
            width: t.implicitWidth + 30
            radius: 20
            color: zona.pressed ? Tema.tarjetaAlta : "transparent"
            border.color: Tema.bordeFuerte
            Text {
                id: t
                anchors.centerIn: parent
                text: modelData
                font.family: Tema.fuenteTitulos; font.pixelSize: 14
                color: Tema.texto
            }
            MouseArea { id: zona; anchors.fill: parent; onClicked: sugerencias.elegida(modelData) }
        }
    }
}
