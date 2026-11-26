import QtQuick

// Pantalla Tu día: línea de tiempo vertical con lo de la persona y el trabajo
// de los agentes, desde las 00:00 de hoy. Datos: AlmacenDia (docs/DIA.md).
//
//   hora (mono) │ raya vertical │ entrada
//   - pasadas, atenuadas;
//   - de agentes, con un rombo lima y, a la derecha, el agente o el progreso;
//   - la línea AHORA (lima, con su punto) entre lo pasado y lo que viene; se
//     mueve sola, una vez por minuto (AlmacenDia.ahora), sin redibujar más;
//   - la siguiente de la persona, destacada en tarjeta clara con un botón;
//   - lo que un agente tiene previsto, con borde discontinuo;
//   - un separador por día ("JUEVES 27").
// El hueco entre filas crece con el tiempo que las separa (con tope), así la
// línea AHORA avanza dentro de su hueco al pasar los minutos.
Item {
    id: p
    required property AlmacenDia dia
    property AlmacenTarjetas almacen: null
    property string filtro: "todo"         // todo, yo, agentes
    signal volver()
    signal verTarjeta(string fichero)
    signal preparar(string texto)
    signal actividad()

    // Para los gestos de main.qml: tirar hacia arriba desde la cabecera, o
    // desde el final de la lista, devuelve a Inicio.
    readonly property real altoCabecera: cabecera.y + cabecera.height + 8
    readonly property bool alFinal: desliza.atYEnd
    readonly property bool moviendo: desliza.moving

    readonly property real xHora: 0
    readonly property real xRaya: 56
    readonly property real xTexto: 74

    function inicioDelDia(ms) { const d = new Date(ms); d.setHours(0, 0, 0, 0); return d.getTime() }
    function hueco(a, b) { return Math.max(8, Math.min(40, (b - a) / 60000 * 0.3)) }

    readonly property var visibles: dia.entradas.filter(e => filtro === "todo"
                                                         || (filtro === "yo" ? e.origen === "yo" : e.origen === "agente"))

    // Filas ya colocadas: separadores de día, entradas y la línea AHORA.
    readonly property var filas: {
        const ahoraMs = dia.ahora.getTime()
        const hoy = inicioDelDia(ahoraMs)
        const res = []
        let previa = -1, diaPrevio = hoy, ahoraPuesta = false, destacada = false
        const ponAhora = () => {
            res.push({ clase: "ahora", hueco: previa < 0 ? 4 : hueco(previa, ahoraMs) })
            previa = ahoraMs
            ahoraPuesta = true
        }
        for (const e of visibles) {
            if (!ahoraPuesta && e.ms > ahoraMs) ponAhora()
            const d = inicioDelDia(e.ms)
            if (d !== diaPrevio) {
                res.push({ clase: "dia", texto: new Date(e.ms).toLocaleDateString(Tema.es, "dddd d").toUpperCase() })
                diaPrevio = d
                previa = -1
            }
            const futura = e.ms > ahoraMs
            const fila = { clase: "entrada", e: e, hueco: previa < 0 ? 4 : hueco(previa, e.ms),
                           pasada: !futura && e.estado !== "en_curso",
                           destacada: false, prevista: false }
            if (futura && e.origen === "yo" && !destacada) { fila.destacada = true; destacada = true }
            else if (futura && e.origen === "agente" && e.estado === "previsto") fila.prevista = true
            res.push(fila)
            previa = e.ms
        }
        if (!ahoraPuesta) ponAhora()
        if (visibles.length === 0) res.push({ clase: "vacio" })
        return res
    }

    // "MIÉ 25 → JUE 27": de hoy al último día con algo.
    readonly property string rango: {
        const hoy = new Date(dia.ahora)
        const ultima = dia.entradas.length ? new Date(dia.entradas[dia.entradas.length - 1].ms) : hoy
        const a = Tema.diaCorto(hoy), b = Tema.diaCorto(ultima)
        return a === b ? a : a + "  →  " + b
    }

    // Lleva la línea AHORA a un tercio de la altura visible.
    function alAhora() {
        for (let i = 0; i < repetidor.count; i++) {
            const it = repetidor.itemAt(i)
            if (it && it.clase === "ahora") {
                const y = it.y + it.height - desliza.height * 0.32
                desliza.contentY = Math.max(0, Math.min(y, desliza.contentHeight - desliza.height))
                return
            }
        }
    }
    onFiltroChanged: Qt.callLater(alAhora)

    // Fondo opaco que tapa la pantalla de debajo durante la transición
    // (se sale de los márgenes de la zona hasta los bordes de la ventana).
    Rectangle {
        id: fondo
        x: -Tema.margen; y: -Tema.arriba - 12
        width: parent.width + 2 * Tema.margen; height: parent.height + Tema.arriba + 20
        color: Tema.fondo
        // Borde de abajo de la hoja: una línea y una sombra corta, para que
        // se lea como algo que baja por encima de Inicio.
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.bordeFuerte }
        Rectangle {
            anchors.top: parent.bottom; width: parent.width; height: 28
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }

    Column {
        id: cabecera
        width: parent.width
        spacing: 14

        Item {
            width: parent.width; height: 44
            Boton {
                texto: "‹  Ahora"
                implicitHeight: 40
                colorFondo: "transparent"
                border.color: Tema.bordeFuerte
                anchors.verticalCenter: parent.verticalCenter
                onPulsado: p.volver()
            }
            Etiqueta {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: p.rango
                color: Tema.textoSuave
            }
        }

        Item {
            width: parent.width; height: 44
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Tu día"
                font.family: Tema.fuenteTitulos; font.pixelSize: 36; font.weight: Font.Light
                font.letterSpacing: -1
                color: Tema.texto
            }
            // Selector Todo / Yo / Agentes
            Rectangle {
                id: selector
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                readonly property var opciones: [["todo", "Todo"], ["yo", "Yo"], ["agentes", "Agentes"]]
                readonly property real anchoOpcion: 66
                width: anchoOpcion * 3 + 8; height: 36
                radius: height / 2
                color: Tema.tarjeta
                border.color: Tema.borde
                Rectangle {
                    // Indicador que se desliza a la opción elegida.
                    y: 4; height: parent.height - 8; width: selector.anchoOpcion; radius: height / 2
                    x: 4 + selector.anchoOpcion * Math.max(0, ["todo", "yo", "agentes"].indexOf(p.filtro))
                    color: Tema.acento
                    Behavior on x { NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } }
                }
                Row {
                    x: 4
                    Repeater {
                        model: selector.opciones
                        delegate: Item {
                            required property var modelData
                            width: selector.anchoOpcion; height: selector.height
                            Text {
                                anchors.centerIn: parent
                                text: modelData[1]
                                font.family: Tema.fuenteMono; font.pixelSize: 11; font.letterSpacing: 1
                                font.capitalization: Font.AllUppercase
                                font.bold: p.filtro === modelData[0]
                                color: p.filtro === modelData[0] ? Tema.sobreClaro : Tema.textoSuave
                                Behavior on color { ColorAnimation { duration: Tema.rapido } }
                            }
                            MouseArea { anchors.fill: parent; onClicked: { p.filtro = modelData[0]; p.actividad() } }
                        }
                    }
                }
            }
        }
    }

    Flickable {
        id: desliza
        anchors.top: cabecera.bottom; anchors.topMargin: 18
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        contentWidth: width
        contentHeight: linea.height + 28
        // Al final de la lista no rebota: el empujón hacia arriba es el gesto
        // para volver a Inicio (main.qml).
        boundsBehavior: atYEnd ? Flickable.StopAtBounds : Flickable.DragAndOvershootBounds
        flickDeceleration: 2500
        maximumFlickVelocity: 4000
        onMovementStarted: p.actividad()

        Item {
            id: linea
            width: desliza.width
            height: columna.height

            // La raya vertical, detrás de todo.
            Rectangle {
                x: p.xRaya; y: 6; width: 1; height: Math.max(0, parent.height - 12)
                color: Tema.borde
            }

            Column {
                id: columna
                width: parent.width
                opacity: 1
                Repeater {
                    id: repetidor
                    model: p.filas
                    delegate: Item {
                        id: fila
                        required property var modelData
                        readonly property string clase: modelData.clase
                        width: columna.width
                        height: cargador.item ? cargador.item.height + (modelData.hueco || 0) : 0
                        Loader {
                            id: cargador
                            y: fila.modelData.hueco || 0
                            width: parent.width
                            sourceComponent: fila.clase === "ahora" ? cAhora
                                           : fila.clase === "dia" ? cDia
                                           : fila.clase === "vacio" ? cVacio
                                           : fila.modelData.destacada ? cDestacada
                                           : fila.modelData.prevista ? cPrevista : cEntrada
                        }

                        Component {
                            id: cAhora
                            Item {
                                width: fila.width; height: 22
                                Etiqueta {
                                    x: p.xHora; anchors.verticalCenter: parent.verticalCenter
                                    text: "Ahora"; font.bold: true; color: Tema.acento
                                }
                                Rectangle {
                                    x: p.xRaya; width: parent.width - p.xRaya; height: 1.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Tema.acento
                                }
                                Rectangle {
                                    x: p.xRaya - 5; width: 11; height: 11; radius: 5.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Tema.acento
                                    border.color: Tema.fondo; border.width: 2
                                }
                                Rectangle {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    width: horaAhora.implicitWidth + 12; height: 18; radius: 9
                                    color: Tema.fondo
                                    Etiqueta {
                                        id: horaAhora
                                        anchors.centerIn: parent
                                        text: p.dia.ahora.toLocaleTimeString(Tema.es, "HH:mm")
                                        color: Tema.acento; font.letterSpacing: 0.5
                                    }
                                }
                            }
                        }

                        Component {
                            id: cDia
                            Item {
                                width: fila.width; height: 52
                                Rectangle {
                                    x: 0; width: p.xRaya + 6; height: 20; y: 22
                                    color: Tema.fondo   // corta la raya bajo el texto
                                }
                                Etiqueta {
                                    x: p.xHora; y: 26
                                    text: fila.modelData.texto
                                    color: Tema.textoSuave
                                }
                                Rectangle {
                                    x: p.xTexto + 60; y: 32; height: 1
                                    width: parent.width - x
                                    color: Tema.borde
                                }
                            }
                        }

                        Component {
                            id: cVacio
                            Column {
                                x: p.xTexto; width: fila.width - p.xTexto
                                topPadding: 18; spacing: 6
                                Text {
                                    width: parent.width; wrapMode: Text.Wrap
                                    text: p.filtro === "agentes" ? "Ningún agente trabajando en tu día"
                                        : p.filtro === "yo" ? "Nada tuyo anotado" : "Nada anotado todavía"
                                    font.family: Tema.fuenteTitulos; font.pixelSize: 17
                                    color: Tema.textoSuave
                                }
                                Text {
                                    width: parent.width; wrapMode: Text.Wrap
                                    text: "Aquí aparecen las tarjetas con hora y lo que hagan los agentes por ti."
                                    font.family: Tema.fuenteTitulos; font.pixelSize: 13
                                    color: Tema.textoTenue
                                }
                            }
                        }

                        Component {
                            id: cEntrada
                            EntradaDia {
                                width: fila.width
                                e: fila.modelData.e
                                pasada: fila.modelData.pasada
                                xRaya: p.xRaya; xTexto: p.xTexto
                            }
                        }

                        Component {
                            id: cPrevista
                            EntradaDia {
                                width: fila.width
                                e: fila.modelData.e
                                prevista: true
                                xRaya: p.xRaya; xTexto: p.xTexto
                            }
                        }

                        Component {
                            id: cDestacada
                            Item {
                                width: fila.width
                                height: caja.height
                                readonly property var e: fila.modelData.e
                                readonly property bool conTarjeta: !!e.tarjeta && !!p.almacen && p.almacen.indice(e.tarjeta) >= 0
                                Text {
                                    x: p.xHora; y: 16
                                    text: Tema.hora(parent.e.iso)
                                    font.family: Tema.fuenteMono; font.pixelSize: 13; font.bold: true
                                    color: Tema.texto
                                }
                                Rectangle {
                                    x: p.xRaya - 5; y: 19; width: 11; height: 11; radius: 5.5
                                    color: Tema.texto
                                }
                                Rectangle {
                                    id: caja
                                    x: p.xTexto - 6; width: parent.width - x
                                    height: dentro.height + 32
                                    radius: 20
                                    color: Tema.claro
                                    Column {
                                        id: dentro
                                        x: 16; y: 16; width: parent.width - 32
                                        spacing: 6
                                        Etiqueta {
                                            text: "Siguiente · " + Tema.falta(caja.parent.e.ms - p.dia.ahora.getTime())
                                            color: Tema.sobreClaroSuave
                                        }
                                        Text {
                                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                                            text: caja.parent.e.titulo
                                            font.family: Tema.fuenteTitulos; font.pixelSize: 19; font.weight: Font.DemiBold
                                            color: Tema.sobreClaro
                                        }
                                        Text {
                                            visible: text !== ""
                                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                                            text: caja.parent.e.detalle
                                            font.family: Tema.fuenteTitulos; font.pixelSize: 14
                                            color: Tema.sobreClaroSuave
                                        }
                                        Item { width: 1; height: 4 }
                                        Boton {
                                            implicitHeight: 38
                                            texto: caja.parent.conTarjeta ? "Ver tarjeta" : "Prepáramelo"
                                            colorFondo: Tema.sobreClaro; colorTexto: Tema.claro
                                            onPulsado: caja.parent.conTarjeta ? p.verTarjeta(caja.parent.e.tarjeta)
                                                                              : p.preparar("Ayúdame a preparar: " + caja.parent.e.titulo)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Degradados en los bordes de la lista (solo si hay más arriba o abajo).
    Rectangle {
        anchors.top: desliza.top
        width: parent.width; height: 22
        visible: !desliza.atYBeginning
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.fondo }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        anchors.bottom: desliza.bottom
        width: parent.width; height: 30
        visible: !desliza.atYEnd
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Tema.fondo }
        }
    }
}
