import QtQuick
import QtQuick.Layouts
import "components"

// Slate Files — real local filesystem through files.py.
FocusScope {
    id: root
    property var win: null
    focus: true

    property string curPath: ""
    property var hist: []
    property int hi: 0
    property var selSet: ({})
    property int selRev: 0
    property string anchor: ""
    property string cursor: ""
    property string query: ""
    property string view: "list"
    property string sortKey: "name"
    property int sortDir: 1
    property var shown: []
    property string renaming: ""
    property var crumbsList: []
    property real diskFree: 0
    property real diskPct: 0
    property string dialogMode: ""
    property string dialogTitle: ""
    property string dialogBody: ""
    property var dialogRows: []
    property bool dialogZip: false
    property string dialogContains: ""
    property string infoPath: ""
    property var pendingDelete: []
    property int trashCount: 0
    property string typedBuf: ""
    property real typedAt: 0

    readonly property string homePath: files.homePath
    readonly property string trashPath: files.trashPath
    readonly property bool inTrash: curPath === trashPath
    readonly property bool compact: listing.width <= 480
    readonly property int gridCols: Math.max(1, Math.floor((listing.width - 24 + 8) / 104))
    readonly property bool dialogOpen: dialogMode !== ""

    function activate() {
        forceActiveFocus()
    }

    function toast(msg) {
        ui.showToast(msg)
    }

    function tintHex(name) {
        switch (name) {
        case "files": case "home": case "projects": return theme.isDark ? "6fb4f0" : "2f86d8"
        case "doc": case "text": return "5b7fa6"
        case "download": return "2f9a6a"
        case "image": return "3f9e55"
        case "file": return "d9534f"
        case "archive": return "c2861a"
        case "trash": return "7c828a"
        default: return theme.textHex
        }
    }

    // ------------------------------------------------------------------
    // data
    // ------------------------------------------------------------------
    function sortEntries(list) {
        var k = sortKey, dir = sortDir
        return list.slice().sort(function(a, b) {
            var ad = a.isDir ? 0 : 1, bd = b.isDir ? 0 : 1
            if (ad !== bd) return ad - bd
            var av, bv
            if (k === "name") { av = a.name.toLowerCase(); bv = b.name.toLowerCase() }
            else if (k === "date") { av = a.mtime; bv = b.mtime }
            else if (k === "type") { av = a.kind; bv = b.kind }
            else { av = a.isDir ? -1 : a.size; bv = b.isDir ? -1 : b.size }
            if (av > bv) return dir
            if (av < bv) return -dir
            return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : (a.name.toLowerCase() > b.name.toLowerCase() ? 1 : 0)
        })
    }

    function rebuildCrumbs() {
        var out = []
        var inHome = curPath === homePath || curPath.indexOf(homePath + "/") === 0
        var parts, acc
        if (inHome) {
            out.push({ name: "Home", path: homePath })
            parts = curPath.slice(homePath.length).split("/").filter(function(x) { return x.length > 0 })
            acc = homePath
        } else {
            out.push({ name: "Computer", path: "/" })
            parts = curPath.split("/").filter(function(x) { return x.length > 0 })
            acc = ""
        }
        for (var i = 0; i < parts.length; i++) {
            acc += "/" + parts[i]
            out.push({ name: parts[i], path: acc })
        }
        crumbsList = out
    }

    function refresh() {
        if (!curPath) curPath = homePath
        var res = files.listDir(curPath)
        if (!res.ok) {
            curPath = homePath
            hist = [homePath]
            hi = 0
            res = files.listDir(curPath)
        }
        var list = res.entries || []
        if (query !== "") list = files.searchFiles(curPath, query, 400)
        shown = sortEntries(list)
        // keep only selections that are still visible
        var ns = {}
        for (var i = 0; i < shown.length; i++) if (selSet[shown[i].path]) ns[shown[i].path] = true
        selSet = ns
        selRev++
        rebuildCrumbs()
        var d = files.diskInfo()
        diskFree = d.free || 0
        diskPct = (d.percent || 0) / 100
        trashCount = files.trashCount(0)
        if (root.win) {
            var title = curPath === homePath ? "Home" : (curPath === "/" ? "Computer" : files.baseName(curPath))
            root.win.setTitle(title)
        }
        statusRev++
    }

    property int statusRev: 0

    function go(p, record) {
        if (record === undefined) record = true
        var res = files.listDir(p)
        if (!res.ok) {
            if (p !== homePath) toast("That folder no longer exists.")
            p = homePath
        }
        if (record && p !== curPath) {
            var h = hist.slice(0, hi + 1)
            h.push(p)
            hist = h
            hi = h.length - 1
        }
        curPath = p
        selSet = ({})
        selRev++
        anchor = ""
        cursor = ""
        query = ""
        searchInput.text = ""
        renaming = ""
        refresh()
        flick.contentY = 0
        forceActiveFocus()
        if (theme.motion && pageContent) {
            pageInAnim.restart()
        }
    }

    function goUp() {
        if (curPath === "/") return
        var from = curPath
        var parent = files.parentPath(curPath)
        go(parent, true)
        if (parent !== homePath && from === homePath) return
        // select the folder we came from
        for (var i = 0; i < shown.length; i++) {
            if (shown[i].path === from) {
                setSelection([from])
                cursor = from
                anchor = from
                break
            }
        }
    }

    function back() { if (hi > 0) { hi -= 1; go(hist[hi], false) } }
    function fwd() { if (hi < hist.length - 1) { hi += 1; go(hist[hi], false) } }

    // ------------------------------------------------------------------
    // selection
    // ------------------------------------------------------------------
    function isSel(p) {
        var rev = selRev
        return !!selSet[p]
    }
    function isCut(p) {
        void files.clipCut
        void files.clipFiles
        return files.clipCut && files.clipFiles.indexOf(p) !== -1
    }
    function setSelection(paths) {
        var o = {}
        for (var i = 0; i < paths.length; i++) o[paths[i]] = true
        selSet = o
        selRev++
        statusRev++
    }
    function chosen() {
        var out = []
        for (var i = 0; i < shown.length; i++) if (selSet[shown[i].path]) out.push(shown[i].path)
        return out
    }
    function selectIndex(i, shift, ctrl) {
        if (i < 0 || i >= shown.length) return
        var p = shown[i].path
        if (shift && anchor !== "") {
            var a = -1
            for (var j = 0; j < shown.length; j++) if (shown[j].path === anchor) { a = j; break }
            if (a === -1) a = i
            var lo = Math.min(a, i), hi2 = Math.max(a, i)
            var arr = []
            for (var k = lo; k <= hi2; k++) arr.push(shown[k].path)
            setSelection(arr)
        } else if (ctrl) {
            var cur = {}
            for (var key in selSet) if (selSet[key]) cur[key] = true
            if (cur[p]) delete cur[p]; else cur[p] = true
            selSet = cur
            selRev++
            statusRev++
            anchor = p
        } else {
            setSelection([p])
            anchor = p
        }
        cursor = p
    }
    function clearSelection() {
        selSet = ({})
        selRev++
        statusRev++
    }
    function selectAll() {
        var arr = []
        for (var i = 0; i < shown.length; i++) arr.push(shown[i].path)
        setSelection(arr)
    }
    function statusText() {
        void root.selRev
        void root.statusRev
        var n = shown.length
        var cnt = 0, bytes = 0
        for (var i = 0; i < n; i++) {
            if (selSet[shown[i].path]) { cnt++; bytes += shown[i].isDir ? 0 : (shown[i].size || 0) }
        }
        var s = n + (n === 1 ? " item" : " items")
        if (cnt > 0) s += " · " + cnt + " selected, " + files.fmtSize(bytes)
        return s
    }

    function scrollToIndex(i) {
        var y, bottom, rowH
        if (view === "grid") { rowH = 100; y = 12 + Math.floor(i / gridCols) * rowH; bottom = y + rowH }
        else { rowH = 28; y = 4 + i * rowH; bottom = y + rowH }
        if (y < flick.contentY) flick.contentY = Math.max(0, y - 4)
        else if (bottom > flick.contentY + flick.height) flick.contentY = bottom - flick.height + 4
    }

    // ------------------------------------------------------------------
    // clipboard / actions
    // ------------------------------------------------------------------
    function movable() {
        var c = chosen()
        var out = []
        for (var i = 0; i < c.length; i++) {
            var prot = false
            for (var j = 0; j < shown.length; j++) if (shown[j].path === c[i] && shown[j].protected) prot = true
            if (prot) toast("“" + files.baseName(c[i]) + "” is a system folder.")
            else out.push(c[i])
        }
        return out
    }

    function openPath(p) {
        var isDir = false
        for (var i = 0; i < shown.length; i++) if (shown[i].path === p) isDir = shown[i].isDir
        if (isDir) { go(p, true); return }
        desktop.openPath(p)
    }

    function openSelected() {
        var c = chosen()
        if (!c.length) return
        for (var i = 0; i < c.length; i++) openPath(c[i])
    }

    function clip(cut) {
        var c = cut ? movable() : chosen()
        if (!c.length) return
        files.setClip(c, cut)
        selRev++
        toast(c.length + (c.length === 1 ? " item " : " items ") + (cut ? "cut" : "copied"))
    }

    function pasteTo(dir) {
        var dest = dir || curPath
        if (dest === trashPath) { toast("Paste is not available in Trash."); return }
        var clipFiles = files.clipFiles
        if (!clipFiles || !clipFiles.length) return
        var res
        if (files.clipCut) {
            res = files.movePaths(clipFiles, dest)
            files.clearClip()
        } else {
            res = files.copyPaths(clipFiles, dest)
        }
        var made = res.made || []
        if (!made.length && clipFiles.length) toast("A folder cannot be placed inside itself.")
        if (made.length) setSelection(made)
        refresh()
    }

    function duplicateSelected() {
        var c = movable()
        if (!c.length) return
        var res = files.duplicatePaths(c)
        if (res.made && res.made.length) setSelection(res.made)
        refresh()
    }

    function startRename() {
        var c = movable()
        if (!c.length) return
        renaming = c[0]
    }

    function commitRename(path, text) {
        if (root.renaming === "") return
        root.renaming = ""
        var name = String(text || "").trim()
        if (!name || name === files.baseName(path)) { refresh(); forceActiveFocus(); return }
        if (name.indexOf("/") !== -1) { toast("Names cannot be empty or contain “/”."); refresh(); forceActiveFocus(); return }
        var res = files.renamePath(path, name)
        if (res.ok) {
            setSelection([res.path])
            cursor = res.path
            anchor = res.path
        }
        refresh()
        forceActiveFocus()
    }

    function cancelRename() {
        if (root.renaming === "") return
        root.renaming = ""
        refresh()
        forceActiveFocus()
    }

    function newFolder() {
        if (inTrash) return
        query = ""
        searchInput.text = ""
        var p = files.mkdir(curPath, "New folder")
        if (!p) return
        refresh()
        setSelection([p])
        cursor = p
        renaming = p
    }

    function newFile() {
        if (inTrash) return
        query = ""
        searchInput.text = ""
        var p = files.newFile(curPath, "Untitled.txt")
        if (!p) return
        refresh()
        setSelection([p])
        cursor = p
        renaming = p
    }

    function trashSelected() {
        var c = movable()
        if (!c.length) return
        if (inTrash) {
            pendingDelete = c
            dialogMode = "confirmDelete"
            dialogTitle = "Delete permanently?"
            dialogBody = (c.length === 1 ? "“" + files.baseName(c[0]) + "”" : c.length + " items") + " cannot be recovered."
            return
        }
        var res = files.trashPaths(c)
        var n = res.count || 0
        if (n) toast(n === 1 ? "Moved to Trash" : n + " items moved to Trash")
        refresh()
    }

    function restoreSelected() {
        var c = chosen()
        if (!c.length) return
        var res = files.restorePaths(c)
        var n = res.count || 0
        toast(n === 1 ? "Item restored" : n + " items restored")
        refresh()
    }

    function askEmptyTrash() {
        var n = files.trashCount(0)
        if (!n) return
        dialogMode = "confirmEmpty"
        dialogTitle = "Empty Trash?"
        dialogBody = n + (n === 1 ? " item" : " items") + " will be deleted permanently."
    }

    function showInfo(p) {
        var res = desktop.info(p)
        if (!res.ok) { toast(res.error || "That item no longer exists."); return }
        infoPath = p
        dialogMode = "info"
        dialogTitle = res.title
        dialogRows = res.rows || []
        dialogZip = !!res.zip
        dialogContains = res.contains || ""
    }

    function closeDialog() {
        dialogMode = ""
        pendingDelete = []
        forceActiveFocus()
    }

    function toggleView() {
        view = view === "list" ? "grid" : "list"
        refresh()
    }

    function sortBy(k) {
        if (sortKey === k) sortDir = -sortDir
        else { sortKey = k; sortDir = 1 }
        refresh()
    }

    // ------------------------------------------------------------------
    // context menus (action strings are routed back through ui.menuAction)
    // ------------------------------------------------------------------
    function openItemMenu(sx, sy) {
        var c = chosen(), one = c.length === 1
        var isDir = false
        if (one) for (var i = 0; i < shown.length; i++) if (shown[i].path === c[0]) isDir = shown[i].isDir
        var items = []
        if (inTrash) {
            items.push({ label: "Restore", icon: "restart", action: "file:restore" })
            items.push({ label: "Get info", icon: "info", disabled: !one, action: "file:info" })
            items.push("-")
            items.push({ label: "Delete permanently", icon: "trash", key: "Del", action: "file:trash" })
        } else {
            items.push({ label: "Open", icon: one ? shownIcon(c[0]) : "file", key: "Enter", action: "file:open" })
            if (isDir) items.push({ label: "Open in new window", action: "file:opennew" })
            if (isDir) items.push({ label: "Open in Terminal", icon: "terminal", action: "file:terminal", arg: c[0] })
            items.push("-")
            items.push({ label: "Cut", key: "Ctrl+X", action: "file:cut" })
            items.push({ label: "Copy", key: "Ctrl+C", action: "file:copy" })
            if (isDir) items.push({ label: "Paste into folder", disabled: !(files.clipFiles && files.clipFiles.length), action: "file:paste", arg: c[0] })
            items.push({ label: "Duplicate", key: "Ctrl+D", action: "file:duplicate" })
            items.push({ label: "Rename", key: "F2", disabled: !one, action: "file:rename" })
            if (one) {
                var de = desktop.desktopMenuEntry(c[0])
                if (de && de.label) items.push({ label: de.label, disabled: !!de.disabled, action: "desktop:toggle", arg: c[0] })
            }
            items.push("-")
            items.push({ label: "Get info", icon: "info", key: "Alt+I", disabled: !one, action: "file:info" })
            items.push({ label: "Move to Trash", icon: "trash", key: "Del", action: "file:trash" })
        }
        ui.openMenu(sx, sy, items)
    }

    function shownIcon(p) {
        for (var i = 0; i < shown.length; i++) if (shown[i].path === p) return shown[i].icon
        return "file"
    }

    function openBlankMenu(sx, sy) {
        var items = []
        var hasClip = !!(files.clipFiles && files.clipFiles.length)
        if (!inTrash) {
            items.push({ label: "New folder", icon: "newfolder", key: "Alt+N", action: "file:newfolder" })
            items.push({ label: "New text file", icon: "text", action: "file:newfile" })
            items.push({ label: "Paste", key: "Ctrl+V", disabled: !hasClip, action: "file:paste" })
        } else {
            items.push({ label: "Empty Trash", icon: "trash", disabled: shown.length === 0, action: "file:emptytrash" })
        }
        items.push({ label: "Select all", key: "Ctrl+A", disabled: shown.length === 0, action: "file:selectall" })
        items.push("-")
        items.push({ label: "Sort by name", checked: sortKey === "name", action: "file:sort", arg: "name" })
        items.push({ label: "Sort by date", checked: sortKey === "date", action: "file:sort", arg: "date" })
        items.push({ label: "Sort by type", checked: sortKey === "type", action: "file:sort", arg: "type" })
        items.push({ label: "Sort by size", checked: sortKey === "size", action: "file:sort", arg: "size" })
        items.push("-")
        items.push({ label: view === "list" ? "Show as icons" : "Show as list", action: "file:view" })
        items.push({ label: "Open in Terminal", icon: "terminal", action: "file:terminal", arg: curPath })
        items.push({ label: "Get info", icon: "info", action: "file:info", arg: curPath })
        ui.openMenu(sx, sy, items)
    }

    function openPlaceMenu(p, sx, sy) {
        var items = [
            { label: "Open", action: "file:go", arg: p },
            { label: "Open in new window", action: "file:opennew", arg: p },
            { label: "Open in Terminal", icon: "terminal", action: "file:terminal", arg: p }
        ]
        if (p === trashPath) {
            items.push("-")
            items.push({ label: "Empty Trash", icon: "trash", disabled: files.trashCount(0) === 0, action: "file:emptytrash" })
        }
        ui.openMenu(sx, sy, items)
    }

    function handleAction(action, arg) {
        if (action === "file:open") openSelected()
        else if (action === "file:opennew") {
            var list = arg ? [arg] : chosen()
            for (var i = 0; i < list.length; i++) {
                if (files.listDir(list[i]).ok) wm.open("files", { path: list[i] })
            }
        }
        else if (action === "file:terminal") {
            var c = arg || curPath
            wm.open("terminal", { cwd: c })
        }
        else if (action === "file:cut") clip(true)
        else if (action === "file:copy") clip(false)
        else if (action === "file:paste") pasteTo(arg || curPath)
        else if (action === "file:duplicate") duplicateSelected()
        else if (action === "file:rename") startRename()
        else if (action === "file:newfolder") newFolder()
        else if (action === "file:newfile") newFile()
        else if (action === "file:trash") trashSelected()
        else if (action === "file:restore") restoreSelected()
        else if (action === "file:emptytrash") askEmptyTrash()
        else if (action === "file:info") showInfo(arg || chosen()[0] || curPath)
        else if (action === "file:selectall") selectAll()
        else if (action === "file:view") toggleView()
        else if (action === "file:sort") sortBy(arg)
        else if (action === "file:go") go(arg, true)
    }

    // ------------------------------------------------------------------
    // keyboard
    // ------------------------------------------------------------------
    function handleKey(event) {
        if (root.renaming !== "") return
        if (searchInput.activeFocus) return
        var mod = event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)
        var alt = event.modifiers & Qt.AltModifier
        var shift = event.modifiers & Qt.ShiftModifier
        var k = String(event.key).toLowerCase()
        if (alt) {
            if (event.key === Qt.Key_N) newFolder()
            else if (event.key === Qt.Key_I) showInfo(chosen()[0] || curPath)
            else return
            event.accepted = true
            return
        }
        if (mod) {
            if (event.key === Qt.Key_C) clip(false)
            else if (event.key === Qt.Key_X) clip(true)
            else if (event.key === Qt.Key_V) pasteTo(curPath)
            else if (event.key === Qt.Key_A) selectAll()
            else if (event.key === Qt.Key_D) duplicateSelected()
            else if (event.key === Qt.Key_F) { searchInput.forceActiveFocus(); searchInput.selectAll() }
            else if (event.key === Qt.Key_Backspace) trashSelected()
            else return
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            event.accepted = true
            if (!shown.length) return
            var cols = view === "grid" ? root.gridCols : 1
            var step = 0
            if (event.key === Qt.Key_Up) step = -cols
            else if (event.key === Qt.Key_Down) step = cols
            else if (event.key === Qt.Key_Left) step = (view === "grid") ? -1 : 0
            else if (event.key === Qt.Key_Right) step = (view === "grid") ? 1 : 0
            var i = -1
            for (var j = 0; j < shown.length; j++) if (shown[j].path === cursor) { i = j; break }
            if (i < 0 || chosen().length === 0) i = 0
            else i = Math.max(0, Math.min(shown.length - 1, i + step))
            selectIndex(i, shift, false)
            scrollToIndex(i)
            return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { event.accepted = true; openSelected(); return }
        if (event.key === Qt.Key_F2) { event.accepted = true; startRename(); return }
        if (event.key === Qt.Key_Delete) { event.accepted = true; trashSelected(); return }
        if (event.key === Qt.Key_Backspace) { event.accepted = true; goUp(); return }
        if (event.key === Qt.Key_Escape) { event.accepted = true; clearSelection(); return }
        if (event.text && event.text.length === 1 && event.text !== " " && event.key !== Qt.Key_Space) {
            var now = Date.now()
            typedBuf = (now - typedAt > 700) ? k : typedBuf + k
            typedAt = now
            for (var n = 0; n < shown.length; n++) {
                if (shown[n].name.toLowerCase().indexOf(typedBuf) === 0) {
                    selectIndex(n, false, false)
                    scrollToIndex(n)
                    break
                }
            }
            event.accepted = true
        }
    }

    Keys.onPressed: function(event) {
        root.handleKey(event)
    }

    // ------------------------------------------------------------------
    // lifecycle
    // ------------------------------------------------------------------
    Connections {
        target: root.win
        function onReceived(args) {
            if (!args) return
            if (args.path) root.go(String(args.path), true)
            if (args.info) root.showInfo(String(args.info))
            if (args.confirmEmpty) root.askEmptyTrash()
        }
        function onFocusedChanged() {
            if (root.win && root.win.focused && root.renaming === "") root.forceActiveFocus()
        }
        function onShortcut(action) {
            if (action === "new") root.newFolder()
        }
    }

    Connections {
        target: files
        function onFilesChanged() {
            if (root.renaming === "") root.refresh()
        }
        function onClipChanged() {
            root.selRev++
        }
    }

    Connections {
        target: ui
        function onMenuAction(action, arg) {
            if (!root.win || !root.win.focused) return
            if (String(action).indexOf("file:") === 0) root.handleAction(String(action), String(arg || ""))
            else if (action === "desktop:toggle") root.refresh()
        }
    }

    Component.onCompleted: {
        var start = root.win && root.win.args && root.win.args.path ? String(root.win.args.path) : homePath
        curPath = start
        hist = [start]
        hi = 0
        refresh()
        var a = root.win ? root.win.args : null
        if (a && a.info) Qt.callLater(function() { root.showInfo(String(a.info)) })
        if (a && a.confirmEmpty) Qt.callLater(function() { root.askEmptyTrash() })
        if (root.win && root.win.focused) forceActiveFocus()
        ui.showToast("FM " + width + "x" + height + " n" + shown.length + " " + curPath + " vis" + visible + " par" + (parent ? parent.width : -1))
    }

    // ==================================================================
    // UI
    // ==================================================================
    Rectangle {
        anchors.fill: parent
        color: theme.bg
    }

    // ---- toolbar ----
    Rectangle {
        id: toolbar
        x: 0; y: 0
        width: parent.width
        height: 40
        color: theme.bg
        z: 3

        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.line }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 4

            Ib { iconName: "back"; enabled: root.hi > 0; onClicked: root.back() }
            Ib { iconName: "fwd"; enabled: root.hi < root.hist.length - 1; onClicked: root.fwd() }
            Ib { iconName: "up"; enabled: root.curPath !== "/"; onClicked: root.goUp() }

            // breadcrumbs
            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 40
                Layout.preferredHeight: 24
                clip: true

                Flickable {
                    id: crumbFlick
                    anchors.fill: parent
                    contentWidth: crumbRow.width
                    contentHeight: height
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    Row {
                        id: crumbRow
                        height: parent.height
                        spacing: 0

                        Repeater {
                            model: root.crumbsList
                            delegate: Row {
                                required property var modelData
                                required property int index
                                height: 24
                                spacing: 0

                                Rectangle {
                                    height: 24
                                    width: crumbText.implicitWidth + 8
                                    radius: 4
                                    color: crumbMa.containsMouse ? theme.hover : "transparent"
                                    Text {
                                        id: crumbText
                                        anchors.centerIn: parent
                                        text: modelData.name
                                        color: index === root.crumbsList.length - 1 ? theme.text : theme.muted
                                        font.pixelSize: 13
                                        font.weight: index === root.crumbsList.length - 1 ? Font.DemiBold : Font.Normal
                                    }
                                    MouseArea {
                                        id: crumbMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: root.go(modelData.path, true)
                                    }
                                }
                                Icon {
                                    visible: index < root.crumbsList.length - 1
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "fwd"
                                    size: 12
                                    color: theme.mutedHex
                                }
                            }
                        }
                    }
                }
                onWidthChanged: crumbFlick.contentX = Math.max(0, crumbFlick.contentWidth - crumbFlick.width)
                Connections {
                    target: root
                    function onCrumbsListChanged() {
                        Qt.callLater(function() { crumbFlick.contentX = Math.max(0, crumbFlick.contentWidth - crumbFlick.width) })
                    }
                }
            }

            Btn {
                visible: root.inTrash
                text: "Empty Trash"
                enabled: root.trashCount > 0
                onClicked: root.askEmptyTrash()
            }
            Ib { iconName: "newfolder"; enabled: !root.inTrash; onClicked: root.newFolder() }
            Ib { iconName: root.view === "list" ? "gridv" : "list"; onClicked: root.toggleView() }

            // search box
            Rectangle {
                Layout.preferredWidth: 176
                Layout.minimumWidth: 80
                Layout.preferredHeight: 28
                radius: 4
                color: theme.bg
                border.width: 1
                border.color: searchInput.activeFocus ? theme.accent : theme.lineStrong

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 4

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "search"
                        size: 16
                        color: theme.mutedHex
                    }
                    Item {
                        width: parent.width - 36
                        height: parent.height
                        TextInput {
                            id: searchInput
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: theme.text
                            selectionColor: theme.sel
                            selectedTextColor: theme.text
                            font.pixelSize: 13
                            clip: true
                            selectByMouse: true
                            onTextEdited: {
                                root.query = text.trim().toLowerCase()
                                root.clearSelection()
                                root.refresh()
                            }
                            Keys.onEscapePressed: function(event) {
                                event.accepted = true
                                searchInput.text = ""
                                root.query = ""
                                root.refresh()
                                root.forceActiveFocus()
                            }
                            Keys.onDownPressed: function(event) {
                                event.accepted = true
                                root.forceActiveFocus()
                                if (root.shown.length) root.selectIndex(0, false, false)
                            }
                            Keys.onReturnPressed: function(event) {
                                event.accepted = true
                                root.forceActiveFocus()
                                if (root.shown.length) { root.selectIndex(0, false, false); root.openSelected() }
                            }
                        }
                        Text {
                            visible: searchInput.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Search"
                            color: theme.muted
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }

    // ---- split: sidebar + listing ----
    Item {
        id: split
        anchors.top: toolbar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: statusbar.top

        // sidebar
        Rectangle {
            id: side
            x: 0; y: 0
            width: 176
            height: parent.height
            color: theme.surface
            border.width: 0

            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: theme.line }

            Column {
                x: 8; y: 8
                width: parent.width - 16
                spacing: 0

                Repeater {
                    model: [
                        { id: "home", name: "Home", path: root.homePath, icon: "home" },
                        { id: "doc", name: "Documents", path: root.homePath + "/Documents", icon: "doc" },
                        { id: "download", name: "Downloads", path: root.homePath + "/Downloads", icon: "download" },
                        { id: "image", name: "Pictures", path: root.homePath + "/Pictures", icon: "image" },
                        { id: "projects", name: "Projects", path: root.homePath + "/Projects", icon: "projects" },
                        { id: "trash", name: "Trash", path: root.trashPath, icon: "trash" }
                    ]
                    delegate: Rectangle {
                        id: navItem
                        required property var modelData
                        readonly property bool on: root.curPath === modelData.path
                        width: parent.width
                        height: 28
                        radius: 4
                        color: navMa.containsMouse ? theme.hover : (on ? ((root.win && root.win.focused) ? theme.sel : theme.selOff) : "transparent")

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: modelData.icon
                                size: 16
                                style: "t"
                                color: root.tintHex(modelData.icon)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name
                                color: theme.text
                                font.pixelSize: 13
                            }
                        }
                        MouseArea {
                            id: navMa
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: function(mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    var p = navMa.mapToItem(null, mouse.x, mouse.y)
                                    root.openPlaceMenu(modelData.path, p.x, p.y)
                                } else {
                                    root.go(modelData.path, true)
                                }
                            }
                        }
                    }
                }
            }

            // disk meter at the bottom of the sidebar
            Rectangle {
                id: diskBtn
                x: 8
                width: parent.width - 16
                height: diskCol.implicitHeight + 16
                y: parent.height - height - 8
                radius: 4
                color: diskMa.containsMouse ? theme.hover : "transparent"

                Column {
                    id: diskCol
                    x: 8; y: 8
                    width: parent.width - 16
                    spacing: 4
                    Rectangle {
                        width: parent.width
                        height: 4
                        radius: 2
                        color: theme.line
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, root.diskPct))
                            height: 4
                            radius: 2
                            color: theme.muted
                            Behavior on width { enabled: theme.motion; NumberAnimation { duration: 300 } }
                        }
                    }
                    Text {
                        text: files.fmtSize(root.diskFree) + " free"
                        color: theme.muted
                        font.pixelSize: 13
                    }
                }
                MouseArea {
                    id: diskMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: wm.open("settings", { page: "storage" })
                }
            }
        }

        // listing
        Item {
            id: listing
            anchors.left: side.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            clip: true

            // column header (list view)
            Item {
                id: header
                visible: root.view === "list"
                x: 0; y: 0
                width: parent.width
                height: 28
                z: 2

                Rectangle { anchors.fill: parent; color: theme.bg }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.line }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Item {
                        width: parent.width - (root.compact ? 72 : 128 + 112 + 72) - 24
                        height: parent.height
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text { text: "Name"; color: theme.muted; font.pixelSize: 13 }
                            Icon {
                                visible: root.sortKey === "name"
                                anchors.verticalCenter: parent.verticalCenter
                                name: root.sortDir > 0 ? "down" : "up"
                                size: 12
                                color: theme.mutedHex
                            }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.sortBy("name") }
                    }
                    Item {
                        visible: !root.compact
                        width: 128; height: parent.height
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text { text: "Date modified"; color: theme.muted; font.pixelSize: 13 }
                            Icon { visible: root.sortKey === "date"; anchors.verticalCenter: parent.verticalCenter; name: root.sortDir > 0 ? "down" : "up"; size: 12; color: theme.mutedHex }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.sortBy("date") }
                    }
                    Item {
                        visible: !root.compact
                        width: 112; height: parent.height
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text { text: "Type"; color: theme.muted; font.pixelSize: 13 }
                            Icon { visible: root.sortKey === "type"; anchors.verticalCenter: parent.verticalCenter; name: root.sortDir > 0 ? "down" : "up"; size: 12; color: theme.mutedHex }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.sortBy("type") }
                    }
                    Item {
                        width: 72; height: parent.height
                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Icon { visible: root.sortKey === "size"; anchors.verticalCenter: parent.verticalCenter; name: root.sortDir > 0 ? "down" : "up"; size: 12; color: theme.mutedHex }
                            Text { text: "Size"; color: theme.muted; font.pixelSize: 13 }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.sortBy("size") }
                    }
                }
            }

            Flickable {
                id: flick
                anchors.top: header.visible ? header.bottom : listing.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                clip: true
                contentWidth: width
                contentHeight: root.view === "list" ? rowsCol.height + 8 : grid.height + 24
                boundsBehavior: Flickable.StopAtBounds

                // blank area: clears selection, opens blank context menu
                MouseArea {
                    x: 0; y: 0
                    width: flick.width
                    height: Math.max(flick.height, flick.contentHeight)
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: function(mouse) {
                        root.forceActiveFocus()
                        root.clearSelection()
                        if (mouse.button === Qt.RightButton) {
                            var p = mapToItem(null, mouse.x, mouse.y)
                            root.openBlankMenu(p.x, p.y)
                        }
                    }
                }

                // empty state
                Text {
                    visible: root.shown.length === 0
                    x: 24; y: 48
                    width: flick.width - 48
                    horizontalAlignment: Text.AlignHCenter
                    text: root.query !== "" ? "No items match “" + root.query + "”." : (root.inTrash ? "Trash is empty." : "This folder is empty.")
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                // ---------------- list view ----------------
                Column {
                    id: rowsCol
                    visible: root.view === "list"
                    y: 4
                    width: flick.width
                    spacing: 0

                    Repeater {
                        model: root.shown
                        delegate: Rectangle {
                            id: frow
                            required property var modelData
                            required property int index
                            readonly property bool editing: root.renaming === modelData.path && root.renaming !== ""
                            readonly property bool selected: root.isSel(modelData.path)
                            readonly property real nameWidth: frow.width - 16 - (root.compact ? 72 : 128 + 112 + 72) - 24
                            x: 4
                            width: flick.width - 8
                            height: 28
                            radius: 4
                            color: selected ? ((root.win && root.win.focused) ? theme.sel : theme.selOff) : (rowMa.containsMouse ? theme.hover : "transparent")
                            opacity: root.isCut(modelData.path) ? 0.45 : 1

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    root.forceActiveFocus()
                                    if (mouse.button === Qt.RightButton) {
                                        if (!root.isSel(modelData.path)) root.selectIndex(index, false, false)
                                        var p = rowMa.mapToItem(null, mouse.x, mouse.y)
                                        root.openItemMenu(p.x, p.y)
                                    } else {
                                        root.selectIndex(index, (mouse.modifiers & Qt.ShiftModifier) !== 0, (mouse.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) !== 0)
                                    }
                                }
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button !== Qt.LeftButton) return
                                    if (!root.isSel(modelData.path)) root.selectIndex(index, false, false)
                                    root.openSelected()
                                }
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 8

                                Item {
                                    width: frow.nameWidth
                                    height: parent.height
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width
                                        spacing: 8
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: modelData.icon
                                            size: 16
                                            style: "t"
                                            color: root.tintHex(modelData.icon)
                                        }
                                        Text {
                                            visible: !frow.editing
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 24
                                            text: modelData.name
                                            color: theme.text
                                            font.pixelSize: 13
                                            elide: Text.ElideRight
                                            wrapMode: Text.NoWrap
                                        }
                                        Rectangle {
                                            visible: frow.editing
                                            width: parent.width - 24
                                            height: 24
                                            color: theme.bg
                                            radius: 4
                                            border.width: 1
                                            border.color: theme.accent
                                            TextInput {
                                                id: nameInput
                                                objectName: "renameInput"
                                                anchors.fill: parent
                                                leftPadding: 4; rightPadding: 4
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: theme.text
                                                selectionColor: theme.sel
                                                selectedTextColor: theme.text
                                                font.pixelSize: 13
                                                clip: true
                                                selectByMouse: true
                                                onVisibleChanged: {
                                                    if (visible) {
                                                        text = modelData.name
                                                        forceActiveFocus()
                                                        var dot = text.lastIndexOf(".")
                                                        select(0, (!modelData.isDir && dot > 0) ? dot : text.length)
                                                    }
                                                }
                                                onActiveFocusChanged: {
                                                    if (!activeFocus && frow.editing) root.commitRename(modelData.path, text)
                                                }
                                                Keys.onEscapePressed: function(event) { event.accepted = true; root.cancelRename() }
                                                Keys.onReturnPressed: function(event) { event.accepted = true; root.commitRename(modelData.path, text) }
                                                Keys.onEnterPressed: function(event) { event.accepted = true; root.commitRename(modelData.path, text) }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    visible: !root.compact
                                    width: 128
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: files.fmtDate(modelData.mtime)
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                                Text {
                                    visible: !root.compact
                                    width: 112
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.kind
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                                Text {
                                    width: 72
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.isDir ? "—" : files.fmtSize(modelData.size)
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                            }
                        }
                    }
                }

                // ---------------- grid view ----------------
                Grid {
                    id: grid
                    visible: root.view === "grid"
                    x: 12; y: 12
                    columns: root.gridCols
                    columnSpacing: 8
                    rowSpacing: 8

                    Repeater {
                        model: root.shown
                        delegate: Rectangle {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property bool editing: root.renaming === modelData.path && root.renaming !== ""
                            readonly property bool selected: root.isSel(modelData.path)
                            width: Math.floor((flick.width - 24 - (root.gridCols - 1) * 8) / root.gridCols)
                            height: 96
                            radius: 4
                            color: selected ? ((root.win && root.win.focused) ? theme.sel : theme.selOff) : (cellMa.containsMouse ? theme.hover : "transparent")
                            opacity: root.isCut(modelData.path) ? 0.45 : 1

                            MouseArea {
                                id: cellMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    root.forceActiveFocus()
                                    if (mouse.button === Qt.RightButton) {
                                        if (!root.isSel(modelData.path)) root.selectIndex(index, false, false)
                                        var p = cellMa.mapToItem(null, mouse.x, mouse.y)
                                        root.openItemMenu(p.x, p.y)
                                    } else {
                                        root.selectIndex(index, (mouse.modifiers & Qt.ShiftModifier) !== 0, (mouse.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) !== 0)
                                    }
                                }
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button !== Qt.LeftButton) return
                                    if (!root.isSel(modelData.path)) root.selectIndex(index, false, false)
                                    root.openSelected()
                                }
                            }

                            Column {
                                x: 4
                                y: 12
                                width: parent.width - 8
                                spacing: 8

                                Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: modelData.icon
                                    size: 32
                                    style: "g"
                                    color: root.tintHex(modelData.icon)
                                }
                                Text {
                                    visible: !cell.editing
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.name
                                    color: theme.text
                                    font.pixelSize: 13
                                    lineHeight: 16; lineHeightMode: Text.FixedHeight
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: cell.editing
                                    width: parent.width
                                    height: 24
                                    color: theme.bg
                                    radius: 4
                                    border.width: 1
                                    border.color: theme.accent
                                    TextInput {
                                        anchors.fill: parent
                                        leftPadding: 4; rightPadding: 4
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: theme.text
                                        selectionColor: theme.sel
                                        selectedTextColor: theme.text
                                        font.pixelSize: 13
                                        clip: true
                                        selectByMouse: true
                                        onVisibleChanged: {
                                            if (visible) {
                                                text = modelData.name
                                                forceActiveFocus()
                                                var dot = text.lastIndexOf(".")
                                                select(0, (!modelData.isDir && dot > 0) ? dot : text.length)
                                            }
                                        }
                                        onActiveFocusChanged: {
                                            if (!activeFocus && cell.editing) root.commitRename(modelData.path, text)
                                        }
                                        Keys.onEscapePressed: function(event) { event.accepted = true; root.cancelRename() }
                                        Keys.onReturnPressed: function(event) { event.accepted = true; root.commitRename(modelData.path, text) }
                                        Keys.onEnterPressed: function(event) { event.accepted = true; root.commitRename(modelData.path, text) }
                                    }
                                }
                            }
                        }
                    }
                }

                // subtle content fade when navigating
                Item {
                    id: pageContent
                    visible: false
                }
                NumberAnimation {
                    id: pageInAnim
                    target: flick
                    property: "opacity"
                    from: 0.0
                    to: 1.0
                    duration: 180
                    easing.type: Easing.Bezier
                    easing.bezierCurve: [0.2, 0.8, 0.2, 1]
                }
            }
        }
    }

    // ---- status bar ----
    Rectangle {
        id: statusbar
        anchors.bottom: parent.bottom
        x: 0
        width: parent.width
        height: 24
        color: theme.bg
        z: 3

        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: theme.line }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: 12
            width: parent.width - 24
            text: root.statusText()
            color: theme.muted
            font.pixelSize: 13
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
    }

    // ---- in-window dialogs ----
    Dialog {
        id: fileDialog
        visible: root.dialogOpen
        title: root.dialogTitle
        body: root.dialogBody
        cancelLabel: root.dialogMode === "info" ? "" : "Cancel"
        primaryLabel: root.dialogMode === "info" ? "Done" : (root.dialogMode === "confirmEmpty" ? "Empty Trash" : "Delete")
        moreActions: root.dialogMode === "info" ? root.infoMoreActions() : []

        function infoMoreActions() {
            var out = []
            if (root.dialogZip && !root.infoPath.startsWith(root.trashPath + "/")) out.push({ label: "Extract here", name: "extract" })
            if (!root.infoPath.startsWith(root.trashPath + "/")) out.push({ label: "Copy path", name: "copy" })
            return out
        }

        onPrimary: {
            if (root.dialogMode === "confirmEmpty") {
                files.emptyTrash()
                quick.playBeep()
            } else if (root.dialogMode === "confirmDelete") {
                files.deletePaths(root.pendingDelete)
            }
            root.closeDialog()
            root.refresh()
        }
        onCancel: root.closeDialog()
        onMoreAction: function(name) {
            if (name === "copy") {
                system.copyText(root.infoPath)
                root.toast("Path copied")
            } else if (name === "extract") {
                var out = files.extractZip(root.infoPath)
                if (out) root.toast("Extracted to " + files.baseName(out))
                root.closeDialog()
                root.refresh()
            }
        }

        Column {
            visible: root.dialogMode === "info"
            width: parent.width
            spacing: 8

            Repeater {
                model: root.dialogRows
                delegate: Row {
                    required property var modelData
                    width: parent.width
                    spacing: 12
                    Text {
                        width: 80
                        text: modelData.k || ""
                        color: theme.muted
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                    Text {
                        width: parent.width - 92
                        text: modelData.v || ""
                        color: theme.text
                        font.pixelSize: 13
                        lineHeight: 20; lineHeightMode: Text.FixedHeight
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                    }
                }
            }
            Row {
                visible: root.dialogZip && root.dialogContains !== ""
                width: parent.width
                spacing: 12
                Text {
                    width: 80
                    text: "Contains"
                    color: theme.muted
                    font.pixelSize: 13
                }
                Text {
                    width: parent.width - 92
                    text: root.dialogContains
                    color: theme.text
                    font.pixelSize: 13
                    lineHeight: 20; lineHeightMode: Text.FixedHeight
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
