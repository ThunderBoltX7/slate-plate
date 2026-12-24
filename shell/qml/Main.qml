import QtQuick
import QtQuick.Window
import "components"

// Slate desktop shell.  One frameless, always-on-top X11 window contains the
// desktop, the Slate-managed windows, the 48px taskbar, popovers, menus,
// toasts and the power cover exactly as laid out in slate.html.
Window {
    id: shell
    visible: true
    x: 0
    y: 0
    width: Math.max(640, ui.screenW)
    height: Math.max(360, ui.screenH)
    title: "Slate"
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.X11BypassWindowManagerHint

    Item {
        id: root
        anchors.fill: parent
        focus: true

        // ---- shell state ----
        property int desktopSel: -1
        property string askSsid: ""
        property string shownWallSrc: ""
        property string curWall: "image://slate/wall/" + settings.wall + "/" + (theme.isDark ? "dark" : "light")
        property bool booted: false

        function clamp(v, a, b) { return Math.max(a, Math.min(b, v)) }

        function refocusActive() {
            if (ui.menuOpen || ui.overlayVisible || ui.coverVisible) return
            if (root.askSsid !== "" && wifiDialog.visible) return
            if (wm.activeId) {
                for (var i = 0; i < winRep.count; i++) {
                    var f = winRep.itemAt(i)
                    if (f && f.win && f.win.winId === wm.activeId) { f.grabFocus(); return }
                }
            } else {
                root.forceActiveFocus()
            }
        }

        function tintHex(name) {
            switch (name) {
            case "home": case "files": case "projects": return "2f86d8"
            case "doc": case "text": return "5b7fa6"
            case "download": return "2f9a6a"
            case "image": return "3f9e55"
            case "file": return "d9534f"
            case "archive": return "c2861a"
            case "trash": return "7c828a"
            }
            return "6c6c69"
        }

        function runLauncherItem(it) {
            if (!it) return
            if (it.kind === "app") wm.open(String(it.appId))
            else if (String(it.path || "") !== "") desktop.openPath(String(it.path), 0)
        }

        function zoneRect(zone) {
            var w = wm.areaW, h = wm.areaH
            var hw = Math.round(w / 2), hh = Math.round(h / 2)
            switch (zone) {
            case "max": return { x: 0, y: 0, w: w, h: h }
            case "left": return { x: 0, y: 0, w: hw, h: h }
            case "right": return { x: hw, y: 0, w: w - hw, h: h }
            case "tl": return { x: 0, y: 0, w: hw, h: hh }
            case "tr": return { x: hw, y: 0, w: w - hw, h: hh }
            case "bl": return { x: 0, y: hh, w: hw, h: h - hh }
            case "br": return { x: hw, y: hh, w: w - hw, h: h - hh }
            }
            return { x: 0, y: 0, w: 0, h: 0 }
        }

        // ==================================================================
        // Desktop (wallpaper, icons, snap preview)
        // ==================================================================
        Rectangle {
            id: deskArea
            x: 0; y: 0
            width: parent.width
            height: Math.max(0, parent.height - 48)
            color: theme.desk
            clip: true

            // ---- wallpaper + 500ms crossfade ----
            Image {
                id: wallNew
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: false
                cache: false
                smooth: true
                sourceSize: Qt.size(Math.max(1, Math.round(width)), Math.max(1, Math.round(height)))
                source: root.curWall
            }
            Image {
                id: wallOld
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: false
                cache: false
                smooth: true
                sourceSize: Qt.size(Math.max(1, Math.round(width)), Math.max(1, Math.round(height)))
                source: ""
                opacity: 0
            }

            Connections {
                target: root
                function onCurWallChanged() {
                    if (!root.booted) return
                    if (root.shownWallSrc !== "" && theme.motion) {
                        wallOld.source = root.shownWallSrc
                        wallOld.opacity = 1
                        wallFade.restart()
                    }
                    root.shownWallSrc = root.curWall
                }
            }

            ParallelAnimation {
                id: wallFade
                NumberAnimation {
                    target: wallOld; property: "opacity"; from: 1; to: 0
                    duration: 500; easing.type: Easing.Linear
                }
                onFinished: { wallOld.source = ""; wallOld.opacity = 0 }
            }

            // ---- desktop background click area ----
            MouseArea {
                id: deskBg
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: function(mouse) {
                    wm.blur()
                    root.desktopSel = -1
                    root.forceActiveFocus()
                    if (mouse.button === Qt.RightButton) {
                        var p = mapToItem(null, mouse.x, mouse.y)
                        ui.openMenu(p.x, p.y, [
                            { label: "Open Home", icon: "home", run: function() { wm.open("files", { path: files.homePath }) } },
                            { label: "Open Terminal", icon: "terminal", run: function() { wm.open("terminal") } },
                            { label: "New note", icon: "notes", run: function() { wm.open("notes", { fresh: true }) } },
                            "-",
                            { label: "Show desktop icons", checked: settings.icons, run: function() { settings.set("icons", !settings.icons) } },
                            { label: "Minimize all windows", key: "Alt+D", disabled: !wm.anyNormal, run: function() { wm.showDesktop() } },
                            "-",
                            { label: "Change wallpaper", icon: "appearance", run: function() { wm.open("settings", { page: "appearance" }) } }
                        ])
                    }
                }
            }

            // ---- desktop icons (#icons: top 16, left 16, gap 8, 96px wide) ----
            Column {
                id: iconsCol
                x: 16; y: 16
                spacing: 8
                visible: settings.icons
                z: 2

                Repeater {
                    model: desktop.entries
                    delegate: Item {
                        id: dicon
                        required property var modelData
                        required property int index
                        readonly property bool selected: root.desktopSel === index
                        readonly property bool isStone: settings.wall === "stone"
                        readonly property color labelColor: isStone ? (theme.isDark ? "#f0f0ed" : "#1d1d1c") : "#ffffff"
                        width: 96
                        height: inner.height
                        opacity: inner.entered ? 1 : 0
                        transform: Translate {
                            y: inner.entered ? 0 : 8
                            Behavior on y {
                                enabled: theme.motion
                                NumberAnimation { duration: 320; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                            }
                        }

                        Behavior on opacity {
                            enabled: theme.motion
                            NumberAnimation { duration: 320; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                        }

                        Component.onCompleted: {
                            if (theme.motion) bootTimer.start()
                            else inner.entered = true
                        }

                        Timer {
                            id: bootTimer
                            interval: 80 + 60 * dicon.index
                            repeat: false
                            onTriggered: inner.entered = true
                        }

                        Item {
                            id: inner
                            property bool entered: false
                            width: 96
                            height: dcol.height + 16

                            Rectangle {
                                anchors.fill: parent
                                radius: 4
                                color: dicon.selected ? Qt.rgba(0, 0, 0, 0.28)
                                       : (diconMa.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent")
                                border.width: 1
                                border.color: dicon.selected ? Qt.rgba(1, 1, 1, 0.7) : "transparent"
                                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
                            }

                            Column {
                                id: dcol
                                x: 4; y: 8
                                width: 88
                                spacing: 4

                                Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: dicon.modelData.icon
                                    size: 48
                                    style: "d"
                                    color: "ffffff"
                                }

                                Item {
                                    width: parent.width
                                    height: dlbl.implicitHeight
                                    Text {
                                        x: 0; y: 1
                                        width: parent.width
                                        text: dicon.modelData.name
                                        color: "#000000"
                                        opacity: dicon.isStone ? 0 : 0.55
                                        font.pixelSize: 13
                                        lineHeight: 16
                                        lineHeightMode: Text.FixedHeight
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    }
                                    Text {
                                        id: dlbl
                                        x: 0; y: 0
                                        width: parent.width
                                        text: dicon.modelData.name
                                        color: dicon.labelColor
                                        font.pixelSize: 13
                                        lineHeight: 16
                                        lineHeightMode: Text.FixedHeight
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    }
                                }
                            }

                            MouseArea {
                                id: diconMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    var p = dicon.modelData.path
                                    wm.blur()
                                    root.desktopSel = dicon.index
                                    root.forceActiveFocus()
                                    if (mouse.button === Qt.RightButton) {
                                        var trash = !!dicon.modelData.isTrash
                                        var items = []
                                        items.push({ label: "Open", key: "Enter", run: function() { desktop.openPath(p, 0) } })
                                        if (!trash) items.push({ label: "Show in Files", icon: "files", run: function() { wm.open("files", { path: files.parentPath(p) }) } })
                                        if (!trash) items.push({ label: "Remove from desktop", key: "Del", run: function() { desktop.togglePinned(p) } })
                                        if (trash) items.push({ label: "Empty Trash", icon: "trash", disabled: files.trashCount(0) === 0,
                                                                run: function() { wm.open("files", { path: files.trashPath, confirmEmpty: true }) } })
                                        var sp = diconMa.mapToItem(null, mouse.x, mouse.y)
                                        ui.openMenu(sp.x, sp.y, items)
                                    }
                                }
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button === Qt.LeftButton) {
                                        root.desktopSel = dicon.index
                                        desktop.openPath(dicon.modelData.path, 0)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- snap preview (#snap: inset 4px, border accent, bg sel, radius 10) ----
            Rectangle {
                id: snapPreview
                visible: opacity > 0
                opacity: 0
                z: 6
                radius: 10
                color: theme.sel
                border.width: 1
                border.color: theme.accent
                transform: Translate { id: snapShift; y: 0 }

                x: 0; y: 0; width: 0; height: 0

                Behavior on x { enabled: theme.motion; NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
                Behavior on y { enabled: theme.motion; NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
                Behavior on width { enabled: theme.motion; NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
                Behavior on height { enabled: theme.motion; NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }

                function applyZone(zone) {
                    if (!zone) return
                    var r = root.zoneRect(zone)
                    snapPreview.x = r.x + 4
                    snapPreview.y = r.y + 4
                    snapPreview.width = Math.max(0, r.w - 8)
                    snapPreview.height = Math.max(0, r.h - 8)
                }

                ParallelAnimation {
                    id: snapRise
                    NumberAnimation { target: snapPreview; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                    NumberAnimation { target: snapShift; property: "y"; from: 8; to: 0; duration: 180; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                }
            }

            Connections {
                target: wm
                function onSnapZoneChanged() {
                    var zone = wm.snapZone
                    if (zone) {
                        snapPreview.applyZone(zone)
                        if (theme.motion) snapRise.restart()
                        else { snapPreview.opacity = 1; snapShift.y = 0 }
                    } else {
                        snapPreview.opacity = 0
                    }
                }
            }
        }

        // ==================================================================
        // Slate-managed windows
        // ==================================================================
        Repeater {
            id: winRep
            model: wm.windowModel
            delegate: WindowFrame {
                win: model.win
            }
        }

        // Keep the QML focus in step with the window manager.
        Connections {
            target: wm
            function onFocusRestored() { Qt.callLater(root.refocusActive) }
            function onChanged() { Qt.callLater(root.refocusActive) }
        }

        // ==================================================================
        // Click-outside layer for popovers (below taskbar, above windows)
        // ==================================================================
        MouseArea {
            id: overlayCloser
            anchors.fill: parent
            z: 8000
            visible: ui.overlayVisible
            enabled: visible
            acceptedButtons: Qt.AllButtons
            hoverEnabled: false
            onPressed: function(mouse) {
                mouse.accepted = true
                ui.closePopover()
            }
            onWheel: function(wheel) { wheel.accepted = true }
        }

        // ==================================================================
        // Taskbar
        // ==================================================================
        Taskbar {
            id: taskbarView
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            z: 9000
            onLauncherRequested: ui.togglePopover("launcher")
            onMenuRequested: function(sx, sy, kind) {
                if (kind === "taskbar") {
                    ui.openMenu(sx, sy, [
                        { label: "Show desktop", icon: "desktop", key: "Alt+D", disabled: wm.windows.length === 0, run: function() { wm.showDesktop() } },
                        { label: "Taskbar settings", icon: "settings", run: function() { wm.open("settings", { page: "desktop" }) } },
                        { label: "Keyboard shortcuts", icon: "keyboard", key: "Alt+/", run: function() { wm.open("settings", { page: "keyboard" }) } }
                    ])
                }
            }
        }

        // ==================================================================
        // Popovers — Network
        // ==================================================================
        Popover {
            id: netPop
            z: 9500
            x: Math.max(4, root.width - width - 8)
            y: root.height - 56 - height
            open: ui.overlayType === "net"

            Row {
                width: parent.width
                height: 32
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - netSwitch.width - 8
                    text: "Wi-Fi"
                    color: theme.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Switch {
                    id: netSwitch
                    anchors.verticalCenter: parent.verticalCenter
                    checked: quick.wifiEnabled
                    enabled: quick.wifiAvailable && !quick.wifiBusy
                    opacity: enabled ? 1 : 0.35
                    onToggled: quick.setWifiEnabled(!quick.wifiEnabled)
                }
            }

            // No adapter
            Item {
                visible: !quick.wifiAvailable
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    width: parent.width - 16
                    text: quick.wifiError !== "" ? quick.wifiError : "No Wi-Fi adapter found."
                    color: theme.muted
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }

            // Radio off
            Item {
                visible: quick.wifiAvailable && !quick.wifiEnabled
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    text: "Wi-Fi is off."
                    color: theme.muted
                    font.pixelSize: 13
                }
            }

            // Scanning / no results
            Item {
                visible: quick.wifiAvailable && quick.wifiEnabled && (quick.networks || []).length === 0
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    text: quick.wifiBusy ? "Looking for networks…" : "No networks found"
                    color: theme.muted
                    font.pixelSize: 13
                }
            }

            Column {
                visible: quick.wifiAvailable && quick.wifiEnabled
                width: parent.width
                spacing: 0

                Repeater {
                    model: (quick.wifiAvailable && quick.wifiEnabled) ? quick.networks : []
                    delegate: Rectangle {
                        id: netRow
                        required property var modelData
                        readonly property bool connected: !!modelData.connected || quick.networkName === modelData.ssid
                        readonly property bool connecting: quick.connectingSsid === modelData.ssid
                        width: parent.width
                        height: 32
                        radius: 4
                        color: connected ? theme.sel : (netRowMa.containsMouse && !connecting ? theme.hover : "transparent")
                        Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }

                        Icon {
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            name: "wifi"
                            size: 16
                            color: theme.textHex
                        }
                        Text {
                            x: 32
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 32 - 8 - netStatus.implicitWidth - 8
                            text: netRow.modelData.ssid
                            color: theme.text
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                        Text {
                            id: netStatus
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            text: netRow.connecting ? "Connecting…" : (netRow.connected ? "Connected" : (netRow.modelData.secured ? "Secured" : "Open"))
                            color: theme.muted
                            font.pixelSize: 13
                        }
                        MouseArea {
                            id: netRowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: quick.connectingSsid === "" && !netRow.connected
                            onClicked: {
                                if (netRow.modelData.secured) {
                                    root.askSsid = String(netRow.modelData.ssid)
                                    askInput.text = ""
                                    wifiDialog.visible = true
                                } else {
                                    quick.connectNetwork(String(netRow.modelData.ssid), "")
                                }
                            }
                        }
                    }
                }
            }

            PopHr { visible: true }
            PopLink {
                label: "Network settings"
                iconName: "settings"
                onClicked: { ui.closePopover(); wm.open("settings", { page: "network" }) }
            }
        }

        // ==================================================================
        // Popovers — Volume
        // ==================================================================
        Popover {
            id: volPop
            z: 9500
            x: Math.max(4, root.width - width - 8)
            y: root.height - 56 - height
            open: ui.overlayType === "vol"

            Row {
                width: parent.width
                height: 32
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - volOutText.implicitWidth - 8
                    text: "Volume"
                    color: theme.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    id: volOutText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width * 0.55)
                    horizontalAlignment: Text.AlignRight
                    text: quick.outputName
                    color: theme.muted
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }

            // No audio device
            Item {
                visible: !quick.audioAvailable
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    text: "No audio output was found."
                    color: theme.muted
                    font.pixelSize: 13
                }
            }

            Rectangle {
                width: parent.width
                height: 32
                radius: 4
                color: "transparent"

                Ib {
                    id: muteBtn
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: taskbar.volumeIcon
                    iconSize: 16
                    enabled: quick.audioAvailable
                    onClicked: quick.toggleMute()
                }
                VolSlider {
                    id: volSlider
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8 + 28 + 8
                    width: parent.width - 8 - 28 - 8 - 8 - 32 - 8
                    enabled: quick.audioAvailable
                    value: quick.muted ? 0 : quick.volume
                    onMoved: function(v) { quick.setVolume(v) }
                    onCommitted: function(v) { quick.setVolume(v); quick.playBeep() }
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    horizontalAlignment: Text.AlignRight
                    text: String(quick.muted ? 0 : quick.volume)
                    color: theme.text
                    font.pixelSize: 13
                }
            }

            PopHr { visible: true }
            PopLink {
                label: "Sound settings"
                iconName: "settings"
                onClicked: { ui.closePopover(); wm.open("settings", { page: "sound" }) }
            }
        }

        // ==================================================================
        // Popovers — Battery
        // ==================================================================
        Popover {
            id: batPop
            z: 9500
            x: Math.max(4, root.width - width - 8)
            y: root.height - 56 - height
            open: ui.overlayType === "bat" && quick.batteryPresent

            Row {
                width: parent.width
                height: 32
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - batPct.implicitWidth - 8
                    text: "Battery"
                    color: theme.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    id: batPct
                    anchors.verticalCenter: parent.verticalCenter
                    text: quick.batteryPercent + "%"
                    color: theme.text
                    font.pixelSize: 13
                }
            }

            Item {
                width: parent.width
                height: 32

                Rectangle {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 16
                    height: 4
                    radius: 2
                    color: theme.line
                    clip: true

                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(100, quick.batteryPercent)) / 100
                        height: parent.height
                        radius: 2
                        color: theme.muted
                        Behavior on width {
                            enabled: theme.motion
                            NumberAnimation { duration: 300; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    width: parent.width - 16
                    text: quick.batteryText
                    color: theme.muted
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }

            Item {
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    width: parent.width - batSaverSwitch.width - 16 - 8
                    text: "Battery saver"
                    color: theme.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
                Switch {
                    id: batSaverSwitch
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    checked: quick.saver
                    enabled: quick.saverSupported
                    opacity: enabled ? 1 : 0.35
                    onToggled: quick.setSaver(!quick.saver)
                }
            }

            PopHr { visible: true }
            PopLink {
                label: "Power settings"
                iconName: "settings"
                onClicked: { ui.closePopover(); wm.open("settings", { page: "power" }) }
            }
        }

        // ==================================================================
        // Popovers — Calendar
        // ==================================================================
        Popover {
            id: calPop
            z: 9500
            x: Math.max(4, root.width - width - 8)
            y: root.height - 56 - height
            open: ui.overlayType === "cal"

            Row {
                width: parent.width
                height: 32
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28 - 8 - todayBtn.width - 8 - 28 - 16
                    text: quick.calTitle
                    color: theme.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Ib {
                    iconName: "back"
                    onClicked: quick.calendarMove(-1)
                }
                Btn {
                    id: todayBtn
                    text: "Today"
                    onClicked: quick.calendarMove(0)
                }
                Ib {
                    iconName: "fwd"
                    onClicked: quick.calendarMove(1)
                }
            }

            Grid {
                id: calGrid
                width: parent.width
                columns: 7
                spacing: 4

                Repeater {
                    model: quick.calWeekdays
                    delegate: Text {
                        required property string modelData
                        width: (calGrid.width - 24) / 7
                        height: 28
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData
                        color: theme.muted
                        font.pixelSize: 13
                    }
                }
                Repeater {
                    model: quick.calCells
                    delegate: Rectangle {
                        id: calCell
                        required property var modelData
                        readonly property bool isSel: !!modelData.selected
                        width: (calGrid.width - 24) / 7
                        height: 28
                        radius: 4
                        color: isSel ? theme.sel : (cellMa.containsMouse ? theme.hover : "transparent")
                        border.width: modelData.today ? 1 : 0
                        border.color: theme.lineStrong
                        Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }

                        Text {
                            anchors.centerIn: parent
                            text: calCell.modelData.day
                            color: calCell.modelData.other ? theme.faint : theme.text
                            font.pixelSize: 13
                            font.weight: calCell.modelData.today ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            id: cellMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: quick.calendarSelect(calCell.modelData.iso)
                        }
                    }
                }
            }

            PopHr { visible: true }

            Item {
                width: parent.width
                height: 32
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    width: parent.width - calRel.implicitWidth - 16 - 8
                    text: quick.calSelectedLine
                    color: theme.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
                Text {
                    id: calRel
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    text: quick.calRelative
                    color: theme.muted
                    font.pixelSize: 13
                }
            }
        }

        // ==================================================================
        // Launcher (left 8, bottom 56, width 360, max-height 480)
        // ==================================================================
        Rectangle {
            id: launcherPop
            readonly property bool open: ui.overlayType === "launcher"
            property string query: ""
            property var items: []
            property var rows: []
            property int at: 0
            readonly property int listMax: Math.min(395, Math.max(40, root.height - 64 - 85 - 1))

            visible: open
            z: 9500
            x: 8
            y: root.height - 56 - height
            width: Math.min(360, root.width - 16)
            height: 40 + listH + 45
            color: theme.bg
            radius: 8
            border.width: 1
            border.color: theme.lineStrong
            opacity: 0
            transform: Translate { id: launcherShift; y: 0 }

            readonly property int listH: Math.min(listMax, Math.max(40, listCol.implicitHeight + 16))

            function rebuild() {
                var res = launcher.search(query)
                var out = []
                var last = ""
                for (var i = 0; i < res.length; i++) {
                    var it = res[i]
                    if (it.section !== last) {
                        last = it.section
                        out.push({ head: true, label: it.section })
                    }
                    out.push({ head: false, idx: i, label: it.label, sub: it.sub || "", kind: it.kind,
                               icon: it.icon || "file", tile: it.tile || "", builtin: !!it.builtin,
                               appId: it.appId || "", path: it.path || "" })
                }
                rows = out
                items = res
                at = Math.max(0, Math.min(at, Math.max(0, res.length - 1)))
            }

            function move(delta) {
                if (items.length === 0) return
                at = (at + delta + items.length) % items.length
                scrollTo(at)
            }

            Item {
                id: rowFor
                visible: false
                function positionOf(itemIndex) {
                    var y = 8
                    for (var i = 0; i < launcherPop.rows.length; i++) {
                        var r = launcherPop.rows[i]
                        if (r.head) { y += 28; continue }
                        if (r.idx === itemIndex) return { y: y, h: 32 }
                        y += 32
                    }
                    return { y: 8, h: 32 }
                }
            }

            function scrollTo(itemIndex) {
                var pos = rowFor.positionOf(itemIndex)
                var top = pos.y
                var bottom = pos.y + pos.h
                if (top < launcherFlick.contentY + 8) launcherFlick.contentY = Math.max(0, top - 8)
                else if (bottom > launcherFlick.contentY + launcherFlick.height - 8) launcherFlick.contentY = Math.min(Math.max(0, launcherFlick.contentHeight - launcherFlick.height), bottom + 8 - launcherFlick.height)
            }

            function runAt(i) {
                var it = items[i]
                if (!it) return
                var copy = { kind: it.kind, appId: it.appId, path: it.path }
                ui.closePopover()
                Qt.callLater(function() { root.runLauncherItem(copy) })
            }

            onOpenChanged: {
                if (open) {
                    query = ""
                    at = 0
                    rebuild()
                    launcherFlick.contentY = 0
                    if (theme.motion) {
                        opacity = 0
                        launcherShift.y = 8
                        riseAnim.restart()
                    } else {
                        opacity = 1
                        launcherShift.y = 0
                    }
                    Qt.callLater(function() { searchInput.forceActiveFocus() })
                } else {
                    riseAnim.stop()
                    opacity = 0
                }
            }

            ParallelAnimation {
                id: riseAnim
                NumberAnimation { target: launcherPop; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                NumberAnimation { target: launcherShift; property: "y"; from: 8; to: 0; duration: 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
            }

            // ---- search (40px, padding 0 12, gap 8, border-bottom) ----
            Item {
                id: searchRow
                x: 0; y: 0
                width: parent.width
                height: 40

                Icon {
                    id: searchIcon
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 16
                    color: theme.textHex
                }
                TextInput {
                    id: searchInput
                    anchors.left: searchIcon.right
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 20
                    verticalAlignment: TextInput.AlignVCenter
                    color: theme.text
                    selectionColor: theme.sel
                    selectedTextColor: theme.text
                    font.pixelSize: 13
                    clip: true
                    selectByMouse: true

                    Text {
                        visible: searchInput.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Search apps and files"
                        color: theme.faint
                        font.pixelSize: 13
                    }

                    onTextEdited: { launcherPop.query = text; launcherPop.at = 0; launcherPop.rebuild(); launcherFlick.contentY = 0 }
                    Keys.onDownPressed: function(event) { event.accepted = true; launcherPop.move(1) }
                    Keys.onUpPressed: function(event) { event.accepted = true; launcherPop.move(-1) }
                    Keys.onReturnPressed: function(event) { event.accepted = true; launcherPop.runAt(launcherPop.at) }
                    Keys.onEnterPressed: function(event) { event.accepted = true; launcherPop.runAt(launcherPop.at) }
                }

                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.line }
            }

            // ---- results ----
            Flickable {
                id: launcherFlick
                x: 0
                y: 40
                width: parent.width
                height: launcherPop.listH
                clip: true
                contentWidth: width
                contentHeight: listCol.implicitHeight + 16
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: listCol
                    x: 8; y: 8
                    width: launcherFlick.width - 16
                    spacing: 0

                    Repeater {
                        model: launcherPop.rows
                        delegate: Item {
                            id: lrow
                            required property var modelData
                            required property int index
                            width: listCol.width
                            height: modelData.head ? 28 : 32

                            // section header
                            Text {
                                visible: lrow.modelData.head === true
                                x: 8
                                y: 4
                                height: 20
                                text: lrow.modelData.head === true ? lrow.modelData.label : ""
                                color: theme.muted
                                font.pixelSize: 13
                            }

                            // result row
                            Rectangle {
                                visible: lrow.modelData.head !== true
                                anchors.fill: parent
                                radius: 4
                                color: (lrow.modelData.idx === launcherPop.at) ? theme.sel : (lrowMa.containsMouse ? theme.hover : "transparent")
                                Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }

                                Tile {
                                    visible: lrow.modelData.kind === "app"
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 20
                                    tile: lrow.modelData.tile || "slate"
                                    icon: lrow.modelData.icon || "file"
                                }
                                Icon {
                                    visible: lrow.modelData.kind !== "app"
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: lrow.modelData.icon || "file"
                                    size: 16
                                    style: "t"
                                    color: root.tintHex(lrow.modelData.icon)
                                }
                                Text {
                                    x: 36
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: lrow.modelData.sub !== ""
                                           ? Math.max(20, parent.width - 36 - 8 - Math.min(subText.implicitWidth, parent.width * 0.45) - 8)
                                           : parent.width - 36 - 8
                                    text: lrow.modelData.label
                                    color: theme.text
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: subText
                                    visible: (lrow.modelData.sub || "") !== ""
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, parent.width * 0.45)
                                    horizontalAlignment: Text.AlignRight
                                    text: lrow.modelData.sub || ""
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: lrowMa
                                visible: lrow.modelData.head !== true
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: launcherPop.at = lrow.modelData.idx
                                onClicked: launcherPop.runAt(lrow.modelData.idx)
                            }
                        }
                    }

                    Text {
                        visible: launcherPop.rows.length === 0
                        x: 8
                        width: parent.width - 16
                        height: 32
                        verticalAlignment: Text.AlignVCenter
                        text: "No results."
                        color: theme.muted
                        font.pixelSize: 13
                    }
                }
            }

            // ---- foot (padding 8, gap 4, border-top) ----
            Item {
                id: footRow
                x: 0
                y: 40 + launcherPop.listH
                width: parent.width
                height: 45

                Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: theme.line }

                Row {
                    x: 8
                    y: 8
                    height: 28
                    spacing: 4

                    Ib { iconName: "settings"; onClicked: { ui.closePopover(); wm.open("settings") } }
                    Ib { iconName: "keyboard"; onClicked: { ui.closePopover(); wm.open("settings", { page: "keyboard" }) } }
                    Item { width: Math.max(0, footRow.width - 16 - 5 * 28 - 4 * 4); height: 1 }
                    Ib { iconName: "lock"; onClicked: { ui.closePopover(); system.lock() } }
                    Ib { iconName: "restart"; onClicked: { ui.closePopover(); ui.startPower("restart") } }
                    Ib { iconName: "power"; onClicked: { ui.closePopover(); ui.startPower("shutdown") } }
                }
            }
        }

        // ==================================================================
        // Wi-Fi password dialog (real NetworkManager connection)
        // ==================================================================
        Item {
            anchors.fill: parent
            z: 9700
            visible: wifiDialog.visible

            Dialog {
                id: wifiDialog
                title: "Connect to " + root.askSsid
                body: "Enter the password for this Wi-Fi network."
                primaryLabel: "Connect"
                cancelLabel: "Cancel"
                primaryEnabled: askInput.text.length > 0
                onPrimary: {
                    var ssid = root.askSsid
                    var pw = askInput.text
                    wifiDialog.visible = false
                    askInput.text = ""
                    root.askSsid = ""
                    quick.connectNetwork(ssid, pw)
                }
                onCancel: {
                    wifiDialog.visible = false
                    askInput.text = ""
                    root.askSsid = ""
                }
                onVisibleChanged: {
                    if (visible) Qt.callLater(function() { askInput.forceActiveFocus() })
                }

                Rectangle {
                    width: parent.width
                    height: 28
                    radius: 4
                    color: theme.bg
                    border.width: 1
                    border.color: askInput.activeFocus ? theme.accent : theme.lineStrong

                    TextInput {
                        id: askInput
                        anchors.fill: parent
                        leftPadding: 8; rightPadding: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: theme.text
                        selectionColor: theme.sel
                        selectedTextColor: theme.text
                        font.pixelSize: 13
                        echoMode: TextInput.Password
                        passwordCharacter: "•"
                        clip: true
                        onAccepted: wifiDialog.accept()
                        Keys.onEscapePressed: function(event) { event.accepted = true; wifiDialog.reject() }
                    }
                    Text {
                        visible: askInput.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        x: 8
                        text: "Password"
                        color: theme.faint
                        font.pixelSize: 13
                    }
                }
            }
        }

        // ==================================================================
        // Menus (scrim + drop-down, 120ms drop)
        // ==================================================================
        FocusScope {
            id: menuLayer
            anchors.fill: parent
            z: 9750
            visible: ui.menuOpen
            focus: ui.menuOpen
            onVisibleChanged: if (visible) forceActiveFocus()

            function step(dir) {
                var items = ui.menuItems || []
                var n = items.length
                if (n === 0) return -1
                var from = menu.hoverIndex
                if (from < 0 || from >= n) from = dir > 0 ? -1 : 0
                for (var k = 0; k < n; k++) {
                    from = (from + dir + n) % n
                    var it = items[from]
                    if (it && !it.separator && !it.disabled) return from
                }
                return -1
            }

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Tab) {
                    event.accepted = true
                    ui.closeMenu(true)
                } else if (event.key === Qt.Key_Down) {
                    event.accepted = true
                    menu.hoverIndex = menuLayer.step(1)
                } else if (event.key === Qt.Key_Up) {
                    event.accepted = true
                    menu.hoverIndex = menuLayer.step(-1)
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    event.accepted = true
                    if (menu.hoverIndex >= 0) ui.activateMenuItem(menu.hoverIndex)
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: function(mouse) { mouse.accepted = true; ui.closeMenu(false) }
                onWheel: function(wheel) { wheel.accepted = true }
            }

            MenuView {
                id: menu
                items: ui.menuItems
                x: Math.max(4, Math.min(ui.menuX, root.width - width - 4))
                y: {
                    var my = ui.menuY
                    if (my + height > root.height - 4) my = my - height
                    return Math.max(4, Math.min(my, Math.max(4, root.height - height - 4)))
                }
                opacity: 0
                transform: Translate { id: menuShift; y: 0 }
                onActivated: function(index) { ui.activateMenuItem(index) }
            }

            ParallelAnimation {
                id: menuDrop
                NumberAnimation { target: menu; property: "opacity"; from: 0; to: 1; duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                NumberAnimation { target: menu; property: "scale"; from: 0.98; to: 1; duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                NumberAnimation { target: menuShift; property: "y"; from: -4; to: 0; duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
            }
        }

        Connections {
            target: ui
            function onMenuChanged() {
                if (ui.menuOpen) {
                    menu.hoverIndex = -1
                    if (theme.motion) {
                        menu.opacity = 0
                        menuDrop.restart()
                    } else {
                        menu.opacity = 1
                        menuShift.y = 0
                    }
                    Qt.callLater(function() { if (ui.menuOpen) menuLayer.forceActiveFocus() })
                }
            }
        }

        // ==================================================================
        // Toast (right 8, bottom 56, max-width 320, 2600ms)
        // ==================================================================
        Rectangle {
            id: toast
            z: 9900
            visible: ui.toastVisible
            x: root.width - width - 8
            y: root.height - 56 - height
            width: Math.max(40, toastW)
            height: toastLbl.implicitHeight + 16
            color: theme.bg
            radius: 8
            border.width: 1
            border.color: theme.lineStrong
            opacity: 0
            transform: Translate { id: toastShift; y: 0 }

            readonly property real toastW: Math.min(320, Math.ceil(toastTm.advanceWidth) + 24)
            TextMetrics { id: toastTm; font.pixelSize: 13; font.weight: Font.Normal }

            Text {
                id: toastLbl
                x: 12; y: 8
                width: toast.width - 24
                text: ui.toastText
                color: theme.text
                font.pixelSize: 13
                lineHeight: 20; lineHeightMode: Text.FixedHeight
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }

            ParallelAnimation {
                id: toastRise
                NumberAnimation { target: toast; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
                NumberAnimation { target: toastShift; property: "y"; from: 8; to: 0; duration: 180; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
            }

            Connections {
                target: ui
                function onToastSeqChanged() {
                    if (theme.motion) {
                        toast.opacity = 0
                        toastShift.y = 8
                        toastRise.restart()
                    } else {
                        toast.opacity = 1
                        toastShift.y = 0
                    }
                }
            }
        }

        // ==================================================================
        // Cover (restart / shutdown; fade 280ms)
        // ==================================================================
        Rectangle {
            id: cover
            z: 10000
            anchors.fill: parent
            color: theme.surface
            visible: ui.coverVisible
            opacity: 0

            // swallow every pointer event while covered
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true
                onWheel: function(wheel) { wheel.accepted = true }
            }

            Column {
                anchors.centerIn: parent
                spacing: 12
                width: Math.min(parent.width - 32, 420)

                // ---- restart ----
                Text {
                    visible: ui.coverMode === "restart"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Slate"
                    color: theme.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    visible: ui.coverMode === "restart"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Restarting…"
                    color: theme.muted
                    font.pixelSize: 13
                }

                // ---- shutdown ----
                Text {
                    visible: ui.coverMode === "shutdown"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Slate is shut down."
                    color: theme.muted
                    font.pixelSize: 13
                }
                Btn {
                    visible: ui.coverMode === "shutdown"
                    anchors.horizontalCenter: parent.horizontalCenter
                    iconName: "power"
                    text: "Start up"
                    onClicked: ui.cancelCover()
                }
            }

            Connections {
                target: ui
                function onCoverChanged() {
                    if (ui.coverVisible) {
                        if (theme.motion) {
                            cover.opacity = 0
                            coverFade.restart()
                        } else {
                            cover.opacity = 1
                        }
                    } else {
                        coverFade.stop()
                        cover.opacity = 0
                    }
                }
            }
            NumberAnimation {
                id: coverFade
                target: cover
                property: "opacity"
                from: 0
                to: 1
                duration: 280
                easing.type: Easing.Linear
            }
        }

        // ==================================================================
        // Wiring
        // ==================================================================
        Connections {
            target: ui
            function onMenuAction(action, arg) {
                var a = String(action)
                if (a === "desktop:toggle") desktop.togglePinned(String(arg))
                else if (a.indexOf("task:") === 0 || a.indexOf("win:") === 0) wm.runMenuAction(a, String(arg))
            }
            function onTaskMenuRequested(appId, items) {
                var p = taskbarView.appButtonPos(String(appId))
                ui.openMenu(p.x - 20, p.y - 4, items)
            }
            function onOverlayChanged() {
                if (!ui.overlayVisible) Qt.callLater(root.refocusActive)
            }
        }

        Connections {
            target: desktop
            function onEntriesChanged() { root.desktopSel = -1 }
        }

        Connections {
            target: files
            function onFilesChanged() {
                // A desktop shortcut's target may have been deleted.
                if (root.desktopSel >= desktop.entries.length) root.desktopSel = -1
            }
        }

        // ---- global keys (slate.html "global keys") ----
        Keys.onPressed: function(event) {
            if (ui.coverVisible) return
            if (wifiDialog.visible) return
            var key = event.key
            var mods = event.modifiers
            var alt = (mods & Qt.AltModifier) !== 0
            var ctrl = (mods & Qt.ControlModifier) !== 0
            var meta = (mods & Qt.MetaModifier) !== 0
            var shift = (mods & Qt.ShiftModifier) !== 0

            if (key === Qt.Key_Escape) {
                if (ui.menuOpen) {
                    event.accepted = true
                    ui.closeMenu(true)
                } else if (ui.overlayVisible) {
                    event.accepted = true
                    ui.closePopover()
                }
                return
            }
            if ((alt || ctrl) && key === Qt.Key_Space) {
                event.accepted = true
                ui.togglePopover("launcher")
                return
            }
            if (alt && !ctrl && !meta) {
                var handled = true
                if (key >= Qt.Key_1 && key <= Qt.Key_9) {
                    if (ui.menuOpen) ui.closeMenu(false)
                    if (ui.overlayVisible) ui.closePopover()
                    wm.handleShortcut("pin:" + (key - Qt.Key_0))
                } else if (key === Qt.Key_QuoteLeft) {
                    if (ui.overlayVisible) ui.closePopover()
                    wm.handleShortcut(shift ? "cycleback" : "cycle")
                } else if (key === Qt.Key_D) {
                    if (ui.overlayVisible) ui.closePopover()
                    wm.handleShortcut("showdesktop")
                } else if (key === Qt.Key_Slash) {
                    if (ui.overlayVisible) ui.closePopover()
                    wm.handleShortcut("shortcuts")
                } else if (wm.activeId && key === Qt.Key_W) {
                    wm.handleShortcut("close")
                } else if (wm.activeId && key === Qt.Key_M) {
                    wm.handleShortcut("minimize")
                } else if (wm.activeId && key === Qt.Key_Up) {
                    wm.handleShortcut("max")
                } else if (wm.activeId && key === Qt.Key_Down) {
                    wm.handleShortcut("minimizedown")
                } else if (wm.activeId && key === Qt.Key_Left) {
                    wm.handleShortcut("snapleft")
                } else if (wm.activeId && key === Qt.Key_Right) {
                    wm.handleShortcut("snapright")
                } else if (key === Qt.Key_N) {
                    wm.handleShortcut("new")
                } else {
                    handled = false
                }
                if (handled) {
                    event.accepted = true
                    if (ui.menuOpen) ui.closeMenu(false)
                    if (ui.overlayVisible) ui.closePopover()
                }
            }
        }

        // ---- boot ----
        Component.onCompleted: {
            root.shownWallSrc = root.curWall
            root.booted = true
            root.forceActiveFocus()
            var docs = files.homePath + "/Documents"
            if (!files.listDir(docs).ok) docs = files.homePath
            wm.open("files", { path: docs })
        }

        // ==================================================================
        // Inline components
        // ==================================================================
        component PopHr: Item {
            width: parent ? parent.width : 0
            height: 9
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 1
                color: theme.line
            }
        }

        component PopLink: Rectangle {
            id: plink
            property string label: ""
            property string iconName: "settings"
            signal clicked()
            width: parent ? parent.width : 0
            height: 32
            radius: 4
            color: plinkMa.containsMouse ? theme.hover : "transparent"
            Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
            Row {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: plink.iconName
                    size: 16
                    color: theme.textHex
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 24
                    text: plink.label
                    color: theme.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }
            MouseArea {
                id: plinkMa
                anchors.fill: parent
                hoverEnabled: true
                onClicked: plink.clicked()
            }
        }

        component VolSlider: Item {
            id: sl
            property int value: 0
            signal moved(int v)
            signal committed(int v)
            implicitWidth: 120
            implicitHeight: 22
            opacity: enabled ? 1 : 0.35

            function valueAt(mx) {
                var t = Math.max(0, Math.min(1, (mx - 7) / Math.max(1, width - 14)))
                return Math.round(t * 100)
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: 7
                width: parent.width - 14
                height: 4
                radius: 2
                color: theme.lineStrong
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(100, sl.value)) / 100
                    height: parent.height
                    radius: 2
                    color: theme.accent
                }
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: 7 + (sl.width - 14) * Math.max(0, Math.min(100, sl.value)) / 100 - 7
                width: 14; height: 14; radius: 7
                color: "#ffffff"
                border.width: 1
                border.color: theme.lineStrong
                scale: slMa.pressed ? 1.15 : 1
                Behavior on scale { enabled: theme.motion; NumberAnimation { duration: 100 } }
            }
            MouseArea {
                id: slMa
                anchors.fill: parent
                enabled: sl.enabled
                preventStealing: true
                onPressed: function(mouse) { sl.moved(sl.valueAt(mouse.x)) }
                onPositionChanged: function(mouse) { if (pressed) sl.moved(sl.valueAt(mouse.x)) }
                onReleased: function(mouse) { sl.committed(sl.valueAt(mouse.x)) }
            }
        }
    }
}
