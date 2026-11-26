import QtQuick

// Diálogo de contraseña del sistema (lo pinta capa.qml encima de todo). Hoy lo
// usa el agente de secretos de NetworkManager del ayudante: la contraseña de
// una red Wi-Fi nueva. "estado" (dialogo.json, sin secretos):
//   {"titulo": "Contraseña de la red", "red": "<nombre visible>", "detalle": "..."}
// La contraseña solo sale por la señal secreto(); cancelar, por cancelado().
Item {
    id: d
    property var estado: ({})
    signal secreto(string texto)
    signal cancelado()
    property bool enviado: false

    function envia() {
        if (!campo.text || enviado) return
        enviado = true
        d.secreto(campo.text)
        campo.text = ""
        Qt.inputMethod.hide()
    }

    Rectangle { anchors.fill: parent; color: Tema.fondo; opacity: 0.92 }
    MouseArea { anchors.fill: parent }    // nada pasa a lo de debajo

    Rectangle {
        id: tarjeta
        x: Tema.margen; y: 96
        width: parent.width - 2 * Tema.margen
        height: contenido.height + 48
        radius: Tema.radioTarjeta
        color: Tema.tarjeta
        border.color: Tema.borde

        Column {
            id: contenido
            x: 24; y: 24
            width: parent.width - 48
            spacing: 14
            Row {
                spacing: 8
                Rectangle { width: 6; height: 6; radius: 3; color: Tema.espera; anchors.verticalCenter: parent.verticalCenter }
                Etiqueta { text: "Sistema · contraseña"; color: Tema.espera }
            }
            Text {
                width: parent.width
                text: d.estado.titulo || "Contraseña de la red"
                wrapMode: Text.Wrap
                font.family: Tema.fuenteTitulos
                font.pixelSize: 24
                font.weight: Font.DemiBold
                color: Tema.texto
            }
            Text {
                width: parent.width
                visible: !!d.estado.red
                text: d.estado.red || ""
                elide: Text.ElideRight
                font.family: Tema.fuenteTitulos
                font.pixelSize: 18
                color: Tema.textoSuave
            }
            Etiqueta {
                width: parent.width
                visible: !!d.estado.detalle
                text: d.estado.detalle || ""
                mayusculas: false
                wrapMode: Text.Wrap
            }
            Rectangle {
                width: parent.width; height: 56
                radius: Tema.radioCelda
                color: Tema.fondo
                border.color: campo.activeFocus ? Tema.bordeFuerte : Tema.borde
                TextInput {
                    id: campo
                    anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 70
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: ver.activo ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "•"
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    font.family: Tema.fuenteTitulos
                    font.pixelSize: 20
                    color: Tema.texto
                    maximumLength: 64
                    focus: true
                    enabled: !d.enviado
                    onAccepted: d.envia()
                }
                Etiqueta {
                    id: ver
                    property bool activo: false
                    anchors.right: parent.right; anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: activo ? "Ocultar" : "Ver"
                    MouseArea { anchors.fill: parent; anchors.margins: -12; onClicked: ver.activo = !ver.activo }
                }
            }
            Item { width: 1; height: 4 }
            Row {
                spacing: 12
                Boton {
                    texto: "Cancelar"
                    onPulsado: { d.enviado = true; campo.text = ""; d.cancelado() }
                }
                Boton {
                    texto: d.enviado ? "Enviando…" : "Conectar"
                    colorFondo: campo.text.length >= 8 && !d.enviado ? Tema.acento : Tema.tarjetaAlta
                    colorTexto: campo.text.length >= 8 && !d.enviado ? Tema.sobreClaro : Tema.textoTenue
                    onPulsado: if (campo.text.length >= 8) d.envia()
                }
            }
        }
    }
}
