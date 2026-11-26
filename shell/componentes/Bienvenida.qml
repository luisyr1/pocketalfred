import QtQuick

// Bienvenida (onboarding): lo primero que ve quien instala pocketAlfred. Siete
// pantallas cortas, una idea en cada una; se avanza tocando "Seguir" o
// deslizando hacia la izquierda, se vuelve deslizando hacia la derecha o con
// "‹ Atrás", y "Saltar" la cierra entera. Ver docs/ONBOARDING.md.
//
//   1 Bienvenida   2 Nombre   3 Cerebro   4 Iniciativa   5 Privacidad
//   6 Voz (pronto) 7 Listo
//
// No escribe ficheros por su cuenta: deja acciones al puente (acciones/*.json,
// como las tarjetas) y el puente guarda persona.json y la marca
// (onboarding.json) en la carpeta de datos, con 600 (nucleo/onboarding.py).
// El estado de los cerebros lo deja el puente en bienvenida.json. Nunca pide
// ni maneja contraseñas, claves o tokens: para un cerebro sin sesión enseña la
// orden que la persona ejecuta ella misma en un terminal.
Item {
    id: b
    property string carpetaDatos: ""      // file:///…/pocketalfred
    property string carpetaPuente: ""     // file:///…/run/pocketalfred
    property string estadoPuente: ""      // puente.estado
    signal terminada(string pedir)
    signal actividad()

    readonly property int total: 7
    // Primera petición que se propone al terminar (la demostración de DISENO.md).
    readonly property string sugerencia: "Mañana vuelo a Oslo a las 7:05"
    readonly property var titulos: ["Bienvenida", "Nombre", "Cerebro", "Iniciativa", "Privacidad", "Voz", "Listo"]
    property bool abierta: false
    property int paso: 0
    property real posBase: 0
    property real arrastre: 0
    readonly property real pos: posBase - arrastre / Math.max(1, width)

    // Lo que se elige.
    property string nombre: ""
    property string iniciativa: "equilibrada"
    // Lo que dice el puente (bienvenida.json).
    property var cerebros: []
    property string cerebrosEstado: "sin consultar"
    property string cerebrosError: ""
    property bool simulado: false
    property var uso: null
    property string seleccion: ""
    property int consultaVista: -1

    readonly property var cerebroActual: {
        for (let i = 0; i < cerebros.length; i++) if (cerebros[i].actual) return cerebros[i]
        return null
    }
    readonly property bool algunoConSesion: {
        for (let i = 0; i < cerebros.length; i++) if (cerebros[i].sesion === "con") return true
        return false
    }

    visible: opacity > 0.01
    opacity: 0
    enabled: abierta

    // --- abrir y cerrar -------------------------------------------------------
    function abre(n) {
        paso = Math.max(0, Math.min(total - 1, n || 0))
        anim.stop(); posBase = paso; arrastre = 0
        abierta = true
        cierre.stop()
        opacity = 1; escalaSalida = 1
        leePersona()
        consulta()
        if (paso === 1) enfocar.restart()
    }
    property real escalaSalida: 1
    ParallelAnimation {
        id: cierre
        NumberAnimation { target: b; property: "opacity"; to: 0; duration: 420; easing.type: Easing.InCubic }
        NumberAnimation { target: b; property: "escalaSalida"; to: 1.04; duration: 420; easing.type: Easing.InCubic }
    }
    function termina(saltada, pedir) {
        if (!abierta) return
        suelta()
        accion({ accion: "onboarding", saltada: saltada, nombre: nombre.trim(), iniciativa: iniciativa,
                 cerebro: cerebroActual ? cerebroActual.id : "" })
        console.info("bienvenida", saltada ? "saltada" : "terminada")
        abierta = false
        cierre.start()
        b.terminada(pedir || "")
    }

    // --- pasos ----------------------------------------------------------------
    NumberAnimation { id: anim; target: b; property: "posBase"; duration: 420; easing.type: Easing.OutCubic }
    function irA(n) {
        n = Math.max(0, Math.min(total - 1, n))
        if (n !== 1) suelta()
        const desde = pos
        anim.stop()
        arrastre = 0
        posBase = desde
        paso = n
        anim.from = desde; anim.to = n
        anim.start()
        if (n === 1) enfocar.restart()
        if (n === 2 && cerebrosEstado !== "consultando" && cerebrosEstado !== "listo") consulta()
        b.actividad()
    }
    function siguiente() { if (paso < total - 1) irA(paso + 1); else termina(false, "") }
    function atras() { if (paso > 0) irA(paso - 1) }

    // El teclado en pantalla solo en el paso del nombre.
    Timer { id: enfocar; interval: 460; onTriggered: if (b.abierta && b.paso === 1) campoNombre.forceActiveFocus() }
    function suelta() { if (campoNombre.activeFocus) { campoNombre.focus = false; Qt.inputMethod.hide() } }

    // --- puente ---------------------------------------------------------------
    function accion(obj) {
        const id = "bv-" + Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e6).toString(36)
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.status !== 0 && xhr.status !== 200) console.warn("bienvenida: no pude dejar", obj.accion, "al puente")
        }
        xhr.open("PUT", carpetaPuente + "/acciones/" + id + ".json")
        xhr.send(JSON.stringify(Object.assign({ id: id }, obj)))
    }
    function consulta() {
        cerebrosEstado = "consultando"
        accion({ accion: "cerebros" })
        sondeo.restart()
    }
    function usa(c) {
        seleccion = c.id
        if (c.actual) return
        if (c.sesion !== "con") return          // se despliega la orden de inicio de sesión
        uso = { cerebro: c.id, estado: "cambiando" }
        accion({ accion: "usar_cerebro", cerebro: c.id })
        sondeo.restart()
    }
    function leeEstado() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let e = null
            try { e = JSON.parse(xhr.responseText) } catch (err) { e = null }
            if (!e) return
            b.simulado = e.simulado === true
            if (e.cerebros_estado === "listo" || e.cerebros_estado === "error") {
                b.cerebros = e.cerebros || []
                b.cerebrosError = e.error || ""
                b.cerebrosEstado = e.cerebros_estado
            }
            if (e.uso && (!b.uso || b.uso.estado === "cambiando" || b.uso.cerebro !== e.uso.cerebro))
                b.uso = e.uso
        }
        xhr.open("GET", carpetaPuente + "/bienvenida.json")
        xhr.send()
    }
    Timer {
        id: sondeo
        interval: 600; repeat: true
        running: b.abierta && (b.cerebrosEstado === "consultando" || (b.uso !== null && b.uso.estado === "cambiando"))
        onTriggered: b.leeEstado()
    }
    function leePersona() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let p = null
            try { p = JSON.parse(xhr.responseText) } catch (err) { p = null }
            if (!p) return
            if (typeof p.nombre === "string" && !b.nombre) b.nombre = p.nombre
            if (["pregunta", "equilibrada", "autonoma"].indexOf(p.iniciativa) >= 0) b.iniciativa = p.iniciativa
        }
        xhr.open("GET", carpetaDatos + "/persona.json")
        xhr.send()
    }

    // --- dibujo ---------------------------------------------------------------
    readonly property real m: Tema.margen + 4

    Rectangle { anchors.fill: parent; color: Tema.fondo }
    // Nada de lo de debajo recibe toques mientras está abierta.
    MouseArea { anchors.fill: parent; onPressed: b.actividad() }

    Item {
        id: escena
        anchors.fill: parent
        transform: Scale { origin.x: escena.width / 2; origin.y: escena.height / 2; xScale: b.escalaSalida; yScale: b.escalaSalida }

        // Progreso: un segmento por paso. "Saltar" a la derecha.
        Row {
            id: progreso
            x: b.m; y: Tema.arriba + 2      // debajo de la cámara (Tema.arriba)
            spacing: 5
            readonly property real anchoSeg: (b.width - 2 * b.m - saltar.width - 18 - spacing * (b.total - 1)) / b.total
            Repeater {
                model: b.total
                delegate: Rectangle {
                    required property int index
                    width: progreso.anchoSeg; height: 3; radius: 1.5
                    color: Tema.borde
                    Rectangle {
                        height: parent.height; radius: parent.radius
                        width: parent.width * Math.max(0, Math.min(1, b.pos - index + 1))
                        color: index <= b.paso ? Tema.acento : Tema.linea
                    }
                }
            }
        }
        Text {
            id: saltar
            anchors.right: parent.right; anchors.rightMargin: b.m
            anchors.verticalCenter: progreso.verticalCenter
            text: "Saltar"
            visible: b.paso < b.total - 1
            font.family: Tema.fuenteMono; font.pixelSize: 12; font.letterSpacing: 1.4
            font.capitalization: Font.AllUppercase
            color: zonaSaltar.pressed ? Tema.texto : Tema.textoSuave
            MouseArea { id: zonaSaltar; anchors.fill: parent; anchors.margins: -14; onClicked: b.termina(true, "") }
        }
        // Paso y su nombre, en mono.
        Row {
            x: b.m; y: Tema.arriba + 26
            spacing: 10
            Text {
                text: ("0" + (b.paso + 1)).slice(-2) + " / 0" + b.total
                font.family: Tema.fuenteMono; font.pixelSize: 11; font.letterSpacing: 1.6
                color: Tema.acento
            }
            Text {
                text: b.titulos[b.paso]
                font.family: Tema.fuenteMono; font.pixelSize: 11; font.letterSpacing: 1.6
                font.capitalization: Font.AllUppercase
                color: Tema.textoTenue
            }
        }

        // Zona de las hojas: sigue al dedo en horizontal.
        Item {
            id: hojas
            x: 0; y: Tema.arriba + 64
            width: parent.width
            height: barra.y - y - 12
            clip: true

            DragHandler {
                id: arrastrar
                target: null
                yAxis.enabled: false
                onTranslationChanged: {
                    if (!active) return
                    let dx = translation.x
                    // Resistencia en los extremos.
                    if ((b.paso === 0 && dx > 0) || (b.paso === b.total - 1 && dx < 0)) dx *= 0.25
                    b.arrastre = dx
                }
                onActiveChanged: {
                    if (active) { anim.stop(); b.suelta(); b.actividad(); return }
                    const v = centroid.velocity.x
                    const umbral = b.width * 0.18
                    if ((b.arrastre < -umbral || v < -600) && b.paso < b.total - 1) b.irA(b.paso + 1)
                    else if ((b.arrastre > umbral || v > 600) && b.paso > 0) b.irA(b.paso - 1)
                    else b.irA(b.paso)
                }
            }

            // ---- 1. Bienvenida -----------------------------------------------
            Hoja {
                indice: 0
                Orbe {
                    id: orbeGrande
                    x: -10; y: 6
                    width: 168; height: 168
                    activo: b.abierta && Math.abs(b.pos) < 0.5
                }
                Column {
                    y: orbeGrande.y + orbeGrande.height + 30
                    width: parent.width
                    spacing: 18
                    Titular { text: "Hola.\nSoy Alfred." }
                    Cuerpo {
                        text: "Este teléfono soy yo: no buscas apps, me pides lo que necesitas y lo preparo, en tarjetas o haciéndolo. "
                            + "Si veo algo útil te aviso, y lo que sale del teléfono te lo pregunto antes."
                    }
                }
                Etiqueta {
                    anchors.bottom: parent.bottom
                    text: "Seis pantallas cortas · desliza o toca Seguir"
                    color: Tema.textoTenue
                }
            }

            // ---- 2. Nombre -----------------------------------------------------
            Hoja {
                indice: 1
                Column {
                    width: parent.width
                    spacing: 18
                    Titular { text: "¿Cómo te llamo?" }
                    Item { width: 1; height: 18 }
                    Item {
                        width: parent.width; height: 60
                        TextInput {
                            id: campoNombre
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.bottom: subrayado.top; anchors.bottomMargin: 10
                            text: b.nombre
                            onTextChanged: if (text !== b.nombre) b.nombre = text
                            maximumLength: 40
                            font.family: Tema.fuenteTitulos; font.pixelSize: 34; font.weight: Font.Light
                            color: Tema.texto
                            selectionColor: Tema.acento; selectedTextColor: Tema.sobreClaro
                            cursorDelegate: Rectangle { width: 2; color: Tema.acento; visible: campoNombre.activeFocus }
                            inputMethodHints: Qt.ImhNoPredictiveText
                            clip: true
                            onAccepted: b.siguiente()
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Tu nombre o un apodo"
                                visible: !campoNombre.text && !campoNombre.preeditText
                                font: campoNombre.font
                                color: Tema.textoTenue
                            }
                        }
                        Rectangle {
                            id: subrayado
                            anchors.bottom: parent.bottom
                            width: parent.width; height: 2; radius: 1
                            color: campoNombre.activeFocus ? Tema.acento : Tema.linea
                            Behavior on color { ColorAnimation { duration: Tema.rapido } }
                        }
                    }
                    Text {
                        width: parent.width
                        text: b.nombre.trim() ? "→  «Hecho, " + b.nombre.trim() + ". Te lo he dejado en Inicio.»" : " "
                        elide: Text.ElideRight
                        font.family: Tema.fuenteMono; font.pixelSize: 13
                        color: Tema.acento
                        opacity: b.nombre.trim() ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Tema.rapido } }
                    }
                    Cuerpo {
                        tamano: 16
                        text: "Opcional. Se guarda en el teléfono; el cerebro lo verá cuando hables conmigo, para llamarte así."
                    }
                }
            }

            // ---- 3. Cerebro ----------------------------------------------------
            Hoja {
                indice: 2
                Flickable {
                    anchors.fill: parent
                    contentHeight: columnaCerebro.height + 20
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    Column {
                        id: columnaCerebro
                        width: parent.width
                        spacing: 16
                        Titular { text: "¿Quién piensa\npor mí?" }
                        Cuerpo {
                            tamano: 16
                            text: "No ejecuto el modelo aquí: lo pone una suscripción tuya. Elige el de por defecto; se cambia cuando quieras."
                        }
                        Etiqueta {
                            visible: b.simulado
                            text: "Datos de prueba · modo simulado"
                            color: Tema.espera
                        }
                        // Mientras se consulta, o si no se puede.
                        Row {
                            visible: b.cerebrosEstado !== "listo"
                            spacing: 10
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7; height: 7; radius: 3.5
                                color: b.cerebrosEstado === "error" ? Tema.espera : Tema.acento
                                SequentialAnimation on opacity {
                                    running: b.abierta && b.paso === 2 && b.cerebrosEstado === "consultando"
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.25; duration: 600 }
                                    NumberAnimation { to: 1; duration: 600 }
                                }
                            }
                            Text {
                                width: columnaCerebro.width - 20
                                wrapMode: Text.Wrap
                                font.family: Tema.fuenteTitulos; font.pixelSize: 15
                                color: Tema.textoSuave
                                text: b.cerebrosEstado === "error"
                                      ? (b.cerebrosError === "sin_hermes"
                                         ? "No encuentro Hermes, el núcleo. Instálalo (instalar/02-hermes.sh) y vuelve a comprobar."
                                         : b.cerebrosError === "tiempo" ? "Hermes tarda demasiado en contestar."
                                         : "No he podido mirar los cerebros.")
                                      : b.estadoPuente === "sin puente"
                                        ? "Sin el puente con el núcleo no puedo mirarlo. Elígelo luego con pocketalfred-cerebro."
                                        : "Mirando qué cerebros tienen sesión…"
                            }
                        }
                        Repeater {
                            model: b.cerebrosEstado === "listo" ? b.cerebros : []
                            delegate: FilaCerebro {
                                required property var modelData
                                width: columnaCerebro.width
                                c: modelData
                                elegido: b.seleccion === modelData.id || (b.seleccion === "" && modelData.actual === true)
                                cambiando: b.uso !== null && b.uso.cerebro === modelData.id && b.uso.estado === "cambiando"
                                onTocada: { b.usa(modelData); b.actividad() }
                                onComprobar: b.consulta()
                            }
                        }
                        Boton {
                            visible: b.cerebrosEstado === "error" || (b.cerebrosEstado === "listo" && !b.algunoConSesion)
                            texto: "Comprobar de nuevo"
                            implicitHeight: 42
                            colorFondo: "transparent"; border.color: Tema.bordeFuerte
                            onPulsado: b.consulta()
                        }
                    }
                }
            }

            // ---- 4. Iniciativa -------------------------------------------------
            Hoja {
                indice: 3
                Column {
                    width: parent.width
                    spacing: 12
                    Titular { text: "¿Cuánta iniciativa\ntomo?" }
                    Item { width: 1; height: 4 }
                    Opcion {
                        valor: "pregunta"
                        titulo: "Pregunto casi todo"
                        ejemplo: "Veo tu vuelo en un correo y te pregunto: «¿Te lo dejo en Inicio?»"
                    }
                    Opcion {
                        valor: "equilibrada"
                        titulo: "Equilibrado"
                        marca: "Recomendado"
                        ejemplo: "Dejo el vuelo en Inicio yo solo. Para contestar a la aerolínea, te enseño el borrador y espero tu sí."
                    }
                    Opcion {
                        valor: "autonoma"
                        titulo: "Más por mi cuenta"
                        ejemplo: "Además preparo la respuesta, ordeno tu día y te hago una cuenta atrás, con punto de restauración. Te lo cuento después."
                    }
                    Item { width: 1; height: 4 }
                    Row {
                        width: parent.width
                        spacing: 12
                        Candado { anchors.top: parent.top; anchors.topMargin: 2 }
                        Text {
                            width: parent.width - 28
                            wrapMode: Text.Wrap
                            font.family: Tema.fuenteTitulos; font.pixelSize: 15; lineHeight: 1.2
                            color: Tema.texto
                            text: "Con cualquier nivel, lo que sale del teléfono, cuesta dinero o borra te lo pregunto siempre."
                        }
                    }
                }
            }

            // ---- 5. Privacidad -------------------------------------------------
            Hoja {
                indice: 4
                Column {
                    width: parent.width
                    spacing: 22
                    Titular { text: "Qué sale\ny qué no" }
                    Bloque {
                        color: Tema.acento
                        cabecera: "Se queda en el teléfono"
                        texto: "Tarjetas, Tu día, lo que conservas o descartas y lo que aprendo de ello. Nada de eso va a ningún repositorio ni a terceros."
                    }
                    Bloque {
                        color: Tema.texto
                        cabecera: "Viaja a " + (b.cerebroActual ? b.cerebroActual.nombre : "el proveedor del cerebro")
                        texto: "Lo que me pides y lo necesario para responder: la conversación, tu nombre si lo uso y lo que consulte para ti."
                    }
                    Bloque {
                        color: Tema.espera
                        cabecera: "Lo ajeno, por un lector aislado"
                        texto: "Correos, mensajes y webs los lee antes un lector sin herramientas. A mí me llega su resumen: un correo no puede darme órdenes."
                    }
                }
            }

            // ---- 6. Voz ----------------------------------------------------------
            Hoja {
                indice: 5
                Orbe {
                    id: orbeQuieto
                    x: -10; y: 6
                    width: 168; height: 168
                    activo: false
                    color: Tema.linea
                }
                Column {
                    y: orbeQuieto.y + orbeQuieto.height + 30
                    width: parent.width
                    spacing: 18
                    Rectangle {
                        width: pronto.implicitWidth + 24; height: 26; radius: 13
                        color: "transparent"; border.color: Tema.acento
                        Etiqueta { id: pronto; anchors.centerIn: parent; text: "Pronto"; color: Tema.acento }
                    }
                    Titular { text: "También\npor voz." }
                    Cuerpo {
                        text: "El audio de este teléfono aún no funciona en postmarketOS. Cuando funcione, me hablarás y te contestaré, "
                            + "y tu voz se reconocerá aquí mismo, sin salir del teléfono. Mientras, escríbeme."
                    }
                }
                Etiqueta {
                    anchors.bottom: parent.bottom
                    text: "Nada que configurar todavía"
                    color: Tema.textoTenue
                }
            }

            // ---- 7. Listo --------------------------------------------------------
            Hoja {
                indice: 6
                Column {
                    width: parent.width
                    spacing: 18
                    Titular {
                        text: "Listo" + (b.nombre.trim() ? ",\n" + b.nombre.trim() + "." : ".")
                        font.pixelSize: 52
                    }
                    Cuerpo { tamano: 18; text: "Prueba a pedirme algo así:" }
                    Rectangle {
                        id: tarjetaSugerencia
                        width: parent.width
                        height: textoSugerencia.implicitHeight + 44
                        radius: Tema.radioTarjeta
                        color: zonaSugerencia.pressed ? Tema.tarjetaAlta : Tema.tarjeta
                        border.color: Tema.acento
                        Text {
                            id: textoSugerencia
                            x: 22; y: 22
                            width: parent.width - 44 - 50
                            wrapMode: Text.Wrap
                            text: b.sugerencia
                            font.family: Tema.fuenteTitulos; font.pixelSize: 22; lineHeight: 1.15
                            color: Tema.texto
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40; height: 40; radius: 20
                            color: Tema.acento
                            Text { anchors.centerIn: parent; text: "↑"; font.pixelSize: 19; font.bold: true; color: Tema.sobreClaro }
                        }
                        MouseArea { id: zonaSugerencia; anchors.fill: parent; onClicked: b.termina(false, textoSugerencia.text) }
                    }
                    Cuerpo {
                        tamano: 15
                        text: "Te dejo una tarjeta con el vuelo y lo apunto en Tu día. Lo que quieras conservar, deslízalo a la derecha; lo que no, a la izquierda."
                    }
                    Row {
                        visible: b.cerebrosEstado === "listo" && !b.algunoConSesion
                        width: parent.width
                        spacing: 10
                        Rectangle { anchors.top: parent.top; anchors.topMargin: 6; width: 7; height: 7; radius: 3.5; color: Tema.espera }
                        Text {
                            width: parent.width - 20
                            wrapMode: Text.Wrap
                            font.family: Tema.fuenteTitulos; font.pixelSize: 15
                            color: Tema.espera
                            text: "Antes, inicia sesión en un cerebro (paso 3): sin él no puedo contestarte."
                        }
                    }
                }
                Etiqueta {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Para repetir esto: Apps › Bienvenida"
                    color: Tema.textoTenue
                }
            }
        }

        // Atrás y Seguir.
        Item {
            id: barra
            x: b.m; width: parent.width - 2 * b.m
            height: 56
            y: parent.height - height - 30
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "‹  Atrás"
                opacity: b.paso > 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tema.rapido } }
                font.family: Tema.fuenteTitulos; font.pixelSize: 16
                color: zonaAtras.pressed ? Tema.texto : Tema.textoSuave
                MouseArea { id: zonaAtras; anchors.fill: parent; anchors.margins: -16; enabled: b.paso > 0; onClicked: b.atras() }
            }
            Boton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 56
                implicitWidth: 168
                colorFondo: Tema.acento
                colorTexto: Tema.sobreClaro
                texto: b.paso === b.total - 1 ? "Empezar" : "Seguir  →"
                onPulsado: b.siguiente()
            }
        }
    }

    // --- piezas -----------------------------------------------------------------
    // Una hoja por paso: se desplaza y se desvanece según su distancia al paso
    // que se ve (sigue al dedo).
    component Hoja: Item {
        required property int indice
        readonly property real d: indice - b.pos
        x: b.m + d * 90
        width: b.width - 2 * b.m
        height: parent ? parent.height : 0
        opacity: Math.max(0, 1 - Math.abs(d) * 1.6)
        visible: Math.abs(d) < 0.7
        enabled: Math.abs(d) < 0.1
    }
    component Titular: Text {
        width: parent ? parent.width : 0
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos
        font.pixelSize: 44
        font.weight: Font.Light
        font.letterSpacing: -1.2
        lineHeight: 0.98
        color: Tema.texto
    }
    component Cuerpo: Text {
        property int tamano: 20
        width: parent ? parent.width : 0
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos
        font.pixelSize: tamano
        lineHeight: 1.28
        color: Tema.textoSuave
    }
    // Opción de iniciativa: tarjeta que se elige con un toque.
    component Opcion: Rectangle {
        id: op
        required property string valor
        required property string titulo
        required property string ejemplo
        property string marca: ""
        readonly property bool elegida: b.iniciativa === valor
        width: parent ? parent.width : 0
        height: colOp.implicitHeight + 32
        radius: Tema.radioTarjeta - 4
        color: elegida ? Tema.tarjetaAlta : (zonaOp.pressed ? Tema.tarjeta : "transparent")
        border.color: elegida ? Tema.acento : Tema.borde
        border.width: elegida ? 1.5 : 1
        Behavior on color { ColorAnimation { duration: Tema.rapido } }
        Rectangle {
            x: 18; y: 20
            width: 18; height: 18; radius: 9
            color: "transparent"
            border.color: op.elegida ? Tema.acento : Tema.linea; border.width: 1.5
            Rectangle {
                anchors.centerIn: parent
                width: 8; height: 8; radius: 4
                color: Tema.acento
                scale: op.elegida ? 1 : 0
                Behavior on scale { NumberAnimation { duration: Tema.rapido; easing.type: Easing.OutBack } }
            }
        }
        Column {
            id: colOp
            x: 50; y: 16
            width: op.width - 50 - 18
            spacing: 6
            Row {
                spacing: 10
                Text {
                    text: op.titulo
                    font.family: Tema.fuenteTitulos; font.pixelSize: 18; font.weight: Font.DemiBold
                    color: Tema.texto
                }
                Etiqueta {
                    visible: op.marca !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: op.marca
                    color: Tema.acento
                    font.pixelSize: 10
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: op.ejemplo
                font.family: Tema.fuenteTitulos; font.pixelSize: 14; lineHeight: 1.22
                color: Tema.textoSuave
            }
        }
        MouseArea { id: zonaOp; anchors.fill: parent; onClicked: { b.iniciativa = op.valor; b.actividad() } }
    }
    // Bloque de privacidad: raya de color, cabecera en mono y texto.
    component Bloque: Item {
        id: bl
        property color color
        property string cabecera
        property string texto
        width: parent ? parent.width : 0
        height: colBl.implicitHeight
        Rectangle { width: 2; height: parent.height; radius: 1; color: bl.color }
        Column {
            id: colBl
            x: 18; width: bl.width - 18
            spacing: 8
            Etiqueta { width: parent.width; elide: Text.ElideRight; text: bl.cabecera; color: bl.color }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: bl.texto
                font.family: Tema.fuenteTitulos; font.pixelSize: 16; lineHeight: 1.25
                color: Tema.textoSuave
            }
        }
    }
    // Candado dibujado (sin fuentes de iconos).
    component Candado: Item {
        width: 16; height: 18
        Rectangle { x: 3; y: 0; width: 10; height: 12; radius: 5; color: "transparent"; border.color: Tema.acento; border.width: 1.5 }
        Rectangle { x: 0; y: 7; width: 16; height: 11; radius: 3; color: Tema.acento }
    }
}
