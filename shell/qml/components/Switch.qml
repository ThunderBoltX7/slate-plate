import QtQuick

Rectangle {
    id: root
    property bool checked: false
    signal toggled()
    signal clicked()

    width: 32
    height: 20
    radius: 10
    color: checked ? theme.accent : theme.lineStrong
    // .switch has no transition on background in slate.html; only the knob moves.
    Behavior on color { enabled: false; ColorAnimation { duration: 0 } }

    Rectangle {
        width: 16
        height: 16
        y: 2
        x: root.checked ? 14 : 2
        radius: 8
        color: "#fff"
        Behavior on x {
            enabled: theme.motion
            NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            root.toggled()
            root.clicked()
        }
    }
}
