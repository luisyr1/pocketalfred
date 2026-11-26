import QtQuick

// Marco común de todas las tarjetas: fondo, borde, cabecera (etiqueta a la
// izquierda, caducidad a la derecha) y una zona de contenido.
// Cada tipo de tarjeta hereda de aquí y mete sus piezas en "contenido".
Rectangle {
    id: base
    property var datos: ({})
    property date ahora: new Date()
    property bool clara: false            // estilo destacado (fondo claro)
    property string etiqueta: datos.etiqueta || datos.tipo || ""
    property bool mostrarCabecera: true
    // Estado que solo vive en el shell (por ejemplo, la respuesta a una
    // invitación): lo guarda AlmacenTarjetas.locales, por fichero.
    property var local: ({})
    property color colorEtiqueta: colSuave
    default property alias contenido: columna.data
    signal accion(string nombre)

    readonly property color colTexto: clara ? Tema.sobreClaro : Tema.texto
    readonly property color colSuave: clara ? Tema.sobreClaroSuave : Tema.textoSuave
    readonly property color colCelda: clara ? Tema.claroCelda : Tema.tarjetaAlta

    implicitHeight: columna.implicitHeight + 36
    radius: Tema.radioTarjeta
    color: clara ? Tema.claro : Tema.tarjeta
    border.color: clara ? "transparent" : (datos.fijada ? Tema.acento : Tema.borde)

    // "se va a las 12:30" / "fijada"
    function textoCaducidad() {
        if (datos.fijada) return "fijada"
        if (!datos.caduca) return ""
        const c = new Date(datos.caduca)
        if (isNaN(c.getTime())) return ""
        const hoy = c.toDateString() === ahora.toDateString()
        return "se va " + (hoy ? "a las " + c.toLocaleTimeString(Qt.locale("es_ES"), "HH:mm")
                               : "el " + c.toLocaleDateString(Qt.locale("es_ES"), "d MMM"))
    }

    Column {
        id: columna
        x: 18; y: 18
        width: parent.width - 36
        spacing: 12

        Item {
            width: parent.width
            height: visible ? cab.height : 0
            visible: base.mostrarCabecera
            Etiqueta { id: cab; text: base.etiqueta; color: base.colorEtiqueta; width: parent.width * 0.64; elide: Text.ElideRight }
            Etiqueta {
                anchors.right: parent.right
                text: base.textoCaducidad()
                mayusculas: false
                color: base.datos.fijada ? (base.clara ? Tema.sobreClaro : Tema.acento) : base.colSuave
            }
        }
    }
}
