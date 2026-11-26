import QtQuick

// tipo "invitacion": alguien invita a un evento de calendario.
// campos: { de, inicio: ISO 8601, fin: ISO 8601, lugar, choca: "con qué choca",
//           respuesta: pendiente|aceptada|quiza|rechazada }
// El título de la tarjeta es el nombre del evento.
//
// Aceptar / Quizá / Rechazar cambian la tarjeta a la vista y lo anotan en el
// registro (AlmacenTarjetas.accion). No se envía nada fuera del teléfono: la
// respuesta vive en memoria del shell hasta que el núcleo sepa contestar.
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}
    readonly property string respuesta: local.respuesta || c.respuesta || "pendiente"
    readonly property bool pendiente: respuesta === "pendiente"

    readonly property var textos: ({ aceptada: "Aceptada", quiza: "Quizá", rechazada: "Rechazada" })
    readonly property var marcas: ({ aceptada: "✓", quiza: "?", rechazada: "✕" })

    etiqueta: "invitación" + (c.de ? " · de " + c.de : "")
    colorEtiqueta: pendiente ? Tema.espera : colSuave
    border.color: datos.fijada ? Tema.acento
                : pendiente ? Tema.espera
                : respuesta === "aceptada" ? Tema.acento : Tema.borde
    border.width: pendiente || respuesta === "aceptada" ? 1.5 : 1

    Text {
        width: parent.width
        text: t.datos.titulo || ""
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 19; font.weight: Font.DemiBold
        font.strikeout: t.respuesta === "rechazada"
        color: t.respuesta === "rechazada" ? Tema.textoSuave : Tema.texto
    }

    // Cuándo y dónde
    Item {
        width: parent.width
        height: cuando.height
        Column {
            id: cuando
            spacing: 4
            Text {
                text: Tema.franja(t.c.inicio, t.c.fin)
                font.family: Tema.fuenteTitulos; font.pixelSize: 28; font.weight: Font.Bold
                color: t.respuesta === "rechazada" ? Tema.textoSuave : Tema.texto
            }
            Etiqueta {
                text: Tema.dia(t.c.inicio, t.ahora) + (t.c.lugar ? "  ·  " + t.c.lugar : "")
                mayusculas: false; font.letterSpacing: 0
                width: t.width - 36; elide: Text.ElideRight
            }
        }
    }

    // Aviso de choque con otra cosa del día
    Rectangle {
        width: parent.width
        visible: !!t.c.choca && t.respuesta !== "rechazada"
        height: visible ? Math.max(40, textoChoque.implicitHeight + 20) : 0
        radius: Tema.radioCelda
        color: Tema.esperaFondo
        Row {
            x: 12; spacing: 10
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                width: 20; height: 20; radius: 6; color: Tema.espera
                anchors.verticalCenter: parent.verticalCenter
                Text { anchors.centerIn: parent; text: "!"; font.family: Tema.fuenteTitulos; font.pixelSize: 13; font.bold: true; color: Tema.sobreClaro }
            }
            Text {
                id: textoChoque
                width: t.width - 36 - 24 - 30
                anchors.verticalCenter: parent.verticalCenter
                text: "Choca con " + (t.c.choca || "")
                wrapMode: Text.Wrap
                font.family: Tema.fuenteTitulos; font.pixelSize: 14
                color: Tema.espera
            }
        }
    }

    // Botones mientras está pendiente
    Row {
        width: parent.width
        spacing: 8
        visible: t.pendiente
        Boton {
            width: (parent.width - 16) / 3
            texto: "Aceptar"
            colorFondo: Tema.acento; colorTexto: Tema.sobreClaro
            onPulsado: t.accion("aceptada")
        }
        Boton {
            width: (parent.width - 16) / 3
            texto: "Quizá"
            colorFondo: Tema.tarjetaAlta; colorTexto: Tema.texto
            onPulsado: t.accion("quiza")
        }
        Boton {
            width: (parent.width - 16) / 3
            texto: "Rechazar"
            colorFondo: "transparent"; colorTexto: Tema.textoSuave
            border.color: Tema.bordeFuerte
            onPulsado: t.accion("rechazada")
        }
    }

    // Respuesta dada: estado a la vista y "Cambiar"
    Item {
        width: parent.width
        height: visible ? 40 : 0
        visible: !t.pendiente
        Rectangle {
            id: pildora
            height: 32; radius: 16
            width: filaEstado.implicitWidth + 24
            anchors.verticalCenter: parent.verticalCenter
            color: t.respuesta === "aceptada" ? Tema.acento
                 : t.respuesta === "quiza" ? Tema.esperaFondo : Tema.tarjetaAlta
            border.color: t.respuesta === "quiza" ? Tema.espera : "transparent"
            Row {
                id: filaEstado
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: t.marcas[t.respuesta] || ""
                    font.family: Tema.fuenteMono; font.pixelSize: 13; font.bold: true
                    color: t.respuesta === "aceptada" ? Tema.sobreClaro
                         : t.respuesta === "quiza" ? Tema.espera : Tema.textoSuave
                }
                Text {
                    text: t.textos[t.respuesta] || t.respuesta
                    font.family: Tema.fuenteTitulos; font.pixelSize: 14; font.weight: Font.DemiBold
                    color: t.respuesta === "aceptada" ? Tema.sobreClaro
                         : t.respuesta === "quiza" ? Tema.espera : Tema.textoSuave
                }
            }
        }
        Etiqueta {
            anchors.left: pildora.right; anchors.leftMargin: 10
            anchors.right: cambiar.left; anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: "sin enviar"
            mayusculas: false; font.letterSpacing: 0
            color: Tema.textoTenue
            elide: Text.ElideRight
        }
        Boton {
            id: cambiar
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: 34
            texto: "Cambiar"
            colorFondo: "transparent"; colorTexto: Tema.textoSuave
            border.color: Tema.bordeFuerte
            onPulsado: t.accion("pendiente")
        }
    }
}
