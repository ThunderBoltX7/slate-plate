"""Reactive Slate design tokens.  Values are lifted from slate.html."""
from __future__ import annotations

from PySide6.QtCore import Property, QObject, QSettings, Signal
from PySide6.QtGui import QColor

LIGHT = {
    "desk": "#c9c9c6", "bg": "#ffffff", "surface": "#f5f5f4", "surface2": "#ececea",
    "bar": "#efefed", "line": "#dcdcd9", "lineStrong": "#c6c6c2", "text": "#1d1d1c",
    "muted": "#6c6c69", "faint": "#96968f", "selOff": "#e6e6e3",
}
DARK = {
    "desk": "#2a2a29", "bg": "#1d1d1c", "surface": "#242423", "surface2": "#2e2e2d",
    "bar": "#202020", "line": "#373735", "lineStrong": "#4a4a47", "text": "#e8e8e5",
    "muted": "#a2a29d", "faint": "#7a7a75", "selOff": "#333331",
}
ACCENTS = {
    "blue": {"light": "#2f72d6", "dark": "#6ea6f2", "selLight": (47, 114, 214, .18), "selDark": (110, 166, 242, .26)},
    "teal": {"light": "#178a80", "dark": "#4fbfb2", "selLight": (23, 138, 128, .18), "selDark": (79, 191, 178, .24)},
    "clay": {"light": "#d0603f", "dark": "#f0896a", "selLight": (208, 96, 63, .18), "selDark": (240, 137, 106, .24)},
    "olive": {"light": "#4d8a37", "dark": "#8cc672", "selLight": (77, 138, 55, .20), "selDark": (140, 198, 114, .24)},
}
PAGE_ICONS = {
    "appearance": "appearance", "desktop": "desktop", "network": "wifi", "sound": "vol",
    "power": "power", "storage": "disk", "keyboard": "keyboard", "about": "info",
}
PAGE_COLORS = {
    "appearance": "#d35c86", "desktop": "#2f86d8", "sound": "#d9534f", "power": "#3f9e55",
    "storage": "#8a6d4f", "about": "#737a84", "network": "#2f86d8", "keyboard": "#34383d",
}


class Theme(QObject):
    changed = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._theme = "light"
        self._accent = "blue"
        self._motion = True
        self._prefers_reduced = False
        self._read_reduced_motion()

    def _read_reduced_motion(self) -> None:
        import os
        val = os.environ.get("SLATE_REDUCE_MOTION", "").lower()
        self._prefers_reduced = val in ("1", "true", "yes", "on")

    def set(self, name: str, accent: str, motion: bool) -> None:
        if (name, accent, motion) == (self._theme, self._accent, self._motion):
            return
        self._theme, self._accent, self._motion = name, accent, motion
        self.changed.emit()

    @property
    def dark(self) -> bool:
        return self._theme == "dark"

    def _c(self, key: str) -> str:
        return (DARK if self.dark else LIGHT)[key]

    desk = Property(QColor, lambda self: QColor(self._c("desk")), notify=changed)
    bg = Property(QColor, lambda self: QColor(self._c("bg")), notify=changed)
    surface = Property(QColor, lambda self: QColor(self._c("surface")), notify=changed)
    surface2 = Property(QColor, lambda self: QColor(self._c("surface2")), notify=changed)
    bar = Property(QColor, lambda self: QColor(self._c("bar")), notify=changed)
    line = Property(QColor, lambda self: QColor(self._c("line")), notify=changed)
    lineStrong = Property(QColor, lambda self: QColor(self._c("lineStrong")), notify=changed)
    text = Property(QColor, lambda self: QColor(self._c("text")), notify=changed)
    muted = Property(QColor, lambda self: QColor(self._c("muted")), notify=changed)
    faint = Property(QColor, lambda self: QColor(self._c("faint")), notify=changed)
    selOff = Property(QColor, lambda self: QColor(self._c("selOff")), notify=changed)

    @Property(str, notify=changed)
    def themeName(self) -> str:
        return self._theme

    @Property(str, notify=changed)
    def accentName(self) -> str:
        return self._accent

    @Property(bool, notify=changed)
    def isDark(self) -> bool:
        return self.dark

    @Property(str, notify=changed)
    def accent(self) -> str:
        return ACCENTS[self._accent]["dark" if self.dark else "light"]

    @Property(str, notify=changed)
    def accentHex(self) -> str:
        return self.accent.lstrip("#")

    @Property(str, notify=changed)
    def textHex(self) -> str:
        return self.text.name().lstrip("#")

    @Property(str, notify=changed)
    def bgHex(self) -> str:
        return self.bg.name().lstrip("#")

    @Property(str, notify=changed)
    def surfaceHex(self) -> str:
        return self.surface.name().lstrip("#")

    @Property(str, notify=changed)
    def lineHex(self) -> str:
        return self.line.name().lstrip("#")

    @Property(str, notify=changed)
    def barHex(self) -> str:
        return self.bar.name().lstrip("#")

    @Property(str, notify=changed)
    def mutedHex(self) -> str:
        return self.muted.name().lstrip("#")

    @Property(str, notify=changed)
    def faintHex(self) -> str:
        return self.faint.name().lstrip("#")

    @Property(str, notify=changed)
    def lineStrongHex(self) -> str:
        return self.lineStrong.name().lstrip("#")

    @Property(QColor, notify=changed)
    def sel(self) -> QColor:
        r, g, b, a = ACCENTS[self._accent]["selDark" if self.dark else "selLight"]
        return QColor(r, g, b, round(a * 255))

    @Property(QColor, notify=changed)
    def hover(self) -> QColor:
        return QColor(255, 255, 255, 15) if self.dark else QColor(0, 0, 0, 13)

    @Property(bool, notify=changed)
    def motion(self) -> bool:
        return self._motion

    @Property(int, constant=True)
    def closeHover(self) -> int:
        return 0xB5473F

    def set_motion(self, enabled: bool) -> None:
        enabled = enabled and not self._prefers_reduced
        if enabled != self._motion:
            self._motion = enabled
            self.changed.emit()

    @staticmethod
    def plain_color(wall: str, dark: bool) -> str:
        if wall == "stone":
            return "#2a2a29" if dark else "#c9c9c6"
        if wall == "graphite":
            return "#161616" if dark else "#5a5b5a"
        return "#2a2a29" if dark else "#c9c9c6"
