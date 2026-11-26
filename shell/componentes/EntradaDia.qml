import QtQuick

// Una fila de la línea de tiempo de Tu día (PantallaDia): hora en mono a la
// izquierda, nodo sobre la raya (punto de la persona, rombo lima de agente) y
// el texto. A la derecha, en las de agente, quién lo hace o cuánto lleva.
// "prevista": trabajo de un agente que aún no ha empezado, con borde
// discontinuo.
Item {
    id: f
    property var e: ({})
    property bool pasada: false
    property bool prevista: false
    property real xRaya: 56
    property real xTexto: 74

    readonly property bool deAgente: e.origen === "agente"
    readonly property bool enCurso: e.estado === "en_curso"
    implicitHeight: Math.max(30, textos.height + (prevista ? 26 : 6))
    height: implicitHeight
    opacity: pasada ? 0.42 : 1

    Text {
        x: 0; y: f.prevista ? 14 : 2
        text: Tema.hora(f.e.iso)
        font.family: Tema.fuenteMono; font.pixelSize: 13
        color: f.pasada ? Tema.textoSuave : Tema.texto
    }

    // Nodo sobre la raya
    Rectangle {
        visible: !f.deAgente
        x: f.xRaya - 5; y: (f.prevista ? 14 : 2) + 4
        width: 11; height: 11; radius: 5.5
        color: f.pasada ? Tema.textoTenue : Tema.fondo
        border.width: f.pasada ? 0 : 2; border.color: Tema.texto
    }
    Rectangle {
        visible: f.deAgente
        x: f.xRaya - 4.5; y: (f.prevista ? 14 : 2) + 4.5
        width: 9; height: 9; rotation: 45
        color: f.prevista ? Tema.fondo : Tema.acento
        border.width: f.prevista ? 1.5 : 0; border.color: Tema.acento
    }

    // Borde discontinuo de lo previsto por un agente. Con Canvas (se pinta
    // una vez y respeta el recorte de la lista; un Shape se salía de él).
    Canvas {
        visible: f.prevista
        x: f.xTexto - 6; y: 0
        width: f.width - x; height: f.height
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const g = getContext("2d")
            g.reset()
            g.strokeStyle = Tema.bordeFuerte
            g.lineWidth = 1.2
            g.setLineDash([3, 3])
            const r = 16, w = width - 1.2, h = height - 1.2
            g.beginPath()
            g.roundedRect(0.6, 0.6, w, h, r, r)
            g.stroke()
        }
    }

    Column {
        id: textos
        x: f.xTexto + (f.prevista ? 10 : 0)
        y: f.prevista ? 12 : 0
        width: f.width - x - derecha.width - (f.prevista ? 22 : 12)
        spacing: 3
        Text {
            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            text: f.e.titulo || ""
            font.family: Tema.fuenteTitulos; font.pixelSize: 16
            font.weight: f.enCurso ? Font.DemiBold : Font.Normal
            color: Tema.texto
        }
        Text {
            visible: text !== ""
            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            text: f.e.detalle || ""
            font.family: Tema.fuenteTitulos; font.pixelSize: 13
            color: Tema.textoSuave
        }
    }

    // Derecha: agente, o progreso si está en curso.
    Column {
        id: derecha
        anchors.right: parent.right; anchors.rightMargin: f.prevista ? 14 : 0
        y: f.prevista ? 14 : 3
        spacing: 5
        visible: f.deAgente
        width: visible ? Math.max(56, nombre.implicitWidth) : 0
        Etiqueta {
            id: nombre
            anchors.right: parent.right
            text: f.enCurso && f.e.progreso >= 0 ? f.e.progreso + " %"
                : f.enCurso ? "en curso" : (f.e.agente || "agente")
            color: f.enCurso ? Tema.acento : Tema.textoSuave
            font.bold: f.enCurso
            font.letterSpacing: f.enCurso && f.e.progreso >= 0 ? 0.5 : 1.6
        }
        Rectangle {
            visible: f.enCurso && f.e.progreso >= 0
            anchors.right: parent.right
            width: 56; height: 3; radius: 1.5
            color: Tema.bordeFuerte
            Rectangle { width: parent.width * Math.max(0, Math.min(100, f.e.progreso)) / 100; height: parent.height; radius: 1.5; color: Tema.acento }
        }
        Etiqueta {
            visible: f.enCurso && !!f.e.agente
            anchors.right: parent.right
            text: f.e.agente || ""
            color: Tema.textoTenue
        }
    }
}
