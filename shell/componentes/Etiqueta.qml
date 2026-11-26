import QtQuick

// Texto pequeño en mayúsculas y monoespaciado (cabeceras de bloque).
Text {
    property bool mayusculas: true
    font.family: Tema.fuenteMono
    font.pixelSize: 11
    font.letterSpacing: 1.6
    font.capitalization: mayusculas ? Font.AllUppercase : Font.MixedCase
    color: Tema.textoSuave
}
