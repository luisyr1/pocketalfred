import QtQuick

// tipo "aprobacion": algo que un agente ha preparado y espera el OK.
// campos: { detalle: "quién espera y por qué", importe: "texto", accion: "Aprobar" }
BaseTarjeta {
    id: t
    mostrarCabecera: false
    border.color: Tema.borde
    readonly property var c: datos.campos || {}

    Item {
        width: parent.width
        height: Math.max(44, textos.height)

        Rectangle {
            id: icono
            width: 40; height: 40; radius: 12
            anchors.verticalCenter: parent.verticalCenter
            color: Tema.espera
            Text { anchors.centerIn: parent; text: "!"; font.family: Tema.fuenteTitulos; font.pixelSize: 20; font.bold: true; color: Tema.sobreClaro }
        }
        Column {
            id: textos
            anchors.left: icono.right; anchors.leftMargin: 14
            anchors.right: boton.left; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                width: parent.width
                text: (t.datos.titulo || "") + (t.c.importe ? " · " + t.c.importe : "")
                elide: Text.ElideRight
                font.family: Tema.fuenteTitulos; font.pixelSize: 16; font.weight: Font.DemiBold
                color: Tema.texto
            }
            Text {
                width: parent.width
                text: t.c.detalle || ""
                elide: Text.ElideRight
                font.family: Tema.fuenteTitulos; font.pixelSize: 13
                color: Tema.textoSuave
            }
        }
        Boton {
            id: boton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            texto: t.c.accion || "Aprobar"
            colorFondo: Tema.espera; colorTexto: Tema.sobreClaro
            onPulsado: t.accion("aprobar")
        }
    }
}
