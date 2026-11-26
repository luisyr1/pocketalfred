import QtQuick

// tipo "programada": algo que no se puede publicar ni contar antes de una
// fecha (un anuncio, un artículo, una noticia con fecha de salida).
// campos: { asunto, desde: ISO 8601, borrador: "borrador al 80 %",
//           progreso: 0-100, notas: ["...", ...] (se ven 3) }
// Compatibilidad: una tarjeta antigua de tipo "embargo" (campos producto y
// levanta) se pinta igual con este componente (Tarjeta.qml).
//
// Cuenta atrás viva hasta la fecha, con su propio reloj: un tic por minuto
// (alineado al minuto que falta) y uno por segundo solo en los últimos
// 10 minutos. Así no obliga a redibujar más de lo necesario.
// Tres aspectos: lejos (oscura), cerca (menos de 1 h: ámbar) y libre
// (clara, ya se puede publicar).
BaseTarjeta {
    id: t
    readonly property var c: datos.campos || {}
    readonly property string desde: c.desde || c.levanta || ""
    readonly property string asunto: c.asunto || c.producto || ""
    readonly property real desdeMs: {
        const d = new Date(desde)
        return isNaN(d.getTime()) ? NaN : d.getTime()
    }

    property real ahoraMs: Date.now()
    readonly property real restante: desdeMs - ahoraMs
    readonly property string fase: isNaN(desdeMs) ? "lejos"
                                 : restante <= 0 ? "libre"
                                 : restante <= 3600000 ? "cerca" : "lejos"
    readonly property bool segundos: restante > 0 && restante <= 600000

    // Progreso del borrador: el número, o el porcentaje que diga el texto.
    readonly property int progreso: {
        if (typeof c.progreso === "number") return Math.max(0, Math.min(100, c.progreso))
        const m = /(\d{1,3})\s*%/.exec(c.borrador || "")
        return m ? Math.min(100, parseInt(m[1])) : -1
    }

    clara: fase === "libre"
    border.color: clara ? "transparent" : datos.fijada ? Tema.acento : fase === "cerca" ? Tema.espera : Tema.borde
    border.width: fase === "cerca" ? 1.5 : 1
    etiqueta: fase === "libre" ? "ya se puede publicar" : "programada · " + (Tema.dia(desde, ahora) || "")
    colorEtiqueta: fase === "cerca" ? Tema.espera : colSuave

    function dos(n) { return (n < 10 ? "0" : "") + n }
    function cuenta() {
        if (isNaN(desdeMs)) return "--"
        const r = restante
        if (r <= 0) return "Ya se puede publicar"
        if (r <= 600000) {
            const s = Math.ceil(r / 1000)
            return dos(Math.floor(s / 60)) + ":" + dos(s % 60)
        }
        const min = Math.floor(r / 60000)
        const d = Math.floor(min / 1440), h = Math.floor((min % 1440) / 60), m = min % 60
        if (d > 0) return d + " d " + h + " h"
        if (h > 0) return h + " h " + dos(m) + " min"
        return m + " min"
    }

    // Reloj propio: el siguiente tic llega justo cuando cambia lo que se ve.
    Timer {
        id: tic
        repeat: false
        onTriggered: { t.ahoraMs = Date.now(); t.programa() }
    }
    function programa() {
        const r = desdeMs - Date.now()
        if (isNaN(r) || r <= 0) { tic.stop(); return }   // ya libre: quieto
        // Lo que se ve cambia al cruzar un segundo (últimos 10 min) o un
        // minuto (antes). Los umbrales de 10 min y 1 h caen en minutos exactos.
        tic.interval = (r <= 600000 ? r % 1000 : r % 60000) + 20
        tic.restart()
    }
    onDesdeMsChanged: { ahoraMs = Date.now(); programa() }
    Component.onCompleted: programa()

    Text {
        width: parent.width
        text: t.datos.titulo || t.asunto
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 19; font.weight: Font.DemiBold
        color: t.colTexto
    }

    // Cuenta atrás
    Column {
        width: parent.width
        spacing: 4
        Text {
            text: t.cuenta()
            font.family: t.segundos ? Tema.fuenteMono : Tema.fuenteTitulos
            font.pixelSize: t.fase === "libre" ? 26 : 38
            font.weight: Font.Bold
            font.letterSpacing: t.segundos ? 0 : -1
            color: t.fase === "libre" ? Tema.sobreClaro
                 : t.fase === "cerca" ? Tema.espera : Tema.acento
        }
        Etiqueta {
            text: isNaN(t.desdeMs) ? "fecha no válida"
                : t.fase === "libre" ? "libre desde " + Tema.dia(t.desde, t.ahora) + " a las " + Tema.hora(t.desde)
                : "se puede publicar " + Tema.dia(t.desde, t.ahora) + " a las " + Tema.hora(t.desde)
            mayusculas: false; font.letterSpacing: 0
            color: t.colSuave
        }
    }

    // Borrador
    Column {
        width: parent.width
        spacing: 8
        visible: !!t.c.borrador || t.progreso >= 0
        Item {
            width: parent.width; height: 16
            Etiqueta { text: t.c.borrador || "borrador"; mayusculas: false; font.letterSpacing: 0; color: t.colTexto; width: parent.width - 50; elide: Text.ElideRight }
            Etiqueta {
                anchors.right: parent.right
                visible: t.progreso >= 0
                text: t.progreso + " %"
                mayusculas: false; font.letterSpacing: 0
                color: t.colSuave
            }
        }
        Rectangle {
            width: parent.width; height: 6; radius: 3
            visible: t.progreso >= 0
            color: t.colCelda
            Rectangle {
                width: parent.width * Math.max(0, t.progreso) / 100; height: parent.height; radius: 3
                color: t.clara ? Tema.sobreClaro
                     : t.progreso < 100 && t.fase === "cerca" ? Tema.espera : Tema.acento
            }
        }
    }

    // Notas cortas
    Column {
        width: parent.width
        spacing: 4
        visible: (t.c.notas || []).length > 0
        Repeater {
            model: (t.c.notas || []).slice(0, 3)
            delegate: Text {
                required property string modelData
                width: t.width - 36
                text: "·  " + modelData
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.family: Tema.fuenteTitulos; font.pixelSize: 14
                color: t.colSuave
            }
        }
    }
}
