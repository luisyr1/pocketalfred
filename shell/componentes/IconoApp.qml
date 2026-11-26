import QtQuick

// Icono pequeño de una app: el del tema si el ayudante lo resolvió a un
// fichero, o un monograma (inicial en monoespaciada) si no hay o no carga.
// Las creaciones de Alfred llevan el monograma en lima.
Rectangle {
    id: ic
    property string icono: ""
    property string nombre: ""
    property bool creacion: false
    property real lado: 36
    width: lado; height: lado
    radius: lado * 0.32
    color: Tema.tarjetaAlta
    border.color: creacion ? Qt.rgba(Tema.acento.r, Tema.acento.g, Tema.acento.b, 0.35) : Tema.borde

    Image {
        id: imagen
        anchors.centerIn: parent
        width: ic.lado * 0.66; height: width
        source: ic.icono ? "file://" + ic.icono : ""
        sourceSize.width: width * 3; sourceSize.height: height * 3
        asynchronous: true
        smooth: true
        visible: status === Image.Ready
    }
    Text {
        anchors.centerIn: parent
        visible: imagen.status !== Image.Ready
        text: (ic.nombre || "?").trim().charAt(0).toUpperCase()
        font.family: Tema.fuenteMono
        font.pixelSize: ic.lado * 0.42
        font.weight: Font.DemiBold
        color: ic.creacion ? Tema.acento : Tema.textoSuave
    }
}
