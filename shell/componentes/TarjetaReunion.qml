import QtQuick

// tipo "reunion"
// campos: { inicio: ISO 8601, datos: [{valor, texto}] (hasta 3), accion: "texto del botón" }
BaseTarjeta {
    id: t
    clara: true
    readonly property var c: datos.campos || {}

    etiqueta: {
        const i = new Date(c.inicio)
        if (isNaN(i.getTime())) return "reunión"
        const min = Math.round((i - ahora) / 60000)
        if (min <= 0) return "reunión · ahora"
        const h = Math.floor(min / 60), m = min % 60
        return "reunión · en " + (h > 0 ? h + " h " : "") + m + " min"
    }

    Text {
        width: parent.width
        text: t.datos.titulo || ""
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 21; font.weight: Font.DemiBold
        color: t.colTexto
    }
    Row {
        width: parent.width
        spacing: 8
        visible: (t.c.datos || []).length > 0
        Repeater {
            model: (t.c.datos || []).slice(0, 3)
            delegate: Dato {
                required property var modelData
                width: (t.width - 36 - 16) / 3
                color: t.colCelda
                valor: modelData.valor; texto: modelData.texto
                colorTexto: t.colTexto; colorSuave: t.colSuave
            }
        }
    }
    Row {
        width: parent.width
        spacing: 10
        visible: !!t.c.accion
        Boton {
            width: parent.width - 54
            texto: t.c.accion || ""
            colorFondo: Tema.sobreClaro; colorTexto: Tema.texto
            onPulsado: t.accion("principal")
        }
        Rectangle {
            width: 44; height: 44; radius: 22
            color: t.datos.fijada ? Tema.sobreClaro : "transparent"
            border.color: Tema.sobreClaro; border.width: 1.5
            // Chincheta dibujada (sin depender de fuentes de iconos)
            Item {
                anchors.centerIn: parent; width: 12; height: 18
                readonly property color tinta: t.datos.fijada ? Tema.acento : Tema.sobreClaro
                Rectangle { width: 12; height: 12; radius: 6; color: parent.tinta }
                Rectangle { x: 5; y: 10; width: 2; height: 8; radius: 1; color: parent.tinta }
            }
            MouseArea { anchors.fill: parent; onClicked: t.accion("fijar") }
        }
    }
}
