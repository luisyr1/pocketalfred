import QtQuick

// Cliente del puente núcleo↔shell (nucleo/puente.py) y modelo de la conversación.
//
// Transporte de prototipo: ficheros en el directorio del puente
// ($XDG_RUNTIME_DIR/pocketalfred). QML puro no lee SSE ni sockets, pero sí
// ficheros con XMLHttpRequest:
//   - la petición se deja con PUT en peticiones/<id>.json
//     (exige QML_XHR_ALLOW_FILE_WRITE=1);
//   - los eventos se leen de eventos/<id>.jsonl, sondeando cada 100 ms solo
//     mientras hay un turno abierto (exige QML_XHR_ALLOW_FILE_READ=1).
// La forma final será un anfitrión C++ con un socket Unix.
//
// El registro (console) anota tiempos y tamaños, nunca el texto.
Item {
    id: puente
    property url carpeta
    // arrancando, listo, ocupado, error, sin puente
    property string estado: "sin puente"
    property string agente: ""
    readonly property bool componiendo: turnosAbiertos > 0
    property int turnosAbiertos: 0
    readonly property alias turnos: modelo

    // Un turno por petición. herramientas: JSON [{nombre, llamada, estado, denegada}]
    // estado del turno: enviando, componiendo, listo, error, cancelado
    ListModel { id: modelo }

    // id -> { fila, leidas, t0, primer, ultimoEvento }
    property var seguimiento: ({})

    function nuevoId() {
        return Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e9).toString(36)
    }

    function fila(id) {
        for (let i = 0; i < modelo.count; i++)
            if (modelo.get(i).clave === id) return i
        return -1
    }

    function escribe(nombre, objeto, alFallar) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            // file:// no da códigos HTTP: 0 o 200 es éxito.
            if (xhr.status !== 0 && xhr.status !== 200 && alFallar) alFallar()
        }
        xhr.open("PUT", carpeta + "/peticiones/" + nombre)
        xhr.send(JSON.stringify(objeto))
    }

    // Envía un texto y devuelve el id del turno.
    function pedir(texto) {
        const id = nuevoId()
        modelo.append({ clave: id, pregunta: texto, respuesta: "", estado: "enviando",
                        error: "", tipoError: "", herramientas: "[]", pensando: false })
        seguimiento[id] = { leidas: 0, t0: Date.now(), primer: -1, ultimoEvento: Date.now(), recibida: false }
        turnosAbiertos++
        escribe(id + ".json", { id: id, texto: texto },
                () => cierraConError(id, "otro", "No pude dejar la petición al puente."))
        console.info("petición", id, "enviada (" + texto.length + " caracteres)")
        sondeo.start()
        return id
    }

    function reintentar(id) {
        const i = fila(id)
        if (i < 0) return
        const texto = modelo.get(i).pregunta
        modelo.remove(i)
        pedir(texto)
    }

    function cancelar(id) {
        escribe(id + "-c.json", { id: id, accion: "cancelar" })
    }

    function cierraConError(id, tipo, mensaje) {
        const i = fila(id)
        if (i < 0 || !seguimiento[id]) return
        modelo.setProperty(i, "estado", "error")
        modelo.setProperty(i, "tipoError", tipo)
        modelo.setProperty(i, "error", mensaje)
        cierra(id)
    }

    function cierra(id) {
        if (!seguimiento[id]) return
        delete seguimiento[id]
        turnosAbiertos = Math.max(0, turnosAbiertos - 1)
        if (turnosAbiertos === 0) sondeo.stop()
    }

    function aplica(id, ev) {
        const i = fila(id)
        const s = seguimiento[id]
        if (i < 0 || !s) return
        s.ultimoEvento = Date.now()
        switch (ev.t) {
        case "recibida":
            s.recibida = true
            modelo.setProperty(i, "estado", "componiendo")
            break
        case "pensando":
            modelo.setProperty(i, "pensando", true)
            break
        case "texto":
            if (s.primer < 0) {
                s.primer = Date.now() - s.t0
                console.info("turno", id, "primer fragmento a", s.primer, "ms (puente:", ev.ms, "ms)")
            }
            modelo.setProperty(i, "respuesta", modelo.get(i).respuesta + ev.d)
            break
        case "herramienta": {
            const h = JSON.parse(modelo.get(i).herramientas)
            if (ev.fase === "inicio") {
                h.push({ nombre: ev.nombre, llamada: ev.llamada, estado: "corriendo" })
            } else {
                let k = h.findIndex(x => x.llamada === ev.llamada)
                if (k < 0) k = h.findIndex(x => x.nombre === ev.nombre && x.estado === "corriendo")
                if (k >= 0) h[k].estado = ev.ok ? "hecha" : "fallida"
            }
            modelo.setProperty(i, "herramientas", JSON.stringify(h))
            console.info("turno", id, "herramienta", ev.nombre, ev.fase, ev.fase === "fin" ? (ev.ok ? "ok" : "fallida") : "", "a", ev.ms, "ms")
            break
        }
        case "permiso": {
            // El puente deniega lo que pide permiso. Se marca la herramienta
            // que lo pidió (la última en curso, casi siempre la terminal); si
            // no hay ninguna, se añade un paso. ev.nombre es la descripción
            // que da Hermes ("script execution via -e/-c flag", "Approve
            // edit"...): no se enseña tal cual (ver Pasos.qml).
            const h = JSON.parse(modelo.get(i).herramientas)
            let k = -1
            for (let j = h.length - 1; j >= 0; j--)
                if (h[j].estado === "corriendo") { k = j; break }
            if (k >= 0) h[k].denegada = true
            else h.push({ nombre: /edit/i.test(ev.nombre || "") ? "editar" : "terminal",
                          llamada: "", estado: "fallida", denegada: true })
            modelo.setProperty(i, "herramientas", JSON.stringify(h))
            break
        }
        case "fin":
            modelo.setProperty(i, "estado", ev.motivo === "cancelled" ? "cancelado" : "listo")
            console.info("turno", id, "fin a", Date.now() - s.t0, "ms (puente:", ev.ms, "ms,",
                         modelo.get(i).respuesta.length, "caracteres)")
            cierra(id)
            break
        case "error":
            console.warn("turno", id, "error", ev.tipo, "a", ev.ms, "ms")
            cierraConError(id, ev.tipo, ev.mensaje)
            break
        }
    }

    function lee(id) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            const s = seguimiento[id]
            if (!s || !xhr.responseText) return
            const lineas = xhr.responseText.split("\n")
            // La última pieza está a medias o vacía: no se procesa todavía.
            for (let k = s.leidas; k < lineas.length - 1; k++) {
                let ev
                try { ev = JSON.parse(lineas[k]) } catch (e) { continue }
                s.leidas = k + 1
                aplica(id, ev)
                if (!seguimiento[id]) return
            }
        }
        xhr.open("GET", carpeta + "/eventos/" + id + ".jsonl")
        xhr.send()
    }

    Timer {
        id: sondeo
        interval: 100; repeat: true
        onTriggered: {
            const ahora = Date.now()
            for (const id in puente.seguimiento) {
                const s = puente.seguimiento[id]
                if (!s.recibida && ahora - s.t0 > 15000)
                    puente.cierraConError(id, "puente", "El puente con el núcleo no responde.")
                else if (ahora - s.ultimoEvento > 360000)
                    puente.cierraConError(id, "tiempo", "El núcleo tarda demasiado en responder.")
                else
                    puente.lee(id)
            }
        }
    }

    // Estado del puente: fichero pequeño, una vez por segundo. Solo cambia
    // propiedades cuando el valor es distinto, así que no fuerza redibujados.
    function leeEstado() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let e = null
            try { e = JSON.parse(xhr.responseText) } catch (err) { e = null }
            const nuevo = e ? (e.estado === "error" ? "error" : e.estado) : "sin puente"
            if (nuevo !== puente.estado) {
                puente.estado = nuevo
                console.info("puente:", nuevo, e && e.detalle ? "(" + e.detalle + ")" : "")
            }
            if (e && e.agente !== puente.agente) puente.agente = e.agente
        }
        xhr.open("GET", carpeta + "/estado.json")
        xhr.send()
    }
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: puente.leeEstado() }
}
