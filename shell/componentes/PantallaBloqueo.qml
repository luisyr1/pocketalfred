import QtQuick

// Pantalla de bloqueo (la pinta capa.qml, encima de todo). Dos estados:
// - reposo: hora grande, fecha, batería y cuántas tarjetas hay (solo el
//   número: nunca su contenido). Tocar o deslizar hacia arriba pasa a...
// - entrada: teclado numérico propio para el PIN, o "ABC" para escribir una
//   contraseña con el teclado en pantalla (stevia queda por encima de esta capa).
// Lo que se teclea solo sale por la señal clave(); el ayudante lo comprueba
// con PAM y contesta en "estado" (bloqueo.json): comprobando, mal, espera...
// Sin actividad durante 20 s vuelve a reposo y olvida lo tecleado. Con la
// pantalla apagada no acepta toques (en el bolsillo no se teclea nada).
//
// La forma de la clave (estado.forma, docs/SESION.md): si el ayudante sabe
// que es un PIN de N dígitos, se pintan N círculos y se envía sola al teclear
// el último. Si ese intento falla, se borra con una sacudida y se puede seguir
// tecleando con el botón (por si el PIN cambió de longitud). Sin forma, los
// puntos crecen al teclear y se envía con el botón. Si la clave no es
// numérica, se abre directamente la entrada con letras.
//
// confirmar: lo mismo para confirmar la clave desde Ajustes (activar o quitar
// el bloqueo; capa.qml --modo=confirmar): sin reposo y con "Cancelar".
Item {
    id: b
    property var estado: ({})
    property bool confirmar: false
    signal clave(string texto)
    signal cancelar()

    property bool entrando: confirmar
    property bool letras: false
    property string tecleado: ""
    property int enviada: 0           // n del último intento enviado
    property bool ultimoAuto: false   // el último intento salió solo (al completar el PIN)
    property bool manual: false       // tras un fallo automático: se teclea y se envía a mano
    property int vistoAtendida: 0
    property bool numericoElegido: false  // volvió al teclado numérico a mano
    readonly property var forma: estado.forma && estado.forma.longitud > 0 ? estado.forma : null
    readonly property bool auto: !!forma && forma.numerica === true && !manual
    readonly property int longitud: auto ? Math.min(12, forma.longitud) : 0
    property date ahora: new Date()
    readonly property var es: Qt.locale("es_ES")
    readonly property bool apagada: estado.pantalla === "apagada"
    readonly property int atendida: estado.atendida || 0
    readonly property bool comprobando: enviada > atendida || estado.estado === "comprobando"
    readonly property real esperaMs: Math.max(0, (estado.esperaHasta || 0) - ahora.getTime())
    readonly property bool esperando: esperaMs > 0
    readonly property int tarjetas: estado.tarjetas || 0

    enabled: !apagada
    onApagadaChanged: if (apagada) olvida()
    onEstadoChanged: {
        // Respuesta a un intento: si fue mal, se borra lo tecleado (con una
        // sacudida). Un fallo del envío automático deja seguir a mano.
        if (atendida !== vistoAtendida) {
            vistoAtendida = atendida
            if (estado.resultado === "mal" && atendida >= enviada && enviada > 0) {
                campo.text = ""
                tecleado = ""
                if (ultimoAuto) manual = true
                sacudida.restart()
            }
        }
    }
    // Una clave que no es un PIN: directamente con letras.
    onEntrandoChanged: if (entrando) abreLetrasSiHaceFalta()
    onFormaChanged: if (entrando && tecleado === "") abreLetrasSiHaceFalta()
    Component.onCompleted: if (entrando) abreLetrasSiHaceFalta()
    function abreLetrasSiHaceFalta() {
        if (!forma || forma.numerica || letras || numericoElegido) return
        letras = true
        tecleado = ""
        enfocaLetras.restart()
    }
    Timer { id: enfocaLetras; interval: 120; onTriggered: if (b.letras && b.entrando) { campo.forceActiveFocus(); Qt.inputMethod.show() } }

    function olvida() {
        tecleado = ""
        campo.text = ""
        letras = false
        manual = false
        numericoElegido = false
        entrando = confirmar
        campo.focus = false
        Qt.inputMethod.hide()
        if (confirmar) abreLetrasSiHaceFalta()
    }
    function actividad() { inactivo.restart() }
    function envia(solo) {
        const t = letras ? campo.text : tecleado
        if (!t || comprobando || esperando) return
        enviada = enviada + 1
        ultimoAuto = solo === true
        b.clave(t)
        tecleado = ""
        campo.text = ""
    }
    function pulsa(d) {
        actividad()
        if (comprobando || esperando) return
        if (tecleado.length < 64) tecleado += d
        // PIN de longitud conocida: al teclear el último dígito, se envía solo.
        if (auto && tecleado.length === forma.longitud) envia(true)
    }

    Timer { id: inactivo; interval: 20000; running: b.entrando; onTriggered: b.olvida() }
    SequentialAnimation {
        id: sacudida
        loops: 1
        NumberAnimation { target: puntos; property: "desplaza"; to: -14; duration: 50 }
        NumberAnimation { target: puntos; property: "desplaza"; to: 12; duration: 70 }
        NumberAnimation { target: puntos; property: "desplaza"; to: -8; duration: 60 }
        NumberAnimation { target: puntos; property: "desplaza"; to: 5; duration: 50 }
        NumberAnimation { target: puntos; property: "desplaza"; to: 0; duration: 40 }
    }
    Timer {
        interval: b.esperando ? 250 : 1000
        running: !b.apagada; repeat: true; triggeredOnStart: true
        onTriggered: b.ahora = new Date()
    }

    // Fondo opaco dentro de la escena (las capturas no incluyen el color de la ventana).
    Rectangle { anchors.fill: parent; color: Tema.fondo }

    // --- cabecera: estado y batería ------------------------------------------
    Item {
        id: cabecera
        x: Tema.margen; y: Tema.arriba - 4     // debajo de la cámara
        width: parent.width - 2 * Tema.margen; height: 16
        Row {
            spacing: 8
            Rectangle {
                width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                color: b.esperando ? Tema.espera : Tema.acento
            }
            Etiqueta { text: b.confirmar ? "Ajustes · bloqueo" : "Bloqueado"; color: Tema.textoSuave }
        }
        // Confirmar desde Ajustes: se puede cancelar.
        Etiqueta {
            anchors.right: parent.right
            visible: b.confirmar
            text: "Cancelar"
            color: zonaCancelar.pressed ? Tema.texto : Tema.acento
            MouseArea {
                id: zonaCancelar
                anchors.fill: parent; anchors.margins: -16
                onClicked: { b.olvida(); b.cancelar() }
            }
        }
        Etiqueta {
            anchors.right: parent.right
            visible: !!b.estado.bateria && !b.confirmar
            text: b.estado.bateria ? b.estado.bateria.porcentaje + " %" + (b.estado.bateria.cargando ? " · cargando" : "") : ""
            color: Tema.textoSuave
        }
    }

    // --- hora y fecha (grandes en reposo, arriba al teclear) ----------------
    Column {
        id: reloj
        x: Tema.margen
        y: b.entrando ? Tema.arriba + 32 : b.height * 0.22
        Behavior on y { NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } }
        spacing: 6
        Text {
            text: b.ahora.toLocaleTimeString(b.es, "HH:mm")
            font.family: Tema.fuenteTitulos
            font.pixelSize: b.entrando ? 56 : 112
            Behavior on font.pixelSize { NumberAnimation { duration: Tema.medio; easing.type: Easing.OutCubic } }
            font.weight: Font.Light
            font.letterSpacing: b.entrando ? -2 : -5
            color: Tema.texto
        }
        Text {
            text: {
                const t = b.ahora.toLocaleDateString(b.es, "dddd d 'de' MMMM")
                return t.charAt(0).toUpperCase() + t.slice(1)
            }
            font.family: Tema.fuenteTitulos
            font.pixelSize: 18
            color: Tema.textoSuave
        }
    }

    // Tarjetas pendientes: solo cuántas.
    Rectangle {
        id: pendientes
        x: Tema.margen
        y: reloj.y + reloj.height + 28
        visible: !b.entrando && !b.confirmar
        opacity: b.entrando ? 0 : 1
        height: 36; radius: 18
        width: textoPendientes.implicitWidth + 44
        color: "transparent"
        border.color: Tema.borde
        Rectangle {
            x: 16; anchors.verticalCenter: parent.verticalCenter
            width: 6; height: 6; radius: 3
            color: b.tarjetas > 0 ? Tema.acento : Tema.textoTenue
        }
        Etiqueta {
            id: textoPendientes
            x: 30; anchors.verticalCenter: parent.verticalCenter
            text: b.tarjetas === 0 ? "Nada pendiente"
                : b.tarjetas + (b.tarjetas === 1 ? " tarjeta pendiente" : " tarjetas pendientes")
        }
    }

    // --- reposo: tocar o deslizar hacia arriba --------------------------------
    MouseArea {
        anchors.fill: parent
        enabled: !b.entrando
        property real y0: 0
        onPressed: (m) => y0 = m.y
        onReleased: (m) => { b.entrando = true; b.actividad() }
    }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 34
        spacing: 14
        visible: !b.entrando
        Etiqueta { anchors.horizontalCenter: parent.horizontalCenter; text: "Toca o desliza para desbloquear"; color: Tema.textoTenue }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 108; height: 4; radius: 2; color: Tema.linea }
    }

    // --- entrada ---------------------------------------------------------------
    Item {
        id: entrada
        anchors.fill: parent
        visible: b.entrando
        opacity: b.entrando ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tema.rapido } }

        MouseArea { anchors.fill: parent; onPressed: b.actividad() }   // no deja pasar nada

        Text {
            id: titulo
            x: Tema.margen
            y: reloj.y + reloj.height + 34
            text: b.confirmar ? (b.estado.activar ? "Activar el bloqueo" : "Quitar el bloqueo")
                : b.letras ? "Contraseña" : "PIN"
            font.family: Tema.fuenteTitulos
            font.pixelSize: 24
            font.weight: Font.DemiBold
            color: Tema.texto
        }
        Etiqueta {
            id: mensaje
            x: Tema.margen
            anchors.top: titulo.bottom; anchors.topMargin: 10
            width: parent.width - 2 * Tema.margen
            mayusculas: true
            color: b.esperando || b.estado.resultado === "mal" ? Tema.espera : Tema.textoSuave
            text: b.comprobando ? "Comprobando…"
                : b.esperando ? "Demasiados intentos · espera " + Math.ceil(b.esperaMs / 1000) + " s"
                : b.estado.resultado === "mal" ? "No es correcto" + (b.estado.intentos > 1 ? " · " + b.estado.intentos + " intentos" : "")
                : b.manual ? "Teclea la clave entera y pulsa Desbloquear"
                : b.confirmar ? "Tu PIN o contraseña del teléfono, para confirmar"
                : b.letras ? "Escribe tu contraseña de usuario" : "El de tu usuario del teléfono"
        }

        // Puntos del PIN. Con la longitud conocida, un círculo por dígito; sin
        // ella crecen al teclear (sin decir cuántos más allá de 12).
        Row {
            id: puntos
            property real desplaza: 0
            visible: !b.letras
            x: Tema.margen + desplaza
            anchors.top: mensaje.bottom; anchors.topMargin: 26
            spacing: 12
            height: 14
            Repeater {
                model: b.auto ? b.longitud : Math.min(12, b.tecleado.length)
                Rectangle {
                    required property int index
                    width: 14; height: 14; radius: 7
                    color: index < b.tecleado.length ? (b.comprobando ? Tema.textoSuave : Tema.acento) : "transparent"
                    border.color: index < b.tecleado.length ? "transparent" : Tema.linea
                    border.width: 1.5
                }
            }
            // Sin longitud y sin nada tecleado: una raya que dice "aquí".
            Rectangle {
                visible: !b.auto && b.tecleado.length === 0
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 2; radius: 1
                color: Tema.linea
            }
        }

        // Contraseña con letras (stevia aparece al enfocar y queda por encima).
        Rectangle {
            id: marco
            visible: b.letras
            x: Tema.margen
            anchors.top: mensaje.bottom; anchors.topMargin: 18
            width: parent.width - 2 * Tema.margen; height: 56
            radius: Tema.radioCelda
            color: Tema.tarjeta
            border.color: campo.activeFocus ? Tema.bordeFuerte : Tema.borde
            TextInput {
                id: campo
                anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 18
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhHiddenText
                font.family: Tema.fuenteTitulos
                font.pixelSize: 22
                font.letterSpacing: 3
                color: Tema.texto
                enabled: !b.comprobando && !b.esperando
                maximumLength: 256
                onTextEdited: b.actividad()
                onAccepted: b.envia(false)
            }
        }

        // Teclado numérico propio.
        Grid {
            id: teclas
            visible: !b.letras
            columns: 3
            spacing: 14
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: desbloquear.top; anchors.bottomMargin: 22
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "ABC", "0", "⌫"]
                Rectangle {
                    required property string modelData
                    readonly property bool especial: modelData === "ABC" || modelData === "⌫"
                    width: 96; height: 64; radius: 32
                    color: zonaTecla.pressed ? Tema.tarjetaAlta : (especial ? "transparent" : Tema.tarjeta)
                    border.color: especial ? "transparent" : Tema.borde
                    scale: zonaTecla.pressed ? 0.95 : 1
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        font.family: parent.especial ? Tema.fuenteMono : Tema.fuenteTitulos
                        font.pixelSize: parent.especial ? 14 : 26
                        font.letterSpacing: parent.especial ? 1.6 : 0
                        color: parent.especial ? Tema.textoSuave : Tema.texto
                    }
                    MouseArea {
                        id: zonaTecla
                        anchors.fill: parent
                        onClicked: {
                            b.actividad()
                            if (modelData === "⌫") b.tecleado = b.tecleado.slice(0, -1)
                            else if (modelData === "ABC") { b.letras = true; b.tecleado = ""; campo.forceActiveFocus(); Qt.inputMethod.show() }
                            else b.pulsa(modelData)
                        }
                    }
                }
            }
        }

        // Con letras: volver al PIN.
        Etiqueta {
            visible: b.letras
            x: Tema.margen
            anchors.top: marco.bottom; anchors.topMargin: 18
            text: "‹ Teclado numérico"
            color: Tema.textoSuave
            MouseArea {
                anchors.fill: parent; anchors.margins: -12
                onClicked: { b.numericoElegido = true; b.letras = false; campo.text = ""; campo.focus = false; Qt.inputMethod.hide(); b.actividad() }
            }
        }

        // Con la longitud conocida no hace falta (se envía sola): no se pinta,
        // pero sigue ocupando su sitio para que el teclado no se mueva.
        Boton {
            id: desbloquear
            visible: !b.letras
            opacity: b.auto ? 0 : 1
            enabled: !b.auto
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 34
            width: parent.width - 2 * Tema.margen; height: 54
            texto: b.comprobando ? "Comprobando…" : b.confirmar ? "Confirmar" : "Desbloquear"
            colorFondo: b.tecleado.length > 0 && !b.esperando && !b.comprobando ? Tema.acento : Tema.tarjetaAlta
            colorTexto: b.tecleado.length > 0 && !b.esperando && !b.comprobando ? Tema.sobreClaro : Tema.textoTenue
            onPulsado: b.envia(false)
        }
        // Con la longitud conocida, en su sitio: "Comprobando…" mientras tanto.
        Etiqueta {
            visible: b.auto && !b.letras
            anchors.horizontalCenter: desbloquear.horizontalCenter
            anchors.verticalCenter: desbloquear.verticalCenter
            text: b.comprobando ? "Comprobando…" : b.confirmar ? "Se confirma al completarlo" : "Se abre al completarlo"
            color: Tema.textoTenue
        }
    }
}
