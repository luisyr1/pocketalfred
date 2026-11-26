import QtQuick

// Línea de metadatos fija arriba de Inicio, en monoespaciada: red con su
// intensidad, Bluetooth, zona horaria y batería. Todo sale de Sistema
// (sistema.json del ayudante); sin ayudante, la línea no ocupa sitio.
// Un toque abre Ajustes (docs/AJUSTES.md).
Item {
    id: linea
    property Sistema sistema
    signal tocada()
    readonly property bool hay: !!sistema && sistema.disponible
    readonly property var red: hay ? sistema.red : null
    readonly property var bat: hay ? sistema.bateria : null
    readonly property var bt: hay ? sistema.bluetooth : null

    implicitHeight: hay ? 16 : 0
    visible: hay

    readonly property string textoRed: {
        if (!red) return ""
        if (!red.conectada)
            return red.tipo === "ninguna" && !red.wifiEncendida ? "sin red · wi-fi apagado" : "sin red"
        const nombres = { wifi: "wi-fi", movil: "móvil", cable: "cable", vpn: "vpn", bluetooth: "bt" }
        let t = nombres[red.tipo] || "red"
        if (red.internet === "limitada" || red.internet === "ninguna") t += " · sin internet"
        else if (red.internet === "portal") t += " · portal"
        return t
    }
    readonly property bool redMal: !!red && (!red.conectada || red.internet === "limitada"
                                             || red.internet === "ninguna" || red.internet === "portal")

    Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Etiqueta {
            id: etRed
            visible: !!linea.red
            text: linea.textoRed
            color: linea.redMal ? Tema.espera : Tema.textoSuave
            anchors.verticalCenter: parent.verticalCenter
        }
        // Intensidad: cuatro rayas, encendidas según la señal (0-4).
        Row {
            visible: !!linea.red && linea.red.conectada && linea.red.intensidad !== null
                     && linea.red.intensidad !== undefined
            anchors.bottom: etRed.baseline
            spacing: 2
            Repeater {
                model: 4
                delegate: Rectangle {
                    required property int index
                    anchors.bottom: parent.bottom
                    width: 3; radius: 1
                    height: 4 + index * 2
                    color: linea.red && index < linea.red.intensidad ? Tema.texto : Tema.linea
                }
            }
        }
        Etiqueta {
            visible: !!linea.bt && linea.bt.encendido
            anchors.verticalCenter: parent.verticalCenter
            text: "· bt" + (linea.bt && linea.bt.conectados > 0 ? " " + linea.bt.conectados : "")
            color: linea.bt && linea.bt.conectados > 0 ? Tema.acento : Tema.textoSuave
        }
    }

    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Etiqueta {
            visible: linea.hay && linea.sistema.ciudad !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: linea.hay ? linea.sistema.ciudad : ""
            color: Tema.textoTenue
        }
        Etiqueta {
            visible: !!linea.bat && linea.bat.presente
            anchors.verticalCenter: parent.verticalCenter
            text: linea.bat && linea.bat.presente ? linea.bat.porcentaje + " %" : ""
            mayusculas: false
            color: linea.bajo ? Tema.espera : Tema.texto
        }
        // Pila dibujada: contorno, relleno según el porcentaje y borne.
        Item {
            visible: !!linea.bat && linea.bat.presente
            anchors.verticalCenter: parent.verticalCenter
            width: 24; height: 11
            Rectangle {
                id: cuerpo
                width: 21; height: 11; radius: 2.5
                color: "transparent"
                border.color: linea.bajo ? Tema.espera : Tema.textoSuave
                border.width: 1
                Rectangle {
                    x: 2; y: 2
                    height: parent.height - 4
                    width: Math.max(1, (parent.width - 4) * Math.min(100, linea.bat ? linea.bat.porcentaje : 0) / 100)
                    radius: 1
                    color: linea.cargando ? Tema.acento : linea.bajo ? Tema.espera : Tema.texto
                }
            }
            Rectangle {
                anchors.left: cuerpo.right; anchors.leftMargin: 1
                anchors.verticalCenter: cuerpo.verticalCenter
                width: 2; height: 5; radius: 1
                color: linea.bajo ? Tema.espera : Tema.textoSuave
            }
        }
        Etiqueta {
            visible: linea.cargando
            anchors.verticalCenter: parent.verticalCenter
            text: linea.bat && linea.bat.estado === "llena" ? "llena" : "carga"
            color: Tema.acento
        }
    }

    // Toque quieto (un arrastre que empieza aquí es para Tu día, no para Ajustes).
    MouseArea {
        anchors.fill: parent; anchors.topMargin: -10; anchors.bottomMargin: -6
        property point inicio
        onPressed: (m) => inicio = Qt.point(m.x, m.y)
        onClicked: (m) => { if (Math.abs(m.x - inicio.x) < 12 && Math.abs(m.y - inicio.y) < 12) linea.tocada() }
    }

    readonly property bool cargando: !!bat && bat.presente && bat.cargando
    readonly property bool bajo: !!bat && bat.presente && !bat.cargando && bat.porcentaje <= 15
}
