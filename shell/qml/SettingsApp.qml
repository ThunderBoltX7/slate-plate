import QtQuick
import QtQuick.Layouts
import "components"

// Slate Settings — eight real pages backed by settings.py, quicksettings.py,
// files.py, desktop.py and system.py. Same copy and layout as slate.html,
// with prototype-only data replaced by live system values.
FocusScope {
    id: root
    property var win: null
    focus: true

    property string page: "appearance"
    property int pageRev: 0
    property int deskRev: 0
    property int fsRev: 0
    property int pinsRev: 0
    property var storageData: ({})
    property string netAsk: ""
    property string netPassword: ""
    property string updateMsg: ""
    property bool updating: false
    property bool showReset: false

    readonly property bool narrow: root.width < 640
    readonly property bool focusedWin: root.win ? root.win.focused : false
    readonly property var pageList: prefs.pages
    readonly property var allApps: apps.allApps()

    function toast(msg) { ui.showToast(msg) }

    function go(p) {
        if (p === page) return
        page = p
        pageRev += 1
        pageScroll.contentY = 0
        if (theme.motion) pageAnim.restart()
        if (p === "storage") reloadStorage()
        if (root.win) root.win.setTitle("Settings — " + prefs.pageName(p))
    }

    function focusDefault() {
        root.forceActiveFocus()
    }

    function reloadStorage() {
        storageData = prefs.storage()
    }

    function isPinned(id) {
        var r = pinsRev
        void r
        return (settings.pins || []).indexOf(id) !== -1
    }

    function togglePin(id) {
        var cur = (settings.pins || []).slice()
        var i = cur.indexOf(id)
        if (i === -1) cur.push(id)
        else cur.splice(i, 1)
        settings.set("pins", cur)
        pinsRev += 1
    }

    function deskCountText() {
        var r = deskRev
        void r
        return desktop.pinnedCount() + " of 3 in use"
    }

    function connectedCount(networks) {
        return (networks || []).length
    }

    function wallKeys() {
        return ["dunes", "coast", "meadow", "stone", "graphite"]
    }
    function wallName(k) {
        switch (k) {
        case "dunes": return "Dunes"
        case "coast": return "Coast"
        case "meadow": return "Meadow"
        case "stone": return "Stone"
        case "graphite": return "Graphite"
        }
        return k
    }

    function accentColor(a) {
        switch (a) {
        case "blue": return "#2f72d6"
        case "teal": return "#178a80"
        case "clay": return "#d0603f"
        case "olive": return "#4d8a37"
        }
        return "#2f72d6"
    }
    function accentName(a) {
        switch (a) {
        case "blue": return "Blue"
        case "teal": return "Teal"
        case "clay": return "Coral"
        case "olive": return "Green"
        }
        return a
    }

    function pickNetwork(ssid, secured) {
        if (quick.connectingSsid !== "") return
        if (quick.networkName === ssid) return
        if (secured) {
            netAsk = ssid
            netPassword = ""
            Qt.callLater(function() { if (netPwdInput) netPwdInput.forceActiveFocus() })
        } else {
            netAsk = ""
            quick.connectNetwork(ssid, "")
        }
    }

    function submitPassword() {
        if (netAsk === "") return
        var ssid = netAsk
        var pw = netPassword
        netAsk = ""
        netPassword = ""
        quick.connectNetwork(ssid, pw)
    }

    function showOutputsMenu(anchor) {
        var outs = quick.outputs || []
        if (outs.length < 2) return
        var items = []
        for (var i = 0; i < outs.length; i++) {
            items.push({ label: outs[i].name, checked: !!outs[i].default, run: (function(o) { return function() { quick.setOutput(o.id) } })(outs[i]) })
        }
        var p = anchor.mapToItem(null, 0, anchor.height)
        ui.openMenu(Math.max(8, p.x + anchor.width - 220), p.y + 4, items)
    }

    function emptyTrashConfirmed() {
        var res = files.emptyTrash()
        reloadStorage()
    }

    // ---- lifecycle ----
    Connections {
        target: root.win
        function onReceived(args) {
            if (args && args.page) root.go(String(args.page))
        }
        function onFocusedChanged() {
            if (root.win && root.win.focused) root.focusDefault()
        }
        function onShortcut(action) {
            if (action === "new") root.focusDefault()
        }
    }

    Connections {
        target: settings
        function onChanged(key) {
            if (key === "pins") root.pinsRev += 1
            if (key === "deskPins") root.deskRev += 1
            if (key === "volume" || key === "muted") {
                // quick keeps the authoritative audio state
            }
        }
    }

    Connections {
        target: desktop
        function onEntriesChanged() { root.deskRev += 1; root.reloadStorage() }
    }

    Connections {
        target: files
        function onFilesChanged() { root.fsRev += 1; root.reloadStorage() }
    }

    Connections {
        target: system
        function onUpdatesChecked(ok, msg) {
            root.updating = false
            root.updateMsg = msg
        }
    }

    Connections {
        target: quick
        function onConnectFinished(ok, ssid, msg) {
            if (ok) {
                root.netAsk = ""
                root.netPassword = ""
            }
        }
    }

    Component.onCompleted: {
        reloadStorage()
        var a = root.win ? root.win.args : null
        if (a && a.page) page = String(a.page)
        if (root.win) root.win.setTitle("Settings — " + prefs.pageName(page))
        root.focusDefault()
    }

    Rectangle { anchors.fill: parent; color: theme.bg }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ---- sidebar (.side) ----
        Rectangle {
            Layout.preferredWidth: root.narrow ? 44 : 176
            Layout.fillHeight: true
            color: theme.surface
            clip: true

            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: theme.line }

            Flickable {
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                contentWidth: width
                contentHeight: navCol.height
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: navCol
                    width: parent.width
                    spacing: 0

                    Repeater {
                        model: root.pageList
                        delegate: Rectangle {
                            id: navRow
                            required property var modelData
                            readonly property bool on: root.page === modelData.id
                            width: navCol.width
                            height: 28
                            radius: 4
                            color: on ? ((root.win && root.win.focused) ? theme.sel : theme.selOff)
                                   : (navMa.containsMouse ? theme.hover : "transparent")

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 8
                                spacing: 8

                                Tile {
                                    size: 20
                                    tile: navRow.modelData.tile
                                    icon: navRow.modelData.icon
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    visible: !root.narrow
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: navRow.modelData.name
                                    color: theme.text
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: navMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.go(navRow.modelData.id)
                            }
                        }
                    }
                }
            }
        }

        // ---- page (.page) ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Flickable {
                id: pageScroll
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: pageCol.implicitHeight + 48
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: pageCol
                    x: 24; y: 16
                    width: Math.min(560, pageScroll.width - 48)
                    spacing: 0

                    // ---------- Appearance ----------
                    Item {
                        visible: root.page === "appearance"
                        width: parent.width
                        height: colAppearance.height

                        Column {
                            id: colAppearance
                            width: parent.width
                            spacing: 0

                            Text { text: "Appearance"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: appGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: appGroup
                                    width: parent.width

                                    // Theme
                                    Item {
                                        width: parent.width
                                        height: 48
                                        Text { anchors.verticalCenter: parent.verticalCenter; x: 12; text: "Theme"; color: theme.text; font.pixelSize: 13 }
                                        Seg {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            options: [{ v: "light", n: "Light" }, { v: "dark", n: "Dark" }]
                                            current: settings.theme
                                            onPicked: function(v) { settings.set("theme", v) }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    // Accent swatches
                                    Item {
                                        width: parent.width
                                        height: Math.max(48, accCol.height + 16)
                                        Column {
                                            id: accCol
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: 12
                                            spacing: 0
                                            Text { text: "Accent"; color: theme.text; font.pixelSize: 13 }
                                            Text { text: "Used for focus and selection"; color: theme.muted; font.pixelSize: 13 }
                                        }
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            spacing: 12
                                            Repeater {
                                                model: ["blue", "teal", "clay", "olive"]
                                                delegate: Rectangle {
                                                    id: swatch
                                                    required property string modelData
                                                    readonly property bool on: settings.accent === swatch.modelData
                                                    width: 24; height: 24; radius: 4
                                                    color: root.accentColor(swatch.modelData)
                                                    border.width: 1
                                                    border.color: theme.lineStrong
                                                    Rectangle {
                                                        visible: swatch.on
                                                        anchors.fill: parent
                                                        anchors.margins: -4
                                                        radius: 6
                                                        color: "transparent"
                                                        border.width: 2
                                                        border.color: theme.accent
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: settings.set("accent", swatch.modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    // Wallpaper
                                    Item {
                                        width: parent.width
                                        height: wallFlow.height + 44
                                        Text { x: 12; y: 12; text: "Wallpaper"; color: theme.text; font.pixelSize: 13 }

                                        Flow {
                                            id: wallFlow
                                            x: 12
                                            y: 32
                                            width: parent.width - 24
                                            spacing: 8

                                            Repeater {
                                                model: root.wallKeys()
                                                delegate: Item {
                                                    id: wallOpt
                                                    required property string modelData
                                                    readonly property bool on: settings.wall === wallOpt.modelData
                                                    width: 80
                                                    height: 76

                                                    Rectangle {
                                                        id: thumb
                                                        x: 0
                                                        width: 80; height: 52
                                                        radius: 8
                                                        clip: true
                                                        border.width: 1
                                                        border.color: theme.lineStrong
                                                        Image {
                                                            anchors.fill: parent
                                                            source: "image://slate/wall/" + wallOpt.modelData + "/" + (theme.isDark ? "dark" : "light")
                                                            sourceSize: Qt.size(160, 104)
                                                            fillMode: Image.PreserveAspectCrop
                                                            cache: false
                                                            asynchronous: false
                                                        }
                                                        Rectangle {
                                                            visible: wallOpt.on
                                                            anchors.fill: parent
                                                            anchors.margins: -3
                                                            radius: 10
                                                            color: "transparent"
                                                            border.width: 2
                                                            border.color: theme.accent
                                                        }
                                                        y: wallMa.containsMouse && !wallOpt.on ? -2 : 0
                                                        Behavior on y { enabled: theme.motion; NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
                                                    }
                                                    Text {
                                                        anchors.top: thumb.bottom
                                                        anchors.topMargin: 6
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: root.wallName(wallOpt.modelData)
                                                        color: theme.text
                                                        font.pixelSize: 13
                                                    }
                                                    MouseArea {
                                                        id: wallMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: settings.set("wall", wallOpt.modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    // Reduce motion
                                    SetRow {
                                        label: "Reduce motion"
                                        sub: "Turns off interface transitions"
                                        Switch {
                                            checked: settings.still
                                            onToggled: settings.set("still", !settings.still)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Desktop & taskbar ----------
                    Item {
                        visible: root.page === "desktop"
                        width: parent.width
                        height: colDesktop.height

                        Column {
                            id: colDesktop
                            width: parent.width
                            spacing: 0

                            Text { text: "Desktop & taskbar"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: deskGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: deskGroup
                                    width: parent.width

                                    SetRow {
                                        label: "Show desktop icons"
                                        Switch {
                                            checked: settings.icons
                                            onToggled: settings.set("icons", !settings.icons)
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Desktop shortcuts"
                                        sub: root.deskCountText()
                                        Btn {
                                            text: "Restore default"
                                            onClicked: { desktop.resetPins(); root.deskRev += 1 }
                                        }
                                    }
                                }
                            }

                            Text { text: "Pinned apps"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; topPadding: 20; bottomPadding: 8; height: 48 }

                            Rectangle {
                                width: parent.width
                                height: pinsGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: pinsGroup
                                    width: parent.width

                                    Repeater {
                                        model: root.allApps
                                        delegate: Item {
                                            id: pinRow
                                            required property var modelData
                                            required property int index
                                            width: pinsGroup.width
                                            height: 48
                                            Rectangle { visible: pinRow.index > 0; width: parent.width; height: 1; color: theme.line }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: 12
                                                text: pinRow.modelData.name
                                                color: theme.text
                                                font.pixelSize: 13
                                            }
                                            Switch {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.right: parent.right
                                                anchors.rightMargin: 12
                                                checked: root.isPinned(pinRow.modelData.id)
                                                onToggled: root.togglePin(pinRow.modelData.id)
                                            }
                                        }
                                    }
                                }
                            }

                            Text { text: "Clock"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; topPadding: 20; bottomPadding: 8; height: 48 }

                            Rectangle {
                                width: parent.width
                                height: clockGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: clockGroup
                                    width: parent.width

                                    Item {
                                        width: parent.width
                                        height: 48
                                        Text { anchors.verticalCenter: parent.verticalCenter; x: 12; text: "Time format"; color: theme.text; font.pixelSize: 13 }
                                        Seg {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            options: [{ v: true, n: "24-hour" }, { v: false, n: "12-hour" }]
                                            current: settings.clock24
                                            onPicked: function(v) { settings.set("clock24", v === true || v === "true") }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Show seconds"
                                        Switch {
                                            checked: settings.seconds
                                            onToggled: settings.set("seconds", !settings.seconds)
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Show date"
                                        Switch {
                                            checked: settings.showDate
                                            onToggled: settings.set("showDate", !settings.showDate)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Network ----------
                    Item {
                        visible: root.page === "network"
                        width: parent.width
                        height: colNetwork.height

                        Column {
                            id: colNetwork
                            width: parent.width
                            spacing: 0

                            Text { text: "Network"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: netGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: netGroup
                                    width: parent.width

                                    SetRow {
                                        label: "Wi-Fi"
                                        sub: !quick.wifiAvailable ? (quick.wifiError || "No Wi-Fi adapter found.")
                                             : (quick.wifiEnabled ? (quick.networkName !== "" ? "Connected to " + quick.networkName : "On") : "Off")
                                        Switch {
                                            checked: quick.wifiEnabled
                                            enabled: quick.wifiAvailable && !quick.wifiBusy
                                            onToggled: quick.setWifiEnabled(!quick.wifiEnabled)
                                        }
                                    }

                                    // networks
                                    Repeater {
                                        model: (quick.wifiAvailable && quick.wifiEnabled) ? quick.networks : []
                                        delegate: Column {
                                            id: netRow
                                            required property var modelData
                                            readonly property bool connected: !!netRow.modelData.connected || quick.networkName === netRow.modelData.ssid
                                            readonly property bool connecting: quick.connectingSsid === netRow.modelData.ssid
                                            width: netGroup.width

                                            Rectangle { width: parent.width; height: 1; color: theme.line }

                                            Item {
                                                width: parent.width
                                                height: 48
                                                Rectangle {
                                                    anchors.fill: parent
                                                    color: netMa.containsMouse && !netRow.connected ? theme.hover : "transparent"
                                                }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    x: 12
                                                    width: parent.width - 124
                                                    text: netRow.modelData.ssid
                                                    color: theme.text
                                                    font.pixelSize: 13
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: 12
                                                    width: 104
                                                    horizontalAlignment: Text.AlignRight
                                                    text: netRow.connecting ? "Connecting…"
                                                          : netRow.connected ? "Connected"
                                                          : netRow.modelData.secured ? "Secured" : "Open"
                                                    color: theme.muted
                                                    font.pixelSize: 13
                                                    elide: Text.ElideRight
                                                }
                                                MouseArea {
                                                    id: netMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    enabled: !netRow.connected && !netRow.connecting && quick.connectingSsid === "" && root.netAsk !== netRow.modelData.ssid
                                                    onClicked: root.pickNetwork(netRow.modelData.ssid, !!netRow.modelData.secured)
                                                }
                                            }

                                            // inline password prompt for secured networks
                                            Rectangle {
                                                visible: root.netAsk === netRow.modelData.ssid
                                                width: parent.width
                                                height: 48
                                                color: theme.surface

                                                Rectangle {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    x: 12
                                                    width: parent.width - 132
                                                    height: 28
                                                    radius: 4
                                                    color: theme.bg
                                                    border.width: 1
                                                    border.color: netPwdInput.activeFocus ? theme.accent : theme.lineStrong

                                                    TextInput {
                                                        id: netPwdInput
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
                                                        text: root.netPassword
                                                        onTextEdited: root.netPassword = text
                                                        onAccepted: root.submitPassword()
                                                        Keys.onEscapePressed: function(event) {
                                                            event.accepted = true
                                                            root.netAsk = ""
                                                            root.netPassword = ""
                                                        }
                                                    }
                                                    Text {
                                                        visible: netPwdInput.text === ""
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        x: 8
                                                        text: "Password"
                                                        color: theme.faint
                                                        font.pixelSize: 13
                                                    }
                                                }
                                                Btn {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: 12
                                                    text: "Connect"
                                                    primary: true
                                                    enabled: root.netPassword.length > 0
                                                    onClicked: root.submitPassword()
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: quick.wifiAvailable && quick.wifiEnabled && quick.networks.length === 0
                                        width: parent.width; height: 1; color: theme.line
                                    }
                                    SetRow {
                                        visible: quick.wifiAvailable && quick.wifiEnabled && quick.networks.length === 0
                                        label: quick.wifiBusy ? "Scanning for networks…" : "No networks found"
                                        sub: quick.wifiBusy ? "" : "Check that Wi-Fi is enabled and in range."
                                        Btn {
                                            text: "Scan"
                                            enabled: !quick.wifiBusy
                                            onClicked: quick.refreshWifi(true)
                                        }
                                    }

                                    // error / status
                                    Rectangle {
                                        visible: quick.wifiError !== "" || (quick.wifiAvailable && quick.wifiEnabled)
                                        width: parent.width; height: 1; color: theme.line
                                    }
                                    Item {
                                        visible: quick.wifiError !== "" || (quick.wifiAvailable && quick.wifiEnabled)
                                        width: parent.width
                                        height: Math.max(40, netStatus.implicitHeight + 16)
                                        Text {
                                            id: netStatus
                                            x: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 110
                                            text: quick.wifiError !== "" ? quick.wifiError
                                                  : quick.wifiBusy ? "Looking for networks…"
                                                  : quick.wifiEnabled ? quick.networks.length + (quick.networks.length === 1 ? " network available" : " networks available") : ""
                                            color: quick.wifiError !== "" ? (theme.isDark ? "#f0896a" : "#b5473f") : theme.muted
                                            font.pixelSize: 13
                                            wrapMode: Text.Wrap
                                        }
                                        Btn {
                                            visible: quick.wifiAvailable && quick.wifiEnabled
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            text: "Scan"
                                            enabled: !quick.wifiBusy
                                            onClicked: quick.refreshWifi(true)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Sound ----------
                    Item {
                        visible: root.page === "sound"
                        width: parent.width
                        height: colSound.height

                        Column {
                            id: colSound
                            width: parent.width
                            spacing: 0

                            Text { text: "Sound"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: soundGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: soundGroup
                                    width: parent.width

                                    SetRow {
                                        label: "Output device"
                                        Button {
                                            id: outputBtn
                                            text: quick.outputName
                                            enabled: (quick.outputs || []).length > 1
                                            onClicked: root.showOutputsMenu(outputBtn)
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    Item {
                                        width: parent.width
                                        height: 48
                                        Text { anchors.verticalCenter: parent.verticalCenter; x: 12; text: "Volume"; color: theme.text; font.pixelSize: 13 }
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            spacing: 12
                                            SlateSlider {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 200
                                                enabled: quick.audioAvailable
                                                value: quick.muted ? 0 : quick.volume
                                                onMoved: function(v) { quick.setVolume(v) }
                                                onCommitted: function(v) { quick.setVolume(v); quick.playBeep() }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 32
                                                horizontalAlignment: Text.AlignRight
                                                text: quick.muted ? "0" : String(quick.volume)
                                                color: theme.text
                                                font.pixelSize: 13
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Mute"
                                        sub: quick.audioAvailable ? "" : "No audio output was found."
                                        Switch {
                                            checked: quick.muted
                                            enabled: quick.audioAvailable
                                            onToggled: quick.toggleMute()
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Test sound"
                                        sub: (quick.muted || quick.volume === 0) ? "Unmute to hear it" : ""
                                        Btn {
                                            text: "Play"
                                            enabled: quick.audioAvailable && !quick.muted && quick.volume > 0
                                            onClicked: quick.playBeep()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Power ----------
                    Item {
                        visible: root.page === "power"
                        width: parent.width
                        height: colPower.height

                        Column {
                            id: colPower
                            width: parent.width
                            spacing: 0

                            Text { text: "Power"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: powerGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: powerGroup
                                    width: parent.width

                                    SetRow {
                                        label: "Battery"
                                        sub: quick.batteryText
                                        Text {
                                            visible: quick.batteryPresent
                                            text: quick.batteryPercent + "%"
                                            color: theme.text
                                            font.pixelSize: 13
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Battery saver"
                                        sub: quick.saverSupported ? "Turns off transitions to save power" : "Requires a battery and power-profiles-daemon"
                                        Switch {
                                            checked: quick.saver
                                            enabled: quick.saverSupported
                                            onToggled: quick.setSaver(!quick.saver)
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Lock screen"
                                        Btn {
                                            text: "Lock now"
                                            onClicked: system.lock()
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Power"
                                        Row {
                                            spacing: 8
                                            Btn { text: "Restart"; onClicked: ui.startPower("restart") }
                                            Btn { text: "Shut down"; onClicked: ui.startPower("shutdown") }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Storage ----------
                    Item {
                        visible: root.page === "storage"
                        width: parent.width
                        height: colStorage.height

                        Column {
                            id: colStorage
                            width: parent.width
                            spacing: 0

                            Text { text: "Storage"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: storeGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: storeGroup
                                    width: parent.width

                                    Item {
                                        width: parent.width
                                        height: 72
                                        Column {
                                            x: 12; y: 10
                                            spacing: 8
                                            width: parent.width - 24
                                            Text {
                                                text: "Home disk"
                                                color: theme.text
                                                font.pixelSize: 13
                                            }
                                            Text {
                                                text: (root.storageData.ok ? files.fmtSize(root.storageData.used) + " of " + files.fmtSize(root.storageData.total) + " used"
                                                      : "Storage information is not available.")
                                                color: theme.muted
                                                font.pixelSize: 13
                                            }
                                            Rectangle {
                                                width: parent.width
                                                height: 8
                                                radius: 4
                                                color: theme.surface2
                                                clip: true
                                                Rectangle {
                                                    width: parent.width * Math.max(0, Math.min(1, (root.storageData.percent || 0) / 100))
                                                    height: parent.height
                                                    radius: 4
                                                    color: theme.accent
                                                    Behavior on width { enabled: theme.motion; NumberAnimation { duration: 300; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
                                                }
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    SetRow {
                                        label: "System and apps"
                                        Text {
                                            text: files.fmtSize(root.storageData.ok ? ((root.storageData.sizes || {}).System || 0) : 0)
                                            color: theme.muted
                                            font.pixelSize: 13
                                        }
                                    }

                                    Repeater {
                                        model: ["Documents", "Downloads", "Pictures", "Projects"]
                                        delegate: Column {
                                            id: storeRow
                                            required property string modelData
                                            width: storeGroup.width
                                            Rectangle { width: parent.width; height: 1; color: theme.line }
                                            SetRow {
                                                label: storeRow.modelData
                                                sub: root.storageData.ok ? files.fmtSize(((root.storageData.sizes || {})[storeRow.modelData]) || 0) : ""
                                                Btn {
                                                    text: "Show in Files"
                                                    onClicked: wm.open("files", { path: files.homePath + "/" + storeRow.modelData })
                                                }
                                            }
                                        }
                                    }

                                    Rectangle { width: parent.width; height: 1; color: theme.line }
                                    SetRow {
                                        label: "Trash"
                                        sub: root.storageData.ok
                                             ? (((root.storageData.sizes || {}).TrashCount || 0) + (((root.storageData.sizes || {}).TrashCount || 0) === 1 ? " item, " : " items, ")
                                                + files.fmtSize(((root.storageData.sizes || {}).Trash || 0)))
                                             : ""
                                        Btn {
                                            text: "Empty Trash"
                                            enabled: root.storageData.ok && ((root.storageData.sizes || {}).TrashCount || 0) > 0
                                            onClicked: root.emptyTrashConfirmed()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Keyboard ----------
                    Item {
                        visible: root.page === "keyboard"
                        width: parent.width
                        height: colKeyboard.height

                        Column {
                            id: colKeyboard
                            width: parent.width
                            spacing: 0

                            Text { text: "Keyboard"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line
                                height: keyCol.height + 24

                                Column {
                                    id: keyCol
                                    x: 12; y: 12
                                    width: parent.width - 24
                                    spacing: 4

                                    Repeater {
                                        model: prefs.shortcuts
                                        delegate: Item {
                                            id: keyRow
                                            required property var modelData
                                            width: keyCol.width
                                            height: 20
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width - keyLabel.implicitWidth - 12
                                                text: keyRow.modelData.a
                                                color: theme.text
                                                font.pixelSize: 13
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                id: keyLabel
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.right: parent.right
                                                text: keyRow.modelData.k
                                                color: theme.text
                                                font.pixelSize: 13
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                topPadding: 12
                                width: parent.width
                                text: "Some of these combinations may be claimed by the desktop or a running application first. Every command is also in a menu or on a button."
                                color: theme.muted
                                font.pixelSize: 13
                                lineHeight: 20; lineHeightMode: Text.FixedHeight
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    // ---------- About ----------
                    Item {
                        visible: root.page === "about"
                        width: parent.width
                        height: colAbout.height

                        Column {
                            id: colAbout
                            width: parent.width
                            spacing: 0

                            Text { text: "About"; color: theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; bottomPadding: 12; height: 32 }

                            Rectangle {
                                width: parent.width
                                height: aboutGroup.height
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: theme.line

                                Column {
                                    id: aboutGroup
                                    width: parent.width

                                    SetRow {
                                        label: "Slate"
                                        sub: "Version " + system.version
                                        Btn {
                                            text: root.updating ? "Checking…" : "Check for updates"
                                            enabled: !root.updating
                                            onClicked: {
                                                root.updating = true
                                                root.updateMsg = "Checking…"
                                                prefs.checkUpdates()
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    // Computer
                                    Item {
                                        width: parent.width
                                        height: compText.implicitHeight + 16
                                        Column {
                                            id: compText
                                            x: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 24
                                            spacing: 0
                                            Text { text: "Computer"; color: theme.text; font.pixelSize: 13 }
                                            Text {
                                                width: parent.width
                                                text: {
                                                    var i = system.info()
                                                    var bits = []
                                                    if (i.host) bits.push(i.host)
                                                    if (i.cores) bits.push(i.cores + " cores")
                                                    if (i.memory && i.memory !== "Unknown") bits.push(i.memory + " memory")
                                                    return bits.join(" · ")
                                                }
                                                color: theme.muted
                                                font.pixelSize: 13
                                                wrapMode: Text.Wrap
                                            }
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    SetRow {
                                        label: "Owner"
                                        Text {
                                            text: system.user_name()
                                            color: theme.text
                                            font.pixelSize: 13
                                        }
                                    }
                                    Rectangle { width: parent.width; height: 1; color: theme.line }

                                    SetRow {
                                        label: "Reset Slate"
                                        sub: "Restores Slate's settings and layout. Your files are kept."
                                        Btn {
                                            text: "Reset…"
                                            onClicked: { root.showReset = true; resetDialog.visible = true }
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: root.updateMsg !== ""
                                topPadding: 12
                                width: parent.width
                                text: root.updateMsg
                                color: theme.muted
                                font.pixelSize: 13
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }

            // page switch fade / rise (180ms)
            Rectangle {
                id: pageFlash
                anchors.fill: parent
                color: theme.bg
                opacity: 0
                visible: opacity > 0
                z: 5
            }
        }
    }

    ParallelAnimation {
        id: pageAnim
        NumberAnimation { target: pageFlash; property: "opacity"; from: 1; to: 0; duration: 180; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] }
    }

    // ---- Reset confirmation ----
    Dialog {
        id: resetDialog
        visible: false
        title: "Reset Slate?"
        body: "Restore Slate's default theme, wallpaper, pinned apps, desktop shortcuts and window layout? Your files and notes will not be deleted."
        primaryLabel: "Reset"
        cancelLabel: "Cancel"
        onPrimary: {
            resetDialog.visible = false
            root.showReset = false
            prefs.resetAll()
        }
        onCancel: { resetDialog.visible = false; root.showReset = false; root.focusDefault() }
    }

    // ---------- reusable pieces ----------
    component Seg: Rectangle {
        id: seg
        property var options: []
        property var current: ""
        signal picked(var value)
        width: segRow.width
        height: 28
        radius: 4
        color: "transparent"
        border.width: 1
        border.color: theme.lineStrong
        clip: true

        Row {
            id: segRow
            Repeater {
                model: seg.options
                delegate: Rectangle {
                    id: segBtn
                    required property var modelData
                    required property int index
                    readonly property bool on: seg.current === modelData.v
                    width: segLbl.implicitWidth + 24
                    height: 26
                    color: on ? theme.sel : (segMa.containsMouse ? theme.hover : "transparent")
                    Rectangle { visible: segBtn.index > 0; x: 0; width: 1; height: parent.height; color: theme.lineStrong }
                    Text {
                        id: segLbl
                        anchors.centerIn: parent
                        text: segBtn.modelData.n
                        color: theme.text
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: segMa
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: seg.picked(segBtn.modelData.v)
                    }
                }
            }
        }
    }

    component Button: Rectangle {
        id: cb
        property string text: ""
        signal clicked()
        implicitWidth: Math.max(40, Math.min(cbLbl.implicitWidth, 220) + 24)
        implicitHeight: 28
        width: implicitWidth
        height: implicitHeight
        radius: 4
        color: cbMa.pressed && enabled ? Qt.rgba(0, 0, 0, 0.08) : (cbMa.containsMouse && enabled ? theme.surface2 : theme.bg)
        border.width: 1
        border.color: theme.lineStrong
        opacity: enabled ? 1 : 0.35
        scale: cbMa.pressed && enabled ? 0.96 : 1
        Behavior on color { ColorAnimation { duration: theme.motion ? 120 : 0 } }
        Behavior on scale { enabled: theme.motion; NumberAnimation { duration: 120; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1] } }
        Text {
            id: cbLbl
            anchors.centerIn: parent
            text: cb.text
            color: theme.text
            font.pixelSize: 13
            elide: Text.ElideRight
            width: cb.width - 24
            horizontalAlignment: Text.AlignHCenter
        }
        MouseArea {
            id: cbMa
            anchors.fill: parent
            hoverEnabled: true
            enabled: cb.enabled
            onClicked: cb.clicked()
        }
    }

    component SlateSlider: Item {
        id: sl
        property int value: 0
        signal moved(int v)
        signal committed(int v)
        implicitWidth: 200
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

    component SetRow: Item {
        id: setRow
        property string label: ""
        property string sub: ""
        default property alias controls: ctrl.data
        width: parent ? parent.width : 0
        height: Math.max(48, rowFlow.implicitHeight + 16)

        Flow {
            id: rowFlow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 12

            Column {
                width: Math.max(120, Math.min(rowFlow.width - 20, Math.max(lbl.implicitWidth, subLbl.implicitWidth) + 4))
                spacing: 0
                Text {
                    id: lbl
                    width: parent.width
                    text: setRow.label
                    color: theme.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
                Text {
                    id: subLbl
                    visible: setRow.sub !== ""
                    width: parent.width
                    text: setRow.sub
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
            }

            Row {
                id: ctrl
                spacing: 8
            }
        }
    }
}
