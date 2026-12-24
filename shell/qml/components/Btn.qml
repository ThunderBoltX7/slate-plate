import QtQuick

Rectangle {
    id: root
    property string text: ""
    property string iconName: ""
    property bool primary: false
    property bool hovered: ma.containsMouse
    signal clicked()

    implicitWidth: row.implicitWidth + 24
    implicitHeight: 28
    width: implicitWidth
    height: implicitHeight
    radius: 4
    color: primary ? theme.text : (ma.pressed && enabled ? Qt.rgba(0, 0, 0, 0.08) : hovered && enabled ? theme.surface2 : theme.bg)
    border.width: 1
    border.color: primary ? theme.text : theme.lineStrong
    opacity: enabled ? 1 : 0.35
    scale: ma.pressed && enabled ? 0.96 : 1

    Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
    Behavior on scale {
        enabled: theme.motion
        NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8
        Icon {
            visible: root.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.iconName
            size: 16
            color: root.primary ? theme.bgHex : theme.textHex
        }
        Text {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.primary ? theme.bg : theme.text
            font.pixelSize: 13
            font.weight: Font.Normal
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}
