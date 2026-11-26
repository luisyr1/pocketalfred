import QtQuick

// Para cualquier tipo sin componente propio: título, texto y los campos
// sencillos (texto o número) como pares clave / valor.
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}
    readonly property var pares: Object.keys(c)
        .filter(k => typeof c[k] === "string" || typeof c[k] === "number")
        .filter(k => k !== "texto")
        .slice(0, 6)

    Text {
        width: parent.width
        text: t.datos.titulo || "(sin título)"
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 18; font.weight: Font.DemiBold
        color: Tema.texto
    }
    Text {
        width: parent.width
        visible: !!t.c.texto
        text: t.c.texto || ""
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 14
        color: Tema.textoSuave
    }
    Repeater {
        model: t.pares
        delegate: Item {
            required property string modelData
            width: t.width - 36; height: 20
            Etiqueta { text: modelData; mayusculas: false; color: Tema.textoTenue }
            Text {
                anchors.right: parent.right
                text: String(t.c[modelData])
                font.family: Tema.fuenteMono; font.pixelSize: 13
                color: Tema.texto
            }
        }
    }
}
