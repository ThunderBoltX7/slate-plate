import QtQuick
import QtQuick.Layouts
import "components"

// A Slate window: 10px radius, 32px title bar, 40px controls, 200ms shadow and
// 220/140/260/280ms motion.  Geometry, focus and state live in wm.py.
Item {
    id: root
    property var win: null
    property bool entered: false
    property bool hideDone: false
    property real dockX: 0
    property real dockY: 0
    property real dockScale: 1
    property bool dragging: false
    property bool resizing: false
    property real dragSX: 0
    property real dragSY: 0
    property real dragOX: 0
    property real dragOY: 0
    property real dragFX: 0
    property bool dragMoved: false
    property bool dragFreed: false
    property string resizeDir: ""
    property real rsX: 0
    property real rsY: 0
    property real rsW: 0
    property real rsH: 0
    property real rsGX: 0
    property real rsGY: 0

    readonly property bool isMax: win ? win.state === "max" : false
    readonly property bool isSnapped: win ? (win.state !== "normal" && win.state !== "max") : false
    readonly property real winRadius: (isMax || isSnapped) ? 0 : 10

    function scenePos(mx, my) {
        return mapToItem(null, mx, my)
    }

    // Return keyboard focus to the app inside this frame (after a popover or
    // menu closes, or when the window manager focuses this window again).
    function grabFocus() {
        if (!win || !win.focused || win.minimized || win.closing) return
        var c = contentLoader.item
        if (!c) return
        if (typeof c.focusDefault === "function") c.focusDefault()
        else c.forceActiveFocus()
    }

    x: win ? win.x + dockX : 0
    y: win ? win.y + dockY : 0
    width: win ? win.w : 0
    height: win ? win.h : 0
    z: win ? win.z : 0
    visible: win ? !(win.minimized && hideDone) : false
    transformOrigin: Item.Center
    scale: dockScale
    opacity: 0

    Behavior on x {
        enabled: root.win && root.win.gliding && theme.motion
        NumberAnimation { duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }
    Behavior on y {
        enabled: root.win && root.win.gliding && theme.motion
        NumberAnimation { duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }
    Behavior on width {
        enabled: root.win && root.win.gliding && theme.motion
        NumberAnimation { duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }
    Behavior on height {
        enabled: root.win && root.win.gliding && theme.motion
        NumberAnimation { duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }
    Component.onCompleted: {
        if (theme.motion) {
            entered = false
            openAnim.restart()
        } else {
            entered = true
            opacity = 1
        }
    }

    Connections {
        target: root.win
        function onClosingChanged() {
            if (!root.win) return
            if (root.win.closing) {
                root.entered = true
                if (theme.motion) {
                    closeAnim.restart()
                } else {
                    root.opacity = 0
                }
            }
        }
        function onMinimizedChanged() {
            if (!root.win) return
            if (root.win.minimized) {
                if (theme.motion && opacity > 0.01) {
                    var dockCX = wm.areaW / 2
                    var dockCY = wm.areaH + 24
                    hideDockAnim.fromX = root.dockX
                    hideDockAnim.fromY = root.dockY
                    hideDockAnim.fromS = root.dockScale
                    hideDockAnim.toX = dockCX - (root.win.x + root.win.w / 2)
                    hideDockAnim.toY = dockCY - (root.win.y + root.win.h / 2)
                    hideDockAnim.restart()
                } else {
                    root.dockX = 0; root.dockY = 0; root.dockScale = 1
                    root.hideDone = true
                }
            } else if (root.hideDone) {
                root.hideDone = false
                if (theme.motion) {
                    hideDockAnim.stop()
                    restoreDockAnim.fromX = root.dockX
                    restoreDockAnim.fromY = root.dockY
                    restoreDockAnim.fromS = root.dockScale
                    restoreDockAnim.restart()
                } else {
                    root.dockX = 0; root.dockY = 0; root.dockScale = 1
                    root.opacity = 1
                }
            }
        }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        ScriptAction { script: root.entered = true }
    }

    NumberAnimation {
        id: closeAnim
        target: root
        property: "opacity"
        to: 0
        duration: 140
        easing.type: Easing.Bezier
        easing.bezierCurve: [0.2, 0.8, 0.2, 1]
    }

    ParallelAnimation {
        id: hideDockAnim
        property real fromX: 0
        property real fromY: 0
        property real fromS: 1
        property real toX: 0
        property real toY: 0
        NumberAnimation { target: root; property: "dockX"; from: hideDockAnim.fromX; to: hideDockAnim.toX; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "dockY"; from: hideDockAnim.fromY; to: hideDockAnim.toY; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "dockScale"; from: hideDockAnim.fromS; to: 0.08; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "opacity"; from: 1; to: 0; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        onFinished: {
            if (root.win && root.win.minimized) {
                root.hideDone = true
                root.dockX = 0; root.dockY = 0; root.dockScale = 1; root.opacity = 1
            }
        }
    }

    ParallelAnimation {
        id: restoreDockAnim
        property real fromX: 0
        property real fromY: 0
        property real fromS: 0.08
        NumberAnimation { target: root; property: "dockX"; from: restoreDockAnim.fromX; to: 0; duration: 280; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "dockY"; from: restoreDockAnim.fromY; to: 0; duration: 280; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "dockScale"; from: restoreDockAnim.fromS; to: 1; duration: 280; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 280; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        onFinished: {
            root.dockX = 0; root.dockY = 0; root.dockScale = 1; root.opacity = 1
        }
    }

    // ---- surface wrapper (open/close motion) ----
    Item {
        id: surface
        anchors.fill: parent
        y: root.entered ? 0 : 8
        scale: (root.entered && !(root.win && root.win.closing)) ? 1 : 0.96
        transformOrigin: Item.Center
        opacity: (root.dockScale < 0.3) ? 0 : 1

        Behavior on y {
            enabled: theme.motion && !root.dragging
            NumberAnimation { duration: (root.win && root.win.closing) ? 140 : 220; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        }
        Behavior on scale {
            enabled: theme.motion && !root.dragging
            NumberAnimation { duration: (root.win && root.win.closing) ? 140 : 220; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
        }

        // soft shadows, three layers standing in for --shadow / --shadow-off
        Rectangle {
            anchors.fill: frame
            anchors.margins: -14
            anchors.topMargin: -2
            anchors.bottomMargin: -20
            radius: root.winRadius + 14
            color: "#000000"
            opacity: root.isMax ? 0 : ((root.win && root.win.focused) ? 0.15 : 0.07)
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        Rectangle {
            anchors.fill: frame
            anchors.margins: -5
            anchors.topMargin: 2
            anchors.bottomMargin: -9
            radius: root.winRadius + 5
            color: "#000000"
            opacity: root.isMax ? 0 : ((root.win && root.win.focused) ? 0.15 : 0.09)
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        // ---- the window ----
        Rectangle {
            id: frame
            anchors.fill: parent
            radius: root.winRadius
            color: theme.bg
            border.width: root.isMax ? 0 : 1
            border.color: theme.lineStrong
            clip: true

            // Focus on clicks landing on empty window surfaces.
            MouseArea {
                anchors.fill: parent
                z: 0
                onPressed: root.win && !root.win.focused && wm.focus(root.win.winId)
            }

            // ---- title bar ----
            Rectangle {
                id: titlebar
                x: 0; y: 0
                width: parent.width
                height: 32
                color: theme.surface
                z: 2

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: theme.line
                }

                Rectangle {
                    id: tbHover
                    anchors.fill: parent
                    color: "transparent"
                }

                MouseArea {
                    id: titleDrag
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: function(mouse) {
                        if (!root.win) return
                        wm.focus(root.win.winId)
                        if (mouse.button === Qt.RightButton) {
                            var p = root.scenePos(mouse.x, mouse.y)
                            wm.setSnapZone("")
                            wm.requestWindowMenu(root.win.winId, p.x, p.y)
                            return
                        }
                        var sp = root.scenePos(mouse.x, mouse.y)
                        root.dragSX = sp.x
                        root.dragSY = sp.y
                        root.dragMoved = false
                        root.dragFreed = false
                        root.dragging = true
                        if (root.win.state === "normal") {
                            root.dragOX = sp.x - root.win.x
                            root.dragOY = sp.y - root.win.y
                            root.dragFX = 0
                        } else {
                            root.dragFX = (sp.x - root.win.x) / Math.max(1, root.win.w)
                        }
                    }
                    onPositionChanged: function(mouse) {
                        if (!root.dragging || !root.win || !(mouse.buttons & Qt.LeftButton)) return
                        var p = root.scenePos(mouse.x, mouse.y)
                        if (!root.dragMoved) {
                            if (Math.hypot(p.x - root.dragSX, p.y - root.dragSY) < 4) return
                            root.dragMoved = true
                            if (root.win.state !== "normal") {
                                // Pull a snapped/maximised window free while keeping the grab point.
                                var w = root.win.w
                                var fx = root.dragFX
                                var curY = root.win.y
                                root.win.markNormal()
                                var nx = root.dragSX - w * fx
                                wm.dragTo(root.win.winId, nx, curY, w, root.win.h)
                                root.dragOX = root.dragSX - nx
                                root.dragOY = root.dragSY - curY
                                root.dragFreed = true
                            }
                        }
                        var nx2 = p.x - root.dragOX
                        var ny2 = p.y - root.dragOY
                        wm.dragTo(root.win.winId, nx2, ny2, root.win.w, root.win.h)
                        wm.setSnapZone(wm.zoneFor(root.win.winId, p.x, p.y))
                    }
                    onReleased: function(mouse) {
                        if (!root.dragging) return
                        root.dragging = false
                        if (root.win && root.dragMoved) {
                            var p = root.scenePos(mouse.x, mouse.y)
                            wm.finishDrag(root.win.winId, root.dragSX, root.dragSY, p.x, p.y)
                        } else {
                            wm.setSnapZone("")
                        }
                    }
                    onCanceled: {
                        root.dragging = false
                        wm.setSnapZone("")
                    }
                    onDoubleClicked: function(mouse) {
                        if (root.win && mouse.button === Qt.LeftButton) wm.toggleMax(root.win.winId)
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    spacing: 8
                    z: 3

                    Tile {
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        Layout.alignment: Qt.AlignVCenter
                        size: 18
                        tile: root.win ? root.win.tileName : "slate"
                        icon: root.win ? root.win.iconName : "file"
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: root.win ? root.win.title : ""
                        color: (root.win && root.win.focused) ? theme.text : theme.faint
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        Behavior on color { ColorAnimation { duration: theme.motion ? 150 : 0 } }
                    }

                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredHeight: 31
                        Layout.rightMargin: 0
                        spacing: 0

                        Rectangle {
                            width: 40; height: 31
                            color: minMa.containsMouse ? theme.hover : "transparent"
                            Icon {
                                anchors.centerIn: parent
                                name: "min"
                                size: 16
                                color: (root.win && root.win.focused) ? theme.textHex : theme.faintHex
                            }
                            MouseArea {
                                id: minMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.win && wm.minimize(root.win.winId)
                            }
                        }
                        Rectangle {
                            width: 40; height: 31
                            color: maxMa.containsMouse ? theme.hover : "transparent"
                            Icon {
                                anchors.centerIn: parent
                                name: root.isMax ? "restore" : "max"
                                size: 16
                                color: (root.win && root.win.focused) ? theme.textHex : theme.faintHex
                            }
                            MouseArea {
                                id: maxMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.win && wm.toggleMax(root.win.winId)
                            }
                        }
                        Rectangle {
                            width: 40; height: 31
                            color: closeMa.containsMouse ? "#b5473f" : "transparent"
                            Icon {
                                anchors.centerIn: parent
                                name: "close"
                                size: 16
                                color: closeMa.containsMouse ? "ffffff" : ((root.win && root.win.focused) ? theme.textHex : theme.faintHex)
                            }
                            MouseArea {
                                id: closeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.win && wm.close(root.win.winId)
                            }
                        }
                    }
                }
            }

            // ---- app body ----
            Item {
                id: body
                anchors.top: titlebar.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                z: 1

                Loader {
                    id: contentLoader
                    anchors.fill: parent
                    sourceComponent: {
                        if (!root.win) return null
                        switch (root.win.appId) {
                        case "files": return filesComp
                        case "notes": return notesComp
                        case "terminal": return terminalComp
                        case "photos": return photosComp
                        case "pdf": return pdfComp
                        case "settings": return settingsComp
                        default: return null
                        }
                    }
                }
            }

            // ---- resize handles (.rz) ----
            MouseArea { id: rzN; x: 8; width: parent.width - 16; y: 0; height: 4; visible: !root.isMax; cursorShape: Qt.SizeVerCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("n", rzN, m) } onPositionChanged: function(m){ root.doResize(rzN, m) } onReleased: root.endResize() }
            MouseArea { id: rzS; x: 8; width: parent.width - 16; y: parent.height - 6; height: 6; visible: !root.isMax; cursorShape: Qt.SizeVerCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("s", rzS, m) } onPositionChanged: function(m){ root.doResize(rzS, m) } onReleased: root.endResize() }
            MouseArea { id: rzE; x: parent.width - 6; y: 8; width: 6; height: parent.height - 16; visible: !root.isMax; cursorShape: Qt.SizeHorCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("e", rzE, m) } onPositionChanged: function(m){ root.doResize(rzE, m) } onReleased: root.endResize() }
            MouseArea { id: rzW; x: 0; y: 8; width: 6; height: parent.height - 16; visible: !root.isMax; cursorShape: Qt.SizeHorCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("w", rzW, m) } onPositionChanged: function(m){ root.doResize(rzW, m) } onReleased: root.endResize() }
            MouseArea { id: rzNE; x: parent.width - 6; y: 0; width: 6; height: 6; visible: !root.isMax; cursorShape: Qt.SizeFDiagCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("ne", rzNE, m) } onPositionChanged: function(m){ root.doResize(rzNE, m) } onReleased: root.endResize() }
            MouseArea { id: rzNW; x: 0; y: 0; width: 16; height: 16; visible: !root.isMax; cursorShape: Qt.SizeFDiagCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("nw", rzNW, m) } onPositionChanged: function(m){ root.doResize(rzNW, m) } onReleased: root.endResize() }
            MouseArea { id: rzSE; x: parent.width - 16; y: parent.height - 16; width: 16; height: 16; visible: !root.isMax; cursorShape: Qt.SizeFDiagCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("se", rzSE, m) } onPositionChanged: function(m){ root.doResize(rzSE, m) } onReleased: root.endResize() }
            MouseArea { id: rzSW; x: 0; y: parent.height - 16; width: 16; height: 16; visible: !root.isMax; cursorShape: Qt.SizeBDiagCursor; z: 5; onPressed: function(m){ if (m.button === Qt.LeftButton) root.beginResize("sw", rzSW, m) } onPositionChanged: function(m){ root.doResize(rzSW, m) } onReleased: root.endResize() }
        }
    }

    function beginResize(dir, area, mouse) {
        if (!win) return
        resizing = true
        wm.focus(win.winId)
        if (win.state !== "normal") win.markNormal()
        resizeDir = dir
        rsX = win.x; rsY = win.y; rsW = win.w; rsH = win.h
        var g = area.mapToItem(null, mouse.x, mouse.y)
        rsGX = g.x; rsGY = g.y
        wm.setSnapZone("")
    }

    function doResize(area, mouse) {
        if (!resizing || !win || !(mouse.buttons & Qt.LeftButton)) return
        var p = area.mapToItem(null, mouse.x, mouse.y)
        var dx = p.x - rsGX, dy = p.y - rsGY
        var aW = wm.areaW, aH = wm.areaH
        var mw = Math.min(win.minW, aW), mh = Math.min(win.minH, aH)
        var r = { x: rsX, y: rsY, w: rsW, h: rsH }
        function clamp(v, a, b) { return Math.max(a, Math.min(b, v)) }
        if (resizeDir.indexOf("e") !== -1) r.w = clamp(rsW + dx, mw, Math.max(mw, aW - rsX))
        if (resizeDir.indexOf("s") !== -1) r.h = clamp(rsH + dy, mh, Math.max(mh, aH - rsY))
        if (resizeDir.indexOf("w") !== -1) { r.w = clamp(rsW - dx, mw, Math.max(mw, rsX + rsW)); r.x = rsX + rsW - r.w }
        if (resizeDir.indexOf("n") !== -1) { r.h = clamp(rsH - dy, mh, Math.max(mh, rsY + rsH)); r.y = rsY + rsH - r.h }
        wm.setRect(win.winId, r.x, r.y, r.w, r.h)
    }

    function endResize() {
        resizing = false
        resizeDir = ""
    }

    // ---- window context menu actions ----
    Connections {
        target: ui
        function onMenuAction(action, arg) {
            if (!root.win || String(root.win.winId) !== String(arg)) return
            if (action === "win:minimize") wm.minimize(root.win.winId)
            else if (action === "win:togglemax") wm.toggleMax(root.win.winId)
            else if (action === "win:restore") wm.restore(root.win.winId)
            else if (action === "win:snapleft") wm.snap(root.win.winId, "left")
            else if (action === "win:snapright") wm.snap(root.win.winId, "right")
            else if (action === "win:close") wm.close(root.win.winId)
        }
    }

    Component { id: filesComp; FileManager { win: root.win } }
    Component { id: notesComp; NotesApp { win: root.win } }
    Component { id: terminalComp; TerminalApp { win: root.win } }
    Component { id: photosComp; ViewerApp { win: root.win; pdfMode: false } }
    Component { id: pdfComp; ViewerApp { win: root.win; pdfMode: true } }
    Component { id: settingsComp; SettingsApp { win: root.win } }
}
