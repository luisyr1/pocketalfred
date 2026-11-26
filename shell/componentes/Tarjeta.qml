import QtQuick

// Despachador: recibe los datos de una tarjeta (el JSON ya leído) y carga el
// componente que corresponde a su "tipo". Un tipo desconocido se pinta con
// TarjetaGenerica, así que un agente puede emitir tipos nuevos sin romper nada.
Item {
    id: tarjeta
    property var datos: ({})
    property date ahora: new Date()
    property var local: ({})
    signal accion(string nombre)

    implicitHeight: cargador.item ? cargador.item.implicitHeight : 0

    readonly property var componentes: ({
        "vuelo": "TarjetaVuelo.qml",
        "reunion": "TarjetaReunion.qml",
        "aprobacion": "TarjetaAprobacion.qml",
        "invitacion": "TarjetaInvitacion.qml",
        "programada": "TarjetaProgramada.qml",
        "embargo": "TarjetaProgramada.qml",   // nombre antiguo de "programada"
        "paquete": "TarjetaPaquete.qml",
        "aviso": "TarjetaAviso.qml"
    })

    Loader {
        id: cargador
        width: parent.width
        source: tarjeta.componentes[tarjeta.datos.tipo] || "TarjetaGenerica.qml"
        onLoaded: {
            item.datos = Qt.binding(() => tarjeta.datos)
            item.ahora = Qt.binding(() => tarjeta.ahora)
            item.local = Qt.binding(() => tarjeta.local)
            item.accion.connect(tarjeta.accion)
        }
    }
}
