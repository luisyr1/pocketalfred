import QtQuick

// Pantalla Inicio: hora, resumen de Tu día y tarjetas por contexto. El pie
// (campo de texto y orbe) es común a todas las pantallas y lo pone main.qml.
// Las tarjetas se deslizan: a la izquierda se descartan (al archivo), a la
// derecha se conservan (Deslizable.qml). Tirar hacia abajo con la lista
// arriba del todo abre Tu día (lo sigue main.qml con el dedo).
Item {
    id: inicio
    required property AlmacenTarjetas almacen
    property AlmacenDia dia: null
    property Sistema sistema: null
    property string estadoNucleo: "sin conectar"
    property bool nucleoActivo: false
    property int archivadas: 0
    // Apps clásicas abiertas detrás del shell (ventanas.json del ayudante).
    property int abiertas: 0
    // Inicio está a la vista de verdad (lo calcula main.qml). Una tarjeta que pasa
    // 1,5 s en pantalla así deja la señal "vista" (una vez; sin contenido).
    property bool enPrimerPlano: false
    signal actividad()
    signal abrirVentanas()
    signal abrirDia()
    signal abrirArchivo()
    signal abrirAjustes()
    signal descartada(string fichero, string tipo)
    signal conservada(string fichero, bool soltar)
    signal arrastrandoTarjeta(bool si)

    // Para los gestos de main.qml.
    readonly property bool alPrincipio: lista.atYBeginning
    readonly property real yLista: lista.y

    // "Ver tarjeta" desde Tu día: lleva la lista a esa tarjeta.
    function muestraTarjeta(fichero) {
        const i = almacen.indice(fichero)
        if (i >= 0) lista.positionViewAtIndex(i, ListView.Center)
    }
    // Para pruebas sin tacto (main.qml --deslizar-tarjeta=i:px): deja la
    // tarjeta i desplazada px, como a mitad de un arrastre.
    function deslizaDePrueba(i, px) {
        const it = lista.itemAtIndex(i)
        if (it) it.desplazamiento = px
    }

    // Para pruebas sin tacto (main.qml --desplazar): "fin" o un número de px.
    function desplaza(cuanto) {
        if (cuanto === "fin") {
            // Con alturas variables y el pie que se compacta, se repite al
            // acabar la animación.
            lista.positionViewAtEnd()
            alFinal.start()
        } else {
            lista.contentY = lista.originY + Number(cuanto)
        }
    }

    // Todo lo de arriba (hora, Tu día y tarjetas) se desplaza junto con el
    // dedo; el pie (sugerencias, campo de texto y orbe) queda fijo debajo y
    // nunca tapa una tarjeta: la lista acaba donde empieza el pie.
    Timer {
        id: alFinal; interval: 400
        onTriggered: lista.contentY = Math.max(lista.originY, lista.originY + lista.contentHeight - lista.height)
    }

    // Línea de estado (red, Bluetooth, zona, batería): fija arriba, no se
    // desplaza con las tarjetas. Sin ayudante no ocupa sitio.
    LineaSistema {
        id: lineaSistema
        anchors.top: parent.top
        width: parent.width
        height: implicitHeight
        sistema: inicio.sistema
        onTocada: inicio.abrirAjustes()
    }

    ListView {
        id: lista
        anchors.top: lineaSistema.bottom
        anchors.topMargin: lineaSistema.visible ? 14 : 0
        anchors.bottom: parent.bottom
        // De borde a borde de la ventana (el contenido lleva su margen dentro):
        // así una tarjeta deslizada sale hasta el borde y no se corta antes.
        x: -Tema.margen
        width: parent.width + 2 * Tema.margen
        clip: true
        spacing: 0      // el hueco entre tarjetas lo lleva cada Deslizable (se pliega con ella)
        model: inicio.almacen.modelo
        // Al final: la entrada discreta al archivo y un margen para que la
        // última tarjeta no quede pegada al borde ni bajo el degradado.
        footer: Item {
            width: lista.width
            height: inicio.archivadas > 0 ? 64 : 20
            Rectangle {
                visible: inicio.archivadas > 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                height: 36; radius: 18
                width: textoArchivo.implicitWidth + 32
                color: zonaArchivo.pressed ? Tema.tarjetaAlta : "transparent"
                border.color: Tema.borde
                Etiqueta {
                    id: textoArchivo
                    anchors.centerIn: parent
                    text: inicio.archivadas + (inicio.archivadas === 1 ? " descartada" : " descartadas") + "  ›"
                    color: Tema.textoSuave
                }
                MouseArea { id: zonaArchivo; anchors.fill: parent; onClicked: inicio.abrirArchivo() }
            }
        }
        // Arriba del todo no rebota: tirar hacia abajo es el gesto que abre
        // Tu día (main.qml lo sigue con el dedo). Abajo rebota como siempre.
        boundsBehavior: atYBeginning ? Flickable.StopAtBounds : Flickable.DragAndOvershootBounds
        flickDeceleration: 2500
        maximumFlickVelocity: 4000
        pressDelay: 0
        onMovementStarted: inicio.actividad()

        header: Item {
            width: lista.width
            height: cabecera.height
            Column {
                id: cabecera
                x: Tema.margen
                width: lista.width - 2 * Tema.margen
                spacing: 0
                Reloj {
                    width: parent.width
                    estadoNucleo: inicio.estadoNucleo
                    nucleoActivo: inicio.nucleoActivo
                }
                Item { width: 1; height: 22 }
                TuDia {
                    width: parent.width
                    eventos: inicio.dia ? inicio.dia.deHoy : []
                    ahora: inicio.dia ? inicio.dia.ahora : new Date()
                    onAbrir: inicio.abrirDia()
                }
                // Indicio discreto de apps abiertas: solo si las hay.
                Item {
                    width: parent.width
                    height: inicio.abiertas > 0 ? 50 : 0
                    visible: inicio.abiertas > 0
                    Rectangle {
                        y: 14
                        height: 36; radius: 18
                        width: textoAbiertas.implicitWidth + 44
                        color: zonaAbiertas.pressed ? Tema.tarjetaAlta : "transparent"
                        border.color: Tema.borde
                        Rectangle {
                            x: 16; anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3; color: Tema.acento
                        }
                        Etiqueta {
                            id: textoAbiertas
                            x: 30; anchors.verticalCenter: parent.verticalCenter
                            text: inicio.abiertas + (inicio.abiertas === 1 ? " app abierta" : " apps abiertas") + "  ›"
                            color: Tema.textoSuave
                        }
                        MouseArea { id: zonaAbiertas; anchors.fill: parent; onClicked: inicio.abrirVentanas() }
                    }
                }
                Item { width: 1; height: 22 }
                Item {
                    width: parent.width; height: 16
                    Etiqueta { text: "Aparece por contexto" }
                    Etiqueta {
                        anchors.right: parent.right
                        mayusculas: false
                        color: Tema.textoTenue
                        text: inicio.almacen.total === 0 ? "nada por ahora"
                            : inicio.almacen.total + (inicio.almacen.total === 1 ? " tarjeta" : " tarjetas") + " · se irán solas"
                    }
                }
                Item { width: 1; height: 12 }
            }
        }

        delegate: Deslizable {
            id: tarjetaDelegado
            required property string json
            required property string fichero
            width: lista.width
            margen: Tema.margen
            datos: JSON.parse(json)
            ahora: inicio.almacen.ahora
            local: inicio.almacen.locales[fichero] || ({})
            onAccion: (nombre) => inicio.almacen.accion(fichero, nombre)
            onArrastrando: (si) => { inicio.arrastrandoTarjeta(si); if (si) inicio.actividad() }
            onDescartar: inicio.descartada(fichero, datos.tipo || "")
            onConservar: inicio.conservada(fichero, !!datos.fijada)

            // Señal "vista": al menos media tarjeta dentro de la lista durante 1,5 s.
            Timer {
                interval: 1500
                running: inicio.enPrimerPlano
                         && tarjetaDelegado.y + tarjetaDelegado.height / 2 > lista.contentY
                         && tarjetaDelegado.y + tarjetaDelegado.height / 2 < lista.contentY + lista.height
                onTriggered: inicio.almacen.vista(tarjetaDelegado.fichero)
            }

            // Entrada y salida animadas por la propia tarjeta: su altura se
            // despliega (o se pliega) y las de debajo se mueven con ella. Sin
            // transiciones "add", "remove" ni "displaced" de ListView: con
            // alturas que cambian durante la animación descolocan la lista
            // (tarjetas solapadas).
            ListView.onAdd: llegada.start()
            ListView.onRemove: marcha.start()
            SequentialAnimation {
                id: llegada
                PropertyAction { target: tarjetaDelegado; property: "opacity"; value: 0 }
                PropertyAction { target: tarjetaDelegado; property: "plegado"; value: 0 }
                PropertyAction { target: tarjetaDelegado; property: "scale"; value: 0.96 }
                NumberAnimation { target: tarjetaDelegado; property: "plegado"; to: 1; duration: Tema.medio; easing.type: Easing.OutCubic }
                ParallelAnimation {
                    NumberAnimation { target: tarjetaDelegado; property: "opacity"; to: 1; duration: 380; easing.type: Easing.OutCubic }
                    NumberAnimation { target: tarjetaDelegado; property: "scale"; to: 1; duration: 380; easing.type: Easing.OutBack }
                }
            }
            SequentialAnimation {
                id: marcha
                PropertyAction { target: tarjetaDelegado; property: "ListView.delayRemove"; value: true }
                NumberAnimation { target: tarjetaDelegado; property: "opacity"; to: 0; duration: Tema.rapido }
                NumberAnimation { target: tarjetaDelegado; property: "plegado"; to: 0; duration: Tema.medio; easing.type: Easing.OutCubic }
                PropertyAction { target: tarjetaDelegado; property: "ListView.delayRemove"; value: false }
            }
        }
    }

    // Degradados en los bordes de la lista: avisan de que hay más contenido
    // arriba o abajo. Solo se ven cuando de verdad lo hay.
    Rectangle {
        anchors.bottom: lista.bottom
        width: parent.width; height: 36
        visible: !lista.atYEnd
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Tema.fondo }
        }
    }
    Rectangle {
        anchors.top: lista.top
        width: parent.width; height: 24
        visible: !lista.atYBeginning
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.fondo }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    // Indicador de posición, fino, solo mientras se mueve.
    Rectangle {
        anchors.right: lista.right; anchors.rightMargin: Tema.margen - 10
        y: lista.y + lista.visibleArea.yPosition * lista.height
        width: 3; radius: 1.5
        height: Math.max(24, lista.visibleArea.heightRatio * lista.height)
        color: Tema.bordeFuerte
        visible: lista.visibleArea.heightRatio < 1
        opacity: lista.moving ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
    }

    // Con la lista desplazada, el pie se compacta (sin sugerencias ni lema, y
    // el orbe más pequeño) para dejar más sitio a las tarjetas. Vuelve al
    // subir del todo. Histéresis y comprobación de altura para que no oscile
    // cuando el contenido apenas sobra.
    property bool compacto: false
    readonly property real ahorro: 220
    Connections {
        target: lista
        function onContentYChanged() {
            const y = lista.contentY - lista.originY
            if (!inicio.compacto && y > 60 && lista.contentHeight > lista.height + inicio.ahorro + 60)
                inicio.compacto = true
            else if (inicio.compacto && y < 8)
                inicio.compacto = false
        }
    }
}
