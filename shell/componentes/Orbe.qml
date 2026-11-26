import QtQuick

// Orbe de voz: núcleo que late, dos ondas que se expanden y barras de "audio".
// Las ondas usan Animators (corren en el hilo de render).
// Con "activo" a false todo queda quieto en su forma de reposo: así la escena
// no se redibuja a 60 fps sin motivo (main.qml lo activa mientras se compone
// una respuesta y unos segundos después de tocar la pantalla).
Item {
    id: orbe
    property color color: Tema.acento
    property bool activo: true
    property real pulso: 1
    signal pulsado()

    implicitWidth: 132
    implicitHeight: 132

    Repeater {
        model: 2
        delegate: Rectangle {
            required property int index
            anchors.centerIn: parent
            width: orbe.width * 0.62; height: width; radius: width / 2
            color: "transparent"
            border.color: orbe.color; border.width: 1.5
            opacity: 0
            visible: orbe.activo
            SequentialAnimation {
                running: orbe.activo; loops: Animation.Infinite
                PauseAnimation { duration: index * 1500 }
                ParallelAnimation {
                    ScaleAnimator { from: 0.8; to: 1.6; duration: 3000; easing.type: Easing.OutCubic }
                    OpacityAnimator { from: 0.7; to: 0; duration: 3000; easing.type: Easing.OutCubic }
                }
            }
        }
    }

    // Halo fijo
    Rectangle {
        anchors.centerIn: parent
        width: orbe.width * 0.9; height: width; radius: width / 2
        color: Qt.rgba(orbe.color.r, orbe.color.g, orbe.color.b, 0.06)
        border.color: Qt.rgba(orbe.color.r, orbe.color.g, orbe.color.b, 0.35)
    }

    Rectangle {
        id: nucleo
        anchors.centerIn: parent
        width: orbe.width * 0.58; height: width; radius: width / 2
        color: orbe.color
        border.color: Qt.lighter(orbe.color, 1.15); border.width: 3
        scale: (zona.pressed ? 0.92 : 1) * orbe.pulso

        SequentialAnimation {
            running: orbe.activo && !zona.pressed; loops: Animation.Infinite
            onRunningChanged: if (!running) orbe.pulso = 1
            NumberAnimation { target: orbe; property: "pulso"; from: 1; to: 1.07; duration: 1500; easing.type: Easing.InOutSine }
            NumberAnimation { target: orbe; property: "pulso"; from: 1.07; to: 1; duration: 1500; easing.type: Easing.InOutSine }
        }

        Row {
            anchors.centerIn: parent
            spacing: 3
            Repeater {
                model: [0.45, 0.8, 1.0, 0.7, 0.4]
                delegate: Rectangle {
                    id: barra
                    required property real modelData
                    required property int index
                    width: 3; radius: 1.5
                    color: Tema.sobreClaro
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22 * modelData
                    SequentialAnimation on height {
                        running: orbe.activo; loops: Animation.Infinite
                        onRunningChanged: if (!running) barra.height = 22 * barra.modelData
                        PauseAnimation { duration: index * 90 }
                        NumberAnimation { to: 22 * modelData * 0.45; duration: 420; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 22 * modelData; duration: 420; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }

    MouseArea { id: zona; anchors.centerIn: parent; width: nucleo.width; height: width; onClicked: orbe.pulsado() }
}
