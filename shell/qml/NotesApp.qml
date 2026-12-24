import QtQuick
import QtQuick.Layouts
import "components"

// Slate Notes — real Markdown / plain-text files in ~/Documents/Notes.
FocusScope {
    id: root
    property var win: null
    focus: true

    property string path: ""
    property string editorText: ""
    property bool preview: false
    property string query: ""
    property var noteList: []
    property bool renaming: false
    property bool loading: false
    property int words: 0
    property var blocks: []
    property string savedPath: ""

    readonly property bool hasNote: path !== ""

    function toast(msg) { ui.showToast(msg) }

    function countWords(t) {
        var m
        try { m = t.match(/[\p{L}\p{N}’']+/gu) } catch (e) { m = t.match(/[A-Za-z0-9_’']+/g) }
        return m ? m.length : 0
    }

    function reloadList() {
        noteList = notes.listNotes(query)
    }

    function showNote(p) {
        path = p || ""
        preview = false
        loadDoc()
        if (root.win && root.win.focused) focusDefault()
    }

    function loadDoc() {
        loading = true
        if (path === "" || !files.statPath(path).ok) {
            savedPath = ""
            editorText = ""
            loading = false
            updateMeta()
            return
        }
        var res = notes.readNote(path)
        savedPath = path
        editorText = res.ok ? String(res.text || "") : ""
        loading = false
        if (editor && editor.text !== editorText) editor.text = editorText
        updateMeta()
    }

    function updateMeta() {
        words = countWords(editorText)
        if (root.win) root.win.setTitle(path ? files.baseName(path) : "Notes")
        // Parsing depends on the theme so code spans pick the right background.
        blocks = parseMarkdown(editorText, theme.isDark)
    }

    function focusDefault() {
        if (path === "") return
        if (preview) root.forceActiveFocus()
        else editor.forceActiveFocus()
    }

    function selectByIndex(idx) {
        if (noteList.length === 0) { showNote(""); return }
        idx = Math.max(0, Math.min(noteList.length - 1, idx))
        showNote(noteList[idx].path)
    }

    function nextAfter(p) {
        if (noteList.length === 0) return ""
        var i = -1
        for (var j = 0; j < noteList.length; j++) if (noteList[j].path === p) { i = j; break }
        var rest = []
        for (var k = 0; k < noteList.length; k++) if (noteList[k].path !== p) rest.push(noteList[k])
        if (!rest.length) return ""
        return rest[Math.min(Math.max(i, 0), rest.length - 1)].path
    }

    function createNote() {
        query = ""
        searchInput.text = ""
        preview = false
        reloadList()
        var p = notes.createNote()
        if (!p) return
        reloadList()
        showNote(p)
        if (editor) editor.forceActiveFocus()
    }

    function saveText(text) {
        if (path === "" || loading) return
        notes.writeNote(path, text)
    }

    function togglePreview() {
        if (path === "") return
        preview = !preview
        updateMeta()
        if (!preview) Qt.callLater(function() { editor.forceActiveFocus() })
    }

    function trashCurrent() {
        if (path === "") return
        var old = path
        var next = nextAfter(old)
        notes.trashNote(old)
        reloadList()
        if (next !== "" && files.statPath(next).ok) showNote(next)
        else showNote("")
        toast("Moved to Trash")
    }

    function startRename() {
        if (path === "") return
        renameDialog.visible = true
        Qt.callLater(function() {
            renameInput.text = files.baseName(path)
            renameInput.forceActiveFocus()
            var dot = renameInput.text.lastIndexOf(".")
            renameInput.select(0, dot > 0 ? dot : renameInput.text.length)
        })
    }

    function applyRename() {
        if (path === "") { renameDialog.visible = false; return }
        var name = renameInput.text.trim()
        if (!name || name === files.baseName(path)) { renameDialog.visible = false; focusDefault(); return }
        if (name.indexOf("/") !== -1 || name === "." || name === "..") {
            toast("Names cannot be empty or contain “/”.")
            renameInput.forceActiveFocus()
            return
        }
        if (name.lastIndexOf(".") <= 0) name += ".md"
        var res = notes.renameNote(path, name)
        renameDialog.visible = false
        if (res.ok) {
            path = res.path
            savedPath = res.path
            reloadList()
            if (root.win) root.win.setTitle(files.baseName(path))
        }
        focusDefault()
    }

    function duplicateCurrent() {
        if (path === "") return
        var res = notes.duplicateNote(path)
        reloadList()
        if (res.ok && res.path) showNote(res.path)
    }

    function reveal() {
        if (path === "") return
        wm.open("files", { path: notes.notes_dir, info: path })
    }

    // ---- markdown -----------------------------------------------------
    function escHtml(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    function inlineHtml(s, dark) {
        var t = escHtml(s)
        var codeBg = dark ? "#2e2e2d" : "#ececea"
        t = t.replace(/`([^`]+)`/g, '<span style="background-color:' + codeBg + '; font-family:monospace;">&nbsp;$1&nbsp;</span>')
        t = t.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
        t = t.replace(/\*([^*]+)\*/g, "<i>$1</i>")
        return t
    }

    function parseMarkdown(src, dark) {
        var out = []
        var lines = String(src || "").split("\n")
        var taskRe = /^\s*[-*] \[([ xX])\] (.*)/
        var bulletRe = /^\s*[-*] (.*)/
        var headRe = /^(#{1,3}) (.*)/
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i]
            var m
            var task = taskRe.exec(line)
            if (task) {
                out.push({ kind: "task", line: i, checked: task[1] !== " ", html: inlineHtml(task[2], dark) })
                continue
            }
            var bullet = bulletRe.exec(line)
            if (bullet) {
                out.push({ kind: "bullet", line: i, html: inlineHtml(bullet[1], dark) })
                continue
            }
            m = headRe.exec(line)
            if (m) {
                out.push({ kind: "h" + m[1].length, level: m[1].length, line: i, html: inlineHtml(m[2], dark) })
                continue
            }
            if (line.trim() !== "") {
                out.push({ kind: "p", line: i, html: inlineHtml(line, dark) })
            }
        }
        return out
    }

    function toggleTask(lineIdx) {
        if (path === "") return
        var lines = editorText.split("\n")
        if (lineIdx < 0 || lineIdx >= lines.length) return
        var m = /^\s*[-*] \[([ xX])\] (.*)/.exec(lines[lineIdx])
        if (!m) return
        lines[lineIdx] = lines[lineIdx].replace(/\[[ xX]\]/, m[1] === " " ? "[x]" : "[ ]")
        var next = lines.join("\n")
        editorText = next
        saveText(next)
        updateMeta()
    }

    // ---- lifecycle ----------------------------------------------------
    Connections {
        target: root.win
        function onReceived(args) {
            if (!args) return
            if (args.fresh) root.createNote()
            else if (args.path) { root.reloadList(); root.showNote(String(args.path)) }
        }
        function onFocusedChanged() {
            if (root.win && root.win.focused && !root.renaming) root.focusDefault()
        }
        function onShortcut(action) {
            if (action === "new") root.createNote()
        }
    }

    Connections {
        target: notes
        function onNotesChanged() {
            var had = root.path
            root.reloadList()
            if (had !== "" && !files.statPath(had).ok) {
                root.showNote("")
                root.toast("That note moved or was deleted.")
            }
        }
    }

    Connections {
        target: files
        function onFilesChanged() {
            if (root.renaming) return
            root.reloadList()
        }
    }

    Connections {
        target: theme
        function onChanged() { root.updateMeta() }
    }

    Connections {
        target: ui
        function onMenuAction(action, arg) {
            if (!root.win || !root.win.focused) return
            if (action === "note:rename") root.startRename()
            else if (action === "note:duplicate") root.duplicateCurrent()
            else if (action === "note:reveal") root.reveal()
            else if (action === "note:trash") root.trashCurrent()
            else if (action === "note:new") root.createNote()
        }
    }

    Keys.onPressed: function(event) {
        var mod = event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)
        if (mod && event.key === Qt.Key_E) { event.accepted = true; root.togglePreview() }
        else if (mod && event.key === Qt.Key_F) { event.accepted = true; searchInput.forceActiveFocus(); searchInput.selectAll() }
        else if (mod && event.key === Qt.Key_S) { event.accepted = true }
        else if (event.key === Qt.Key_F2) { event.accepted = true; root.startRename() }
    }

    Component.onCompleted: {
        reloadList()
        var a = root.win ? root.win.args : null
        if (a && a.fresh) createNote()
        else if (a && a.path) showNote(String(a.path))
        else showNote(noteList.length ? noteList[0].path : "")
        if (root.win && root.win.focused) focusDefault()
    }

    Rectangle { anchors.fill: parent; color: theme.bg }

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

            Btn {
                text: "New note"
                iconName: "plus"
                onClicked: root.createNote()
            }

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
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 16; color: theme.mutedHex }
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
                                root.reloadList()
                            }
                            Keys.onEscapePressed: function(event) {
                                event.accepted = true
                                text = ""
                                root.query = ""
                                root.reloadList()
                                root.focusDefault()
                            }
                            Keys.onReturnPressed: function(event) {
                                event.accepted = true
                                if (root.noteList.length) {
                                    root.showNote(root.noteList[0].path)
                                    if (!root.preview) editor.forceActiveFocus()
                                    else root.forceActiveFocus()
                                }
                            }
                        }
                        Text {
                            visible: searchInput.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Search notes"
                            color: theme.muted
                            font.pixelSize: 13
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true; Layout.minimumWidth: 4 }

            Ib { iconName: "eye"; on: root.preview; enabled: root.hasNote; onClicked: root.togglePreview() }
            Ib { iconName: "files"; enabled: root.hasNote; onClicked: root.reveal() }
            Ib { iconName: "trash"; enabled: root.hasNote; onClicked: root.trashCurrent() }
        }
    }

    // ---- split ----
    Item {
        id: split
        anchors.top: toolbar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: statusbar.top

        // notes list
        Rectangle {
            id: side
            x: 0; y: 0
            width: 216
            height: parent.height
            color: theme.surface
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: theme.line }

            Flickable {
                id: listFlick
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                contentWidth: width
                contentHeight: listCol.height
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: listCol
                    width: listFlick.width
                    spacing: 0

                    Repeater {
                        model: root.noteList
                        delegate: Rectangle {
                            id: noteRow
                            required property var modelData
                            required property int index
                            readonly property bool on: root.path === modelData.path
                            width: parent.width
                            height: noteCol.implicitHeight + 16
                            radius: 4
                            color: (root.win && root.win.focused && on) ? theme.sel
                                   : (noteMa.containsMouse ? theme.hover : (on ? theme.selOff : "transparent"))

                            Column {
                                id: noteCol
                                x: 8; y: 8
                                width: parent.width - 16
                                spacing: 0
                                Text {
                                    width: parent.width
                                    text: modelData.title
                                    color: theme.text
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                                Text {
                                    width: parent.width
                                    text: files.fmtDate(modelData.mtime)
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.snippet || "Empty note"
                                    color: theme.muted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                            }

                            MouseArea {
                                id: noteMa
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    if (mouse.button === Qt.RightButton) {
                                        root.showNote(modelData.path)
                                        var p = noteMa.mapToItem(null, mouse.x, mouse.y)
                                        ui.openMenu(p.x, p.y, [
                                            { label: "Rename", key: "F2", action: "note:rename" },
                                            { label: "Duplicate", action: "note:duplicate" },
                                            { label: "Show in Files", icon: "files", action: "note:reveal" },
                                            "-",
                                            { label: "Move to Trash", icon: "trash", action: "note:trash" }
                                        ])
                                    } else {
                                        root.showNote(modelData.path)
                                    }
                                }
                                onDoubleClicked: function(mouse) {
                                    if (mouse.button === Qt.LeftButton) root.startRename()
                                }
                            }
                        }
                    }
                }
            }

            // right-click on empty list area
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                z: -1
                onClicked: function(mouse) {
                    var p = mapToItem(null, mouse.x, mouse.y)
                    ui.openMenu(p.x, p.y, [{ label: "New note", icon: "plus", key: "Alt+N", action: "note:new" }])
                }
            }

            Rectangle {
                visible: root.noteList.length === 0
                anchors.fill: parent
                color: "transparent"
                Text {
                    x: 8; y: 8
                    width: parent.width - 16
                    text: root.query !== "" ? "No matching notes." : "No notes yet."
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: function(mouse) {
                        var p = mapToItem(null, mouse.x, mouse.y)
                        ui.openMenu(p.x, p.y, [{ label: "New note", icon: "plus", key: "Alt+N", action: "note:new" }])
                    }
                }
            }
        }

        // editor / preview
        Item {
            id: editorArea
            anchors.left: side.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            clip: true

            TextEdit {
                id: editor
                visible: !root.preview
                anchors.fill: parent
                enabled: root.hasNote
                readOnly: !root.hasNote
                text: root.editorText
                color: theme.text
                selectionColor: theme.sel
                selectedTextColor: theme.text
                font.pixelSize: 13
                selectByMouse: true
                persistentSelection: true
                wrapMode: TextEdit.Wrap
                leftPadding: 24
                rightPadding: 24
                topPadding: 16
                bottomPadding: 16
                // TextEdit uses 20px line height for 13px text by default.
                cursorVisible: activeFocus
                onTextChanged: {
                    if (root.loading) return
                    if (text !== root.editorText) {
                        root.editorText = text
                        root.updateMeta()
                        root.saveText(text)
                    }
                }
            }

            // placeholder
            Text {
                visible: !root.preview && root.editorText === ""
                x: 24; y: 16
                text: root.hasNote ? "Start writing" : ""
                color: theme.faint
                font.pixelSize: 13
            }

            Flickable {
                id: previewFlick
                visible: root.preview
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: previewCol.height + 32
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: previewCol
                    x: 24; y: 16
                    width: Math.min(560, previewFlick.width - 48)
                    spacing: 8

                    Text {
                        visible: root.blocks.length === 0
                        text: "Nothing to preview."
                        color: theme.muted
                        font.pixelSize: 13
                    }

                    Repeater {
                        model: root.blocks
                        delegate: Item {
                            id: blk
                            required property var modelData
                            required property int index
                            width: previewCol.width - 12
                            height: bcol.implicitHeight + (modelData.kind === "h1" ? 9 : 0)

                            Column {
                                id: bcol
                                width: parent.width
                                spacing: 0

                                // heading 1
                                Text {
                                    visible: blk.modelData.kind === "h1"
                                    width: parent.width
                                    text: blk.modelData.html || ""
                                    textFormat: Text.RichText
                                    color: theme.text
                                    font.pixelSize: 26
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                                Rectangle {
                                    visible: blk.modelData.kind === "h1"
                                    width: parent.width
                                    height: 1
                                    color: theme.line
                                }
                                // heading 2
                                Text {
                                    visible: blk.modelData.kind === "h2"
                                    width: parent.width
                                    text: blk.modelData.html || ""
                                    textFormat: Text.RichText
                                    color: theme.text
                                    font.pixelSize: 20
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                                // heading 3
                                Text {
                                    visible: blk.modelData.kind === "h3"
                                    width: parent.width
                                    text: blk.modelData.html || ""
                                    textFormat: Text.RichText
                                    color: theme.text
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                                // paragraph
                                Text {
                                    visible: blk.modelData.kind === "p"
                                    width: parent.width
                                    text: blk.modelData.html || ""
                                    textFormat: Text.RichText
                                    color: theme.text
                                    font.pixelSize: 13
                                    lineHeight: 20; lineHeightMode: Text.FixedHeight
                                    wrapMode: Text.Wrap
                                }
                                // bullet
                                Row {
                                    visible: blk.modelData.kind === "bullet"
                                    x: 20
                                    width: parent.width - 20
                                    spacing: 6
                                    Text { text: "•"; color: theme.text; font.pixelSize: 13; lineHeight: 20; lineHeightMode: Text.FixedHeight }
                                    Text {
                                        width: parent.width - 16
                                        text: blk.modelData.html || ""
                                        textFormat: Text.RichText
                                        color: theme.text
                                        font.pixelSize: 13
                                        lineHeight: 20; lineHeightMode: Text.FixedHeight
                                        wrapMode: Text.Wrap
                                    }
                                }
                                // task checkbox
                                Item {
                                    visible: blk.modelData.kind === "task"
                                    width: parent.width
                                    height: taskRow.implicitHeight
                                    Row {
                                        id: taskRow
                                        width: parent.width
                                        spacing: 8
                                        Rectangle {
                                            width: 14; height: 14
                                            anchors.verticalCenter: parent.verticalCenter
                                            radius: 3
                                            color: blk.modelData.checked ? theme.accent : "transparent"
                                            border.width: 1
                                            border.color: blk.modelData.checked ? theme.accent : theme.lineStrong
                                            Icon {
                                                visible: blk.modelData.checked
                                                anchors.centerIn: parent
                                                name: "check"
                                                size: 11
                                                color: theme.bgHex
                                            }
                                        }
                                        Text {
                                            width: parent.width - 22
                                            text: blk.modelData.html || ""
                                            textFormat: Text.RichText
                                            color: theme.text
                                            font.pixelSize: 13
                                            lineHeight: 20; lineHeightMode: Text.FixedHeight
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleTask(blk.modelData.line)
                                    }
                                }
                            }
                        }
                    }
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
            text: root.path !== "" ? files.shortPath(root.path) : ""
            color: theme.muted
            font.pixelSize: 13
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 12
            text: root.path !== "" ? root.words + (root.words === 1 ? " word · Saved" : " words · Saved") : ""
            color: theme.muted
            font.pixelSize: 13
        }
    }

    // ---- rename dialog ----
    Dialog {
        id: renameDialog
        visible: false
        title: "Rename note"
        primaryLabel: "Rename"
        cancelLabel: "Cancel"
        onPrimary: root.applyRename()
        onCancel: { renameDialog.visible = false; root.focusDefault() }

        Rectangle {
            width: parent.width
            height: 28
            radius: 4
            color: theme.bg
            border.width: 1
            border.color: renameInput.activeFocus ? theme.accent : theme.lineStrong
            TextInput {
                id: renameInput
                anchors.fill: parent
                leftPadding: 8; rightPadding: 8
                verticalAlignment: TextInput.AlignVCenter
                color: theme.text
                selectionColor: theme.sel
                selectedTextColor: theme.text
                font.pixelSize: 13
                clip: true
                selectByMouse: true
                onAccepted: root.applyRename()
                Keys.onEscapePressed: function(event) { event.accepted = true; renameDialog.visible = false; root.focusDefault() }
            }
        }
    }
}
