import QtQuick

// Dónde estás: tres marcas (Tu día, Inicio, Petición). La de la pantalla
// actual es una píldora lima; durante un gesto se reparte de forma continua
// entre las dos pantallas en juego. Petición solo aparece con conversación.
// El cajón de apps (a la izquierda) solo tiene marca mientras se ve: las
// apps no son el centro.
Row {
    id: ind
    property real pDia: 0
    property real pPeticion: 0
    property real pApps: 0
    property bool conPeticion: false
    spacing: 6

    readonly property bool conApps: pApps > 0.01
    readonly property var pesos: (conApps ? [pApps] : []).concat(
        [pDia, Math.max(0, 1 - pDia - pPeticion - pApps), pPeticion])

    Repeater {
        model: (ind.conApps ? 1 : 0) + (ind.conPeticion ? 3 : 2)
        delegate: Rectangle {
            required property int index
            readonly property real peso: Math.max(0, Math.min(1, ind.pesos[index]))
            anchors.verticalCenter: parent.verticalCenter
            width: 5 + 13 * peso; height: 5; radius: 2.5
            color: Qt.rgba(Tema.textoTenue.r + (Tema.acento.r - Tema.textoTenue.r) * peso,
                           Tema.textoTenue.g + (Tema.acento.g - Tema.textoTenue.g) * peso,
                           Tema.textoTenue.b + (Tema.acento.b - Tema.textoTenue.b) * peso, 1)
        }
    }
}
