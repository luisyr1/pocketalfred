import QtQuick

// Ventanas abiertas: carrusel horizontal, una tarjeta tipográfica por ventana
// (app, título). Tocar una la trae al frente; deslizarla hacia arriba la
// cierra. Se abre desde Inicio ("2 apps abiertas ›"), desde el cajón o con
// el deslizamiento largo de la franja del borde inferior (el ayudante lo
// pide en ventanas.json). Sin miniaturas: phoc solo copia la pantalla entera
// (wlr-screencopy); la de cada ventana (phosh_private.get_thumbnail) queda
// pendiente (docs/APPS.md).
Item {
    id: v
    required property Apps apps
    signal volver()
    signal actividad()
    signal todas()

    // Ventanas que se han pedido cerrar (hasta que desaparezcan de la lista).
    property var cerrando: ({})

    Rectangle {
        x: -Tema.margen; y: -Tema.arriba - 12
        width: parent.width + 2 * Tema.margen; height: parent.height + Tema.arriba + 20
        color: Tema.fondo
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
            onPulsado: v.volver()
        }
        Etiqueta {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: "Toca para ir · arriba para cerrar"
            mayusculas: false; color: Tema.textoTenue
        }
    }
    Text {
        id: titulo
        anchors.top: barra.bottom; anchors.topMargin: 14
        text: "Abiertas"
        font.family: Tema.fuenteTitulos; font.pixelSize: 36; font.weight: Font.Light; font.letterSpacing: -1
        color: Tema.texto
    }
    Etiqueta {
        anchors.baseline: titulo.baseline
        anchors.right: parent.right
        text: v.apps.abiertas === 1 ? "1 app" : v.apps.abiertas + " apps"
    }

    ListView {
        id: carrusel
        anchors.top: titulo.bottom; anchors.topMargin: 24
        anchors.bottom: pieVista.top; anchors.bottomMargin: 18
        // De borde a borde: las tarjetas vecinas asoman por los lados.
        x: -Tema.margen; width: parent.width + 2 * Tema.margen
        orientation: ListView.Horizontal
        spacing: 14
        model: v.apps.ventanas
        clip: false
        readonly property real anchoTarjeta: Math.min(300, width - 2 * Tema.margen - 60)
        preferredHighlightBegin: (width - anchoTarjeta) / 2
        preferredHighlightEnd: (width + anchoTarjeta) / 2
        highlightRangeMode: ListView.StrictlyEnforceRange
        snapMode: ListView.SnapToItem
        highlightMoveDuration: Tema.medio
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3000
        onMovementStarted: v.actividad()

        delegate: Item {
            id: hueco
            required property var modelData
            required property int index
            readonly property bool pedida: !!v.cerrando[modelData.id]
            width: carrusel.anchoTarjeta
            height: carrusel.height
            // El dedo arrastra la tarjeta hacia arriba; al soltar, si pasó el
            // umbral (o fue rápido), se cierra; si no, vuelve a su sitio.
            property real dy: 0
            Behavior on dy { enabled: !arrastre.active; NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } }

            Rectangle {
                id: tarjeta
                width: parent.width
                height: Math.min(parent.height, 440)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: hueco.dy
                radius: Tema.radioTarjeta
                color: zonaTarjeta.pressed ? Tema.tarjetaAlta : Tema.tarjeta
                border.color: hueco.modelData.activa ? Qt.rgba(Tema.acento.r, Tema.acento.g, Tema.acento.b, 0.45) : Tema.borde
                opacity: Math.max(0, 1 + hueco.dy / 360) * (hueco.pedida ? 0.4 : 1)
                scale: hueco.ListView.isCurrentItem ? 1 : 0.94
                Behavior on scale { NumberAnimation { duration: Tema.rapido } }

                IconoApp {
                    id: icono
                    x: 22; y: 22
                    lado: 44
                    icono: hueco.modelData.icono || ""
                    nombre: hueco.modelData.nombre || hueco.modelData.app || ""
                }
                Etiqueta {
                    anchors.left: icono.right; anchors.leftMargin: 14
                    anchors.right: parent.right; anchors.rightMargin: 22
                    anchors.verticalCenter: icono.verticalCenter
                    elide: Text.ElideRight
                    text: hueco.modelData.nombre || hueco.modelData.app || "App"
                    color: Tema.textoSuave
                }
                Text {
                    x: 22; y: icono.y + icono.height + 28
                    width: parent.width - 44
                    text: hueco.modelData.titulo || hueco.modelData.nombre || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    font.family: Tema.fuenteTitulos; font.pixelSize: 26; font.weight: Font.Light
                    lineHeight: 1.1
                    color: Tema.texto
                }
                Row {
                    x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 22
                    spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: hueco.modelData.activa ? Tema.acento : Tema.textoTenue
                    }
                    Etiqueta {
                        text: hueco.pedida ? "cerrando…" : hueco.modelData.activa ? "delante" : "en segundo plano"
                        color: hueco.modelData.activa ? Tema.acento : Tema.textoTenue
                    }
                }
                MouseArea {
                    id: zonaTarjeta
                    anchors.fill: parent
                    property point inicio
                    onPressed: (m) => inicio = Qt.point(m.x, m.y)
                    onClicked: (m) => {
                        if (Math.abs(m.x - inicio.x) > 12 || Math.abs(m.y - inicio.y) > 12) return
                        if (!hueco.ListView.isCurrentItem) { carrusel.currentIndex = hueco.index; return }
                        v.apps.activa(hueco.modelData.id)
                        v.actividad()
                    }
                }
                DragHandler {
                    id: arrastre
                    target: null
                    xAxis.enabled: false
                    enabled: !hueco.pedida
                    onActiveChanged: {
                        if (active) { v.actividad(); return }
                        if (hueco.dy < -140 || (centroid.velocity.y < -900 && hueco.dy < -40)) {
                            const c = Object.assign({}, v.cerrando); c[hueco.modelData.id] = true; v.cerrando = c
                            v.apps.cierra(hueco.modelData.id)
                            hueco.dy = -carrusel.height
                        } else {
                            hueco.dy = 0
                        }
                    }
                    // En unidades del lienzo (main.qml lo escala): se mapea desde la escena.
                    onCentroidChanged: if (active) {
                        const y0 = hueco.mapFromItem(null, centroid.scenePressPosition).y
                        hueco.dy = Math.min(0, hueco.mapFromItem(null, centroid.scenePosition).y - y0)
                    }
                }
            }
        }
    }

    Text {
        visible: v.apps.abiertas === 0
        anchors.centerIn: carrusel
        text: "No hay apps abiertas"
        font.family: Tema.fuenteTitulos; font.pixelSize: 17
        color: Tema.textoSuave
    }

    Item {
        id: pieVista
        anchors.bottom: parent.bottom
        width: parent.width; height: 44
        Row {
            anchors.centerIn: parent
            spacing: 6
            visible: v.apps.abiertas > 1
            Repeater {
                model: v.apps.abiertas
                delegate: Rectangle {
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    width: index === carrusel.currentIndex ? 18 : 5; height: 5; radius: 2.5
                    color: index === carrusel.currentIndex ? Tema.acento : Tema.textoTenue
                    Behavior on width { NumberAnimation { duration: Tema.rapido } }
                }
            }
        }
        Boton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: 38
            texto: "Todas las apps"
            colorFondo: "transparent"; colorTexto: Tema.textoSuave
            border.color: Tema.bordeFuerte
            onPulsado: v.todas()
        }
    }
}
