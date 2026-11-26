pragma Singleton
import QtQuick

// Tokens de diseño de pocketAlfred (pantalla Inicio).
// Las fuentes no van en el repo: se elige la primera familia instalada de cada
// pila. Falta decidir las fuentes definitivas y cómo se instalan.
QtObject {
    id: tema

    // Colores
    readonly property color fondo: "#07080A"
    readonly property color tarjeta: "#111317"
    readonly property color tarjetaAlta: "#1A1D22"
    readonly property color borde: "#1E2127"
    readonly property color bordeFuerte: "#2A2E35"
    readonly property color texto: "#F2F4F5"
    readonly property color textoSuave: "#8A9099"
    readonly property color textoTenue: "#5A606B"
    readonly property color linea: "#3B4048"
    readonly property color acento: "#C6FF3D"
    readonly property color acentoClaro: "#E2FF9E"
    readonly property color espera: "#FFB547"      // ámbar: espera aprobación
    readonly property color esperaFondo: "#2B2410"
    readonly property color claro: "#F2F4F5"       // tarjeta destacada
    readonly property color claroCelda: "#E1E4E8"
    readonly property color sobreClaro: "#07080A"
    readonly property color sobreClaroSuave: "#3B4048"
    // Deslizar tarjetas: lo que hay debajo al arrastrar (descartar / conservar).
    readonly property color descarte: "#FF7A66"
    readonly property color descarteFondo: "#24110E"
    readonly property color conservaFondo: "#18200A"

    // Movimiento: duraciones cortas y una sola curva para todo lo que se mueve.
    readonly property int rapido: 180
    readonly property int medio: 280

    // Lienzo de diseño: todo se dibuja en 448 px lógicos de ancho y main.qml
    // lo escala al ancho real de la ventana. Así da igual la escala que elija
    // el compositor (en el teléfono, phoc con 1344 px físicos de ancho).
    readonly property real anchoDiseno: 448

    // Cámara frontal y esquinas (docs/DISENO.md, "La cámara"). En el teléfono
    // hay un agujero centrado arriba (a unos 25-45 px lógicos del borde) y las
    // esquinas de la pantalla son muy redondas: nada se pinta en esa zona.
    //   --recorte=Y0:Y1:ANCHO   zona a evitar, centrada en x (unidades de diseño)
    //   --recorte=no            sin recorte (también por defecto con --ventana)
    // Sin opción, el del teléfono. capa.qml (bloqueo) usa lo mismo.
    readonly property var argsRecorte: Qt.application.arguments
    readonly property var recorte: {
        const a = argsRecorte
        let v = ""
        for (let i = 0; i < a.length; i++)
            if (a[i].startsWith("--recorte=")) v = a[i].slice(10)
        if (v === "no" || (v === "" && a.indexOf("--ventana") >= 0))
            return null
        const m = /^(\d{1,3}):(\d{1,3}):(\d{1,3})$/.exec(v)
        if (m && Number(m[2]) > Number(m[1]))
            return { y0: Number(m[1]), y1: Number(m[2]), ancho: Number(m[3]) }
        // DISPOSITIVO (Pixel 9 Pro XL): agujero de la cámara frontal de este teléfono. En otro,
        // --recorte=Y0:Y1:ANCHO con el suyo, o --recorte=no.
        return { y0: 18, y1: 52, ancho: 64 }
    }
    readonly property bool hayRecorte: recorte !== null
    readonly property real recorteFin: hayRecorte ? recorte.y1 : 0
    // Margen seguro de arriba: aquí empiezan las pantallas (Inicio, Tu día...).
    readonly property real arriba: hayRecorte ? recorte.y1 + 14 : 28
    // Lo pequeño que vive en el margen (las marcas de dónde estás) va justo
    // debajo del agujero, nunca sobre él.
    readonly property real yMarcas: hayRecorte ? recorte.y1 + 3 : 11
    // ¿Choca un rectángulo (unidades de diseño) con la zona de la cámara?
    function pisaRecorte(x, y, w, h) {
        if (!hayRecorte) return false
        const c = anchoDiseno / 2, r = recorte
        return y < r.y1 && y + h > r.y0 && x < c + r.ancho / 2 && x + w > c - r.ancho / 2
    }

    // Radios y espaciado
    readonly property real radioTarjeta: 22
    readonly property real radioCelda: 14
    readonly property real radioBoton: 999
    readonly property real margen: 20
    readonly property real hueco: 12

    // Tipografía
    readonly property string fuenteTitulos: elige(["Space Grotesk", "Inter", "Noto Sans", "DejaVu Sans", "Sans"])
    readonly property string fuenteMono: elige(["JetBrains Mono", "JetBrainsMono Nerd Font", "Noto Sans Mono", "DejaVu Sans Mono", "Monospace"])

    // Fechas de las tarjetas (ISO 8601 con zona), en la hora local del teléfono.
    readonly property var es: Qt.locale("es_ES")
    function hora(iso) {
        const d = new Date(iso)
        return isNaN(d.getTime()) ? "--:--" : d.toLocaleTimeString(es, "HH:mm")
    }
    // Hora "de pared" tal como viene en el texto ISO, en su propia zona: en un
    // vuelo, la salida en la hora del aeropuerto de origen y la llegada en la
    // del destino (como en la tarjeta de embarque).
    function horaDe(iso) {
        const m = /T(\d{2}):(\d{2})/.exec(String(iso || ""))
        return m ? m[1] + ":" + m[2] : hora(iso)
    }
    // "hoy", "mañana", "ayer", "viernes" (esta semana) o "vie 28 nov".
    function dia(iso, ahora) {
        const d = new Date(iso)
        if (isNaN(d.getTime())) return ""
        const a = new Date(ahora); a.setHours(0, 0, 0, 0)
        const b = new Date(d); b.setHours(0, 0, 0, 0)
        const n = Math.round((b - a) / 86400000)
        if (n === 0) return "hoy"
        if (n === 1) return "mañana"
        if (n === -1) return "ayer"
        if (n > 1 && n < 7) return d.toLocaleDateString(es, "dddd")
        return d.toLocaleDateString(es, "ddd d MMM").replace(/\./g, "")
    }
    // "10:00–11:00" o "10:00" si no hay fin.
    function franja(inicio, fin) {
        return hora(inicio) + (fin && !isNaN(new Date(fin).getTime()) ? "–" + hora(fin) : "")
    }

    // "MIÉ 25" (cabeceras de día, en mayúsculas sin punto).
    function diaCorto(fecha) {
        return fecha.toLocaleDateString(es, "ddd d").replace(/\./g, "").toUpperCase()
    }
    // "en 1 h 20 min", "en 5 min", "ahora".
    function falta(ms) {
        const m = Math.round(ms / 60000)
        if (m <= 0) return "ahora"
        if (m < 60) return "en " + m + " min"
        const h = Math.floor(m / 60), r = m % 60
        return "en " + h + " h" + (r ? " " + r + " min" : "")
    }

    function elige(pila) {
        const instaladas = Qt.fontFamilies()
        for (let i = 0; i < pila.length; i++)
            if (instaladas.indexOf(pila[i]) >= 0)
                return pila[i]
        return pila[pila.length - 1]
    }
}
