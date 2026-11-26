import QtQuick

// Comunicación de la capa de sistema (capa.qml) con el ayudante de la sesión.
//
// - Hacia el ayudante: envia(objeto) escribe una línea JSON en "canal", el
//   extremo de un tubo heredado (/proc/self/fd/N), con XHR PUT. Es memoria del
//   núcleo, no un fichero: por aquí va el PIN o la contraseña y nada lo anota.
// - Desde el ayudante: relee "estado" (un JSON sin secretos) cada 400 ms con
//   rapido, cada 2 s sin él. "datos" es lo último leído.
QtObject {
    id: c
    property string canal: ""
    property string estado: ""
    property bool rapido: false
    property var datos: ({})
    property int enviadas: 0
    property string ultimo: ""

    function envia(obj) {
        if (!canal) return false
        const x = new XMLHttpRequest()
        x.open("PUT", "file://" + canal)
        x.send(JSON.stringify(obj) + "\n")
        return true
    }

    function lee() {
        if (!estado) return
        const x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE || !x.responseText) return
            if (x.responseText === c.ultimo) return
            try {
                const d = JSON.parse(x.responseText)
                c.ultimo = x.responseText
                c.datos = d
            } catch (e) { }
        }
        x.open("GET", "file://" + estado)
        x.send()
    }

    property Timer reloj: Timer {
        interval: c.rapido ? 400 : 2000
        running: c.estado !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: c.lee()
    }
}
