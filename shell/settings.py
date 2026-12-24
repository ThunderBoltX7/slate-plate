"""Settings window helpers, shared action routing and reset."""
from __future__ import annotations

import os

from PySide6.QtCore import QObject, Property, Signal, Slot, QTimer

try:
    from .desktop import DesktopBridge
    from .files import FileBackend
    from .system import ShellSettings, SystemBridge
except ImportError:
    from desktop import DesktopBridge  # type: ignore
    from files import FileBackend  # type: ignore
    from system import ShellSettings, SystemBridge  # type: ignore

PAGES = [
    {"id": "appearance", "name": "Appearance", "icon": "appearance", "tile": "appearance"},
    {"id": "desktop", "name": "Desktop & taskbar", "icon": "desktop", "tile": "desktop"},
    {"id": "network", "name": "Network", "icon": "wifi", "tile": "network"},
    {"id": "sound", "name": "Sound", "icon": "vol", "tile": "sound"},
    {"id": "power", "name": "Power", "icon": "power", "tile": "power"},
    {"id": "storage", "name": "Storage", "icon": "disk", "tile": "storage"},
    {"id": "keyboard", "name": "Keyboard", "icon": "keyboard", "tile": "keyboard"},
    {"id": "about", "name": "About", "icon": "info", "tile": "about"},
]

# Label, key — identical to KEYS in slate.html.
SHORTCUTS = [
    ["Open launcher", "Alt+Space"], ["Open pinned app", "Alt+1 … 4"], ["Next window", "Alt+`"],
    ["Close window", "Alt+W"], ["Minimize", "Alt+M"], ["Maximize", "Alt+↑"],
    ["Restore or minimize", "Alt+↓"], ["Snap left or right", "Alt+← →"], ["Show desktop", "Alt+D"],
    ["New folder or note", "Alt+N"], ["Rename", "F2"], ["Move to Trash", "Del"],
    ["Cut, copy, paste", "Ctrl X C V"], ["Search in window", "Ctrl F"], ["This list", "Alt+/"],
]


class SettingsBridge(QObject):
    resetDone = Signal()

    def __init__(self, settings: ShellSettings, system: SystemBridge, files: FileBackend,
                 desktop: DesktopBridge, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.system = system
        self.files = files
        self.desktop = desktop
        self.wm = None

    def attach_wm(self, wm) -> None:
        self.wm = wm

    @Property("QVariantList", constant=True)
    def pages(self) -> list:
        return [dict(p) for p in PAGES]

    @Property("QVariantList", constant=True)
    def shortcuts(self) -> list:
        return [{"a": a, "k": k} for a, k in SHORTCUTS]

    @Slot(str, result=str)
    def pageName(self, page: str) -> str:
        for p in PAGES:
            if p["id"] == page:
                return p["name"]
        return "Appearance"

    @Slot(result="QVariantMap")
    def about(self) -> dict:
        return self.system.info()

    @Slot()
    def checkUpdates(self) -> None:  # noqa: N802
        self.system.checkUpdates()

    @Slot()
    def resetAll(self) -> None:  # noqa: N802
        """Reset Slate's shell settings, shortcuts and window layout.

        Unlike the browser prototype this does NOT delete or rewrite any
        personal files; it only restores shell preferences and desktop pins.
        """
        if self.wm is not None:
            for w in list(self.wm.model.items):
                self.wm.close(w.winId)
            self.wm._seq = 0
        self.files.clearClip()
        self.settings.reset()
        self.desktop.resetPins()
        self.resetDone.emit()

    @Slot(result="QVariantMap")
    def storage(self) -> dict:
        return self.files.storageInfo()
