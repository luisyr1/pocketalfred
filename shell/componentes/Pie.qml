import QtQuick

// Pie común a todas las pantallas: campo de texto y orbe, siempre en su
// sitio. "completo" (0..1) lo lleva main.qml de forma continua:
//   1  Inicio arriba del todo: sugerencias, campo, orbe grande y lema;
//   0  el resto (Inicio desplazado, Tu día, Petición): campo y orbe pequeño
//      a su derecha, en una sola fila.
// Entre medias, todo se interpola, así que el pie sigue al dedo durante los
// gestos entre pantallas.
Item {
    id: pie
    property real completo: 1
    property bool orbeAnimado: false
    property string marcador: "Pide lo que quieras"
    property alias texto: entrada.texto
    readonly property string escrito: entrada.escrito
    property var sugerencias: []
    signal enviar(string texto)
    signal actividad()

    function enfoca() { entrada.enfoca() }
    function suelta() { entrada.suelta() }

    readonly property real c: Math.max(0, Math.min(1, completo))
    readonly property real orbeChico: 50
    readonly property real orbeGrande: 132
    readonly property real orbe: orbeChico + (orbeGrande - orbeChico) * c
    readonly property real altoSugerencias: (filaSugerencias.height + 12) * c
    readonly property real altoLema: (lema.implicitHeight + 12) * c

    implicitHeight: altoSugerencias + entrada.height + (12 + orbeGrande) * c + altoLema

    function lerp(a, b, t) { return a + (b - a) * t }

    Item {
        width: parent.width
        height: pie.altoSugerencias
        opacity: pie.c * pie.c
        visible: opacity > 0.01
        clip: true
        Sugerencias {
            id: filaSugerencias
            anchors.horizontalCenter: parent.horizontalCenter
            textos: pie.sugerencias
            onElegida: (t) => { entrada.texto = t; entrada.enfoca() }
        }
    }

    Entrada {
        id: entrada
        y: pie.altoSugerencias
        width: pie.width - (pie.orbeChico + 10) * (1 - pie.c)
        marcador: pie.marcador
        onEnviar: (t) => pie.enviar(t)
        onTextoChanged: pie.actividad()
    }

    Orbe {
        width: pie.orbe; height: width
        x: pie.lerp(pie.width - pie.orbeChico, (pie.width - pie.orbeGrande) / 2 + (pie.orbeGrande - pie.orbe) / 2, pie.c)
        y: pie.lerp(entrada.y + (entrada.height - pie.orbeChico) / 2,
                    entrada.y + entrada.height + 12 + (pie.orbeGrande - pie.orbe) / 2, pie.c)
        activo: pie.orbeAnimado
        onPulsado: { pie.actividad(); entrada.enfoca() }
    }

    Etiqueta {
        id: lema
        anchors.horizontalCenter: parent.horizontalCenter
        y: entrada.y + entrada.height + 12 + pie.orbeGrande * pie.c + 12 * pie.c
        opacity: pie.c * pie.c
        visible: opacity > 0.01
        text: "Pide lo que quieras · ‹ apps"
        mayusculas: false
        color: Tema.textoTenue
    }
}
