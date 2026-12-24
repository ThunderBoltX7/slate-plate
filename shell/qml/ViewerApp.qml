import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import "components"

// Slate Photos and PDF Viewer — real local images and real PDF pages
// rendered locally with Qt PDF (no network, no sample content).
FocusScope {
    id: root
    property var win: null
    property bool pdfMode: false
    focus: true

    property string path: ""
    property var fileList: []
    property real zoom: 1
    property int turn: 0
    property string infoText: ""
    property string imageSource: ""

    // PDF state
    property int page: 0
    property int pages: 0
    property string pdfUrl: ""
    property real pdfRenderW: 0
    property real pdfRenderH: 0
    property string pdfInfo: ""

    readonly property string modeName: pdfMode ? "PDF Viewer" : "Photos"

    function toast(msg) { ui.showToast(msg) }

    function rebuildList() {
        var l = viewers.listFiles(pdfMode ? "pdf" : "photos")
        if (path !== "" && l.indexOf(path) === -1) l = [path].concat(l)
        fileList = l
    }

    function show(p) {
        path = p || ""
        zoom = 1
        turn = 0
        page = 0
        pages = 0
        pdfUrl = ""
        pdfInfo = ""
        imageSource = ""
        infoText = ""
        if (path === "" || !files.statPath(path).ok) {
            path = ""
            rebuildList()
            updateTitle()
            return
        }
        rebuildList()
        updateTitle()
        if (pdfMode) {
            var inf = viewers.pdfInfo(path)
            if (!inf.ok) {
                pdfInfo = inf.error || "This PDF could not be opened."
            } else {
                pages = inf.pages || 0
                renderPdfPage(0)
            }
        } else {
            imageSource = files.fileUrl(path)
            updateInfo()
        }
    }

    function updateTitle() {
        if (root.win) root.win.setTitle(path !== "" ? files.baseName(path) : modeName)
    }

    function updateInfo() {
        if (pdfMode) {
            infoText = pages > 0 ? ("Page " + (page + 1) + " of " + pages) : ""
        } else {
            infoText = (zoom === 1 ? "Fit" : Math.round(zoom * 100) + "%") + (turn ? " · " + turn + "°" : "")
        }
    }

    function renderPdfPage(n) {
        if (path === "" || pages <= 0) return
        page = Math.max(0, Math.min(pages - 1, n))
        var w = Math.max(1000, Math.min(1800, Math.round(Math.max(320, stage.width) * 1.5)))
        var res = viewers.renderPdf(path, page, w)
        if (res.ok) {
            pdfUrl = String(res.url) + "?t=" + Date.now()
            pdfRenderW = res.width || w
            pdfRenderH = res.height || Math.round(w * 1.414)
            pdfInfo = ""
        } else {
            pdfUrl = ""
            pdfInfo = res.error || "This page could not be rendered."
        }
        updateInfo()
    }

    function step(d) {
        if (path === "") return
        if (pdfMode) {
            if (pages > 1) renderPdfPage((page + d + pages) % pages)
            return
        }
        rebuildList()
        if (!fileList.length) return
        var i = fileList.indexOf(path)
        show(fileList[(i + d + fileList.length) % fileList.length])
    }

    function setZoom(z) {
        if (pdfMode) return
        zoom = Math.max(0.25, Math.min(4, z))
        updateInfo()
    }

    function rotate() {
        if (pdfMode) return
        turn = (turn + 90) % 360
        updateInfo()
    }

    function imageNaturalW() {
        if (img.sourceSize.width > 0) return img.sourceSize.width
        if (img.implicitWidth > 0) return img.implicitWidth
        return 0
    }
    function imageNaturalH() {
        if (img.sourceSize.height > 0) return img.sourceSize.height
        if (img.implicitHeight > 0) return img.implicitHeight
        return 0
    }
    function imgW() {
        var nw = imageNaturalW(), nh = imageNaturalH()
        if (nw <= 0 || nh <= 0) return 0
        var wq
        if (zoom === 1) {
            var sc = Math.min(1, Math.max(40, stage.width) / nw, Math.max(40, stage.height) / nh)
            wq = nw * sc
        } else {
            wq = Math.max(40, stage.width) * zoom
        }
        return wq
    }
    function imgH() {
        var nw = imageNaturalW(), nh = imageNaturalH()
        if (nw <= 0 || nh <= 0) return 0
        return imgW() * nh / nw
    }
    readonly property real shownW: imgW()
    readonly property real shownH: imgH()
    readonly property real frameW: ((turn % 180) === 90) ? shownH : shownW
    readonly property real frameH: ((turn % 180) === 90) ? shownW : shownH
    readonly property real contentW: Math.max(stage.width, frameW + 32)
    readonly property real contentH: Math.max(stage.height, frameH + 32)
    function imgX() { return Math.max(16, Math.round((stage.width - shownW) / 2)) }
    function imgY() { return Math.max(16, Math.round((stage.height - shownH) / 2)) }
    function pdfDisplayW() { return Math.min(Math.max(120, stage.width - 32), pdfRenderW > 0 ? pdfRenderW : Math.max(120, stage.width - 32)) }
    function pdfDisplayH() {
        if (pdfRenderW <= 0) return 0
        return pdfDisplayW() * pdfRenderH / pdfRenderW
    }

    Connections {
        target: root.win
        function onReceived(args) {
            if (args && args.path) root.show(String(args.path))
        }
        function onFocusedChanged() {
            if (root.win && root.win.focused) root.forceActiveFocus()
        }
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Left) { event.accepted = true; root.step(-1) }
        else if (event.key === Qt.Key_Right) { event.accepted = true; root.step(1) }
        else if (!root.pdfMode && (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)) { event.accepted = true; root.setZoom(root.zoom + 0.25) }
        else if (!root.pdfMode && event.key === Qt.Key_Minus) { event.accepted = true; root.setZoom(root.zoom - 0.25) }
    }

    Component.onCompleted: {
        var a = root.win ? root.win.args : null
        show(a && a.path ? String(a.path) : "")
        if (root.win && root.win.focused) root.forceActiveFocus()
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
                text: "Open from computer"
                iconName: "plus"
                onClicked: openDialog.open()
            }

            Item { Layout.fillWidth: true; Layout.minimumWidth: 4 }

            Btn { text: "‹"; onClicked: root.step(-1) }
            Btn { text: "›"; onClicked: root.step(1) }

            Btn {
                visible: root.pdfMode
                text: "Open in tab"
                enabled: root.path !== ""
                onClicked: {
                    if (root.path !== "") wm.open("chromium", { path: files.fileUrl(root.path) })
                }
            }
            Btn { visible: !root.pdfMode; text: "−"; onClicked: root.setZoom(root.zoom - 0.25) }
            Btn { visible: !root.pdfMode; text: "Fit"; onClicked: root.setZoom(1) }
            Btn { visible: !root.pdfMode; text: "+"; onClicked: root.setZoom(root.zoom + 0.25) }
            Btn { visible: !root.pdfMode; text: "Rotate"; onClicked: root.rotate() }
        }
    }

    // ---- stage ----
    Rectangle {
        id: stage
        anchors.top: toolbar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: statusbar.top
        color: theme.hover
        clip: true

        onWidthChanged: {
            if (root.pdfMode && root.path !== "") pdfResizeTimer.restart()
        }
    }

    Timer {
        id: pdfResizeTimer
        interval: 220
        onTriggered: {
            if (root.pdfMode && root.path !== "" && root.pages > 0) root.renderPdfPage(root.page)
        }
    }

    // ---------------- photos ----------------
    Flickable {
        id: photoFlick
        visible: !root.pdfMode
        anchors.fill: parent
        clip: true
        interactive: root.contentW > width || root.contentH > height
        contentWidth: root.contentW
        contentHeight: root.contentH
        boundsBehavior: Flickable.StopAtBounds

        Image {
            id: img
            visible: root.path !== "" && status !== Image.Error
            x: root.imgX()
            y: root.imgY()
            width: root.shownW
            height: root.shownH
            source: root.imageSource
            sourceSize.width: 4096
            sourceSize.height: 4096
            fillMode: Image.Stretch
            asynchronous: true
            cache: false
            smooth: true
            transform: Rotation {
                origin.x: img.width / 2
                origin.y: img.height / 2
                angle: root.turn
            }
            onStatusChanged: {
                if (status === Image.Ready) root.updateInfo()
            }
        }

        Column {
            visible: root.path === "" || img.status === Image.Error
            anchors.centerIn: parent
            spacing: 8
            width: Math.min(parent.width - 48, 420)
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.path === "" ? "Nothing to show" : "This image could not be opened."
                color: theme.muted
                font.pixelSize: 13
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                width: parent.width
            }
            Text {
                visible: root.path === ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Use “Open from computer” to choose a picture."
                color: theme.faint
                font.pixelSize: 13
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                width: parent.width
            }
        }
    }

    // ---------------- PDF ----------------
    Flickable {
        id: pdfFlick
        visible: root.pdfMode
        anchors.fill: parent
        clip: true
        interactive: contentHeight > height
        contentWidth: width
        contentHeight: Math.max(height, root.pdfDisplayH() + 32)
        boundsBehavior: Flickable.StopAtBounds

        Item {
            visible: root.pdfUrl !== ""
            x: 16
            y: 16
            width: pdfFlick.width - 32
            height: root.pdfDisplayH()

            Rectangle {
                anchors.fill: pdfImage
                anchors.margins: -1
                color: "transparent"
                border.width: 1
                border.color: theme.isDark ? "#000000" : "#c6c6c2"
            }
            Rectangle {
                x: Math.round((pdfFlick.width - 32 - root.pdfDisplayW()) / 2) + 2
                y: 3
                width: root.pdfDisplayW()
                height: root.pdfDisplayH()
                color: "#000000"
                opacity: 0.18
            }
            Image {
                id: pdfImage
                x: Math.max(0, Math.round((pdfFlick.width - 32 - root.pdfDisplayW()) / 2))
                y: 0
                width: root.pdfDisplayW()
                height: root.pdfDisplayH()
                source: root.pdfUrl
                fillMode: Image.Stretch
                asynchronous: true
                cache: false
                smooth: true
            }
        }

        Column {
            visible: root.path === "" || root.pdfInfo !== ""
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 460)
            spacing: 8
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.path === "" ? "Nothing to show" : root.pdfInfo
                color: theme.muted
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }
            Text {
                visible: root.path === ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Use “Open from computer” to choose a PDF."
                color: theme.faint
                font.pixelSize: 13
                wrapMode: Text.Wrap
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

        Row {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 16

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - infoLabel.implicitWidth - 16
                text: root.path !== "" ? files.shortPath(root.path) : "Nothing to show"
                color: theme.muted
                font.pixelSize: 13
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            Text {
                id: infoLabel
                anchors.verticalCenter: parent.verticalCenter
                text: root.infoText
                color: theme.muted
                font.pixelSize: 13
            }
        }
    }

    FileDialog {
        id: openDialog
        title: root.pdfMode ? "Open PDF" : "Open image"
        nameFilters: root.pdfMode ? ["PDF documents (*.pdf)"]
                                  : ["Images (*.png *.jpg *.jpeg *.gif *.webp *.bmp)", "All files (*)"]
        fileMode: FileDialog.OpenFile
        onAccepted: {
            var p = files.localPath(String(selectedFile))
            if (p !== "") root.show(p)
        }
    }
}
