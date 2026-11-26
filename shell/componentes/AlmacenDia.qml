import QtQuick

// Línea de tiempo "Tu día" (formato en docs/DIA.md). Junta dos fuentes:
//   - las entradas de $XDG_DATA_HOME/pocketalfred/dia/*.json (las escribe el
//     núcleo con anotar_en_dia, y crear_tarjeta cuando la tarjeta tiene hora);
//   - las tarjetas con hora propia que no tienen entrada (las creadas antes de
//     que existiera el día, o por otra vía). Se marcan "derivada".
// "entradas" va ordenada por hora y solo trae desde las 00:00 de hoy. El reloj
// "ahora" avanza una vez por minuto, alineado al cambio de minuto: nada de lo
// que dependa de él se redibuja más a menudo.
Item {
    id: dia
    property url carpeta
    property AlmacenTarjetas tarjetas: null
    property date ahora: new Date()
    // [{clave, ms, iso, titulo, detalle, origen, agente, estado, progreso,
    //   tarjeta, derivada}]
    property var entradas: []
    readonly property int total: entradas.length
    // Las de hoy (para el resumen de Inicio).
    readonly property var deHoy: {
        const fin = new Date(ahora); fin.setHours(24, 0, 0, 0)
        return entradas.filter(e => e.ms < fin.getTime())
    }

    // Campo con la hora propia de cada tipo de tarjeta (igual que en el servidor).
    // "embargo" es el nombre antiguo de "programada" (tarjetas ya guardadas).
    readonly property var horaDeTipo: ({ vuelo: "salida", reunion: "inicio", invitacion: "inicio",
                                         programada: "desde", embargo: "levanta", paquete: "franjaInicio" })

    LectorCarpeta {
        id: lector
        carpeta: dia.carpeta
        onCambiado: Qt.callLater(dia.recalcula)
    }
    Connections {
        target: dia.tarjetas ? dia.tarjetas.modelo : null
        function onCountChanged() { Qt.callLater(dia.recalcula) }
        function onDataChanged() { Qt.callLater(dia.recalcula) }
    }

    // Un tic por minuto, alineado: se programa para el segundo 0 del siguiente.
    Timer {
        id: minuto
        repeat: false; running: true
        interval: 60000 - (Date.now() % 60000) + 50
        onTriggered: {
            dia.ahora = new Date()
            interval = 60000 - (Date.now() % 60000) + 50
            start()
        }
    }

    function detalleDe(d) {
        const c = d.campos || {}
        switch (d.tipo) {
        case "vuelo": return (c.origen || "") + " → " + (c.destino || "") + (c.puerta ? " · puerta " + c.puerta : "")
        case "reunion": return c.lugar || ""
        case "invitacion": return "invita " + (c.de || "") + (c.lugar ? " · " + c.lugar : "")
        case "programada":
        case "embargo": return "ya se puede publicar"
        case "paquete": return "llega " + Tema.franja(c.franjaInicio, c.franjaFin)
        }
        return ""
    }

    function recalcula() {
        const hoy = new Date(); hoy.setHours(0, 0, 0, 0)
        const desde = hoy.getTime()
        const lista = []
        const conEntrada = {}
        for (let i = 0; i < lector.modelo.count; i++) {
            const f = lector.modelo.get(i)
            let e
            try { e = JSON.parse(f.json) } catch (x) { continue }
            const ms = Date.parse(e.hora)
            if (isNaN(ms) || typeof e.titulo !== "string") continue
            if (e.tarjeta) conEntrada[e.tarjeta] = true
            if (ms < desde) continue
            lista.push({ clave: f.fichero, ms: ms, iso: e.hora, titulo: e.titulo, detalle: e.detalle || "",
                         origen: e.origen === "agente" ? "agente" : "yo", agente: e.agente || "",
                         estado: e.estado || "previsto", progreso: typeof e.progreso === "number" ? e.progreso : -1,
                         tarjeta: e.tarjeta || "", derivada: false })
        }
        if (tarjetas) {
            for (let j = 0; j < tarjetas.modelo.count; j++) {
                const t = tarjetas.modelo.get(j)
                if (conEntrada[t.fichero]) continue
                let d
                try { d = JSON.parse(t.json) } catch (x) { continue }
                const campo = horaDeTipo[d.tipo]
                const iso = campo && d.campos ? d.campos[campo] : ""
                const ms = iso ? Date.parse(iso) : NaN
                if (isNaN(ms) || ms < desde) continue
                lista.push({ clave: "t:" + t.fichero, ms: ms, iso: iso, titulo: d.titulo || "", detalle: detalleDe(d),
                             origen: "yo", agente: "", estado: ms > Date.now() ? "previsto" : "hecho",
                             progreso: -1, tarjeta: t.fichero, derivada: true })
            }
        }
        lista.sort((a, b) => a.ms - b.ms || (a.clave < b.clave ? -1 : 1))
        entradas = lista
    }
    Component.onCompleted: recalcula()
}
