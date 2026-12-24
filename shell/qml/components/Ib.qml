import QtQuick

Rectangle {
    id: root
    property string iconName: "file"
    property int iconSize: 16
    property bool on: false
    property bool active: false
    property string iconColor: ""
    property bool hovered: ma.containsMouse
    signal clicked()

    implicitWidth: 28
    implicitHeight: 28
    width: 28
    height: 28
    radius: 4
    color: on ? theme.sel : (hovered && enabled ? theme.hover : "transparent")
    opacity: enabled ? 1 : 0.35
    scale: ma.pressed && enabled ? 0.96 : 1

    Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
    Behavior on scale {
        enabled: theme.motion
        NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }

    Icon {
        anchors.centerIn: parent
        name: root.iconName
        size: root.iconSize
        color: root.iconColor !== "" ? root.iconColor : (root.on ? theme.accentHex : theme.textHex)
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}
