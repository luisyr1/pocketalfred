import QtQuick
import QtQuick.Window
import QtCore
import "componentes"

// pocketAlfred: shell en QML puro con tres pantallas hermanas (Inicio, Tu día
// y Petición) y un pie común (campo de texto y orbe). Lanzar con lanzar.sh,
// que arranca también el puente con el núcleo (nucleo/puente.py).
//
// Navegación (ver docs/DIA.md, "Navegación"):
//   Tu día está ENCIMA de Inicio: se abre tirando hacia abajo con Inicio
//   arriba del todo (o tocando el resumen) y se cierra empujando hacia arriba
//   desde su cabecera o desde el final de su lista (o con "‹ Ahora").
//   Petición está a la DERECHA de Inicio cuando hay conversación: se abre
//   desde el borde derecho y se vuelve desde el borde izquierdo (o con
//   "‹ Inicio"). Los bordes quedan fuera de las tarjetas, así que deslizar
//   una tarjeta (descartar / conservar) nunca cambia de pantalla.
//   El cajón de apps está a la IZQUIERDA de Inicio (simétrico a Petición):
//   se abre desde el borde izquierdo de Inicio y se cierra deslizando hacia
//   la izquierda en cualquier punto del cajón (o con "Inicio ›"). Las
//   ventanas abiertas son una hoja encima de Inicio, como el archivo
//   (docs/APPS.md). Desde una app se vuelve con la franja del borde
//   inferior, que pinta el ayudante de la sesión.
//   La transición sigue al dedo; al soltar, termina hacia donde se iba si se
//   pasó un cuarto del recorrido (un octavo para cerrar Tu día, que se cierra
//   desde arriba) o el gesto fue rápido.
//
// Opciones (siempre con la forma --opcion=valor):
//   --ventana          ventana de 448x998 en lugar de maximizada
//   --fps              muestra y registra los fotogramas por segundo
//   --captura=<png>    guarda una captura de la escena (a los 4 s, o con
//                      --pedir 1,5 s después de que acabe la respuesta)
//   --salir-tras=<s>   se cierra sola tras s segundos
//   --tarjetas=<dir>   directorio de tarjetas (por defecto
//                      $XDG_DATA_HOME/pocketalfred/tarjetas); el día (dia/) y
//                      el archivo (archivo/) van en su carpeta madre
//   --puente=<dir>     directorio de la cola del puente (por defecto
//                      $XDG_RUNTIME_DIR/pocketalfred)
//   --pedir=<texto>    envía ese texto al arrancar (pruebas sin tacto)
//   --desplazar=<px|fin>  desplaza la lista de Inicio a los 2 s (pruebas)
//   --pantalla=<inicio|dia|peticion|archivo|apps|ventanas|ajustes>  pantalla al arrancar (pruebas)
//   --ajustes-bajar=<px>  con --pantalla=ajustes, desplaza la hoja (capturas)
//   --recorte=<Y0:Y1:ANCHO|no>  zona de la cámara a evitar (Tema.qml; por defecto
//                      la del teléfono, y ninguna con --ventana)
//   --buscar=<texto>   con --pantalla=apps, escribe eso en la búsqueda (capturas)
//   --escribir=<texto> deja ese texto en el campo principal sin enviarlo (capturas)
//   --transicion=<dia|peticion>:<0..1>  deja la transición a medias (capturas)
//   --deslizar-tarjeta=<i>:<px>  deja la tarjeta i desplazada px (capturas)
//   --onboarding       abre la bienvenida aunque ya se hiciera (docs/ONBOARDING.md)
//   --onboarding-paso=<1..7>  abre la bienvenida en ese paso (capturas); con
//                      --escribir, el texto va al nombre
//   --onboarding-guion=<orden,orden,...>  pruebas sin tacto: una orden cada
//                      0,7 s: seguir, atras, nombre:<texto>, iniciativa:<nivel>,
//                      cerebro:<id> (como tocar su fila), saltar, terminar, pedir
Window {
    id: ventana
    readonly property var args: Qt.application.arguments
    readonly property bool enVentana: args.indexOf("--ventana") >= 0
    readonly property bool medirFps: args.indexOf("--fps") >= 0

    // Acepta "--opcion valor" y "--opcion=valor". lanzar.sh pasa siempre la
    // segunda forma: qmlscene (el runtime de Alpine) toma cualquier argumento
    // suelto que no empiece por "-" como el fichero QML que debe cargar.
    function argumento(nombre) {
        for (let i = 0; i < args.length; i++) {
            if (args[i].startsWith(nombre + "="))
                return args[i].slice(nombre.length + 1)
            if (args[i] === nombre && i + 1 < args.length)
                return args[i + 1]
        }
        return ""
    }
    function aUrl(ruta) { return ruta.startsWith("/") ? "file://" + ruta : ruta }
    readonly property url carpetaTarjetas: {
        const a = argumento("--tarjetas")
        if (a) return aUrl(a)
        return StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/pocketalfred/tarjetas"
    }
    // dia/ y archivo/ son hermanas de tarjetas/.
    readonly property string carpetaDatos: String(carpetaTarjetas).replace(/\/+$/, "").replace(/\/[^\/]*$/, "")
    readonly property url carpetaPuente: {
        const a = argumento("--puente")
        if (a) return aUrl(a)
        return StandardPaths.writableLocation(StandardPaths.RuntimeLocation) + "/pocketalfred"
    }

    // Factor entre el ancho real de la ventana y el del diseño (1 en --ventana).
    readonly property real escala: width > 0 ? width / Tema.anchoDiseno : 1

    // Pantalla estable: "inicio", "dia" o "peticion". El archivo es una hoja
    // encima de Inicio.
    property string pantalla: "inicio"
    property bool archivoAbierto: false
    property bool ventanasAbiertas: false
    property bool ajustesAbiertos: false
    readonly property bool hayConversacion: puente.turnos.count > 0
    // Avance continuo de las transiciones (0 = Inicio): lo mueve el dedo o una
    // animación corta.
    property real pDia: 0
    property real pPeticion: 0
    property real pArchivo: 0
    property real pApps: 0
    property real pVentanas: 0
    property real pAjustes: 0
    property bool deslizandoTarjeta: false

    width: Tema.anchoDiseno; height: 998
    // Maximizada y no a pantalla completa: así phoc la encoge cuando aparece
    // el teclado en pantalla (stevia reserva su zona) y el campo de texto de
    // abajo queda por encima del teclado. A pantalla completa lo taparía.
    visibility: enVentana ? Window.Windowed : Window.Maximized
    visible: true
    color: Tema.fondo
    title: "pocketAlfred"

    Component.onCompleted: {
        console.info("carpeta de tarjetas:", carpetaTarjetas)
        console.info("carpeta del puente:", carpetaPuente)
        const p = argumento("--pedir")
        if (p) arranquePedido.start()
        const pa = argumento("--pantalla")
        if (pa) arranquePantalla.start()
        compruebaBienvenida()
    }

    // Bienvenida: sale si no hay marca (onboarding.json en la carpeta de
    // datos, la escribe el puente al terminarla o saltarla) o si se fuerza.
    function compruebaBienvenida() {
        const paso = argumento("--onboarding-paso")
        if (args.indexOf("--onboarding") >= 0 || paso !== "") {
            abreBienvenida(paso !== "" ? Math.max(1, Number(paso) || 1) - 1 : 0)
            return
        }
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let m = null
            try { m = JSON.parse(xhr.responseText) } catch (e) { m = null }
            if (!m || m.version !== 1 || typeof m.hecha !== "string") abreBienvenida(0)
            else console.info("bienvenida: hecha", m.saltada ? "(saltada)" : "")
        }
        xhr.open("GET", carpetaDatos + "/onboarding.json")
        xhr.send()
    }
    property var guion: argumento("--onboarding-guion") ? argumento("--onboarding-guion").split(",") : []
    Timer {
        interval: 700; repeat: true
        running: bienvenida.abierta && ventana.guion.length > 0
        onTriggered: {
            const o = ventana.guion[0]
            ventana.guion = ventana.guion.slice(1)
            const [orden, valor] = [o.split(":")[0], o.split(":").slice(1).join(":")]
            console.info("bienvenida: guion", orden)
            if (orden === "seguir") bienvenida.siguiente()
            else if (orden === "atras") bienvenida.atras()
            else if (orden === "nombre") bienvenida.nombre = valor
            else if (orden === "iniciativa") bienvenida.iniciativa = valor
            else if (orden === "cerebro") {
                const c = bienvenida.cerebros.find(x => x.id === valor)
                if (c) bienvenida.usa(c)
            }
            else if (orden === "saltar") bienvenida.termina(true, "")
            else if (orden === "terminar") bienvenida.termina(false, "")
            else if (orden === "pedir") bienvenida.termina(false, bienvenida.sugerencia)
        }
    }
    function abreBienvenida(paso) {
        cierraArchivo(); cierraVentanas(); cierraAjustes(); ve("inicio")
        pie.suelta()
        bienvenida.abre(paso)
        const e = argumento("--escribir")
        if (e) bienvenida.nombre = e
        console.info("bienvenida: abierta en el paso", paso + 1)
    }
    // --pedir espera a que AlmacenTarjetas haya leído las tarjetas previas, para
    // que Petición no las cuente como creadas en la conversación.
    Timer { id: arranquePedido; interval: 600; onTriggered: ventana.pide(ventana.argumento("--pedir")) }
    Timer {
        id: arranquePantalla; interval: 700
        onTriggered: {
            const pa = ventana.argumento("--pantalla")
            if (pa === "archivo") ventana.abreArchivo()
            else if (pa === "ventanas") ventana.abreVentanas()
            else if (pa === "ajustes") {
                ventana.abreAjustes()
                const bajar = Number(ventana.argumento("--ajustes-bajar"))
                if (bajar) vistaAjustes.bajaDePrueba(bajar)
            }
            else ventana.ve(pa)
            const b = ventana.argumento("--buscar")
            if (b) cajon.busqueda = b
            const e = ventana.argumento("--escribir")
            if (e && !bienvenida.abierta) pie.texto = e
        }
    }
    Timer {
        interval: 2000
        running: ventana.argumento("--desplazar") !== ""
        onTriggered: inicio.desplaza(ventana.argumento("--desplazar"))
    }
    Timer {
        interval: 1500
        running: ventana.argumento("--transicion") !== ""
        onTriggered: {
            const t = ventana.argumento("--transicion").split(":")
            const v = Math.max(0, Math.min(1, Number(t[1] || 0.5)))
            if (t[0] === "dia") { diaPantalla.alAhora(); ventana.pDia = v }
            else if (t[0] === "peticion") ventana.pPeticion = v
        }
    }
    Timer {
        interval: 1500
        running: ventana.argumento("--deslizar-tarjeta") !== ""
        onTriggered: {
            const t = ventana.argumento("--deslizar-tarjeta").split(":")
            inicio.deslizaDePrueba(Number(t[0]), Number(t[1]))
        }
    }

    AlmacenTarjetas {
        id: almacen
        carpeta: ventana.carpetaTarjetas
        // Respuestas a los avisos (cerrar, acciones): las recoge el ayudante.
        carpetaAvisos: ventana.carpetaPuente + "/avisos"
        // Descartar, conservar, responder, recuperar: las atiende el puente.
        carpetaAcciones: ventana.carpetaPuente + "/acciones"
    }
    AlmacenDia {
        id: dia
        carpeta: ventana.carpetaDatos + "/dia"
        tarjetas: almacen
    }
    LectorCarpeta {
        id: archivo
        carpeta: ventana.carpetaDatos + "/archivo"
    }
    Puente { id: puente; carpeta: ventana.carpetaPuente }
    // Apps y ventanas abiertas, del ayudante de la sesión (apps.json,
    // ventanas.json). Sin ayudante, el cajón lo dice y no hay indicio.
    Apps {
        id: apps
        carpeta: ventana.carpetaPuente
        carpetaAcciones: ventana.carpetaPuente + "/acciones"
        // Órdenes de la franja del borde inferior (las pasa el ayudante).
        onOrden: (vista) => {
            if (vista === "ventanas") ventana.abreVentanas()
            else if (vista === "ajustes") ventana.abreAjustes()
            else if (vista === "inicio") { ventana.cierraVentanas(); ventana.cierraAjustes(); ventana.ve("inicio") }
        }
    }
    // Estado real del sistema (batería, red, Bluetooth, zona), del ayudante
    // de la sesión. Sin ayudante no hay fichero y Reloj no enseña nada.
    Sistema {
        id: estadoSistema
        carpeta: ventana.carpetaPuente
        // Pantalla apagada: el orbe deja de animar.
        onPantallaApagadaChanged: if (pantallaApagada) ventana.despierto = false
    }

    // --- Navegación -------------------------------------------------------
    NumberAnimation { id: animDia; target: ventana; property: "pDia"; duration: 320; easing.type: Easing.OutCubic }
    NumberAnimation { id: animPeticion; target: ventana; property: "pPeticion"; duration: 320; easing.type: Easing.OutCubic }
    NumberAnimation { id: animArchivo; target: ventana; property: "pArchivo"; duration: 300; easing.type: Easing.OutCubic }
    NumberAnimation { id: animApps; target: ventana; property: "pApps"; duration: 320; easing.type: Easing.OutCubic }
    NumberAnimation { id: animVentanas; target: ventana; property: "pVentanas"; duration: 300; easing.type: Easing.OutCubic }
    NumberAnimation { id: animAjustes; target: ventana; property: "pAjustes"; duration: 300; easing.type: Easing.OutCubic }

    function ve(destino) {
        if (["dia", "peticion", "apps"].indexOf(destino) < 0) destino = "inicio"
        if (destino === "peticion" && !hayConversacion) destino = "inicio"
        if (destino === "dia" && pDia === 0) diaPantalla.alAhora()
        if (destino !== "inicio") { cierraArchivo(); cierraVentanas(); cierraAjustes() }
        // Al irse de la conversación (o abrir Tu día), fuera el teclado.
        if (destino !== pantalla && destino !== "peticion") pie.suelta()
        if (destino !== "apps" && pantalla === "apps") { cajon.suelta(); cajon.limpia() }
        pantalla = destino
        animDia.stop(); animPeticion.stop(); animApps.stop()
        animDia.to = destino === "dia" ? 1 : 0
        animPeticion.to = destino === "peticion" ? 1 : 0
        animApps.to = destino === "apps" ? 1 : 0
        if (pDia !== animDia.to) animDia.start()
        if (pPeticion !== animPeticion.to) animPeticion.start()
        if (pApps !== animApps.to) animApps.start()
        despierta()
    }
    function abreVentanas() {
        ve("inicio")
        ventanasAbiertas = true
        animVentanas.stop(); animVentanas.to = 1; animVentanas.start()
    }
    function cierraVentanas() {
        if (!ventanasAbiertas) return
        ventanasAbiertas = false
        vistaVentanas.cerrando = ({})
        animVentanas.stop(); animVentanas.to = 0; animVentanas.start()
    }
    // Ajustes: hoja encima de Inicio (como el archivo), desde el cajón, la
    // línea de estado o una orden (Alfred: abrir_app pocketalfred.ajustes).
    function abreAjustes() {
        if (bienvenida.abierta) return
        cierraArchivo(); cierraVentanas()
        ve("inicio")
        pie.suelta()
        ajustesAbiertos = true
        vistaAjustes.abre()
        animAjustes.stop(); animAjustes.to = 1; animAjustes.start()
    }
    function cierraAjustes() {
        if (!ajustesAbiertos) return
        ajustesAbiertos = false
        vistaAjustes.cierra()
        animAjustes.stop(); animAjustes.to = 0; animAjustes.start()
    }
    function abreArchivo() {
        ve("inicio")
        archivoAbierto = true
        animArchivo.stop(); animArchivo.to = 1; animArchivo.start()
    }
    function cierraArchivo() {
        if (!archivoAbierto) return
        archivoAbierto = false
        animArchivo.stop(); animArchivo.to = 0; animArchivo.start()
    }

    function pide(texto) {
        if (pantalla !== "peticion") {
            peticion.empieza()
            puente.pedir(texto)    // antes de ve(): así ya hay conversación
            ve("peticion")
        } else {
            peticion.enviado()
            puente.pedir(texto)
        }
        despierta()
    }

    // Reposo: el orbe solo anima mientras se compone una respuesta o durante
    // unos segundos tras tocar o escribir. Quieto, la escena no se redibuja.
    property bool despierto: true
    function despierta() { despierto = true; dormir.restart() }
    Timer { id: dormir; interval: 6000; running: true; onTriggered: ventana.despierto = false }

    // Fondo opaco dentro de la escena (las capturas de contentItem no
    // incluyen el color de la ventana y el texto claro saldría desvaído).
    Rectangle { anchors.fill: parent; color: Tema.fondo }

    // Lienzo de ancho fijo (Tema.anchoDiseno) escalado al ancho de la ventana;
    // su alto es el de la ventana en unidades de diseño.
    Item {
        id: lienzo
        width: Tema.anchoDiseno
        height: ventana.height / ventana.escala
        scale: ventana.escala
        transformOrigin: Item.TopLeft

        // Zona de las pantallas: entre el margen de arriba y el pie.
        Item {
            id: zona
            x: Tema.margen; width: parent.width - 2 * Tema.margen
            y: Tema.arriba
            height: pie.y - 8 - y

            Inicio {
                id: inicio
                width: parent.width; height: parent.height
                almacen: almacen
                dia: dia
                sistema: estadoSistema
                archivadas: archivo.total
                abiertas: apps.abiertas
                // Para la señal "vista" (aprendizaje): Inicio delante, la ventana
                // activa (no lo está con una app encima ni con el bloqueo puesto)
                // y la pantalla encendida.
                enPrimerPlano: enabled && ventana.active && !estadoSistema.pantallaApagada
                onAbrirVentanas: ventana.abreVentanas()
                estadoNucleo: puente.componiendo ? "componiendo"
                            : puente.estado === "listo" ? (puente.agente === "simulado" ? "simulado" : "en marcha")
                            : puente.estado
                nucleoActivo: puente.estado === "listo" || puente.estado === "ocupado"
                onActividad: ventana.despierta()
                onAbrirDia: ventana.ve("dia")
                onAbrirArchivo: ventana.abreArchivo()
                onAbrirAjustes: ventana.abreAjustes()
                onArrastrandoTarjeta: (si) => ventana.deslizandoTarjeta = si
                onDescartada: (fichero, tipo) => {
                    if (tipo === "aviso") { almacen.accion(fichero, "cerrar"); return }
                    almacen.pide("descartar", fichero, { por: "deslizar" })
                    deshacer.muestra("Descartada · al archivo", () =>
                        almacen.pide("recuperar", fichero, { por: "boton", deshacer: true }))
                }
                onConservada: (fichero, soltar) => {
                    almacen.pide(soltar ? "soltar" : "conservar", fichero, { por: "deslizar" })
                    deshacer.muestra(soltar ? "Ya no está fijada" : "Fijada · no caduca", () =>
                        almacen.pide(soltar ? "conservar" : "soltar", fichero, { por: "boton", deshacer: true }))
                }

                // Se aparta hacia la pantalla que entra: baja un poco si entra
                // Tu día (desde arriba), se va a la izquierda si entra Petición.
                readonly property real fuera: Math.max(ventana.pDia, ventana.pPeticion, ventana.pArchivo,
                                                       ventana.pApps, ventana.pVentanas, ventana.pAjustes)
                opacity: 1 - 0.75 * fuera
                visible: opacity > 0.02
                enabled: ventana.pantalla === "inicio" && !ventana.archivoAbierto && !ventana.ventanasAbiertas
                         && !ventana.ajustesAbiertos
                transform: [
                    Scale { origin.x: inicio.width / 2; origin.y: 0; xScale: 1 - 0.05 * inicio.fuera; yScale: 1 - 0.05 * inicio.fuera },
                    Translate { y: ventana.pDia * 90; x: (ventana.pApps - ventana.pPeticion) * zona.width * 0.3 }
                ]
            }

            VistaArchivo {
                id: vistaArchivo
                width: parent.width; height: parent.height
                archivo: archivo
                almacen: almacen
                ahora: almacen.ahora
                visible: ventana.pArchivo > 0.01
                enabled: ventana.archivoAbierto
                opacity: ventana.pArchivo
                onVolver: ventana.cierraArchivo()
                onActividad: ventana.despierta()
                transform: Translate { y: (1 - ventana.pArchivo) * 80 }
            }

            // Ventanas abiertas: hoja encima de Inicio (como el archivo).
            Ventanas {
                id: vistaVentanas
                width: parent.width; height: parent.height
                apps: apps
                visible: ventana.pVentanas > 0.01
                enabled: ventana.ventanasAbiertas
                opacity: ventana.pVentanas
                onVolver: ventana.cierraVentanas()
                onActividad: ventana.despierta()
                onTodas: { ventana.cierraVentanas(); ventana.ve("apps") }
                transform: Translate { y: (1 - ventana.pVentanas) * 80 }
            }

            // El cajón de apps entra desde la izquierda.
            Cajon {
                id: cajon
                width: parent.width; height: parent.height
                apps: apps
                visible: ventana.pApps > 0.005
                enabled: ventana.pantalla === "apps"
                onVolver: ventana.ve("inicio")
                onActividad: ventana.despierta()
                onVerVentanas: ventana.abreVentanas()
                onLanzada: cajon.suelta()
                onBienvenida: ventana.abreBienvenida(0)
                onAjustes: ventana.abreAjustes()
                onPedirAlfred: (texto) => { cajon.limpia(); ventana.pide(texto) }
                transform: Translate { x: -(1 - ventana.pApps) * (zona.width + 2 * Tema.margen) }
            }

            // Tu día baja desde arriba: su borde inferior sigue al dedo.
            PantallaDia {
                id: diaPantalla
                width: parent.width; height: parent.height
                dia: dia
                almacen: almacen
                visible: ventana.pDia > 0.005
                enabled: ventana.pantalla === "dia"
                onVolver: ventana.ve("inicio")
                onActividad: ventana.despierta()
                onVerTarjeta: (fichero) => { ventana.ve("inicio"); inicio.muestraTarjeta(fichero) }
                onPreparar: (texto) => { pie.texto = texto; pie.enfoca() }
                transform: Translate { y: -(1 - ventana.pDia) * (zona.height + zona.y) }
            }

            // Petición entra desde la derecha.
            Peticion {
                id: peticion
                width: parent.width; height: parent.height
                puente: puente
                almacen: almacen
                visible: ventana.pPeticion > 0.005
                enabled: ventana.pantalla === "peticion"
                onVolver: ventana.ve("inicio")
                onActividad: ventana.despierta()
                transform: Translate { x: (1 - ventana.pPeticion) * (zona.width + 2 * Tema.margen) }
            }

            // Ajustes: hoja encima de todo lo de la zona (docs/AJUSTES.md).
            Ajustes {
                id: vistaAjustes
                // Hasta abajo: el pie se aparta mientras está abierta.
                width: parent.width; height: lienzo.height - zona.y - 14
                sistema: estadoSistema
                carpetaPuente: String(ventana.carpetaPuente)
                carpetaDatos: ventana.carpetaDatos
                visible: ventana.pAjustes > 0.01
                enabled: ventana.ajustesAbiertos
                opacity: ventana.pAjustes
                onVolver: ventana.cierraAjustes()
                onActividad: ventana.despierta()
                onBienvenida: { ventana.cierraAjustes(); ventana.abreBienvenida(0) }
                transform: Translate { y: (1 - ventana.pAjustes) * 80 }
            }
        }

        // Dónde estás (arriba, en el margen; debajo del agujero de la cámara).
        Indicador {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Tema.yMarcas
            pDia: ventana.pDia
            pPeticion: ventana.pPeticion
            pApps: ventana.pApps
            conPeticion: ventana.hayConversacion
        }

        // Pie común: completo solo en Inicio arriba del todo.
        property real kCompacto: inicio.compacto ? 0 : 1
        Behavior on kCompacto { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Pie {
            id: pie
            x: Tema.margen; width: parent.width - 2 * Tema.margen
            opacity: 1 - ventana.pAjustes
            visible: opacity > 0.01
            height: implicitHeight
            y: parent.height - 14 - height
            completo: lienzo.kCompacto * (1 - Math.max(ventana.pDia, ventana.pPeticion, ventana.pArchivo,
                                                        ventana.pApps, ventana.pVentanas, ventana.pAjustes))
            sugerencias: ["Prepara el viaje del jueves", "¿Qué me perdí ayer?"]
            marcador: ventana.pantalla === "peticion" ? "Sigue hablando…"
                    : ventana.pantalla === "dia" ? "«Libérame la tarde del jueves»" : "Pide lo que quieras"
            orbeAnimado: !estadoSistema.pantallaApagada && (ventana.despierto || puente.componiendo)
            onEnviar: (t) => ventana.pide(t)
            onActividad: ventana.despierta()
        }

        // Escribir el nombre de una app ofrece abrirla al momento, sin Alfred.
        SugerenciaApp {
            id: sugerenciaApp
            x: Tema.margen
            y: pie.y - height - 12
            z: 19
            app: ventana.pantalla !== "apps" && !ventana.ventanasAbiertas && !ventana.ajustesAbiertos && pie.escrito.length >= 3
                 ? apps.sugiere(pie.escrito) : null
            onAbrir: (id) => { Qt.inputMethod.reset(); apps.lanza(id); pie.texto = ""; pie.suelta(); ventana.despierta() }
        }

        Deshacer {
            id: deshacer
            x: Tema.margen; width: parent.width - 2 * Tema.margen
            y: pie.y - height - 12
            z: 20
        }

        // Gestos entre pantallas. Un PointHandler pasivo ve el dedo sin
        // quitárselo a nadie (listas, tarjetas, botones siguen funcionando) y
        // decide en los primeros píxeles si el gesto es de navegación.
        Item {
            id: gestos
            anchors.fill: parent
            z: 50
            PointHandler {
                id: dedo
                property string modo: ""          // "", "no", dia, diaCierra, peticion, peticionCierra, apps, appsCierra
                property real x0: 0
                property real y0: 0
                property bool arribaAlEmpezar: false
                property bool finalAlEmpezar: false
                readonly property real borde: Tema.margen + 4
                readonly property real alto: zona.height + zona.y
                readonly property real ancho: lienzo.width

                onActiveChanged: {
                    if (active) {
                        ventana.despierta()
                        modo = ""
                        x0 = point.pressPosition.x; y0 = point.pressPosition.y
                        arribaAlEmpezar = inicio.alPrincipio
                        finalAlEmpezar = diaPantalla.alFinal
                    } else {
                        termina()
                    }
                }
                onPointChanged: if (active) sigue()

                function decide(dx, dy) {
                    const ax = Math.abs(dx), ay = Math.abs(dy)
                    if (Math.max(ax, ay) < 10) return ""
                    if (ventana.deslizandoTarjeta || ventana.archivoAbierto || ventana.ventanasAbiertas
                        || ventana.ajustesAbiertos || bienvenida.abierta) return "no"
                    const p = ventana.pantalla
                    const enZona = y0 > zona.y && y0 < zona.y + zona.height
                    if (p === "inicio") {
                        if (ax > ay * 1.3 && dx < 0 && x0 > ancho - borde && ventana.hayConversacion) return "peticion"
                        if (ay > ax * 1.5 && dy > 0 && arribaAlEmpezar && enZona) return "dia"
                        if (ax > ay * 1.3 && dx > 0 && x0 < borde) return "apps"
                    } else if (p === "dia") {
                        const enCabecera = y0 < zona.y + diaPantalla.altoCabecera
                        if (ay > ax * 1.5 && dy < 0 && (enCabecera || finalAlEmpezar) && enZona) return "diaCierra"
                    } else if (p === "apps") {
                        // El cajón no tiene nada que se deslice en horizontal: vale en cualquier punto.
                        if (ax > ay * 1.3 && dx < 0 && enZona) return "appsCierra"
                    } else if (p === "peticion") {
                        if (ax > ay * 1.3 && dx > 0 && x0 < borde) return "peticionCierra"
                    }
                    return "no"
                }
                function sigue() {
                    const dx = point.position.x - x0, dy = point.position.y - y0
                    if (modo === "") {
                        modo = decide(dx, dy)
                        if (modo === "dia") diaPantalla.alAhora()
                        if (modo !== "" && modo !== "no") { animDia.stop(); animPeticion.stop(); animApps.stop() }
                    }
                    const lim = (v) => Math.max(0, Math.min(1, v))
                    if (modo === "dia") ventana.pDia = lim(dy / alto)
                    else if (modo === "diaCierra") ventana.pDia = lim(1 + dy / alto)
                    else if (modo === "peticion") ventana.pPeticion = lim(-dx / ancho)
                    else if (modo === "peticionCierra") ventana.pPeticion = lim(1 - dx / ancho)
                    else if (modo === "apps") ventana.pApps = lim(dx / ancho)
                    else if (modo === "appsCierra") ventana.pApps = lim(1 + dx / ancho)
                }
                function termina() {
                    const m = modo
                    modo = ""
                    if (m === "" || m === "no") return
                    // Velocidad en unidades de diseño por segundo.
                    const vx = point.velocity.x / ventana.escala, vy = point.velocity.y / ventana.escala
                    let abre
                    if (m === "dia") abre = vy > 700 || (vy > -300 && ventana.pDia > 0.25)
                    // Cerrar desde la cabecera deja poco recorrido (está arriba):
                    // basta con subir un octavo de la pantalla o un gesto rápido.
                    else if (m === "diaCierra") abre = !(vy < -500 || (vy < 300 && ventana.pDia < 0.88))
                    else if (m === "peticion") abre = vx < -700 || (vx < 300 && ventana.pPeticion > 0.25)
                    else if (m === "peticionCierra") abre = !(vx > 700 || (vx > -300 && ventana.pPeticion < 0.75))
                    else if (m === "apps") abre = vx > 700 || (vx > -300 && ventana.pApps > 0.25)
                    else abre = !(vx < -700 || (vx < 300 && ventana.pApps < 0.75))
                    if (m === "dia" || m === "diaCierra") ventana.ve(abre ? "dia" : "inicio")
                    else if (m === "apps" || m === "appsCierra") ventana.ve(abre ? "apps" : "inicio")
                    else ventana.ve(abre ? "peticion" : "inicio")
                }
            }
        }
    }

    // Bienvenida (primer arranque): encima de todo lo del lienzo, gestos incluidos.
    Bienvenida {
        id: bienvenida
        parent: lienzo
        z: 60
        width: lienzo.width; height: lienzo.height
        carpetaDatos: ventana.carpetaDatos
        carpetaPuente: String(ventana.carpetaPuente)
        estadoPuente: puente.estado
        onActividad: ventana.despierta()
        onTerminada: (pedir) => { if (pedir) ventana.pide(pedir) }
    }

    // Ayudas para pruebas: --captura guarda la escena y --salir-tras cierra.
    property bool capturada: false
    function captura() {
        if (capturada) return
        capturada = true
        ventana.contentItem.grabToImage(r => {
            const ok = r.saveToFile(ventana.argumento("--captura"))
            console.info("captura", ok ? "guardada" : "fallida")
        })
    }
    Timer {
        interval: 4000
        running: ventana.argumento("--captura") !== "" && ventana.argumento("--pedir") === ""
        onTriggered: ventana.captura()
    }
    Timer {
        interval: 1500
        running: ventana.argumento("--captura") !== "" && ventana.argumento("--pedir") !== ""
                 && puente.turnos.count > 0 && !puente.componiendo
        onTriggered: ventana.captura()
    }
    Timer {
        interval: Number(ventana.argumento("--salir-tras")) * 1000
        running: ventana.argumento("--salir-tras") !== ""
        onTriggered: Qt.quit()
    }

    Fotogramas {
        ventana: ventana
        visible: ventana.medirFps
        enabled: ventana.medirFps
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6
    }
}
