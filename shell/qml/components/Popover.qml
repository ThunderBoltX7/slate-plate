import QtQuick

// Taskbar popover card (.pop): width 280, padding 8, radius 8, gap rows 0,
// rise animation 200ms from translateY(8px).
Rectangle {
    id: root
    property bool open: false
    default property alias content: body.data
    visible: open
    width: 280
    height: body.implicitHeight + 16
    color: theme.bg
    radius: 8
    border.width: 1
    border.color: theme.lineStrong
    opacity: 0
    transform: Translate { id: shift; y: 0 }

    onOpenChanged: {
        if (open) {
            if (theme.motion) {
                rise.restart()
            } else {
                opacity = 1
                shift.y = 0
            }
        } else {
            opacity = 0
            rise.stop()
        }
    }

    ParallelAnimation {
        id: rise
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: shift; property: "y"; from: 8; to: 0; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }

    Column {
        id: body
        x: 8
        y: 8
        width: parent.width - 16
        spacing: 0
    }
}
