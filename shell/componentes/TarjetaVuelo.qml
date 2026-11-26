import QtQuick

// tipo "vuelo"
// campos: { vuelo, estado, origen, destino, ciudadOrigen, ciudadDestino,
//           salida: ISO 8601, llegada: ISO 8601, embarque: ISO 8601,
//           terminal, puerta, asiento }
// Las horas se enseñan en la zona de cada aeropuerto (la del texto ISO).
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}

    // Estado: ámbar si hay problema, lima si toca moverse, gris si va normal.
    readonly property string estado: c.estado || ""
    readonly property bool problema: /retras|cancel|desv|demor/i.test(estado)
    readonly property bool moverse: /embarc|puerta|última|ultima/i.test(estado)

    // Avance del avión entre salida y llegada (0 antes de salir, 1 al llegar).
    readonly property real avance: {
        const s = new Date(c.salida).getTime(), l = new Date(c.llegada).getTime()
        if (isNaN(s) || isNaN(l) || l <= s) return 0
        return Math.max(0, Math.min(1, (ahora.getTime() - s) / (l - s)))
    }

    // Celdas de abajo: solo las que tienen dato; la última, en lima, es la hora
    // que importa (embarque si se sabe, si no la salida).
    readonly property var celdas: {
        const l = []
        if (c.terminal) l.push({ valor: c.terminal, texto: "terminal" })
        l.push({ valor: c.puerta || "—", texto: "puerta" })
        if (c.asiento) l.push({ valor: c.asiento, texto: "asiento" })
        if (c.embarque) l.push({ valor: Tema.horaDe(c.embarque), texto: "embarque", acento: true })
        else l.push({ valor: Tema.horaDe(c.salida), texto: "salida", acento: true })
        return l
    }

    etiqueta: "vuelo" + (c.vuelo ? " · " + c.vuelo : "") + (c.salida ? " · " + Tema.dia(c.salida, ahora) : "")

    Item {
        width: parent.width
        height: Math.max(titulo.height, pildora.visible ? pildora.height : 0)
        Text {
            id: titulo
            width: parent.width - (pildora.visible ? pildora.width + 10 : 0)
            text: t.datos.titulo || ""
            wrapMode: Text.Wrap
            font.family: Tema.fuenteTitulos; font.pixelSize: 19; font.weight: Font.DemiBold
            color: Tema.texto
        }
        Rectangle {
            id: pildora
            visible: t.estado !== ""
            anchors.right: parent.right
            height: 24; radius: 12
            width: Math.min(textoEstado.implicitWidth + 20, parent.width * 0.5)
            color: t.problema ? Tema.esperaFondo : "transparent"
            border.color: t.problema ? Tema.espera : t.moverse ? Tema.acento : Tema.bordeFuerte
            Etiqueta {
                id: textoEstado
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 20)
                elide: Text.ElideRight
                text: t.estado
                mayusculas: false; font.letterSpacing: 0
                color: t.problema ? Tema.espera : t.moverse ? Tema.acento : Tema.textoSuave
            }
        }
    }

    Item {
        width: parent.width
        height: 64
        Column {
            Text { text: t.c.origen || ""; font.family: Tema.fuenteTitulos; font.pixelSize: 30; font.weight: Font.Bold; color: Tema.texto }
            Etiqueta { text: Tema.horaDe(t.c.salida) + "  " + (t.c.ciudadOrigen || ""); mayusculas: false; font.letterSpacing: 0 }
        }
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 18; width: parent.width * 0.32; height: 2
            Rectangle { anchors.fill: parent; color: Tema.linea }
            Rectangle { width: parent.width * t.avance; height: 2; color: Tema.acento }
            Rectangle { x: (parent.width - 8) * t.avance; width: 8; height: 8; radius: 4; y: -3; color: Tema.acento }
            Rectangle { x: parent.width - 8; width: 8; height: 8; radius: 4; y: -3; color: Tema.linea; visible: t.avance < 1 }
        }
        Column {
            anchors.right: parent.right
            Text { anchors.right: parent.right; text: t.c.destino || ""; font.family: Tema.fuenteTitulos; font.pixelSize: 30; font.weight: Font.Bold; color: Tema.texto }
            Etiqueta { anchors.right: parent.right; text: (t.c.ciudadDestino || "") + (t.c.llegada ? "  " + Tema.horaDe(t.c.llegada) : ""); mayusculas: false; font.letterSpacing: 0 }
        }
    }

    Row {
        width: parent.width
        spacing: 8
        Repeater {
            model: t.celdas
            delegate: Dato {
                required property var modelData
                width: (t.width - 36 - 8 * (t.celdas.length - 1)) / t.celdas.length
                color: t.colCelda
                valor: modelData.valor; texto: modelData.texto
                colorTexto: modelData.acento ? Tema.acento : Tema.texto
            }
        }
    }
}
