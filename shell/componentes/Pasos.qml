import QtQuick

// Fila de pasos de un turno en chips: ✓ hecho, ● en curso, ○ pendiente, ✕ fallido.
// Pasos: "entendido", una chip por herramienta que usa el agente (con nombre
// para personas, ver "etiquetas"), y "respuesta".
Flow {
    id: pasos
    property string estado: "enviando"     // estado del turno (Puente.qml)
    property var herramientas: []           // [{nombre, llamada, estado}]
    property bool hayTexto: false
    property bool pensando: false
    spacing: 6

    // Nombres internos del agente (Hermes) -> etiqueta para la persona.
    // null: paso interno que no aporta y no se enseña.
    readonly property var etiquetas: ({
        crear_tarjeta: "creando tarjeta",
        anotar_en_dia: "anotando en tu día",
        tool_describe: "consultando herramientas", tool_search: "consultando herramientas",
        tools_list: "consultando herramientas",
        skills_list: "leyendo instrucciones", skill_view: "leyendo instrucciones",
        skill_manage: "guardando instrucciones",
        terminal: "terminal", process_manage: "terminal", read_terminal: "terminal",
        execute_code: "ejecutando código",
        read_file: "leyendo ficheros", search_files: "buscando ficheros",
        write_file: "escribiendo ficheros", patch: "editando ficheros",
        web_search: "buscando en la web", x_search: "buscando en la web", web_extract: "leyendo la web",
        memory: "memoria", session_search: "buscando en conversaciones",
        clarify: "preguntando", delegate_task: "subagente",
        cronjob: "programando tarea", cronjob_manage: "programando tarea",
        vision_analyze: "mirando la imagen", video_analyze: "mirando el vídeo",
        image_generate: "creando imagen", video_generate: "creando vídeo",
        text_to_speech: "voz", send_message: "enviando mensaje",
        todo: null, todo_list: null, close_terminal: null, show_tip: null
    })
    // Pasos que se agrupan sin "×n": repetirlos no dice nada.
    readonly property var sinCuenta: ["consultando herramientas", "leyendo instrucciones"]

    // "mcp__telefono__crear_tarjeta" o "mcp_telefono_crear_tarjeta" -> "crear_tarjeta"
    function interno(n) {
        return String(n).trim().replace(/^mcp_+[A-Za-z0-9-]+?_+/, "").toLowerCase()
    }
    // Etiqueta legible; null si se oculta. Lo desconocido, con nombre genérico.
    function etiqueta(n) {
        const k = interno(n)
        if (k in etiquetas) return etiquetas[k]
        if (k.startsWith("browser_")) return "navegando"
        return "otra herramienta"
    }

    readonly property bool terminado: estado === "listo" || estado === "error" || estado === "cancelado"
    readonly property bool herramientaEnCurso: herramientas.some(h => h.estado === "corriendo")

    readonly property var lista: {
        const l = []
        l.push({ texto: pensando && estado === "componiendo" && !hayTexto && herramientas.length === 0
                        ? "pensando" : "entendido",
                 marca: estado === "enviando" ? "○"
                      : (pensando && !hayTexto && herramientas.length === 0 && !terminado ? "●" : "✓") })
        // Una chip por herramienta distinta, en orden de primer uso, con "×n"
        // si se repite (Hermes encadena búsquedas, lecturas...).
        // Lo denegado va aparte: "terminal (no permitido)". Lo interno, fuera.
        const grupos = []
        for (const h of herramientas) {
            const base = h.denegada ? (h.nombre === "editar" ? "editar ficheros" : etiqueta(h.nombre) || "acción")
                                    : etiqueta(h.nombre)
            if (base === null) continue
            const nombre = h.denegada ? base + " (no permitido)" : base
            let g = grupos.find(x => x.nombre === nombre)
            if (!g) { g = { nombre: nombre, n: 0, corriendo: false, fallida: false }; grupos.push(g) }
            g.n++
            if (h.estado === "corriendo" && !h.denegada) g.corriendo = true
            // Cuenta el último intento: si falló y se repitió bien, va bien.
            else g.fallida = h.estado === "fallida" || !!h.denegada
        }
        for (const g of grupos)
            l.push({ texto: g.nombre + (g.n > 1 && sinCuenta.indexOf(g.nombre) < 0 ? " ×" + g.n : ""),
                     marca: g.corriendo ? (terminado ? "✕" : "●") : g.fallida ? "✕" : "✓" })
        let m = "○"
        if (estado === "listo") m = "✓"
        else if (estado === "error" || estado === "cancelado") m = "✕"
        else if (hayTexto && !herramientaEnCurso) m = "●"
        l.push({ texto: "respuesta", marca: m })
        return l
    }

    Repeater {
        model: pasos.lista
        delegate: Rectangle {
            required property var modelData
            readonly property bool enCurso: modelData.marca === "●"
            readonly property bool fallo: modelData.marca === "✕"
            height: 28
            width: fila.implicitWidth + 20
            radius: 8
            color: enCurso ? Tema.esperaFondo : Tema.tarjeta
            border.color: enCurso ? Tema.espera : Tema.borde
            Row {
                id: fila
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: modelData.marca
                    font.family: Tema.fuenteMono; font.pixelSize: 12
                    color: enCurso ? Tema.espera : fallo ? Tema.espera : modelData.marca === "✓" ? Tema.acento : Tema.textoTenue
                }
                Text {
                    text: modelData.texto
                    font.family: Tema.fuenteMono; font.pixelSize: 12
                    color: enCurso ? Tema.espera : modelData.marca === "○" ? Tema.textoTenue : Tema.acentoClaro
                }
            }
        }
    }
}
