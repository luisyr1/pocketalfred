import QtQuick

// Celda con un valor grande y una línea de texto ("3 / temas abiertos").
Rectangle {
    property string valor
    property string texto
    property color colorTexto: Tema.texto
    property color colorSuave: Tema.textoSuave

    implicitHeight: 62
    radius: Tema.radioCelda
    Column {
        x: 12; anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text { text: valor; font.family: Tema.fuenteTitulos; font.pixelSize: 20; font.weight: Font.DemiBold; color: colorTexto }
        Text { text: texto; font.family: Tema.fuenteTitulos; font.pixelSize: 12; color: colorSuave }
    }
}
