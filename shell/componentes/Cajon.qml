import QtQuick

// Cajón de apps: a la IZQUIERDA de Inicio (simétrico a Petición, que está a
// la derecha). Se abre desde el borde izquierdo de Inicio y se cierra
// deslizando hacia la izquierda en cualquier sitio (o con "Inicio ›").
// Arriba, búsqueda que filtra al escribir. Sin búsqueda: las apps abiertas
// (si hay), las creaciones de Alfred, las recientes y todas por orden
// alfabético, en una lista tipográfica (icono pequeño o monograma).
Item {
    id: cajon
    required property Apps apps
    signal volver()
    signal actividad()
    signal verVentanas()
    signal pedirAlfred(string texto)
    signal lanzada()
    signal bienvenida()
    signal ajustes()

    property alias busqueda: campo.text
    function enfoca() { campo.forceActiveFocus() }
    function suelta() { if (campo.activeFocus) { campo.focus = false; Qt.inputMethod.hide() } }
    function limpia() { campo.text = ""; lista.positionViewAtBeginning() }

    readonly property var filas: {
        const r = []
        const q = (campo.text + campo.preeditText).trim()
        if (q) {
            const res = apps.busca(q)
            r.push({ clase: "seccion", texto: res.length === 1 ? "1 resultado" : res.length + " resultados" })
            for (const a of res) r.push({ clase: "app", a: a })
            if (res.length === 0) r.push({ clase: "pedir", texto: q })
            if (q.length >= 3 && "bienvenida".indexOf(q.toLowerCase()) === 0) r.push({ clase: "bienvenida" })
            // Ajustes está en el catálogo (lo pone el ayudante); sin ayudante, aquí.
            if (!apps.disponible && q.length >= 3 && "ajustes".indexOf(q.toLowerCase()) === 0) r.push({ clase: "ajustes" })
            return r
        }
        if (apps.abiertas > 0) r.push({ clase: "abiertas" })
        if (apps.creaciones.length) {
            r.push({ clase: "seccion", texto: "Creaciones de Alfred" })
            for (const a of apps.creaciones) r.push({ clase: "app", a: a })
        }
        if (apps.recientes.length) {
            r.push({ clase: "seccion", texto: "Recientes" })
            for (const a of apps.recientes) r.push({ clase: "app", a: a })
        }
        if (apps.todas.length) {
            r.push({ clase: "seccion", texto: "Todas · " + apps.todas.length })
            for (const a of apps.todas) r.push({ clase: "app", a: a })
        }
        // Al final, discretos: Ajustes (docs/AJUSTES.md) y repetir la bienvenida
        // (docs/ONBOARDING.md).
        r.push({ clase: "seccion", texto: "pocketAlfred" })
        r.push({ clase: "ajustes" })
        r.push({ clase: "bienvenida" })
        return r
    }

    // Fondo opaco (como Petición, pero el borde va a la derecha: entra por la izquierda).
    Rectangle {
        x: -Tema.margen; y: -Tema.arriba - 12
        width: parent.width + 2 * Tema.margen; height: parent.height + Tema.arriba + 20
        color: Tema.fondo
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tema.bordeFuerte }
        Rectangle {
            anchors.left: parent.right; width: 28; height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }

    Item {
        id: barra
        width: parent.width; height: 44
        Etiqueta {
            anchors.verticalCenter: parent.verticalCenter
            text: cajon.apps.disponible ? "Apps · casi nunca hacen falta" : "Apps"
            mayusculas: true
            color: Tema.textoTenue
        }
        Boton {
            anchors.right: parent.right
            texto: "Inicio  ›"
            implicitHeight: 40
            colorFondo: "transparent"
            border.color: Tema.bordeFuerte
            anchors.verticalCenter: parent.verticalCenter
            onPulsado: cajon.volver()
        }
    }

    // Búsqueda: filtra al escribir (con el teclado en pantalla).
    Rectangle {
        id: buscador
        anchors.top: barra.bottom; anchors.topMargin: 14
        width: parent.width; height: 48
        radius: height / 2
        color: Tema.tarjeta
        border.color: campo.activeFocus ? Tema.acento : Tema.borde
        visible: cajon.apps.disponible
        // Todo el óvalo enfoca el campo, no solo la línea del texto (el TextInput mide
        // unos 22 px de alto en un óvalo de 48): un toque en el borde del óvalo no
        // hacía nada y parecía que el teclado no salía al primer toque. Va debajo
        // del campo y de los botones, que siguen recibiendo sus toques.
        MouseArea {
            anchors.fill: parent
            onClicked: {
                campo.forceActiveFocus()
                campo.cursorPosition = campo.text.length
                Qt.inputMethod.show()
            }
        }
        Item {
            id: lupa
            x: 18; anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 16
            Rectangle { width: 12; height: 12; radius: 6; color: "transparent"; border.width: 2; border.color: Tema.textoTenue }
            Rectangle { x: 10; y: 11; width: 6; height: 2; radius: 1; rotation: 45; color: Tema.textoTenue }
        }
        TextInput {
            id: campo
            anchors.left: lupa.right; anchors.leftMargin: 10
            anchors.right: borrar.left; anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            font.family: Tema.fuenteTitulos; font.pixelSize: 16
            color: Tema.texto
            selectionColor: Tema.acento; selectedTextColor: Tema.sobreClaro
            clip: true
            inputMethodHints: Qt.ImhNoPredictiveText
            onTextChanged: { cajon.actividad(); lista.positionViewAtBeginning() }
            onAccepted: {
                const r = cajon.apps.busca(text)
                if (r.length) { cajon.apps.lanza(r[0].id); cajon.lanzada() }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Busca una app"
                visible: !campo.text && !campo.preeditText
                font: campo.font
                color: Tema.textoTenue
            }
        }
        Rectangle {
            id: borrar
            anchors.right: parent.right; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 36; radius: 18
            visible: campo.text.length > 0 || campo.preeditText.length > 0
            color: zonaBorrar.pressed ? Tema.bordeFuerte : Tema.tarjetaAlta
            Text { anchors.centerIn: parent; text: "×"; font.pixelSize: 20; color: Tema.textoSuave }
            MouseArea { id: zonaBorrar; anchors.fill: parent; onClicked: { Qt.inputMethod.reset(); campo.text = "" } }
        }
    }

    ListView {
        id: lista
        anchors.top: buscador.bottom; anchors.topMargin: 10
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        visible: cajon.apps.disponible
        model: cajon.filas
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2500
        maximumFlickVelocity: 4000
        pressDelay: 0
        onMovementStarted: { cajon.actividad(); cajon.suelta() }

        delegate: Item {
            id: fila
            required property var modelData
            required property int index
            readonly property string clase: modelData.clase
            width: lista.width
            height: clase === "seccion" ? 40 : clase === "abiertas" ? 64 : clase === "pedir" ? 120 : 58

            // Ajustes de pocketAlfred.
            Item {
                visible: fila.clase === "ajustes"
                anchors.fill: parent
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -10; anchors.rightMargin: -10
                    radius: Tema.radioCelda
                    color: zonaAjustes.pressed ? Tema.tarjeta : "transparent"
                }
                Rectangle {
                    id: marcaAjustes
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36; height: 36; radius: 10
                    color: "transparent"; border.color: Tema.bordeFuerte
                    // Tres rayas con su tirador: un mezclador dibujado.
                    Repeater {
                        model: 3
                        Item {
                            required property int index
                            x: 9; y: 11 + index * 7; width: 18; height: 2
                            Rectangle { width: parent.width; height: 2; radius: 1; color: Tema.textoSuave }
                            Rectangle {
                                x: [10, 3, 8][index] - 2; y: -2
                                width: 6; height: 6; radius: 3
                                color: index === 1 ? Tema.acento : Tema.texto
                            }
                        }
                    }
                }
                Column {
                    anchors.left: marcaAjustes.right; anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text { text: "Ajustes"; font.family: Tema.fuenteTitulos; font.pixelSize: 16; color: Tema.texto }
                    Text {
                        text: "Bloqueo, cerebro, pantalla y datos"
                        font.family: Tema.fuenteTitulos; font.pixelSize: 12; color: Tema.textoTenue
                    }
                }
                MouseArea { id: zonaAjustes; anchors.fill: parent; onClicked: cajon.ajustes() }
            }

            // Repetir la bienvenida.
            Item {
                visible: fila.clase === "bienvenida"
                anchors.fill: parent
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -10; anchors.rightMargin: -10
                    radius: Tema.radioCelda
                    color: zonaBienvenida.pressed ? Tema.tarjeta : "transparent"
                }
                Rectangle {
                    id: marcaBienvenida
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36; height: 36; radius: 10
                    color: "transparent"; border.color: Tema.bordeFuerte
                    Rectangle { anchors.centerIn: parent; width: 12; height: 12; radius: 6; color: Tema.acento }
                }
                Column {
                    anchors.left: marcaBienvenida.right; anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text { text: "Bienvenida"; font.family: Tema.fuenteTitulos; font.pixelSize: 16; color: Tema.texto }
                    Text {
                        text: "Tu nombre, el cerebro, la iniciativa"
                        font.family: Tema.fuenteTitulos; font.pixelSize: 12; color: Tema.textoTenue
                    }
                }
                MouseArea { id: zonaBienvenida; anchors.fill: parent; onClicked: cajon.bienvenida() }
            }

            // Cabecera de sección: metadato en mono mayúscula.
            Etiqueta {
                visible: fila.clase === "seccion"
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                text: fila.modelData.texto || ""
                color: Tema.textoTenue
            }

            // Apps abiertas: entrada a la vista de ventanas.
            Rectangle {
                visible: fila.clase === "abiertas"
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 52
                radius: Tema.radioCelda + 4
                color: zonaAbiertas.pressed ? Tema.tarjetaAlta : Tema.tarjeta
                border.color: Tema.borde
                Rectangle {
                    x: 18; anchors.verticalCenter: parent.verticalCenter
                    width: 8; height: 8; radius: 4; color: Tema.acento
                }
                Text {
                    x: 38; anchors.verticalCenter: parent.verticalCenter
                    text: cajon.apps.abiertas === 1 ? "1 app abierta" : cajon.apps.abiertas + " apps abiertas"
                    font.family: Tema.fuenteTitulos; font.pixelSize: 16; color: Tema.texto
                }
                Etiqueta {
                    anchors.right: parent.right; anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Ver  ›"; color: Tema.acento
                }
                MouseArea { id: zonaAbiertas; anchors.fill: parent; onClicked: cajon.verVentanas() }
            }

            // Una app: icono o monograma, nombre y descripción.
            Item {
                visible: fila.clase === "app"
                anchors.fill: parent
                readonly property var a: fila.modelData.a || ({})
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -10; anchors.rightMargin: -10
                    radius: Tema.radioCelda
                    color: zonaApp.pressed ? Tema.tarjeta : "transparent"
                }
                IconoApp {
                    id: icono
                    anchors.verticalCenter: parent.verticalCenter
                    icono: parent.a.icono || ""
                    nombre: parent.a.nombre || ""
                    creacion: parent.a.tipo === "creacion"
                }
                Column {
                    anchors.left: icono.right; anchors.leftMargin: 14
                    anchors.right: meta.left; anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: parent.parent.a.nombre || ""
                        font.family: Tema.fuenteTitulos; font.pixelSize: 16
                        color: Tema.texto
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        visible: text !== ""
                        text: parent.parent.a.descripcion || ""
                        font.family: Tema.fuenteTitulos; font.pixelSize: 12
                        color: Tema.textoTenue
                    }
                }
                Etiqueta {
                    id: meta
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property bool abierta: cajon.apps.abierta(parent.a.id)
                    text: abierta ? "abierta" : parent.a.tipo === "creacion" ? (parent.a.creadoPor || "Alfred") : ""
                    color: abierta ? Tema.acento : Tema.textoTenue
                    font.pixelSize: 10
                }
                // Solo un toque quieto abre: un arrastre que acaba encima de
                // una fila (cerrar el cajón deslizando) no lanza nada.
                MouseArea {
                    id: zonaApp
                    anchors.fill: parent
                    property point inicio
                    onPressed: (m) => inicio = Qt.point(m.x, m.y)
                    onClicked: (m) => {
                        if (Math.abs(m.x - inicio.x) > 12 || Math.abs(m.y - inicio.y) > 12) return
                        cajon.apps.lanza(parent.a.id); cajon.lanzada()
                    }
                }
            }

            // Nada encontrado: pasárselo a Alfred.
            Column {
                visible: fila.clase === "pedir"
                y: 14; width: parent.width
                spacing: 12
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: "Ninguna app se llama «" + (fila.modelData.texto || "") + "»."
                    font.family: Tema.fuenteTitulos; font.pixelSize: 16; color: Tema.textoSuave
                }
                Boton {
                    texto: "Pedírselo a Alfred  ›"
                    implicitHeight: 40
                    colorFondo: Tema.tarjetaAlta; colorTexto: Tema.acento
                    onPulsado: cajon.pedirAlfred(fila.modelData.texto || "")
                }
            }
        }
    }

    // Sin ayudante no hay catálogo: se dice con calma, sin rejilla vacía.
    Column {
        visible: !cajon.apps.disponible
        anchors.top: barra.bottom; anchors.topMargin: 60
        width: parent.width
        spacing: 12
        Text {
            text: "Apps"
            font.family: Tema.fuenteTitulos; font.pixelSize: 36; font.weight: Font.Light; font.letterSpacing: -1
            color: Tema.texto
        }
        Text {
            width: parent.width; wrapMode: Text.Wrap
            text: "Aquí aparecen las apps instaladas y las que construya Alfred cuando pocketAlfred es la sesión del teléfono."
            font.family: Tema.fuenteTitulos; font.pixelSize: 16; lineHeight: 1.25
            color: Tema.textoSuave
        }
        Etiqueta { text: "Sin catálogo · falta el ayudante de la sesión"; color: Tema.textoTenue }
        Item { width: 1; height: 24 }
        Row {
            spacing: 10
            Boton {
                texto: "Ajustes  ›"
                implicitHeight: 40
                colorFondo: "transparent"; border.color: Tema.bordeFuerte
                onPulsado: cajon.ajustes()
            }
            Boton {
                texto: "Repetir la bienvenida  ›"
                implicitHeight: 40
                colorFondo: "transparent"; border.color: Tema.bordeFuerte
                onPulsado: cajon.bienvenida()
            }
        }
    }
}
