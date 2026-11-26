import QtQuick

// Ajustes de pocketAlfred: una hoja encima de Inicio (como el archivo). Se
// abre desde el cajón (sección pocketAlfred), tocando la línea de estado de
// Inicio o pidiéndoselo a Alfred ("abre los ajustes"). Ver docs/AJUSTES.md.
//
// El shell no escribe ficheros ni ejecuta nada: cada cambio es una acción
// para el puente (acciones/*.json). Lo de la sesión (sesion.conf, bloqueo,
// brillo) lo pasa el puente al ayudante, que escribe sesion.conf y publica el
// resultado en sistema.json ("sesion"); lo de Alfred y los datos lo atiende
// el puente (ajustes.json, persona.json). Nunca pide ni maneja aquí el PIN o
// la contraseña: para activar o quitar el bloqueo, la clave se teclea en la
// capa de sistema del ayudante (capa.qml --modo=confirmar).
Item {
    id: aj
    required property Sistema sistema
    property string carpetaPuente: ""     // file:///…/run/pocketalfred
    property string carpetaDatos: ""      // file:///…/pocketalfred
    property bool abierta: false
    signal volver()
    signal actividad()
    signal bienvenida()

    // --- estado de la sesión (sistema.json) ------------------------------------
    readonly property var ses: sistema.sesion
    readonly property var conf: ses && ses.conf ? ses.conf : null
    readonly property bool hayAyudante: conf !== null
    // Lo que se acaba de tocar, hasta que el ayudante contesta (o pasan 6 s).
    property var propuesto: ({})
    function valor(clave) {
        if (propuesto[clave] !== undefined) return propuesto[clave].valor
        return conf ? conf[clave] : undefined
    }
    property string avisoBloqueo: ""
    property string idBloqueo: ""
    onSesChanged: {
        const u = ses && ses.ultimo
        if (!u || !u.id) return
        if (propuesto[u.clave] !== undefined && propuesto[u.clave].id === u.id) {
            const p = Object.assign({}, propuesto); delete p[u.clave]; propuesto = p
        }
        if (u.id === idBloqueo) {
            idBloqueo = ""
            avisoBloqueo = u.resultado === "hecho" ? ""
                : u.resultado === "cancelado" ? "Cancelado: el bloqueo no ha cambiado."
                : u.resultado === "no_disponible" ? "No se puede activar aquí: " + (ses.falta || []).join(", ") + "."
                : "No he podido cambiarlo (" + u.resultado + ")."
        }
    }
    Timer {
        id: caduca; interval: 6000
        onTriggered: aj.propuesto = ({})
    }

    // --- lo del puente (ajustes.json, bienvenida.json, persona.json) ----------
    property var datos: null              // ajustes.json -> datos
    property var acerca: null             // ajustes.json -> acerca
    property var ultimoPuente: null
    property string nombre: ""
    property string iniciativa: "equilibrada"
    property var cerebros: []
    property string cerebrosEstado: "sin consultar"
    property var uso: null
    property string seleccion: ""
    property string confirmaBorrar: ""    // "archivo" | "aprendido" mientras se confirma
    readonly property var cerebroActual: {
        for (let i = 0; i < cerebros.length; i++) if (cerebros[i].actual) return cerebros[i]
        return null
    }

    function abre() {
        abierta = true
        confirmaBorrar = ""
        avisoBloqueo = ""
        seleccion = ""
        accion({ accion: "ajustes" })
        leePersona()
        lee("bienvenida.json", aplicaCerebros)
        lista.contentY = 0
    }
    function bajaDePrueba(px) { bajar.px = px; bajar.restart() }
    Timer { id: bajar; property real px: 0; interval: 900; onTriggered: lista.contentY = Math.min(px, Math.max(0, lista.contentHeight - lista.height)) }
    function cierra() {
        abierta = false
        Qt.inputMethod.hide()
        campoNombre.focus = false
    }

    function nuevoId() { return "aj-" + Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e6).toString(36) }
    function accion(obj) {
        const id = nuevoId()
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status !== 0 && xhr.status !== 200)
                console.warn("ajustes: no pude dejar", obj.accion, "al puente")
        }
        xhr.open("PUT", carpetaPuente + "/acciones/" + id + ".json")
        xhr.send(JSON.stringify(Object.assign({ id: id, peticion: id }, obj)))
        console.info("ajustes:", obj.accion, obj.clave || "")
        aj.actividad()
        return id
    }
    // Un ajuste de sesion.conf (lo escribe el ayudante).
    function ajusta(clave, v) {
        const id = accion({ accion: "ajuste", clave: clave, valor: v })
        const p = Object.assign({}, propuesto); p[clave] = { valor: v, id: id }; propuesto = p
        caduca.restart()
    }
    function cambiaBloqueo(activar) {
        avisoBloqueo = ""
        idBloqueo = accion({ accion: "confirmar_bloqueo", activar: activar })
    }
    function lee(nombre, al) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let d = null
            try { d = JSON.parse(xhr.responseText) } catch (e) { d = null }
            if (d) al(d)
        }
        xhr.open("GET", (nombre === "persona.json" ? carpetaDatos : carpetaPuente) + "/" + nombre)
        xhr.send()
    }
    function aplicaAjustes(d) {
        if (d.version !== 1) return
        datos = d.datos || null
        acerca = d.acerca || null
        ultimoPuente = d.ultimo || null
    }
    function aplicaCerebros(e) {
        if (e.cerebros_estado === "listo" || e.cerebros_estado === "error") {
            cerebros = e.cerebros || []
            cerebrosEstado = e.cerebros_estado
        }
        if (e.uso && (!uso || uso.estado === "cambiando" || uso.cerebro !== e.uso.cerebro)) uso = e.uso
    }
    function leePersona() {
        lee("persona.json", function(p) {
            if (typeof p.nombre === "string") { aj.nombre = p.nombre; campoNombre.text = p.nombre }
            if (["pregunta", "equilibrada", "autonoma"].indexOf(p.iniciativa) >= 0) aj.iniciativa = p.iniciativa
        })
    }
    function guardaPersona(nombreNuevo, iniciativaNueva) {
        nombre = nombreNuevo.trim()
        iniciativa = iniciativaNueva
        accion({ accion: "persona", nombre: nombre, iniciativa: iniciativa })
    }
    function consultaCerebros() {
        cerebrosEstado = "consultando"
        accion({ accion: "cerebros" })
    }
    function usaCerebro(c) {
        uso = { cerebro: c.id, estado: "cambiando" }
        accion({ accion: "usar_cerebro", cerebro: c.id })
    }
    // Mientras está abierta se relee lo del puente (ajustes.json es pequeño).
    Timer {
        interval: 700; repeat: true
        running: aj.abierta
        onTriggered: {
            aj.lee("ajustes.json", aj.aplicaAjustes)
            if (aj.cerebrosEstado === "consultando" || (aj.uso && aj.uso.estado === "cambiando"))
                aj.lee("bienvenida.json", aj.aplicaCerebros)
        }
    }

    // --- dibujo ------------------------------------------------------------------
    Rectangle {
        x: -Tema.margen; y: -Tema.arriba - 12
        width: parent.width + 2 * Tema.margen; height: parent.height + Tema.arriba + 20
        color: Tema.fondo
    }
    MouseArea { anchors.fill: parent; onPressed: (m) => { m.accepted = false; aj.actividad() } }

    Item {
        id: barra
        width: parent.width; height: 44
        Boton {
            texto: "‹  Inicio"
            implicitHeight: 40
            colorFondo: "transparent"
            border.color: Tema.bordeFuerte
            anchors.verticalCenter: parent.verticalCenter
            onPulsado: aj.volver()
        }
        Etiqueta {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: aj.hayAyudante ? "De pocketAlfred" : "Sin ayudante de la sesión"
            color: Tema.textoTenue
        }
    }

    Flickable {
        id: lista
        anchors.top: barra.bottom; anchors.topMargin: 10
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        contentHeight: columna.height + 30
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2500
        maximumFlickVelocity: 4000
        onMovementStarted: { aj.actividad(); if (campoNombre.activeFocus) { campoNombre.focus = false; Qt.inputMethod.hide() } }

        Column {
            id: columna
            width: parent.width
            spacing: 28

            Text {
                text: "Ajustes"
                font.family: Tema.fuenteTitulos; font.pixelSize: 36; font.weight: Font.Light; font.letterSpacing: -1
                color: Tema.texto
            }

            // Lo que solo cambia al volver a entrar en la sesión.
            Aviso {
                visible: aj.hayAyudante && (aj.ses.pendientes || []).length > 0
                color: Tema.espera
                text: "Se aplica al volver a entrar en la sesión: " + (aj.ses && aj.ses.pendientes ? aj.ses.pendientes.map(aj.nombreClave).join(", ") : "") + "."
            }

            // ---- Bloqueo ---------------------------------------------------------
            Seccion {
                titulo: "Bloqueo"
                Fila {
                    titulo: "Bloqueo de pantalla"
                    detalle: aj.ses && aj.ses.confirmando ? "Esperando tu clave…"
                           : !aj.hayAyudante ? "Solo en la sesión pocketAlfred del teléfono"
                           : aj.valor("bloqueo") ? "Con tu PIN o contraseña al encender"
                           : aj.ses.bloqueoPosible ? "Sin bloqueo: quien coja el teléfono entra"
                           : "Falta " + (aj.ses.falta || []).join(", ")
                    Interruptor {
                        encendido: aj.valor("bloqueo") === true
                        activo: aj.hayAyudante && !aj.ses.confirmando && (aj.valor("bloqueo") === true || aj.ses.bloqueoPosible)
                        onCambia: aj.cambiaBloqueo(!encendido)
                    }
                }
                Aviso {
                    visible: aj.avisoBloqueo !== ""
                    color: Tema.espera
                    text: aj.avisoBloqueo
                }
                Fila {
                    titulo: "Apagar la pantalla"
                    detalle: "Sin tocarla"
                    columna: true
                    Chips {
                        activo: aj.hayAyudante
                        opciones: aj.opcionesApagar(aj.valor("apagar_tras"))
                        actual: aj.valor("apagar_tras")
                        onElige: (v) => aj.ajusta("apagar_tras", v)
                    }
                }
                Fila {
                    titulo: "Un toque enciende"
                    detalle: "Si no, solo el botón de encendido"
                    Interruptor {
                        encendido: aj.valor("toque_enciende") === true
                        activo: aj.hayAyudante
                        onCambia: aj.ajusta("toque_enciende", !encendido)
                    }
                }
                Fila {
                    titulo: "Desbloquear al completar el PIN"
                    detalle: "Recuerda cuántos dígitos tiene; nunca el PIN"
                    Interruptor {
                        encendido: aj.valor("pin_auto") === true
                        activo: aj.hayAyudante
                        onCambia: aj.ajusta("pin_auto", !encendido)
                    }
                }
                Item {
                    visible: aj.valor("bloqueo") === true
                    width: parent.width; height: 56
                    Boton {
                        anchors.verticalCenter: parent.verticalCenter
                        texto: "Bloquear ahora"
                        implicitHeight: 42
                        colorFondo: "transparent"; border.color: Tema.bordeFuerte
                        onPulsado: aj.accion({ accion: "bloquear" })
                    }
                }
                Nota {
                    text: "El PIN es la contraseña de tu usuario del teléfono. Cambiarla desde aquí llegará pronto; mientras, con «passwd» en un terminal."
                }
            }

            // ---- Alfred ----------------------------------------------------------
            Seccion {
                titulo: "Alfred"
                Fila {
                    titulo: "Cómo te llamo"
                    detalle: ""
                    columna: true
                    Rectangle {
                        width: parent ? parent.width : 0; height: 48
                        radius: 24
                        color: Tema.fondo
                        border.color: campoNombre.activeFocus ? Tema.acento : Tema.borde
                        TextInput {
                            id: campoNombre
                            anchors.left: parent.left; anchors.leftMargin: 18
                            anchors.right: guardar.left; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Tema.fuenteTitulos; font.pixelSize: 16
                            color: Tema.texto
                            clip: true
                            maximumLength: 40
                            selectionColor: Tema.acento; selectedTextColor: Tema.sobreClaro
                            inputMethodHints: Qt.ImhNoPredictiveText
                            onAccepted: { aj.guardaPersona(text, aj.iniciativa); focus = false; Qt.inputMethod.hide() }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !campoNombre.text && !campoNombre.preeditText
                                text: "Sin nombre"
                                font: campoNombre.font; color: Tema.textoTenue
                            }
                        }
                        Etiqueta {
                            id: guardar
                            anchors.right: parent.right; anchors.rightMargin: 18
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property bool cambiado: (campoNombre.text + campoNombre.preeditText).trim() !== aj.nombre
                            visible: cambiado
                            text: "Guardar"
                            color: Tema.acento
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -14
                                onClicked: {
                                    Qt.inputMethod.commit()
                                    aj.guardaPersona(campoNombre.text, aj.iniciativa)
                                    campoNombre.focus = false; Qt.inputMethod.hide()
                                }
                            }
                        }
                    }
                }
                Fila {
                    titulo: "Iniciativa"
                    detalle: aj.iniciativa === "pregunta" ? "Te pregunto casi todo antes de hacerlo"
                           : aj.iniciativa === "autonoma" ? "Hago más por mi cuenta y te lo cuento después"
                           : "Dejo lo útil en Inicio; para lo que sale de aquí, espero tu sí"
                    columna: true
                    Chips {
                        opciones: [{ v: "pregunta", t: "Pregunto" }, { v: "equilibrada", t: "Equilibrado" },
                                   { v: "autonoma", t: "Por mi cuenta" }]
                        actual: aj.iniciativa
                        onElige: (v) => aj.guardaPersona(aj.nombre, v)
                    }
                }
                Nota { text: "Con cualquier nivel, lo que sale del teléfono, cuesta dinero o borra te lo pregunto siempre." }
                Enlace { texto: "Repetir la bienvenida"; onPulsado: aj.bienvenida() }
            }

            // ---- Cerebro ---------------------------------------------------------
            Seccion {
                id: seccionCerebro
                titulo: "Cerebro"
                Fila {
                    titulo: aj.cerebroActual ? aj.cerebroActual.nombre || aj.cerebroActual.id : "El de por defecto"
                    detalle: aj.cerebroActual ? (aj.cerebroActual.proveedor || "") + " · " + (aj.cerebroActual.modelo || "")
                           : aj.cerebrosEstado === "consultando" ? "Mirando qué cerebros tienen sesión…"
                           : aj.cerebrosEstado === "error" ? "No he podido mirar los cerebros"
                           : "Quién piensa cuando me pides algo"
                }
                Repeater {
                    model: aj.cerebrosEstado === "listo" ? aj.cerebros : []
                    delegate: FilaCerebro {
                        required property var modelData
                        width: seccionCerebro.anchoContenido
                        c: modelData
                        pideConfirmar: true
                        elegido: aj.seleccion === modelData.id
                        cambiando: aj.uso !== null && aj.uso.cerebro === modelData.id && aj.uso.estado === "cambiando"
                        onTocada: { aj.seleccion = aj.seleccion === modelData.id ? "" : modelData.id; aj.actividad() }
                        onConfirmada: { aj.usaCerebro(modelData); aj.seleccion = "" }
                        onComprobar: aj.consultaCerebros()
                    }
                }
                Enlace {
                    visible: aj.cerebrosEstado !== "consultando"
                    texto: aj.cerebrosEstado === "listo" ? "Comprobar de nuevo" : "Ver los cerebros"
                    onPulsado: aj.consultaCerebros()
                }
            }

            // ---- Pantalla y teclado ----------------------------------------------
            Seccion {
                titulo: "Pantalla y teclado"
                Fila {
                    titulo: "Brillo"
                    detalle: !aj.hayAyudante ? "Solo en la sesión pocketAlfred del teléfono"
                           : aj.ses.brillo && aj.ses.brillo.disponible ? (aj.brilloVisto + " %") : "Pronto: este teléfono no deja cambiarlo aún"
                    columna: aj.hayAyudante && !!aj.ses.brillo && aj.ses.brillo.disponible
                    Deslizador {
                        visible: aj.hayAyudante && !!aj.ses.brillo && aj.ses.brillo.disponible
                        valor: aj.brilloVisto
                        onMueve: (v) => { aj.brilloArrastre = v; envioBrillo.restart() }
                        onSuelta: (v) => { aj.brilloArrastre = -1; envioBrillo.stop(); aj.ajusta("brillo", v) }
                    }
                }
                Fila {
                    titulo: "Teclado en pantalla"
                    detalle: "Distribución de las letras"
                    columna: true
                    Chips {
                        activo: aj.hayAyudante
                        opciones: aj.opcionesTeclado(aj.valor("teclado"))
                        actual: aj.valor("teclado")
                        onElige: (v) => aj.ajusta("teclado", v)
                    }
                }
                Fila {
                    titulo: "Franja para volver"
                    detalle: "El gesto del borde inferior, encima de las apps"
                    Interruptor {
                        encendido: aj.valor("franja") === true
                        activo: aj.hayAyudante
                        onCambia: aj.ajusta("franja", !encendido)
                    }
                }
            }

            // ---- Conexiones (solo lectura) ---------------------------------------
            Seccion {
                titulo: "Conexiones"
                Fila {
                    titulo: "Wi-Fi"
                    detalle: aj.textoRed()
                }
                Fila {
                    titulo: "Bluetooth"
                    detalle: !aj.sistema.bluetooth ? "—"
                           : !aj.sistema.bluetooth.presente ? "No hay"
                           : !aj.sistema.bluetooth.encendido ? "Apagado"
                           : aj.sistema.bluetooth.conectados > 0 ? "Encendido · " + aj.sistema.bluetooth.conectados + " conectado" + (aj.sistema.bluetooth.conectados > 1 ? "s" : "")
                           : "Encendido · nada conectado"
                }
                Fila {
                    titulo: "Batería"
                    detalle: !aj.sistema.bateria || !aj.sistema.bateria.presente ? "—"
                           : aj.sistema.bateria.porcentaje + " %" + (aj.sistema.bateria.cargando
                               ? (aj.sistema.bateria.estado === "llena" ? " · llena" : " · cargando") : "")
                }
                Fila {
                    titulo: "Contraseña de una Wi-Fi nueva"
                    detalle: "Te la pido yo al conectarte a una red"
                    Interruptor {
                        encendido: aj.valor("agente_red") === true
                        activo: aj.hayAyudante
                        onCambia: aj.ajusta("agente_red", !encendido)
                    }
                }
                Nota { text: "Para conectarte a una red o emparejar algo, usa la app de ajustes del sistema (cajón › Todas)." }
            }

            // ---- Privacidad y datos ----------------------------------------------
            Seccion {
                titulo: "Privacidad y datos"
                Fila {
                    titulo: aj.datos ? aj.cuenta(aj.datos.archivadas, "tarjeta archivada", "tarjetas archivadas") : "Archivo"
                    detalle: "Lo descartado; se borra solo a los 7 días"
                    Etiqueta {
                        visible: aj.confirmaBorrar !== "archivo" && !!aj.datos && aj.datos.archivadas > 0
                        text: "Vaciar"; color: Tema.acento
                        MouseArea { anchors.fill: parent; anchors.margins: -14; onClicked: aj.confirmaBorrar = "archivo" }
                    }
                }
                Confirmacion {
                    visible: aj.confirmaBorrar === "archivo"
                    text: "Se borran las tarjetas archivadas. No se puede deshacer."
                    boton: "Vaciar el archivo"
                    onSi: { aj.accion({ accion: "vaciar_archivo", confirmado: true }); aj.confirmaBorrar = "" }
                    onNo: aj.confirmaBorrar = ""
                }
                Fila {
                    titulo: aj.datos ? aj.cuenta(aj.datos.senales, "señal aprendida", "señales aprendidas") : "Lo aprendido"
                    detalle: "Qué conservas, descartas y abres"
                    Etiqueta {
                        visible: aj.confirmaBorrar !== "aprendido" && !!aj.datos && (aj.datos.senales > 0 || aj.datos.aprendido)
                        text: "Olvidar"; color: Tema.acento
                        MouseArea { anchors.fill: parent; anchors.margins: -14; onClicked: aj.confirmaBorrar = "aprendido" }
                    }
                }
                Confirmacion {
                    visible: aj.confirmaBorrar === "aprendido"
                    text: "Olvido las señales y lo que deduje de ellas. Tu nombre y la iniciativa se quedan. No se puede deshacer."
                    boton: "Olvidar lo aprendido"
                    onSi: { aj.accion({ accion: "olvidar_aprendido", confirmado: true }); aj.confirmaBorrar = "" }
                    onNo: aj.confirmaBorrar = ""
                }
                Nota { text: "Todo esto vive solo en el teléfono. Borrarlo no toca tus tarjetas de Inicio ni Tu día." }
            }

            // ---- Acerca de -------------------------------------------------------
            Seccion {
                titulo: "Acerca de"
                Dato2 { clave: "pocketAlfred"; valor: aj.acerca ? aj.acerca.pocketalfred : "…" }
                Dato2 { clave: "Hermes"; valor: aj.acerca ? aj.acerca.hermes : "…" }
                Dato2 { clave: "Kernel"; valor: aj.acerca ? aj.acerca.kernel : "…" }
                Dato2 { clave: "Licencia"; valor: aj.acerca ? aj.acerca.licencia : "MIT" }
            }
        }
    }

    // --- brillo: sigue al dedo (en vivo, sin guardar) y se guarda al soltar -----
    property int brilloArrastre: -1
    readonly property int brilloVisto: brilloArrastre >= 0 ? brilloArrastre
        : (valor("brillo") !== undefined && valor("brillo") !== null && propuesto["brillo"] !== undefined) ? valor("brillo")
        : ses && ses.brillo && ses.brillo.porcentaje !== null && ses.brillo.porcentaje !== undefined ? ses.brillo.porcentaje : 50
    Timer {
        id: envioBrillo; interval: 120
        onTriggered: if (aj.brilloArrastre >= 0) aj.accion({ accion: "brillo", porcentaje: aj.brilloArrastre })
    }

    // --- textos ------------------------------------------------------------------
    function cuenta(n, uno, varios) { n = n || 0; return n === 0 ? "Ninguna " + uno.split(" ")[0] : n === 1 ? "1 " + uno : n + " " + varios }
    function nombreClave(k) {
        return ({ teclado: "teclado", agente_red: "contraseña de Wi-Fi", agente_polkit: "contraseña de administrador" })[k] || k
    }
    function opcionesApagar(actual) {
        const o = [{ v: 1, t: "1 min" }, { v: 2, t: "2 min" }, { v: 5, t: "5 min" }, { v: 10, t: "10 min" }, { v: 0, t: "Nunca" }]
        if (typeof actual === "number" && !o.some(x => x.v === actual))
            o.splice(o.length - 1, 0, { v: actual, t: String(actual).replace(".", ",") + " min" })
        return o
    }
    function opcionesTeclado(actual) {
        const o = [{ v: "es", t: "Español" }, { v: "us", t: "Inglés (EE. UU.)" }]
        if (typeof actual === "string" && actual !== "" && !o.some(x => x.v === actual)) o.push({ v: actual, t: actual })
        if (actual === "") o.push({ v: "", t: "El del usuario" })
        return o
    }
    function textoRed() {
        const r = sistema.red
        if (!r) return "—"
        if (!r.wifiEncendida && r.tipo !== "wifi") return "Wi-Fi apagado" + (r.conectada ? " · conectado por " + r.tipo : "")
        if (!r.conectada) return "Sin conexión"
        const t = r.tipo === "wifi" ? "Conectado" + (r.intensidad !== null && r.intensidad !== undefined ? " · señal " + r.intensidad + " de 4" : "")
                                    : "Conectado por " + r.tipo
        return t + (r.internet === "limitada" || r.internet === "ninguna" ? " · sin internet"
                    : r.internet === "portal" ? " · pide iniciar sesión en la red" : "")
    }

    // --- piezas ------------------------------------------------------------------
    // Una sección: cabecera en mono y un bloque con sus filas.
    component Seccion: Column {
        id: sec
        property string titulo
        default property alias contenido: interior.data
        readonly property real anchoContenido: width - 36
        width: parent ? parent.width : 0
        spacing: 10
        Etiqueta { text: sec.titulo; color: Tema.textoTenue }
        Rectangle {
            width: parent.width
            height: interior.height + 24
            radius: Tema.radioTarjeta
            color: Tema.tarjeta
            border.color: Tema.borde
            Column {
                id: interior
                x: 18; y: 12
                width: parent.width - 36
                spacing: 8
            }
        }
    }
    // Una fila: título y detalle a la izquierda; el control a la derecha (o
    // debajo, con "columna").
    component Fila: Item {
        id: fi
        property string titulo
        property string detalle
        property bool columna: false
        default property alias control: hueco.data
        width: parent ? parent.width : 0
        height: columna ? textos.height + 12 + hueco.childrenRect.height + 12
                        : Math.max(textos.height, hueco.childrenRect.height) + 24
        Column {
            id: textos
            y: fi.columna ? 12 : (fi.height - height) / 2
            width: fi.columna ? fi.width : fi.width - hueco.childrenRect.width - 14
            spacing: 3
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: fi.titulo
                font.family: Tema.fuenteTitulos; font.pixelSize: 16
                color: Tema.texto
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                visible: text !== ""
                text: fi.detalle
                font.family: Tema.fuenteTitulos; font.pixelSize: 13; lineHeight: 1.15
                color: Tema.textoTenue
            }
        }
        Item {
            id: hueco
            x: fi.columna ? 0 : fi.width - childrenRect.width
            y: fi.columna ? textos.y + textos.height + 12 : (fi.height - childrenRect.height) / 2
            width: fi.columna ? fi.width : childrenRect.width
            height: childrenRect.height
        }
    }
    // Interruptor: píldora con bola; lima encendido.
    component Interruptor: Rectangle {
        id: it
        property bool encendido: false
        property bool activo: true
        signal cambia()
        width: 52; height: 30; radius: 15
        opacity: activo ? 1 : 0.4
        color: encendido ? Tema.acento : Tema.tarjetaAlta
        border.color: encendido ? Tema.acento : Tema.bordeFuerte
        Behavior on color { ColorAnimation { duration: Tema.rapido } }
        Rectangle {
            width: 22; height: 22; radius: 11
            y: 4; x: it.encendido ? it.width - width - 4 : 4
            Behavior on x { NumberAnimation { duration: Tema.rapido; easing.type: Easing.OutCubic } }
            color: it.encendido ? Tema.sobreClaro : Tema.textoSuave
        }
        MouseArea { anchors.fill: parent; anchors.margins: -10; enabled: it.activo; onClicked: it.cambia() }
    }
    // Opciones en fila (píldoras); la elegida en lima.
    component Chips: Flow {
        id: ch
        property var opciones: []
        property var actual
        property bool activo: true
        signal elige(var v)
        width: parent ? parent.width : 0
        spacing: 8
        opacity: activo ? 1 : 0.4
        Repeater {
            model: ch.opciones
            delegate: Rectangle {
                required property var modelData
                readonly property bool elegida: ch.actual === modelData.v
                height: 36; radius: 18
                width: tch.implicitWidth + 30
                color: elegida ? Tema.acento : (zch.pressed ? Tema.tarjetaAlta : "transparent")
                border.color: elegida ? Tema.acento : Tema.bordeFuerte
                Text {
                    id: tch
                    anchors.centerIn: parent
                    text: modelData.t
                    font.family: Tema.fuenteTitulos; font.pixelSize: 14
                    font.weight: parent.elegida ? Font.DemiBold : Font.Normal
                    color: parent.elegida ? Tema.sobreClaro : Tema.texto
                }
                MouseArea { id: zch; anchors.fill: parent; enabled: ch.activo; onClicked: if (!parent.elegida) ch.elige(modelData.v) }
            }
        }
    }
    // Deslizador de 2 a 100 (brillo): nunca llega a 0.
    component Deslizador: Item {
        id: de
        property int valor: 50
        signal mueve(int v)
        signal suelta(int v)
        width: parent ? parent.width : 0; height: 36
        readonly property real k: (valor - 2) / 98
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3
            color: Tema.tarjetaAlta
            Rectangle { width: Math.max(6, parent.width * de.k); height: parent.height; radius: 3; color: Tema.acento }
        }
        Rectangle {
            width: 26; height: 26; radius: 13
            anchors.verticalCenter: parent.verticalCenter
            x: (de.width - width) * de.k
            color: Tema.texto
            border.color: Tema.acento; border.width: 2
        }
        MouseArea {
            anchors.fill: parent; anchors.topMargin: -10; anchors.bottomMargin: -10
            preventStealing: true
            function v(m) { return Math.round(2 + 98 * Math.max(0, Math.min(1, m.x / de.width))) }
            onPressed: (m) => de.mueve(v(m))
            onPositionChanged: (m) => de.mueve(v(m))
            onReleased: (m) => de.suelta(v(m))
        }
    }
    // Texto de ayuda dentro de una sección.
    component Nota: Text {
        width: parent ? parent.width : 0
        topPadding: 6; bottomPadding: 6
        wrapMode: Text.Wrap
        font.family: Tema.fuenteTitulos; font.pixelSize: 13; lineHeight: 1.2
        color: Tema.textoTenue
    }
    // Aviso con raya de color.
    component Aviso: Item {
        id: av
        property color color: Tema.espera
        property string text
        width: parent ? parent.width : 0
        height: visible ? tav.implicitHeight + 12 : 0
        Rectangle { y: 6; width: 2; height: parent.height - 12; radius: 1; color: av.color }
        Text {
            id: tav
            x: 14; y: 6; width: parent.width - 14
            wrapMode: Text.Wrap
            text: av.text
            font.family: Tema.fuenteTitulos; font.pixelSize: 14; lineHeight: 1.2
            color: av.color
        }
    }
    // Enlace en lima con flecha.
    component Enlace: Item {
        id: en
        property string texto
        signal pulsado()
        width: parent ? parent.width : 0; height: 48
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: en.texto + "  ›"
            font.family: Tema.fuenteTitulos; font.pixelSize: 15; font.weight: Font.DemiBold
            color: zen.pressed ? Tema.acentoClaro : Tema.acento
        }
        MouseArea { id: zen; anchors.fill: parent; onClicked: en.pulsado() }
    }
    // Confirmar un borrado: qué se borra, y "sí" o "no" de un toque.
    component Confirmacion: Column {
        id: co
        property string text
        property string boton
        signal si()
        signal no()
        width: parent ? parent.width : 0
        spacing: 10
        bottomPadding: 10
        Text {
            width: parent.width; wrapMode: Text.Wrap
            text: co.text
            font.family: Tema.fuenteTitulos; font.pixelSize: 14; lineHeight: 1.2
            color: Tema.espera
        }
        Row {
            spacing: 10
            Boton { texto: co.boton; implicitHeight: 40; colorFondo: Tema.descarte; colorTexto: Tema.sobreClaro; onPulsado: co.si() }
            Boton { texto: "No"; implicitHeight: 40; colorFondo: "transparent"; border.color: Tema.bordeFuerte; onPulsado: co.no() }
        }
    }
    // Clave y valor en una línea (Acerca de).
    component Dato2: Item {
        id: d2
        property string clave
        property string valor
        width: parent ? parent.width : 0; height: 40
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: d2.clave
            font.family: Tema.fuenteTitulos; font.pixelSize: 15
            color: Tema.textoSuave
        }
        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.62; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft
            text: d2.valor
            font.family: Tema.fuenteMono; font.pixelSize: 12
            color: Tema.texto
        }
    }
}
