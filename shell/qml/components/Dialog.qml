import QtQuick
import QtQuick.Layouts

// In-window modal matching .scrim / .dialog: rgba(0,0,0,.18) scrim, 320px
// dialog, 8px radius, 16px padding, fade .16s and rise .2s.
Rectangle {
    id: root
    property string title: ""
    property string body: ""
    property string primaryLabel: "Done"
    property string cancelLabel: ""
    property bool primaryEnabled: true
    property var moreActions: []
    property alias dialogWidth: dlg.width
    default property alias content: extra.data
    signal primary()
    signal cancel()
    signal moreAction(string name)

    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.18)
    visible: false
    z: 60
    focus: true

    function accept() {
        if (primaryEnabled) root.primary()
    }
    function reject() {
        root.cancel()
    }

    component ActionBtn: Rectangle {
        id: b
        property string label: ""
        property bool primary: false
        property bool hovered: bma.containsMouse
        signal clicked()
        implicitWidth: labelText.implicitWidth + 24
        implicitHeight: 28
        width: implicitWidth
        height: implicitHeight
        radius: 4
        color: primary ? theme.text : (hovered ? theme.surface2 : theme.bg)
        border.width: 1
        border.color: primary ? theme.text : theme.lineStrong
        opacity: enabled ? 1 : 0.35
        scale: bma.pressed && enabled ? 0.96 : 1
        Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
        Behavior on scale { enabled: theme.motion; NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
        Text {
            id: labelText
            anchors.centerIn: parent
            text: b.label
            color: b.primary ? theme.bg : theme.text
            font.pixelSize: 13
        }
        MouseArea {
            id: bma
            anchors.fill: parent
            hoverEnabled: true
            onClicked: b.clicked()
        }
    }

    Rectangle {
        id: dlg
        anchors.centerIn: parent
        width: 320
        height: Math.min(parent.height - 32, col.implicitHeight + 32)
        color: theme.bg
        radius: 8
        border.width: 1
        border.color: theme.lineStrong
        opacity: 0
        y: 8

        Keys.onEscapePressed: function(event) {
            event.accepted = true
            root.reject()
        }
        Keys.onReturnPressed: function(event) {
            if (activeFocusItem && activeFocusItem !== dlg) return
            event.accepted = true
            root.accept()
        }
        Keys.onEnterPressed: function(event) {
            if (activeFocusItem && activeFocusItem !== dlg) return
            event.accepted = true
            root.accept()
        }

        Column {
            id: col
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 12

            Text {
                width: parent.width
                text: root.title
                color: theme.text
                font.pixelSize: 13
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text {
                visible: root.body !== ""
                width: parent.width
                text: root.body
                color: theme.text
                font.pixelSize: 13
                lineHeight: 20; lineHeightMode: Text.FixedHeight
                wrapMode: Text.Wrap
            }
            Column {
                id: extra
                width: parent.width
                spacing: 8
                visible: children.length > 0
            }
            Row {
                width: parent.width
                spacing: 8
                layoutDirection: Qt.RightToLeft
                ActionBtn {
                    visible: root.primaryLabel !== ""
                    label: root.primaryLabel
                    primary: true
                    enabled: root.primaryEnabled
                    onClicked: root.accept()
                }
                ActionBtn {
                    visible: root.cancelLabel !== ""
                    label: root.cancelLabel
                    onClicked: root.reject()
                }
                Repeater {
                    model: root.moreActions
                    delegate: ActionBtn {
                        required property var modelData
                        label: modelData.label || ""
                        onClicked: root.moreAction(modelData.name || "")
                    }
                }
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            dlg.opacity = 0
            dlg.y = 8
            if (theme.motion) {
                showAnim.restart()
            } else {
                dlg.opacity = 1
                dlg.y = 0
            }
        }
    }

    ParallelAnimation {
        id: showAnim
        NumberAnimation { target: dlg; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: dlg; property: "y"; from: 8; to: 0; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }
}
