import QtQuick
import Qt.labs.folderlistmodel

// Estado real del sistema que publica el ayudante de la sesión
// (sesion/ayudante.py) en $XDG_RUNTIME_DIR/pocketalfred/sistema.json:
//
//   { "version": 1, "actualizado": "...",
//     "bateria": { "presente": true, "porcentaje": 91, "estado": "llena",
//                  "cargando": true, "minutos": null },
//     "red": { "tipo": "wifi", "conectada": true, "internet": "total",
//              "intensidad": 3, "wifiEncendida": true },
//     "bluetooth": { "presente": true, "encendido": true, "conectados": 0 },
//     "zona": "Atlantic/Reykjavik", "desfase": "+00:00",
//     "pantalla": "encendida", "escudo": "bajado", "shell": true, "avisos": 0,
//     "bloqueo": "desactivado",
//     "sesion": { "conf": {...sesion.conf...}, "pendientes": [], "bloqueoPosible": true,
//                 "falta": [], "confirmando": false,
//                 "brillo": { "disponible": true, "porcentaje": 30 },
//                 "ultimo": { "id", "clave", "resultado" } } }
//
// "sesion" es lo que enseña y cambia Ajustes (docs/AJUSTES.md).
//
// Sin ayudante (en el ordenador, o dentro de Phosh) no hay fichero:
// "disponible" queda en false y quien lo pinta no enseña nada.
//
// Sin sondeo: FolderListModel vigila el directorio (inotify) y el ayudante
// reemplaza el fichero de forma atómica solo cuando algo cambia.
Item {
    id: sistema
    property url carpeta
    property bool disponible: false
    property var bateria: null
    property var red: null
    property var bluetooth: null
    property string zona: ""
    property bool pantallaApagada: false
    property var sesion: null

    // "Atlantic/Reykjavik" -> "Reykjavik"; "America/Argentina/Salta" -> "Salta"
    readonly property string ciudad: zona ? zona.split("/").pop().replace(/_/g, " ") : ""

    FolderListModel {
        id: vigia
        folder: sistema.carpeta
        nameFilters: ["sistema.json"]
        showDirs: false
        showHidden: false
        onStatusChanged: if (status === FolderListModel.Ready) sistema.relee()
        onCountChanged: sistema.relee()
    }
    Connections {
        target: vigia
        function onDataChanged() { sistema.relee() }
    }

    property string ultimo: ""
    function relee() {
        if (vigia.status !== FolderListModel.Ready) return
        if (vigia.count === 0) { aplica(null); return }
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.responseText === sistema.ultimo) return
            sistema.ultimo = xhr.responseText
            let d = null
            try { d = JSON.parse(xhr.responseText) } catch (e) { d = null }
            sistema.aplica(d)
        }
        xhr.open("GET", carpeta + "/sistema.json")
        xhr.send()
    }

    function aplica(d) {
        const ok = !!d && d.version === 1
        if (ok !== disponible) console.info("estado del sistema:", ok ? "disponible" : "sin ayudante")
        disponible = ok
        bateria = ok ? d.bateria : null
        red = ok ? d.red : null
        bluetooth = ok ? d.bluetooth : null
        zona = ok && d.zona ? d.zona : ""
        pantallaApagada = ok && d.pantalla === "apagada"
        sesion = ok && d.sesion && typeof d.sesion === "object" ? d.sesion : null
    }
}
