import QtQuick

// Archivo de descartadas: lo que se descartó deslizando y lo que caducó solo.
// Se abre desde el final de Inicio ("N descartadas"). Una tarjeta que no ha
// caducado se puede recuperar; las caducadas solo se pueden vaciar. El puente
// borra lo archivado hace más de 7 días.
Item {
    id: v
    required property LectorCarpeta archivo
    required property AlmacenTarjetas almacen
    property date ahora: new Date()
    signal volver()
    signal actividad()

    // Más reciente arriba.
    readonly property var filas: {
        const res = []
        for (let i = 0; i < archivo.modelo.count; i++) {
            const f = archivo.modelo.get(i)
            let d
            try { d = JSON.parse(f.json) } catch (e) { continue }
            const c = Date.parse(d.caduca)
            res.push({ fichero: f.fichero, d: d, archivada: Date.parse(d.archivada) || 0,
                       caducada: !d.fijada && !isNaN(c) && c <= ahora.getTime() })
        }
        res.sort((a, b) => b.archivada - a.archivada)
        return res
    }
    readonly property int caducadas: filas.filter(f => f.caducada).length
    // Ficheros cuya recuperación ya se ha pedido (hasta que desaparezcan).
    property var pedidas: ({})

    function haceCuanto(ms) {
        const m = Math.round((ahora.getTime() - ms) / 60000)
        if (m < 1) return "ahora mismo"
        if (m < 60) return "hace " + m + " min"
        const h = Math.round(m / 60)
        if (h < 24) return "hace " + h + " h"
        return "hace " + Math.round(h / 24) + " d"
    }

    // Fondo opaco que tapa la pantalla de debajo durante la transición
    // (se sale de los márgenes de la zona hasta los bordes de la ventana).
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
            text: "Se borran solas a los 7 días"
            mayusculas: false; color: Tema.textoTenue
        }
    }
    Text {
        id: titulo
        anchors.top: barra.bottom; anchors.topMargin: 14
        text: "Archivo"
        font.family: Tema.fuenteTitulos; font.pixelSize: 36; font.weight: Font.Light; font.letterSpacing: -1
        color: Tema.texto
    }
    Etiqueta {
        anchors.baseline: titulo.baseline
        anchors.right: parent.right
        text: v.filas.length === 1 ? "1 tarjeta" : v.filas.length + " tarjetas"
    }

    ListView {
        id: lista
        anchors.top: titulo.bottom; anchors.topMargin: 18
        anchors.bottom: vaciar.top; anchors.bottomMargin: 10
        width: parent.width
        clip: true
        spacing: 10
        model: v.filas
        boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: v.actividad()

        delegate: Rectangle {
            id: fila
            required property var modelData
            readonly property bool pedida: !!v.pedidas[modelData.fichero]
            width: lista.width
            height: 76
            radius: Tema.radioCelda + 4
            color: Tema.tarjeta
            border.color: Tema.borde
            opacity: modelData.caducada ? 0.55 : 1
            Column {
                x: 16; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 32 - accion.width - 10
                spacing: 4
                Etiqueta {
                    width: parent.width; elide: Text.ElideRight
                    text: (fila.modelData.d.tipo || "") + " · "
                          + (fila.modelData.d.motivo === "caducada" ? "caducó " : "")
                          + v.haceCuanto(fila.modelData.archivada)
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: fila.modelData.d.titulo || ""
                    font.family: Tema.fuenteTitulos; font.pixelSize: 16
                    color: Tema.texto
                }
            }
            Boton {
                id: accion
                anchors.right: parent.right; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 38
                enabled: !fila.modelData.caducada && !fila.pedida
                texto: fila.modelData.caducada ? "Caducada" : fila.pedida ? "…" : "Recuperar"
                colorFondo: enabled ? Tema.tarjetaAlta : "transparent"
                colorTexto: enabled ? Tema.acento : Tema.textoTenue
                border.color: enabled ? "transparent" : Tema.borde
                onPulsado: {
                    const p = Object.assign({}, v.pedidas); p[fila.modelData.fichero] = true; v.pedidas = p
                    v.almacen.pide("recuperar", fila.modelData.fichero, { por: "boton" })
                    v.actividad()
                }
            }
        }

        Text {
            visible: v.filas.length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: 40
            text: "Nada en el archivo"
            font.family: Tema.fuenteTitulos; font.pixelSize: 17
            color: Tema.textoSuave
        }
    }

    Boton {
        id: vaciar
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        visible: v.caducadas > 0
        height: visible ? implicitHeight : 0
        texto: "Vaciar caducadas (" + v.caducadas + ")"
        colorFondo: "transparent"; colorTexto: Tema.textoSuave
        border.color: Tema.bordeFuerte
        onPulsado: { v.almacen.pide("vaciar_caducadas", "", { por: "boton" }); v.actividad() }
    }
}
