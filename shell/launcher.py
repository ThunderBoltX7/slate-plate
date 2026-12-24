"""Launcher search over registered apps and real files."""
from __future__ import annotations

import os

from PySide6.QtCore import QObject, Slot

try:
    from .apps import AppRegistry
    from .files import FileBackend
except ImportError:
    from apps import AppRegistry  # type: ignore
    from files import FileBackend  # type: ignore


class LauncherController(QObject):
    def __init__(self, apps: AppRegistry, files: FileBackend, parent=None):
        super().__init__(parent)
        self.apps = apps
        self.files = files

    def _short(self, path: str) -> str:
        if path == self.files.home:
            return "~"
        if path.startswith(self.files.home + "/"):
            return "~" + path[len(self.files.home):]
        return path

    @Slot(str, result="QVariantList")
    def search(self, query: str) -> list:
        q = (query or "").strip().lower()
        out = []
        for a in self.apps.builtin + self.apps.external:
            if q in a["name"].lower():
                out.append({"section": "Apps", "label": a["name"], "sub": "", "kind": "app",
                            "appId": a["id"], "icon": a.get("icon", "file"), "tile": a.get("tile", "slate"),
                            "builtin": self.apps.is_builtin(a["id"]), "path": ""})
        if q:
            found = self.files.searchFiles(self.files.home, q, 8)
        else:
            found = self.files.recentFiles(4)
        for e in found:
            out.append({"section": "Files" if q else "Recent", "label": e["name"],
                        "sub": self._short(os.path.dirname(e["path"])), "kind": "file",
                        "appId": "", "icon": e["icon"], "tile": "", "builtin": True, "path": e["path"],
                        "isDir": e["isDir"]})
        return out

    @Slot(str, result=str)
    def appIconForPath(self, path: str) -> str:  # noqa: N802
        return self.files._icon_for(path, os.path.isdir(path))
