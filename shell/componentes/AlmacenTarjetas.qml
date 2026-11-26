import QtQuick
import Qt.labs.folderlistmodel

// Vigila un directorio con un JSON por tarjeta y mantiene "modelo" al día.
//
// Formato (version 1):
//   { "version": 1, "tipo": "vuelo", "titulo": "...", "campos": { ... },
//     "caduca": "2026-11-26T12:30:00+01:00", "fijada": false, "creada": "..." }
//
// - Solo se leen ficheros *.json. Quien escriba tarjetas debe hacerlo de forma
//   atómica (escribir "x.json.tmp" y renombrar a "x.json") para que el shell
//   nunca lea un fichero a medias.
// - Una tarjeta no fijada desaparece cuando llega "caduca". El shell no borra
//   ni escribe tarjetas: solo lee. Lo que cambia una tarjeta (descartar al
//   archivo, conservar, soltar, responder una invitación, recuperar) se le
//   pide al puente (nucleo/puente.py) con un fichero en su cola "acciones/"
//   (función pide). El puente pasa también las caducadas al archivo. Los
//   avisos los cierra el ayudante de la sesión (buzón "avisos/").
// - Orden: fijadas; después las que esperan una decisión (aprobación,
//   invitación sin responder); después el resto. Dentro de cada grupo, la
//   que antes caduca, arriba.
// - Leer ficheros locales con XMLHttpRequest exige QML_XHR_ALLOW_FILE_READ=1.
Item {
    id: almacen
    property url carpeta
    // Buzón del ayudante de la sesión: las respuestas a los avisos (cerrar o
    // una acción) se dejan aquí como {id, accion}.
    property url carpetaAvisos
    // Cola de acciones del puente ($XDG_RUNTIME_DIR/pocketalfred/acciones).
    property url carpetaAcciones
    property date ahora: new Date()
    readonly property alias modelo: tarjetas
    readonly property int total: tarjetas.count

    // fichero -> fecha de modificación leída (para no releer lo que no cambió)
    property var leidos: ({})

    // fichero -> estado del shell mientras el puente hace su parte, p. ej.
    // { respuesta: "aceptada" } en una invitación hasta que el JSON la trae.
    property var locales: ({})

    // Pide una acción al puente: descartar, conservar, soltar, responder,
    // recuperar, vaciar_caducadas. extra: { por: "deslizar"|"boton",
    // respuesta, deshacer }. Devuelve false si no se pudo dejar.
    function pide(accion, fichero, extra) {
        const id = Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e6).toString(36)
        const p = Object.assign({ id: id, accion: accion, fichero: fichero }, extra || {})
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.status !== 0 && xhr.status !== 200)
                console.warn("acción", accion, ": no pude dejarla al puente")
        }
        xhr.open("PUT", carpetaAcciones + "/" + id + ".json")
        xhr.send(JSON.stringify(p))
        console.info("acción", accion, "(al puente)")
        return true
    }

    // La tarjeta estuvo en pantalla: señal "vista" para el aprendizaje (el puente
    // la anota sin contenido). Una vez por tarjeta mientras vive el shell.
    property var vistas: ({})
    function vista(fichero) {
        if (!fichero || vistas[fichero]) return
        vistas[fichero] = true
        pide("vista", fichero, { por: "pantalla" })
    }

    // Acción pulsada en una tarjeta. Se anota en el registro (stderr) sin el
    // contenido de la tarjeta: solo fichero, tipo y acción.
    function accion(fichero, nombre) {
        const i = indice(fichero)
        if (i < 0) return
        let d = {}
        try { d = JSON.parse(tarjetas.get(i).json) } catch (e) { d = {} }
        const tipo = d.tipo || ""
        if (tipo === "invitacion" && ["pendiente", "aceptada", "quiza", "rechazada"].indexOf(nombre) >= 0) {
            ponLocal(fichero, { respuesta: nombre })
            // Se guarda en el propio JSON (lo hace el puente) para que sobreviva
            // a cerrar el shell. No se envía nada fuera del teléfono.
            pide("responder", fichero, { respuesta: nombre, por: "boton" })
            console.info("invitación", fichero, "→", nombre, "(se guarda en la tarjeta; no se envía nada)")
            // Respondida deja de esperar decisión (o vuelve a esperarla con "Cambiar").
            const e = espera(fichero, d)
            if (e !== tarjetas.get(i).espera) {
                tarjetas.setProperty(i, "espera", e)
                recoloca(i)
            }
            return
        }
        if (tipo === "aviso") {
            const id = d.campos ? Number(d.campos.id) : NaN
            if (!(id > 0)) return
            // "cerrar" (botón, deslizar) solo cierra; una acción solo sale si la persona la
            // confirmó en la tarjeta ("confirmada:<clave>", TarjetaAviso.qml). Lo demás no sale.
            let respuesta
            if (nombre === "cerrar") respuesta = { id: id, accion: "cerrar" }
            else if (nombre.startsWith("confirmada:")) respuesta = { id: id, accion: nombre.slice(11), confirmada: true }
            else { console.warn("aviso", id, ": acción sin confirmar; no se envía"); return }
            ponLocal(fichero, { enviada: respuesta.accion })
            const xhr = new XMLHttpRequest()
            xhr.onreadystatechange = function() {
                if (xhr.readyState !== XMLHttpRequest.DONE) return
                if (xhr.status !== 0 && xhr.status !== 200) {
                    console.warn("aviso", id, ": no pude dejar la respuesta (¿hay ayudante?)")
                    ponLocal(fichero, { enviada: "" })
                }
            }
            xhr.open("PUT", carpetaAvisos + "/" + id + "-" + Date.now().toString(36) + ".json")
            xhr.send(JSON.stringify(respuesta))
            console.info("aviso", id, "→", respuesta.confirmada ? "acción confirmada" : "cerrar", "(al ayudante)")
            return
        }
        console.info("acción", nombre, "en", fichero, "tipo", tipo, "(sin núcleo todavía)")
    }

    function ponLocal(fichero, cambios) {
        const l = Object.assign({}, locales)
        l[fichero] = Object.assign({}, l[fichero] || {}, cambios)
        locales = l
    }

    ListModel { id: tarjetas }   // roles: fichero, json, caducaMs, fijada, espera

    FolderListModel {
        id: carpetaModelo
        folder: almacen.carpeta
        nameFilters: ["*.json"]
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready) almacen.sincroniza()
        onCountChanged: almacen.sincroniza()
    }
    Connections {
        target: carpetaModelo
        function onDataChanged() { almacen.sincroniza() }
    }

    Timer {
        // Caducidad y repaso de seguridad, una vez por segundo.
        interval: 1000; running: true; repeat: true
        onTriggered: { almacen.ahora = new Date(); almacen.retiraCaducadas(); almacen.sincroniza() }
    }

    function indice(fichero) {
        for (let i = 0; i < tarjetas.count; i++)
            if (tarjetas.get(i).fichero === fichero) return i
        return -1
    }

    function sincroniza() {
        if (carpetaModelo.status !== FolderListModel.Ready) return
        const presentes = {}
        for (let i = 0; i < carpetaModelo.count; i++) {
            const nombre = carpetaModelo.get(i, "fileName")
            const mtime = String(carpetaModelo.get(i, "fileModified"))
            presentes[nombre] = true
            if (leidos[nombre] !== mtime) {
                leidos[nombre] = mtime
                lee(nombre, carpetaModelo.get(i, "fileUrl"))
            }
        }
        for (let j = tarjetas.count - 1; j >= 0; j--)
            if (!presentes[tarjetas.get(j).fichero]) tarjetas.remove(j)
        for (const n in leidos)
            if (!presentes[n]) delete leidos[n]
    }

    function lee(nombre, url) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let d
            try { d = JSON.parse(xhr.responseText) }
            catch (e) { console.warn("tarjeta ignorada (JSON no válido):", nombre); return }
            coloca(nombre, d)
        }
        xhr.open("GET", url)
        xhr.send()
    }

    function caducaMs(d) {
        const t = d.caduca ? Date.parse(d.caduca) : NaN
        return isNaN(t) ? 8.64e15 : t
    }

    function coloca(nombre, d) {
        if (typeof d !== "object" || !d || typeof d.tipo !== "string") {
            console.warn("tarjeta ignorada (falta 'tipo'):", nombre)
            return
        }
        const fila = { fichero: nombre, json: JSON.stringify(d), caducaMs: caducaMs(d), fijada: !!d.fijada,
                       espera: espera(nombre, d) }
        const previa = indice(nombre)
        if (!fila.fijada && fila.caducaMs <= Date.now()) {
            if (previa >= 0) tarjetas.remove(previa)
            return
        }
        if (previa >= 0) {
            const o = tarjetas.get(previa)
            const mismoOrden = o.fijada === fila.fijada && o.caducaMs === fila.caducaMs && o.espera === fila.espera
            tarjetas.set(previa, fila)
            // Cambió lo que decide el orden (se fijó, cambió la caducidad o
            // dejó de esperar): se mueve sin recrear el delegado.
            if (!mismoOrden) recoloca(previa)
            return
        }
        tarjetas.insert(posicion(fila), fila)
        if (previa < 0) console.info("tarjeta nueva:", nombre, "tipo", d.tipo)
    }

    // ¿Espera una decisión de la persona? Aprobaciones siempre; invitaciones
    // mientras no tengan respuesta (la del shell, si la hay, manda).
    function espera(fichero, d) {
        if (d.tipo === "aprobacion") return true
        if (d.tipo === "invitacion") {
            const l = locales[fichero] || {}
            return (l.respuesta || (d.campos && d.campos.respuesta) || "pendiente") === "pendiente"
        }
        return false
    }

    // Orden: fijadas, después las que esperan decisión, después el resto;
    // dentro de cada grupo, la que antes caduca arriba.
    function grupo(f) { return f.fijada ? 0 : f.espera ? 1 : 2 }
    function antes(a, b) {
        const ga = grupo(a), gb = grupo(b)
        return ga !== gb ? ga < gb : a.caducaMs < b.caducaMs
    }
    function posicion(fila, salvo) {
        let pos = 0
        for (let k = 0; k < tarjetas.count; k++) {
            if (k === salvo) continue
            if (antes(fila, tarjetas.get(k))) break
            pos++
        }
        return pos
    }
    function recoloca(i) {
        const o = tarjetas.get(i)
        const destino = posicion({ fijada: o.fijada, espera: o.espera, caducaMs: o.caducaMs }, i)
        if (destino !== i) tarjetas.move(i, destino, 1)
    }

    function retiraCaducadas() {
        const t = Date.now()
        for (let i = tarjetas.count - 1; i >= 0; i--) {
            const o = tarjetas.get(i)
            if (!o.fijada && o.caducaMs <= t) {
                console.info("tarjeta caducada:", o.fichero)
                tarjetas.remove(i)
            }
        }
    }
}
