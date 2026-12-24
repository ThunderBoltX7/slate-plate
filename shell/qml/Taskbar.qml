import QtQuick
import "components"

// Slate taskbar: 48px, padding 0 8, gap 4. Left: launcher + pinned/running
// apps. Right: Wi-Fi, volume, battery (when present) and the clock.
Item {
    id: root
    property real slide: 0
    signal menuRequested(real sx, real sy, string kind)
    signal launcherRequested()

    height: 48

    // Scene position of an app button's top-left, used to anchor the window
    // chooser / context menu above the taskbar.
    function appButtonPos(id) {
        for (var i = 0; i < appRep.count; i++) {
            var it = appRep.itemAt(i)
            if (it && it.modelData && it.modelData.id === id) {
                var p = it.mapToItem(null, 0, 0)
                return { x: p.x, y: p.y, w: it.width, h: it.height }
            }
        }
        return { x: 8, y: root.height - 8, w: 40, h: 40 }
    }

    Component.onCompleted: {
        if (theme.motion) enterAnim.restart()
        else slide = 1
    }

    Rectangle {
        id: bar
        x: 0
        y: (1 - root.slide) * 48
        width: root.width
        height: 48
        color: theme.bar

        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: theme.line }

        // background: right-click on empty taskbar space
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: function(mouse) {
                var p = mapToItem(null, mouse.x, mouse.y)
                root.menuRequested(p.x, p.y, "taskbar")
            }
        }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            // ---- launcher button (#start) ----
            Rectangle {
                id: startBtn
                width: 40; height: 40
                radius: 4
                color: ui.overlayType === "launcher" ? theme.surface2 : (startMa.containsMouse ? theme.hover : "transparent")
                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }

                Icon {
                    anchors.centerIn: parent
                    name: "launcher"
                    size: 20
                    color: theme.accentHex
                    scale: startMa.pressed ? 0.9 : 1
                    Behavior on scale {
                        enabled: theme.motion
                        NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                    }
                }
                MouseArea {
                    id: startMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.launcherRequested()
                }
            }

            Rectangle { width: 1; height: 24; color: theme.line; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 4; anchors.rightMargin: 4 }

            // ---- pinned + running apps ----
            Repeater {
                id: appRep
                model: taskbar.items
                delegate: Item {
                    id: appSlot
                    required property var modelData
                    width: 40; height: 40

                    Rectangle {
                        anchors.fill: parent
                        radius: 4
                        color: appSlot.modelData.focused ? theme.surface2 : (appMa.containsMouse ? theme.hover : (appMa.pressed ? theme.surface2 : "transparent"))
                        Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                    }

                    Tile {
                        x: Math.round((parent.width - width) / 2)
                        y: Math.round((parent.height - height) / 2) + ((appMa.containsMouse && !appMa.pressed) ? -2 : 0)
                        size: 28
                        tile: appSlot.modelData.tile
                        icon: appSlot.modelData.icon
                        scale: appMa.pressed ? 0.9 : 1
                        Behavior on y {
                            enabled: theme.motion
                            NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                        }
                        Behavior on scale {
                            enabled: theme.motion
                            NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                        }
                    }

                    // running / focused indicator (::after)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        height: 2
                        radius: 1
                        width: appSlot.modelData.focused ? 16 : (appSlot.modelData.running ? 8 : 0)
                        color: appSlot.modelData.focused ? theme.accent : theme.faint
                        Behavior on width {
                            enabled: theme.motion
                            NumberAnimation { duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                        }
                    }

                    MouseArea {
                        id: appMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                var p = mapToItem(null, mouse.x, mouse.y)
                                wm.taskMenu(appSlot.modelData.id)
                            } else if (mouse.button === Qt.MiddleButton) {
                                wm.open(appSlot.modelData.id)
                            } else {
                                wm.taskClick(appSlot.modelData.id)
                            }
                        }
                    }
                }
            }
        }

        // ---- tray ----
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            // network
            Rectangle {
                width: 32; height: 40
                radius: 4
                color: ui.overlayType === "net" ? theme.surface2 : (netMa.containsMouse ? theme.hover : "transparent")
                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                Icon {
                    anchors.centerIn: parent
                    name: taskbar.networkIcon
                    size: 16
                    color: theme.textHex
                }
                MouseArea {
                    id: netMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: ui.togglePopover("net")
                }
            }

            // volume (+ wheel)
            Rectangle {
                width: 32; height: 40
                radius: 4
                color: ui.overlayType === "vol" ? theme.surface2 : (volMa.containsMouse ? theme.hover : "transparent")
                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                Icon {
                    anchors.centerIn: parent
                    name: taskbar.volumeIcon
                    size: 16
                    color: theme.textHex
                }
                MouseArea {
                    id: volMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: ui.togglePopover("vol")
                    onWheel: function(wheel) {
                        if (!quick.audioAvailable) return
                        quick.adjustVolume(wheel.angleDelta.y < 0 ? -5 : 5)
                    }
                }
            }

            // battery (only when the machine really has one)
            Rectangle {
                visible: quick.batteryPresent
                width: 32; height: 40
                radius: 4
                color: ui.overlayType === "bat" ? theme.surface2 : (batMa.containsMouse ? theme.hover : "transparent")
                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                Image {
                    anchors.centerIn: parent
                    width: 20; height: 16
                    sourceSize: Qt.size(20, 16)
                    source: "image://slate/batt/" + quick.batteryPercent + "/" + (quick.batteryCharging ? "1" : "0") + "/" + theme.textHex
                    cache: false
                    smooth: true
                }
                MouseArea {
                    id: batMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: ui.togglePopover("bat")
                }
            }

            // clock
            Rectangle {
                id: clockBtn
                width: clockRow.implicitWidth + 16
                height: 40
                radius: 4
                color: ui.overlayType === "cal" ? theme.surface2 : (clockMa.containsMouse ? theme.hover : "transparent")
                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                Row {
                    id: clockRow
                    anchors.centerIn: parent
                    spacing: 0
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: taskbar.clockTimeProp
                        color: theme.text
                        font.pixelSize: 13
                        lineHeight: 16; lineHeightMode: Text.FixedHeight
                    }
                    Text {
                        visible: settings.showDate
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 5
                        text: taskbar.clockDateProp
                        color: theme.muted
                        font.pixelSize: 13
                        lineHeight: 16; lineHeightMode: Text.FixedHeight
                    }
                }
                MouseArea {
                    id: clockMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: ui.togglePopover("cal")
                }
            }
        }
    }

    NumberAnimation {
        id: enterAnim
        target: root
        property: "slide"
        from: 0
        to: 1
        duration: 360
        easing.type: Easing.Bezier
        easing.bezierCurve: [0.2, 0.8, 0.2, 1]
    }
}
