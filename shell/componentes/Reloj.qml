import QtQuick

// Hora grande, fecha y estado del núcleo.
Item {
    id: reloj
    property date ahora: new Date()
    property string estadoNucleo: "sin conectar"
    property bool nucleoActivo: false
    implicitHeight: hora.height + fila.height + 8

    readonly property var es: Qt.locale("es_ES")

    Timer {
        // Se alinea al cambio de minuto comprobando cada segundo.
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: reloj.ahora = new Date()
    }

    Text {
        id: hora
        text: reloj.ahora.toLocaleTimeString(reloj.es, "HH:mm")
        font.family: Tema.fuenteTitulos
        font.pixelSize: 76
        font.weight: Font.Light
        font.letterSpacing: -3
        color: Tema.texto
    }

    Item {
        id: fila
        anchors.top: hora.bottom
        anchors.topMargin: 4
        width: parent.width
        height: fecha.height

        Etiqueta {
            id: fecha
            text: reloj.ahora.toLocaleDateString(reloj.es, "ddd d MMM").replace(/\./g, "")
            color: Tema.textoSuave
        }
        Column {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: 4
            Etiqueta {
                anchors.right: parent.right
                text: "Núcleo"
                color: reloj.nucleoActivo ? Tema.acento : Tema.textoTenue
                font.bold: true
            }
            Etiqueta {
                anchors.right: parent.right
                text: reloj.estadoNucleo
                mayusculas: false
            }
        }
    }
}
