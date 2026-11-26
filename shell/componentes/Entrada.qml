import QtQuick

// Campo de texto para pedir cosas (mientras no hay audio, es la entrada principal).
Rectangle {
    id: entrada
    property alias texto: campo.text
    // Lo que se ve escrito, contando la palabra que el teclado aún compone.
    readonly property string escrito: campo.text + campo.preeditText
    property string marcador: "Pide lo que quieras"
    signal enviar(string texto)

    implicitHeight: 50
    radius: height / 2
    color: Tema.tarjeta
    border.color: campo.activeFocus ? Tema.acento : Tema.borde

    function envia() {
        const t = campo.text.trim()
        if (t.length === 0) return
        entrada.enviar(t)
        campo.text = ""
    }

    // Todo el óvalo enfoca el campo, no solo la línea del texto (el TextInput mide
    // unos 22 px de alto en un óvalo de 50): un toque en el borde del óvalo no
    // hacía nada y parecía que el teclado no salía al primer toque. Va debajo
    // del campo y de los botones, que siguen recibiendo sus toques.
    MouseArea {
        anchors.fill: parent
        onClicked: {
            campo.forceActiveFocus()
            campo.cursorPosition = campo.text.length
            Qt.inputMethod.show()
        }
    }

    TextInput {
        id: campo
        anchors.left: parent.left; anchors.leftMargin: 20
        anchors.right: botonEnviar.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        font.family: Tema.fuenteTitulos; font.pixelSize: 16
        color: Tema.texto
        selectionColor: Tema.acento; selectedTextColor: Tema.sobreClaro
        clip: true
        onAccepted: entrada.envia()
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: entrada.marcador
            visible: !campo.text && !campo.preeditText
            font: campo.font
            color: Tema.textoTenue
        }
    }

    Rectangle {
        id: botonEnviar
        anchors.right: parent.right; anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 38; height: 38; radius: 19
        color: campo.text.trim() ? Tema.acento : Tema.tarjetaAlta
        Text { anchors.centerIn: parent; text: "↑"; font.pixelSize: 18; font.bold: true; color: campo.text.trim() ? Tema.sobreClaro : Tema.textoTenue }
        MouseArea { anchors.fill: parent; onClicked: entrada.envia() }
    }

    function enfoca() { campo.forceActiveFocus() }
    // Suelta el foco y esconde el teclado (al cambiar de pantalla).
    function suelta() { if (campo.activeFocus) { campo.focus = false; Qt.inputMethod.hide() } }
}
