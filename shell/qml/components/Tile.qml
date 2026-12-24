import QtQuick

Rectangle {
    id: root
    property int size: 32
    property string tile: "slate"
    property string icon: "files"
    width: size
    height: size
    radius: Math.round(size * 0.22)
    color: {
        switch (tile) {
        case "files": case "blue": case "p-files": case "p-network": case "p-desktop": return "#2f86d8"
        case "notes": case "amber": return "#e59a12"
        case "terminal": case "dark": case "p-keyboard": return "#34383d"
        case "settings": case "slate": case "p-about": return "#737a84"
        case "p-appearance": return "#d35c86"
        case "p-sound": return "#d9534f"
        case "p-power": return "#3f9e55"
        case "p-storage": return "#8a6d4f"
        default: return "#737a84"
        }
    }

    Icon {
        anchors.centerIn: parent
        name: root.icon
        size: Math.round(root.size * 0.66)
        color: "ffffff"
        style: "w"
    }
}
