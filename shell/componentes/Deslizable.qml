import QtQuick

// Tarjeta de Inicio que se desliza con el dedo:
//   - hacia la izquierda, descartar (va al archivo, recuperable);
//   - hacia la derecha, conservar (fijar); en una fijada, soltar.
// La tarjeta sigue al dedo; debajo aparece lo que va a pasar (color e icono),
// que se enciende al pasar el umbral (un tercio del ancho, o un gesto rápido).
// Al soltar pasado el umbral: descartar sale volando y se pliega; conservar
// vuelve a su sitio. Sin pasar el umbral, vuelve con un rebote corto.
// Los avisos solo se cierran (la notificación, sin invocar ninguna de sus
// acciones) y no se conservan.
//
// Quien mueve los ficheros es el puente (AlmacenTarjetas.pide): si al cabo de
// unos segundos la tarjeta sigue en su carpeta, vuelve a aparecer.
Item {
    id: d
    property var datos: ({})
    property date ahora: new Date()
    property var local: ({})
    property real hueco: Tema.hueco          // margen inferior (en lugar del spacing de la lista)
    property real margen: 0                  // margen lateral: la tarjeta va dentro, el arrastre llega al borde
    readonly property real anchoTarjeta: width - 2 * margen
    signal accion(string nombre)
    signal descartar()
    signal conservar()
    signal arrastrando(bool si)

    readonly property bool esAviso: datos.tipo === "aviso"
    readonly property bool fijada: !!datos.fijada
    readonly property real umbral: anchoTarjeta * 0.33
    property real desplazamiento: 0
    property real plegado: 1                  // 1 normal, 0 plegada tras descartar
    property bool fuera: false
    readonly property real avance: Math.min(1, Math.abs(desplazamiento) / umbral)
    readonly property bool pasado: Math.abs(desplazamiento) >= umbral

    height: (tarjeta.implicitHeight + hueco) * plegado
    implicitHeight: height
    clip: plegado < 1

    // Debajo: lo que va a pasar. Izquierda visible al tirar a la derecha.
    Rectangle {
        id: fondo
        x: d.margen
        width: d.anchoTarjeta; height: tarjeta.implicitHeight
        radius: Tema.radioTarjeta
        visible: d.desplazamiento !== 0
        readonly property bool aDerecha: d.desplazamiento > 0
        color: aDerecha ? (d.pasado ? Qt.rgba(Tema.acento.r, Tema.acento.g, Tema.acento.b, 0.16) : Tema.conservaFondo)
                        : (d.pasado ? Qt.rgba(Tema.descarte.r, Tema.descarte.g, Tema.descarte.b, 0.16) : Tema.descarteFondo)
        border.color: aDerecha ? Qt.rgba(Tema.acento.r, Tema.acento.g, Tema.acento.b, 0.25 + 0.5 * d.avance)
                               : Qt.rgba(Tema.descarte.r, Tema.descarte.g, Tema.descarte.b, 0.25 + 0.5 * d.avance)
        Behavior on color { ColorAnimation { duration: Tema.rapido } }

        Row {
            id: pista
            spacing: 10
            anchors.verticalCenter: parent.verticalCenter
            x: fondo.aDerecha ? 22 : parent.width - width - 22
            layoutDirection: fondo.aDerecha ? Qt.LeftToRight : Qt.RightToLeft
            opacity: 0.35 + 0.65 * d.avance
            scale: d.pasado ? 1.08 : 0.92 + 0.08 * d.avance
            Behavior on scale { NumberAnimation { duration: Tema.rapido; easing.type: Easing.OutBack } }
            // Icono
            Item {
                width: 30; height: 30
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.centerIn: parent
                    width: 30; height: 30; radius: 15
                    color: d.pasado ? (fondo.aDerecha ? Tema.acento : Tema.descarte) : "transparent"
                    border.width: 1.5
                    border.color: fondo.aDerecha ? Tema.acento : Tema.descarte
                }
                // Conservar: rombo (lleno al fijar, hueco al soltar). Descartar: aspa.
                Rectangle {
                    visible: fondo.aDerecha
                    anchors.centerIn: parent
                    width: 10; height: 10; rotation: 45
                    color: d.fijada ? "transparent" : (d.pasado ? Tema.sobreClaro : Tema.acento)
                    border.width: d.fijada ? 1.5 : 0
                    border.color: d.pasado ? Tema.sobreClaro : Tema.acento
                }
                Repeater {
                    model: fondo.aDerecha ? 0 : 2
                    delegate: Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: 13; height: 1.8; radius: 1
                        rotation: index ? 45 : -45
                        color: d.pasado ? Tema.sobreClaro : Tema.descarte
                    }
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Etiqueta {
                    anchors.right: fondo.aDerecha ? undefined : parent.right
                    text: fondo.aDerecha ? (d.fijada ? "Soltar" : "Conservar") : (d.esAviso ? "Cerrar" : "Descartar")
                    color: fondo.aDerecha ? Tema.acento : Tema.descarte
                    font.bold: true
                }
                Etiqueta {
                    anchors.right: fondo.aDerecha ? undefined : parent.right
                    text: d.pasado ? "suelta" : (fondo.aDerecha ? (d.fijada ? "ya no se queda" : "no caduca")
                                                               : (d.esAviso ? "solo la cierra" : "al archivo"))
                    mayusculas: false; font.letterSpacing: 0
                    color: Tema.textoSuave
                }
            }
        }
    }

    Tarjeta {
        id: tarjeta
        width: d.anchoTarjeta
        x: d.margen + d.desplazamiento
        rotation: d.desplazamiento / d.width * 3     // un punto de inclinación, nada más
        opacity: d.fuera ? 0 : 1 - 0.35 * Math.max(0, Math.abs(d.desplazamiento) - d.umbral) / d.width
        datos: d.datos
        ahora: d.ahora
        local: d.local
        onAccion: (n) => d.accion(n)
    }

    // Arrastre horizontal: solo eje X, para no pelear con el desplazamiento
    // vertical de la lista (que se queda el gesto si es más vertical).
    // Solo empieza dentro de esta zona, que deja libres las franjas de los
    // bordes de la pantalla (main.qml las usa para cambiar de pantalla).
    Item {
        id: zonaArrastre
        readonly property real libre: Math.max(d.margen, Tema.margen + 8)
        x: libre; width: d.width - 2 * libre
        height: tarjeta.implicitHeight
    DragHandler {
        id: arrastre
        target: null
        enabled: !d.fuera
        xAxis.enabled: true
        yAxis.enabled: false
        dragThreshold: 14
        onActiveChanged: {
            d.arrastrando(active)
            if (active) { vuelta.stop(); salida.stop(); return }
            const v = centroid.velocity.x     // px de escena por segundo (≈ px de diseño)
            const rapido = Math.abs(v) > 1400
            const derecha = d.desplazamiento > 0
            if (derecha && d.esAviso) { vuelve(); return }
            if (d.pasado || (rapido && (v > 0) === derecha && Math.abs(d.desplazamiento) > 40)) {
                if (derecha) { d.conservar(); vuelve() }
                else sale()
            } else {
                vuelve()
            }
        }
        onTranslationChanged: {
            if (!active) return
            let x = activeTranslation.x
            // Hacia la derecha en un aviso: resistencia (no hay nada que hacer).
            if (x > 0 && d.esAviso) x = x * 0.2
            d.desplazamiento = x
        }
    }
    }

    function vuelve() { salida.stop(); vuelta.start() }
    function sale() {
        vuelta.stop()
        salida.start()
    }
    // Si el fichero no se mueve (sin puente), la tarjeta vuelve a su sitio.
    function restaura() {
        fuera = false
        plegado = 1
        desplazamiento = 0
    }

    NumberAnimation {
        id: vuelta
        target: d; property: "desplazamiento"; to: 0
        duration: Tema.medio; easing.type: Easing.OutBack; easing.overshoot: 1.2
    }
    SequentialAnimation {
        id: salida
        NumberAnimation {
            target: d; property: "desplazamiento"
            to: -d.width * 1.15; duration: Tema.rapido; easing.type: Easing.InCubic
        }
        ScriptAction { script: { d.fuera = true; d.descartar() } }
        NumberAnimation { target: d; property: "plegado"; to: 0; duration: Tema.medio; easing.type: Easing.OutCubic }
        // Si en 4 s el fichero sigue (sin puente o falló), vuelve.
        PauseAnimation { duration: 4000 }
        ScriptAction { script: { console.warn("la tarjeta sigue en su carpeta: vuelve"); d.restaura() } }
    }
}
