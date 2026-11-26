import QtQuick

// Un turno de la conversación: burbuja con lo que pidió la persona, pasos,
// respuesta (crece con el streaming) y, si falla, el error con "Reintentar".
Column {
    id: turno
    // Los nombres coinciden con los roles del modelo de Puente.qml.
    required property string pregunta
    required property string respuesta
    required property string estado
    required property string error
    required property string tipoError
    required property string herramientas      // JSON [{nombre, llamada, estado}]
    required property bool pensando
    signal reintentar()
    spacing: 12

    // Burbuja de la persona, a la derecha.
    Item {
        width: parent.width
        height: burbuja.height
        Rectangle {
            id: burbuja
            anchors.right: parent.right
            width: Math.min(parent.width * 0.86, textoPregunta.implicitWidth + 32)
            height: textoPregunta.implicitHeight + 26
            radius: 18
            color: Tema.tarjetaAlta
            border.color: Tema.borde
            Text {
                id: textoPregunta
                x: 16; y: 13
                width: parent.width - 32
                text: turno.pregunta
                wrapMode: Text.Wrap
                font.family: Tema.fuenteTitulos; font.pixelSize: 16
                color: Tema.texto
            }
        }
    }

    // Hermes manda a veces saltos de línea sueltos entre herramientas (antes
    // de la respuesta de verdad): no deben abrir un hueco bajo los pasos.
    readonly property string textoLimpio: respuesta.replace(/^\s+/, "").replace(/\n{3,}/g, "\n\n").replace(/\s+$/, "")

    Pasos {
        width: parent.width
        estado: turno.estado
        herramientas: JSON.parse(turno.herramientas)
        hayTexto: turno.textoLimpio.length > 0
        pensando: turno.pensando
    }

    Text {
        width: parent.width
        visible: turno.textoLimpio.length > 0
        text: turno.textoLimpio
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: Tema.fuenteTitulos; font.pixelSize: 16
        lineHeight: 1.15
        color: Tema.texto
    }

    // Error a la vista, con reintento.
    Rectangle {
        width: parent.width
        visible: turno.estado === "error"
        height: visible ? colError.implicitHeight + 28 : 0
        radius: Tema.radioCelda
        color: Tema.esperaFondo
        border.color: Tema.espera
        Column {
            id: colError
            x: 14; y: 14
            width: parent.width - 28
            spacing: 10
            Etiqueta {
                text: ({ sin_sesion: "sin sesión", sin_red: "sin red", tiempo: "tiempo agotado",
                         limite: "límite de uso", nucleo: "núcleo caído", puente: "sin puente",
                         permiso: "permiso" })[turno.tipoError] || "error"
                color: Tema.espera
            }
            Text {
                width: parent.width
                text: turno.error
                wrapMode: Text.Wrap
                font.family: Tema.fuenteTitulos; font.pixelSize: 14
                color: Tema.texto
            }
            Boton {
                texto: "Reintentar"
                colorFondo: Tema.espera
                colorTexto: Tema.sobreClaro
                implicitHeight: 38
                onPulsado: turno.reintentar()
            }
        }
    }
}
