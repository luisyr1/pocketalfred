import QtQuick

// Bloque "Tu día" de Inicio: el día de hoy en una línea, con la marca de
// "ahora" según la hora real. Lo alimenta AlmacenDia (entradas de hoy). Sin
// entradas no se inventa nada: la línea, "ahora" y un texto que lo dice.
// Tocarlo abre la pantalla Tu día (también se abre tirando hacia abajo).
Rectangle {
    id: bloque
    property var eventos: []        // AlmacenDia.deHoy
    property date ahora: new Date()
    signal abrir()

    // La línea va de 06:00 a 22:00, o más si hay algo antes o después.
    readonly property int horaInicio: {
        let h = 6
        for (const e of eventos) h = Math.min(h, new Date(e.ms).getHours())
        return h
    }
    readonly property int horaFin: {
        let h = 22
        for (const e of eventos) h = Math.max(h, Math.min(24, new Date(e.ms).getHours() + 1))
        return h
    }

    implicitHeight: 116
    radius: Tema.radioTarjeta
    color: zona.pressed ? Tema.tarjetaAlta : Tema.tarjeta
    border.color: Tema.borde
    Behavior on color { ColorAnimation { duration: Tema.rapido } }

    function fraccionDe(fecha) {
        const m = fecha.getHours() * 60 + fecha.getMinutes()
        return Math.max(0, Math.min(1, (m - horaInicio * 60) / ((horaFin - horaInicio) * 60)))
    }
    readonly property real fraccionAhora: fraccionDe(ahora)

    // Etiquetas: como mucho tres, empezando por lo siguiente a "ahora", y
    // solo si no se pisan con otra (se calcula con su sitio real, ya
    // arrimado a los bordes).
    readonly property real anchoEtiqueta: 116
    function izquierdaEtiqueta(x, ancho) { return Math.max(0, Math.min(x - anchoEtiqueta / 2, ancho - anchoEtiqueta)) }
    readonly property var conEtiqueta: {
        const ancho = width - 44
        const orden = eventos.map((e, i) => ({ i: i, x: fraccionDe(new Date(e.ms)) * ancho, futuro: e.ms >= ahora.getTime() }))
        orden.sort((a, b) => (b.futuro - a.futuro) || (a.futuro ? a.x - b.x : b.x - a.x))
        const ocupados = []
        const res = {}
        for (const o of orden) {
            if (ocupados.length >= 3) break
            const l = izquierdaEtiqueta(o.x, ancho)
            if (ocupados.some(m => l < m + anchoEtiqueta + 8 && m < l + anchoEtiqueta + 8)) continue
            ocupados.push(l)
            res[o.i] = true
        }
        return res
    }

    MouseArea { id: zona; anchors.fill: parent; onClicked: bloque.abrir() }

    Etiqueta { x: 18; y: 16; text: "Tu día" }
    Etiqueta {
        anchors.right: parent.right; anchors.rightMargin: 18; y: 16
        text: "desliza ↓ o toca"
        mayusculas: false; color: Tema.textoTenue
    }

    Item {
        id: pista
        x: 22; width: parent.width - 44
        y: 60; height: 2

        Rectangle { anchors.fill: parent; color: Tema.linea; radius: 1; opacity: 0.6 }
        Rectangle { width: parent.width * bloque.fraccionAhora; height: parent.height; color: Tema.textoSuave; radius: 1 }

        Repeater {
            model: bloque.eventos
            delegate: Item {
                id: marca
                required property var modelData
                required property int index
                readonly property bool pasado: modelData.ms < bloque.ahora.getTime() && modelData.estado !== "en_curso"
                readonly property bool deAgente: modelData.origen === "agente"
                x: pista.width * bloque.fraccionDe(new Date(modelData.ms))
                // Persona: punto (hueco si está por venir). Agente: rombo lima.
                Rectangle {
                    visible: !marca.deAgente
                    width: 11; height: 11; radius: 5.5
                    x: -5.5; y: -4.5
                    color: marca.pasado ? Tema.textoTenue : Tema.tarjeta
                    border.width: marca.pasado ? 0 : 2
                    border.color: Tema.texto
                }
                Rectangle {
                    visible: marca.deAgente
                    width: 8; height: 8; rotation: 45
                    x: -4; y: -3
                    color: marca.pasado ? Qt.darker(Tema.acento, 2.2) : Tema.acento
                }
                Etiqueta {
                    visible: !!bloque.conEtiqueta[marca.index]
                    y: 14
                    x: bloque.izquierdaEtiqueta(marca.x, pista.width) - marca.x
                    text: Tema.hora(marca.modelData.iso) + " " + marca.modelData.titulo.toLowerCase()
                    width: bloque.anchoEtiqueta; elide: Text.ElideRight
                    horizontalAlignment: marca.x < bloque.anchoEtiqueta / 2 ? Text.AlignLeft
                                       : marca.x > pista.width - bloque.anchoEtiqueta / 2 ? Text.AlignRight : Text.AlignHCenter
                    mayusculas: false; font.letterSpacing: 0
                    color: marca.pasado ? Tema.textoSuave : Tema.texto
                }
            }
        }

        // Marca de "ahora": se mueve sola, un paso por minuto.
        Item {
            x: pista.width * bloque.fraccionAhora
            Rectangle { x: -1; y: -14; width: 2; height: 26; color: Tema.acento }
            Etiqueta {
                x: Math.max(-parent.x - 4, Math.min(-width / 2, pista.width - parent.x - width + 4)); y: -30
                text: "ahora"; mayusculas: false; font.bold: true; font.letterSpacing: 0
                color: Tema.acento
            }
        }
    }

    Etiqueta {
        visible: bloque.eventos.length === 0
        x: 18; y: 82
        width: parent.width - 36; elide: Text.ElideRight
        text: "Nada anotado para hoy"
        mayusculas: false; font.letterSpacing: 0
        color: Tema.textoTenue
    }
}
