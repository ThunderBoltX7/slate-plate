import QtQuick
import "components"

// Slate Terminal — real bash commands through terminal.py.
// Line oriented by design: interactive full-screen programs are not supported.
FocusScope {
    id: root
    property var win: null
    focus: true

    property string cwd: files.homePath
    property var lines: []
    property var history: []
    property int hi: 0
    property string draft: ""
    property string inputText: ""

    function shortPath(p) {
        if (p === files.homePath) return "~"
        if (p.indexOf(files.homePath + "/") === 0) return "~" + p.slice(files.homePath.length)
        return p
    }

    function setPrompt() {
        var sp = shortPath(cwd)
        if (root.win) root.win.setTitle("Terminal — " + sp)
    }

    function scrollBottom() {
        Qt.callLater(function() {
            termFlick.contentY = Math.max(0, termFlick.contentHeight - termFlick.height)
        })
    }

    function pushLocal(text, cls) {
        var arr = lines.slice()
        arr.push({ text: text, cls: cls || "" })
        lines = arr
    }

    function runLine(line) {
        var cmd = String(line || "")
        var sp = shortPath(cwd)
        pushLocal(sp + " $ " + cmd, "cmd")
        var res = terminal.run(root.win ? root.win.winId : 0, cwd, cmd)
        if (res.clear) lines = []
        var arr = lines.slice()
        var out = res.lines || []
        for (var i = 0; i < out.length; i++) arr.push(out[i])
        lines = arr
        if (res.cwd && res.cwd !== cwd) cwd = String(res.cwd)
        setPrompt()
        history = terminal.history()
        hi = history.length
        draft = ""
        inputText = ""
        scrollBottom()
        if (res.exit) {
            wm.close(root.win.winId)
            return
        }
        input.forceActiveFocus()
    }

    function submit() {
        var line = inputText
        inputText = ""
        runLine(line)
    }

    function historyUp() {
        if (!history.length) return
        if (hi === history.length) draft = inputText
        if (hi > 0) hi -= 1
        inputText = history[hi] || ""
        input.cursorPosition = inputText.length
    }

    function historyDown() {
        if (!history.length) return
        if (hi < history.length - 1) {
            hi += 1
            inputText = history[hi] || ""
        } else {
            hi = history.length
            inputText = draft
        }
        input.cursorPosition = inputText.length
    }

    function focusInput() {
        input.forceActiveFocus()
    }

    Connections {
        target: root.win
        function onFocusedChanged() {
            if (root.win && root.win.focused) input.forceActiveFocus()
        }
        function onShortcut(action) {
            if (action === "new") input.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        var a = root.win ? root.win.args : null
        var start = a && a.cwd ? String(a.cwd) : files.homePath
        if (files.statPath(start).ok) cwd = start
        history = terminal.history()
        hi = history.length
        setPrompt()
        input.forceActiveFocus()
    }

    Rectangle { anchors.fill: parent; color: theme.bg }

    Flickable {
        id: termFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: termCol.height + 16
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: function(mouse) {
                root.forceActiveFocus()
                root.focusInput()
                mouse.accepted = false
            }
        }

        Column {
            id: termCol
            x: 12; y: 8
            width: termFlick.width - 24
            spacing: 0

            Repeater {
                model: root.lines
                delegate: Text {
                    id: ln
                    required property var modelData
                    width: termCol.width
                    text: modelData.text || ""
                    textFormat: Text.PlainText
                    color: modelData.cls === "err" ? (theme.isDark ? "#f0896a" : "#c0392b")
                         : modelData.cls === "muted" ? theme.muted
                         : modelData.cls === "cmd" ? theme.text
                         : theme.text
                    font.pixelSize: 13
                    font.weight: modelData.cls === "cmd" ? Font.DemiBold : Font.Normal
                    lineHeight: 20; lineHeightMode: Text.FixedHeight
                    wrapMode: Text.WrapAnywhere
                }
            }

            // prompt + input
            Item {
                width: termCol.width
                height: Math.max(20, promptRow.implicitHeight)

                Row {
                    id: promptRow
                    width: parent.width
                    spacing: 8

                    Text {
                        id: promptText
                        text: root.shortPath(root.cwd) + " $"
                        color: theme.accent
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        lineHeight: 20; lineHeightMode: Text.FixedHeight
                    }

                    Item {
                        width: Math.max(40, parent.width - promptText.implicitWidth - 8)
                        height: 20

                        TextInput {
                            id: input
                            anchors.fill: parent
                            color: theme.text
                            selectionColor: theme.sel
                            selectedTextColor: theme.text
                            font.pixelSize: 13
                            selectByMouse: true
                            clip: true
                            verticalAlignment: TextInput.AlignVCenter
                            autoScroll: true
                            text: root.inputText
                            onTextEdited: { root.inputText = text }
                            onAccepted: root.submit()
                            Keys.onUpPressed: function(event) { event.accepted = true; root.historyUp() }
                            Keys.onDownPressed: function(event) { event.accepted = true; root.historyDown() }
                            Keys.onPressed: function(event) {
                                if ((event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) && event.key === Qt.Key_L) {
                                    event.accepted = true
                                    root.lines = []
                                } else if ((event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) && event.key === Qt.Key_C && input.selectedText === "") {
                                    event.accepted = true
                                    root.pushLocal(root.shortPath(root.cwd) + " $ " + root.inputText + "^C", "cmd")
                                    root.inputText = ""
                                    root.scrollBottom()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Keys.onPressed: function(event) {
        // Any typing that reaches the scope is forwarded to the prompt.
        if (!input.activeFocus) {
            input.forceActiveFocus()
            if (event.text && event.text.length > 0) {
                root.inputText += event.text
                event.accepted = true
            } else if (event.key === Qt.Key_Backspace) {
                root.inputText = root.inputText.slice(0, -1)
                event.accepted = true
            }
        }
    }
}
