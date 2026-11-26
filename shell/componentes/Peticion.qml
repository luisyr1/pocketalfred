import QtQuick

// Pantalla Petición: la respuesta se compone por pasos y las tarjetas creadas
// durante la conversación aparecen debajo. Arriba, volver a Inicio y el estado.
// El campo de texto ("Sigue hablando…") es el pie común de main.qml.
Item {
    id: peticion
    required property Puente puente
    required property AlmacenTarjetas almacen
    signal volver()
    signal actividad()

    // Ficheros de tarjeta que ya existían al empezar la conversación: las
    // demás se consideran creadas en ella.
    property var previas: ({})
    function empieza() {
        const p = {}
        for (let i = 0; i < almacen.modelo.count; i++) p[almacen.modelo.get(i).fichero] = true
        previas = p
    }
    // Al enviar desde el pie: se vuelve a pegar abajo para seguir la respuesta.
    function enviado() { desliza.pegadoAbajo = true }

    readonly property int nuevas: {
        let n = 0
        for (let i = 0; i < almacen.modelo.count; i++)
            if (!previas[almacen.modelo.get(i).fichero]) n++
        return n
    }

    // Fondo opaco que tapa la pantalla de debajo durante la transición
    // (se sale de los márgenes de la zona hasta los bordes de la ventana).
    Rectangle {
        x: -Tema.margen; y: -Tema.arriba - 12
        width: parent.width + 2 * Tema.margen; height: parent.height + Tema.arriba + 20
        color: Tema.fondo
        // Borde izquierdo de la hoja que entra desde la derecha.
        Rectangle { width: 1; height: parent.height; color: Tema.bordeFuerte }
        Rectangle {
            anchors.right: parent.left; width: 28; height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.55) }
            }
        }
    }

    Item {
        id: barra
        width: parent.width; height: 44
        Boton {
            texto: "‹  Inicio"
            implicitHeight: 40
            colorFondo: "transparent"
            border.color: Tema.bordeFuerte
            anchors.verticalCenter: parent.verticalCenter
            onPulsado: peticion.volver()
        }
        Etiqueta {
            id: estado
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            readonly property var ultimo: peticion.puente.turnos.count > 0
                ? peticion.puente.turnos.get(peticion.puente.turnos.count - 1) : null
            text: peticion.puente.componiendo ? "componiendo…"
                : peticion.puente.estado === "error" || (ultimo && ultimo.estado === "error") ? "error"
                : peticion.puente.estado === "sin puente" ? "sin puente"
                : peticion.puente.agente === "simulado" ? "listo · simulado" : "listo"
            color: peticion.puente.componiendo ? Tema.acento
                 : text === "error" || text === "sin puente" ? Tema.espera : Tema.textoSuave
            font.bold: true
            // Parpadeo solo mientras compone (no anima en reposo).
            SequentialAnimation on opacity {
                running: peticion.puente.componiendo && peticion.visible
                loops: Animation.Infinite
                onRunningChanged: if (!running) estado.opacity = 1
                NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
            }
        }
    }

    Flickable {
        id: desliza
        anchors.top: barra.bottom; anchors.topMargin: 16
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        contentWidth: width
        contentHeight: contenido.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: peticion.actividad()

        // Mientras llega texto, se mantiene abajo salvo que la persona haya subido.
        property bool pegadoAbajo: true
        onMovementEnded: pegadoAbajo = contentY >= contentHeight - height - 24
        onContentHeightChanged: if (pegadoAbajo && contentHeight > height) contentY = contentHeight - height

        Column {
            id: contenido
            width: desliza.width
            spacing: 22

            Repeater {
                model: peticion.puente.turnos
                delegate: Turno {
                    required property string clave
                    width: contenido.width
                    onReintentar: peticion.puente.reintentar(clave)
                }
            }

            Etiqueta {
                visible: peticion.nuevas > 0
                text: peticion.nuevas === 1 ? "1 tarjeta creada · también en inicio"
                                            : peticion.nuevas + " tarjetas creadas · también en inicio"
            }

            // Solo las tarjetas creadas en la conversación. Con un Loader por
            // tarjeta (inactivo para las previas) y sin "spacing": un Column
            // no se entera de que un hijo se oculta mientras la pantalla
            // entera está oculta, y dejaba el hueco de las tarjetas previas.
            Column {
                width: parent.width
                Repeater {
                    model: peticion.almacen.modelo
                    delegate: Loader {
                        id: hueco
                        required property string json
                        required property string fichero
                        width: contenido.width
                        active: !peticion.previas[fichero]
                        height: item ? item.implicitHeight + Tema.hueco : 0
                        sourceComponent: Tarjeta {
                            width: contenido.width
                            datos: JSON.parse(hueco.json)
                            ahora: peticion.almacen.ahora
                            local: peticion.almacen.locales[hueco.fichero] || ({})
                            onAccion: (nombre) => peticion.almacen.accion(hueco.fichero, nombre)
                            NumberAnimation on opacity { from: 0; to: 1; duration: 450; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
        }
    }
}
