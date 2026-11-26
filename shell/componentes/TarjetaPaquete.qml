import QtQuick

// tipo "paquete": un envío en camino.
// campos: { contenido, remitente, estado: preparado|en_reparto|entregado,
//           franjaInicio: ISO 8601, franjaFin: ISO 8601, paradas: entero }
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}
    readonly property var pasos: ["preparado", "en_reparto", "entregado"]
    readonly property var nombres: ["preparado", "en reparto", "entregado"]
    readonly property int paso: Math.max(0, pasos.indexOf(c.estado))
    readonly property bool entregado: c.estado === "entregado"
    readonly property bool hayFranja: !isNaN(new Date(c.franjaInicio).getTime())

    etiqueta: "paquete" + (c.remitente ? " · de " + c.remitente : "")
    border.color: datos.fijada || entregado ? Tema.acento : Tema.borde

    Text {
        width: parent.width
        text: t.datos.titulo || t.c.contenido || ""
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 19; font.weight: Font.DemiBold
        color: Tema.texto
    }

    // Franja de entrega (o "entregado") y paradas que faltan
    Item {
        width: parent.width
        height: Math.max(franja.height, paradas.visible ? paradas.height : 0)
        Column {
            id: franja
            spacing: 4
            Text {
                // Sin franja conocida, el paso en el que va.
                text: t.entregado ? "Entregado"
                    : t.hayFranja ? Tema.franja(t.c.franjaInicio, t.c.franjaFin)
                    : t.paso === 1 ? "En reparto" : "Preparado"
                font.family: Tema.fuenteTitulos; font.pixelSize: 28; font.weight: Font.Bold
                color: t.entregado ? Tema.acento : t.hayFranja ? Tema.texto : Tema.textoSuave
            }
            Etiqueta {
                visible: t.hayFranja || t.entregado
                text: t.entregado ? "ya está en casa" : "llega " + Tema.dia(t.c.franjaInicio, t.ahora)
                mayusculas: false; font.letterSpacing: 0
            }
        }
        Dato {
            id: paradas
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: !t.entregado && typeof t.c.paradas === "number"
            width: 112
            color: t.colCelda
            valor: String(t.c.paradas)
            texto: t.c.paradas === 1 ? "parada antes" : "paradas antes"
            colorTexto: t.c.paradas <= 2 ? Tema.acento : Tema.texto
        }
    }

    // Pasos: preparado → en reparto → entregado
    Item {
        width: parent.width
        height: 40
        readonly property real hueco: (width - 14) / 2

        // Línea de fondo y tramo hecho
        Rectangle { x: 7; y: 6; width: parent.width - 14; height: 2; color: Tema.linea }
        Rectangle { x: 7; y: 6; width: parent.hueco * t.paso; height: 2; color: Tema.acento }

        Repeater {
            model: 3
            delegate: Item {
                required property int index
                readonly property bool hecho: index < t.paso || (index === t.paso && t.entregado)
                readonly property bool actual: index === t.paso && !t.entregado
                x: 7 + index * parent.hueco
                Rectangle {
                    x: -7; y: 0
                    width: 14; height: 14; radius: 7
                    color: hecho ? Tema.acento : actual ? Tema.fondo : Tema.tarjeta
                    border.width: hecho ? 0 : 2
                    border.color: actual ? Tema.acento : Tema.linea
                    Rectangle {
                        visible: actual
                        anchors.centerIn: parent
                        width: 6; height: 6; radius: 3
                        color: Tema.acento
                    }
                }
                Etiqueta {
                    y: 22
                    x: index === 0 ? -7 : index === 2 ? -width + 7 : -width / 2
                    text: t.nombres[index]
                    mayusculas: false; font.letterSpacing: 0
                    color: actual ? Tema.acento : hecho ? Tema.texto : Tema.textoTenue
                    font.bold: actual
                }
            }
        }
    }
}
