import QtQuick
import Qt.labs.folderlistmodel

// Lee un directorio con un JSON por fichero y mantiene "modelo" al día
// (roles: fichero, json). Mismo patrón que AlmacenTarjetas: FolderListModel
// para enterarse de los cambios y XMLHttpRequest para leer (exige
// QML_XHR_ALLOW_FILE_READ=1). Solo lee: nunca escribe ni borra.
// Quien escriba aquí debe hacerlo de forma atómica (temporal oculto + rename).
Item {
    id: lector
    property url carpeta
    readonly property alias modelo: filas
    readonly property int total: filas.count
    // Se emite tras cada lectura o retirada (para recalcular lo que dependa).
    signal cambiado()

    property var leidos: ({})

    ListModel { id: filas }

    FolderListModel {
        id: carpetaModelo
        folder: lector.carpeta
        nameFilters: ["*.json"]
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready) lector.sincroniza()
        onCountChanged: lector.sincroniza()
    }
    Connections {
        target: carpetaModelo
        function onDataChanged() { lector.sincroniza() }
    }

    function indice(fichero) {
        for (let i = 0; i < filas.count; i++)
            if (filas.get(i).fichero === fichero) return i
        return -1
    }

    function sincroniza() {
        if (carpetaModelo.status !== FolderListModel.Ready) return
        const presentes = {}
        let quitadas = false
        for (let i = 0; i < carpetaModelo.count; i++) {
            const nombre = carpetaModelo.get(i, "fileName")
            const mtime = String(carpetaModelo.get(i, "fileModified"))
            presentes[nombre] = true
            if (leidos[nombre] !== mtime) {
                leidos[nombre] = mtime
                lee(nombre, carpetaModelo.get(i, "fileUrl"))
            }
        }
        for (let j = filas.count - 1; j >= 0; j--)
            if (!presentes[filas.get(j).fichero]) { filas.remove(j); quitadas = true }
        for (const n in leidos)
            if (!presentes[n]) delete leidos[n]
        if (quitadas) cambiado()
    }

    function lee(nombre, url) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            let d
            try { d = JSON.parse(xhr.responseText) } catch (e) { d = null }
            if (typeof d !== "object" || !d) {
                console.warn("fichero ignorado (JSON no válido):", nombre)
                return
            }
            const i = indice(nombre)
            const fila = { fichero: nombre, json: JSON.stringify(d) }
            if (i >= 0) filas.set(i, fila)
            else filas.append(fila)
            lector.cambiado()
        }
        xhr.open("GET", url)
        xhr.send()
    }
}
