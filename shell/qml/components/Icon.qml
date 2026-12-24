import QtQuick

Item {
    id: root
    property string name: "file"
    property int size: 16
    property string color: theme.textHex
    property string style: "s"   // s = plain, t = tinted, d = desktop, g = grid cell, w = white
    width: size
    height: size
    implicitWidth: size
    implicitHeight: size

    Image {
        anchors.fill: parent
        source: "image://slate/icons/" + root.name + "/" + root.size + "/" + root.color + "/" + root.style
        sourceSize: Qt.size(root.size, root.size)
        smooth: true
        cache: true
        fillMode: Image.Stretch
    }
}
