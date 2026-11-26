import QtQuick

// Contador de fotogramas para medir fluidez y reposo. Cuenta los fotogramas
// que la ventana prepara de verdad (señal afterAnimating, hilo de la GUI), así
// que en reposo el número cae. Cada "periodo" ms escribe en la consola
// "fps: N (max X ms)" y, si "visible", lo pinta.
// No usa FrameAnimation: esa forzaría por sí misma un fotograma por vsync.
Text {
    id: contador
    property Window ventana
    property int periodo: 5000
    property int cuenta: 0
    property real peor: 0
    property real anterior: 0
    property real inicio: Date.now()

    font.family: Tema.fuenteMono; font.pixelSize: 12
    color: Tema.acento
    text: "fps …"

    Connections {
        target: contador.enabled ? contador.ventana : null
        function onAfterAnimating() {
            const t = Date.now()
            if (contador.anterior > 0 && t - contador.anterior > contador.peor) contador.peor = t - contador.anterior
            contador.anterior = t
            contador.cuenta++
        }
    }
    Timer {
        interval: contador.periodo; running: contador.enabled; repeat: true
        onTriggered: {
            const t = Date.now()
            const fps = contador.cuenta * 1000 / (t - contador.inicio)
            const linea = "fps: " + fps.toFixed(1) + " (max " + contador.peor.toFixed(0) + " ms)"
            contador.text = linea
            console.info(linea)
            contador.cuenta = 0; contador.peor = 0; contador.inicio = t
        }
    }
}
