import QtQuick

// tipo "aviso": una notificación de una app, convertida en tarjeta por el
// ayudante de la sesión (sesion/ayudante.py). La crea el ayudante, nunca el
// modelo: crear_tarjeta no admite este tipo.
// campos: { id, app, cuerpo, urgencia: baja|normal|critica,
//           acciones: [{clave, texto}] (hasta 3), tocar: true si la app
//           tiene acción por defecto (al tocar el texto) }
//
// Cerrar (el botón, o deslizar la tarjeta) deja al ayudante la respuesta
// "cerrar", que SOLO cierra la notificación: nunca invoca una de sus acciones.
// Una acción (un botón, o tocar el texto si la app tiene acción por defecto)
// pide antes una confirmación de un toque («¿Aplicar «MTP»?»): algunas tienen
// efecto real (el aviso de modo USB cambia la red USB). Solo «Aplicar» manda
// la acción, como "confirmada:<clave>" (AlmacenTarjetas.accion), y el ayudante
// no invoca ninguna que no llegue confirmada. La confirmación se retira sola a
// los 8 s. Hasta que el ayudante responde, la tarjeta se queda atenuada.
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}
    readonly property bool critica: c.urgencia === "critica"
    readonly property bool enviada: !!local.enviada
    readonly property var acciones: (c.acciones || []).slice(0, 3)
    // Acción a la espera de confirmación: su clave ("" si ninguna) y su texto.
    property string pendiente: ""
    property string textoPendiente: ""
    function pide(clave, texto) { pendiente = clave; textoPendiente = texto; espera.restart() }
    function cancela() { pendiente = ""; textoPendiente = ""; espera.stop() }
    Timer { id: espera; interval: 8000; onTriggered: t.cancela() }

    etiqueta: "aviso" + (c.app ? " · " + c.app : "")
    colorEtiqueta: critica ? Tema.espera : colSuave
    border.color: datos.fijada ? Tema.acento : critica ? Tema.espera : Tema.borde
    border.width: critica ? 1.5 : 1
    opacity: enviada ? 0.5 : 1
    Behavior on opacity { NumberAnimation { duration: 200 } }

    // Título y texto. Tocarlos lanza la acción por defecto de la app, si tiene.
    Item {
        width: parent.width
        height: textos.height
        Column {
            id: textos
            width: parent.width
            spacing: 6
            Text {
                width: parent.width
                text: t.datos.titulo || ""
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Tema.fuenteTitulos; font.pixelSize: 17; font.weight: Font.DemiBold
                color: Tema.texto
            }
            Text {
                width: parent.width
                visible: !!t.c.cuerpo
                text: t.c.cuerpo || ""
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Tema.fuenteTitulos; font.pixelSize: 14
                lineHeight: 1.15
                color: Tema.textoSuave
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !!t.c.tocar && !t.enviada && t.pendiente === ""
            onClicked: t.pide("default", "")
        }
    }

    // Confirmación de un toque, en lugar de los botones.
    Column {
        width: parent.width
        spacing: 8
        visible: t.pendiente !== ""
        Text {
            width: parent.width
            text: t.pendiente === "default"
                  ? "¿Aplicar la acción principal" + (t.c.app ? " de «" + t.c.app + "»" : "") + "?"
                  : "¿Aplicar «" + t.textoPendiente + "»?"
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            font.family: Tema.fuenteTitulos; font.pixelSize: 15; font.weight: Font.DemiBold
            color: Tema.espera
        }
        Flow {
            width: parent.width
            spacing: 8
            Boton {
                texto: "Aplicar"
                implicitHeight: 38
                colorFondo: Tema.espera; colorTexto: Tema.sobreClaro
                enabled: !t.enviada
                onPulsado: { const k = t.pendiente; t.cancela(); t.accion("confirmada:" + k) }
            }
            Boton {
                texto: "No"
                implicitHeight: 38
                colorFondo: "transparent"; colorTexto: Tema.textoSuave
                border.color: Tema.bordeFuerte
                onPulsado: t.cancela()
            }
        }
    }

    Flow {
        width: parent.width
        spacing: 8
        visible: t.pendiente === ""
        Repeater {
            model: t.acciones
            delegate: Boton {
                required property var modelData
                required property int index
                texto: modelData.texto || modelData.clave
                implicitHeight: 38
                colorFondo: index === 0 ? (t.critica ? Tema.espera : Tema.acento) : Tema.tarjetaAlta
                colorTexto: index === 0 ? Tema.sobreClaro : Tema.texto
                enabled: !t.enviada
                onPulsado: t.pide(modelData.clave, modelData.texto || modelData.clave)
            }
        }
        Boton {
            texto: "Cerrar"
            implicitHeight: 38
            colorFondo: "transparent"; colorTexto: Tema.textoSuave
            border.color: Tema.bordeFuerte
            enabled: !t.enviada
            onPulsado: t.accion("cerrar")
        }
    }
}
