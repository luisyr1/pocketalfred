import QtQuick
import Qt.labs.folderlistmodel

// Apps clásicas y ventanas abiertas, de lo que publica el ayudante de la
// sesión (sesion/ayudante.py, docs/APPS.md) en $XDG_RUNTIME_DIR/pocketalfred/:
//
//   apps.json      { "version": 1, "apps": [ { "id", "tipo": "app"|"creacion",
//                    "nombre", "descripcion", "claves", "icono", "veces",
//                    "ultima", "creadoPor" } ] }
//   ventanas.json  { "version": 1, "delante": "shell"|"app",
//                    "ventanas": [ { "id": "v3", "app", "titulo", "nombre",
//                                    "icono", "catalogo", "activa" } ],
//                    "orden": { "n": 4, "vista": "ventanas"|"inicio"|"" } }
//
// Sin ayudante (en el ordenador, en Phosh) no hay ficheros: "disponible"
// queda en false y el cajón lo dice. Sin sondeo: FolderListModel (inotify)
// y el ayudante reescribe los ficheros de forma atómica solo si cambian.
//
// Lanzar, activar, cerrar y volver se piden al puente (cola acciones/), que
// los pasa al ayudante: el shell solo da identificadores, nunca comandos.
// Todo esto son datos personales: no se anota en el registro ni un nombre.
Item {
    id: apps
    property url carpeta
    property url carpetaAcciones
    property bool disponible: false
    property var lista: []          // apps.json -> apps
    property var ventanas: []       // ventanas.json -> ventanas
    property string delante: "shell"
    readonly property int abiertas: ventanas.length
    signal orden(string vista)

    property int ordenVista: -1     // última orden atendida (-1: aún sin leer)

    FolderListModel {
        id: vigia
        folder: apps.carpeta
        nameFilters: ["apps.json", "ventanas.json"]
        showDirs: false
        showHidden: false
        onStatusChanged: if (status === FolderListModel.Ready) apps.relee()
        onCountChanged: apps.relee()
    }
    Connections {
        target: vigia
        function onDataChanged() { apps.relee() }
    }

    property var ultimo: ({})
    function relee() {
        if (vigia.status !== FolderListModel.Ready) return
        const hay = {}
        for (let i = 0; i < vigia.count; i++) hay[vigia.get(i, "fileName")] = true
        if (!hay["apps.json"]) { lista = []; disponible = false; ultimo["apps.json"] = "" }
        else lee("apps.json")
        if (!hay["ventanas.json"]) { ventanas = []; delante = "shell"; ultimo["ventanas.json"] = "" }
        else lee("ventanas.json")
    }
    function lee(nombre) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (!xhr.responseText || xhr.responseText === apps.ultimo[nombre]) return
            apps.ultimo[nombre] = xhr.responseText
            let d = null
            try { d = JSON.parse(xhr.responseText) } catch (e) { d = null }
            if (!d || d.version !== 1) return
            if (nombre === "apps.json") {
                apps.lista = Array.isArray(d.apps) ? d.apps : []
                if (!apps.disponible) console.info("catálogo de apps:", apps.lista.length, "entradas")
                apps.disponible = true
            } else {
                apps.ventanas = Array.isArray(d.ventanas) ? d.ventanas : []
                apps.delante = d.delante === "app" ? "app" : "shell"
                const o = d.orden || {}
                const n = Number(o.n) || 0
                // La primera lectura solo fija la referencia: no repite órdenes viejas.
                if (apps.ordenVista >= 0 && n > apps.ordenVista) apps.orden(String(o.vista || ""))
                apps.ordenVista = n
            }
        }
        xhr.open("GET", carpeta + "/" + nombre)
        xhr.send()
    }

    // --- acciones (al puente) ------------------------------------------------
    function pide(objeto) {
        const id = Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e6).toString(36)
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status !== 0 && xhr.status !== 200)
                console.warn("acción", objeto.accion, ": no pude dejarla al puente")
        }
        xhr.open("PUT", carpetaAcciones + "/" + id + ".json")
        xhr.send(JSON.stringify(Object.assign({ id: id }, objeto)))
        console.info("acción", objeto.accion, "(al puente)")
    }
    // Las vistas del propio shell (tipo "sistema", como Ajustes) se abren aquí
    // mismo, sin pasar por el ayudante.
    function lanza(id) {
        const a = lista.find(x => x.id === id)
        if (a && a.tipo === "sistema") { orden(String(a.vista || "")); return }
        pide({ accion: "lanzar_app", app: id })
    }
    function activa(v) { pide({ accion: "activar_ventana", ventana: v }) }
    function cierra(v) { pide({ accion: "cerrar_ventana", ventana: v }) }
    function volver() { pide({ accion: "volver_a_alfred" }) }

    function abierta(id) {
        for (let i = 0; i < ventanas.length; i++)
            if (ventanas[i].catalogo === id) return true
        return false
    }

    // --- búsqueda ------------------------------------------------------------
    function norma(t) {
        let s = String(t || "").toLowerCase()
        try { s = s.normalize("NFD").replace(/[̀-ͯ]/g, "") } catch (e) {}
        return s.trim()
    }
    // 4 nombre empieza así, 3 una palabra del nombre, 2 una palabra clave,
    // 1 contiene; 0 nada.
    function puntua(a, q) {
        const n = norma(a.nombre)
        if (n.startsWith(q)) return 4
        if (n.split(/[\s\-_.]+/).some(p => p.startsWith(q))) return 3
        const claves = (a.claves || []).map(norma)
        if (claves.some(k => k.startsWith(q))) return 2
        if (q.length >= 3 && (n.indexOf(q) >= 0 || norma(a.descripcion).indexOf(q) >= 0)) return 1
        return 0
    }
    function busca(texto) {
        const q = norma(texto)
        if (!q) return []
        const r = []
        for (const a of lista) {
            const p = puntua(a, q)
            if (p > 0) r.push({ a: a, p: p })
        }
        r.sort((x, y) => (y.p - x.p) || (y.a.tipo === "creacion") - (x.a.tipo === "creacion")
                         || x.a.nombre.localeCompare(y.a.nombre, "es"))
        return r.map(x => x.a)
    }
    // Sugerencia inmediata para el campo principal: "calcu", "abre la calcu",
    // "abrir ajustes"... Solo si el texto parece el nombre de una app (nunca
    // con frases largas: eso es para Alfred).
    function sugiere(texto) {
        let q = norma(texto)
        q = q.replace(/^(abre(me)?|abrir|abra|lanza|pon(me)?|ensename|ir a|ve a)\s+/, "")
             .replace(/^(el|la|los|las|mi|una?)\s+/, "").replace(/^app\s+(de\s+)?/, "")
        if (q.length < 3 || q.split(/\s+/).length > 3) return null
        let mejor = null, pm = 0
        for (const a of lista) {
            const p = puntua(a, q)
            if (p >= 3 && p > pm) { mejor = a; pm = p }
        }
        return mejor
    }

    // Secciones del cajón sin búsqueda: creaciones, recientes (las 4 últimas
    // abiertas desde pocketAlfred) y todas por orden alfabético.
    readonly property var creaciones: lista.filter(a => a.tipo === "creacion")
    readonly property var recientes: lista.filter(a => a.tipo === "app" && a.ultima)
                                          .sort((x, y) => String(y.ultima).localeCompare(String(x.ultima)))
                                          .slice(0, 4)
    // Ajustes (tipo "sistema") va aparte, en la sección pocketAlfred del cajón.
    readonly property var todas: lista.filter(a => a.tipo !== "creacion" && a.tipo !== "sistema")
                                      .sort((x, y) => x.nombre.localeCompare(y.nombre, "es"))
}
