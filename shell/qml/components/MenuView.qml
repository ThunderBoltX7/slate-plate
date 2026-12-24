import QtQuick

// Drop-down menu matching .menu in slate.html: min-width 200, padding 4,
// radius 8, drop animation 120ms, items 28px tall with 16px icon slot.
Rectangle {
    id: root
    property var items: []
    property int hoverIndex: -1
    property real measuredWidth: 200
    signal activated(int index)

    function measure() {
        var w = 0
        var list = items || []
        for (var i = 0; i < list.length; i++) {
            var it = list[i]
            if (!it || it.separator) continue
            var row = 4 + 4 + 8 + 16 + 8 + tm.advanceWidth + 8 + 16 + 8
            if (it.key) row += 24 + tm.advanceWidth
            if (row > w) w = row
        }
        measuredWidth = Math.max(200, Math.ceil(w) + 8)
    }
    onItemsChanged: measure()
    Component.onCompleted: measure()

    TextMetrics { id: tm; font.pixelSize: 13; font.weight: Font.Normal }
    width: measuredWidth
    height: col.implicitHeight + 8
    color: theme.bg
    radius: 8
    border.width: 1
    border.color: theme.lineStrong
    transformOrigin: Item.TopLeft

    Column {
        id: col
        x: 4
        y: 4
        spacing: 0

        Repeater {
            model: root.items
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: root.width - 8
                height: modelData && modelData.separator ? 9 : 28

                Rectangle {
                    visible: !!row.modelData && row.modelData.separator
                    anchors.verticalCenter: parent.verticalCenter
                    x: 0
                    width: parent.width
                    height: 1
                    color: theme.line
                }

                Rectangle {
                    visible: !!row.modelData && !row.modelData.separator
                    anchors.fill: parent
                    radius: 4
                    color: (root.hoverIndex === row.index && !row.modelData.disabled) ? theme.sel : "transparent"
                }

                Row {
                    visible: !!row.modelData && !row.modelData.separator
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8
                    opacity: row.modelData.disabled ? 0.35 : 1

                    Item {
                        width: 16
                        height: 16
                        anchors.verticalCenter: parent.verticalCenter
                        Icon {
                            visible: row.modelData.checked === true
                            anchors.centerIn: parent
                            name: "check"
                            size: 16
                            color: theme.textHex
                        }
                        Icon {
                            visible: !row.modelData.checked && (row.modelData.icon || "") !== ""
                            anchors.centerIn: parent
                            name: row.modelData.icon || "file"
                            size: 16
                            color: theme.textHex
                        }
                    }

                    Text {
                        id: labelText
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 16 - 8 - (keyText.visible ? keyText.implicitWidth + 24 : 0)
                        text: row.modelData.label || ""
                        color: theme.text
                        font.pixelSize: 13
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }

                    Text {
                        id: keyText
                        anchors.verticalCenter: parent.verticalCenter
                        visible: (row.modelData.key || "") !== ""
                        text: row.modelData.key || ""
                        color: theme.faint
                        font.pixelSize: 13
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !!row.modelData && !row.modelData.separator && !row.modelData.disabled
                    hoverEnabled: true
                    onEntered: root.hoverIndex = row.index
                    onClicked: root.activated(row.index)
                }
            }
        }
    }
}
