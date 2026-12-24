"""Desktop icons and the shared 'Open with' router."""
from __future__ import annotations

import os

from PySide6.QtCore import Property, QObject, Signal, Slot

try:
    from .apps import AppRegistry
    from .files import FileBackend, ext_of, type_of
    from .system import ShellSettings
except ImportError:
    from apps import AppRegistry  # type: ignore
    from files import FileBackend, ext_of, type_of  # type: ignore
    from system import ShellSettings  # type: ignore

DESK_ICON = {"home": "home", "files": "files", "projects": "projects", "trash": "trash",
             "text": "text", "doc": "doc", "image": "image", "archive": "archive", "file": "file"}


class DesktopBridge(QObject):
    entriesChanged = Signal()
    toastRequested = Signal(str)

    def __init__(self, settings: ShellSettings, files: FileBackend, apps: AppRegistry, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.files = files
        self.apps = apps
        self.wm = None
        self.ui = None
        settings.deskPinsChanged.connect(self.entriesChanged)
        files.filesChanged.connect(self.entriesChanged)

    def attach(self, wm, ui) -> None:
        self.wm = wm
        self.ui = ui

    def _icon(self, path: str, is_dir: bool) -> str:
        if path == self.files.trashDir:
            return "trash"
        if path in self.files.protected and path not in (self.files.trashDir,):
            return "projects" if os.path.basename(path) == "Projects" else "files"
        e = ext_of(os.path.basename(path))
        if e in ("png", "jpg", "jpeg", "gif", "webp", "svg", "bmp"):
            return "image"
        if e in ("zip", "tar", "gz", "xz", "7z", "rar", "dmg"):
            return "archive"
        return "text" if self.files._is_text_name(os.path.basename(path)) else "file"

    @Property("QVariantList", notify=entriesChanged)
    def entries(self) -> list:
        out = []
        pins = [p for p in list(self.settings.deskPins) if os.path.exists(p) and p != self.files.trashDir][:2]
        for p in pins:
            is_dir = os.path.isdir(p)
            try:
                import time
                size = 0 if is_dir else os.path.getsize(p)
            except OSError:
                continue
            out.append({"path": p, "name": os.path.basename(p.rstrip("/")) or p, "icon": self._icon(p, is_dir),
                        "isTrash": False, "isDir": is_dir, "size": size, "kind": type_of(os.path.basename(p), is_dir)})
        out.append({"path": self.files.trashDir, "name": "Trash", "icon": "trash", "isTrash": True,
                    "isDir": True, "size": 0, "kind": "Folder"})
        return out

    @Slot(result=int)
    def pinnedCount(self) -> int:
        return len([p for p in list(self.settings.deskPins) if os.path.exists(p)]) + 1

    @Slot(str, result=bool)
    def isPinned(self, path: str) -> bool:  # noqa: N802
        return os.path.normpath(path) in [os.path.normpath(p) for p in list(self.settings.deskPins)]

    @Slot(str)
    def togglePinned(self, path: str) -> None:  # noqa: N802
        if not path or os.path.normpath(path) == os.path.normpath(self.files.trashDir):
            return
        path = os.path.normpath(path)
        pins = [os.path.normpath(p) for p in list(self.settings.deskPins) if os.path.exists(p)]
        if path in pins:
            pins.remove(path)
            self.settings.set("deskPins", pins)
            return
        if len(pins) >= 2:
            self.toastRequested.emit("Desktop is full (3 items)")
            return
        pins.append(path)
        self.settings.set("deskPins", pins)

    @Slot()
    def resetPins(self) -> None:  # noqa: N802
        defaults = self.settings.defaults()
        pins = [p.replace("{home}", self.files.home) for p in defaults.get("deskPins", [])]
        pins = [p for p in pins if os.path.exists(p) and p != self.files.trashDir][:2]
        self.settings.set("deskPins", pins)
        self.toastRequested.emit("Desktop shortcuts restored")

    @Slot(str, result="QVariantMap")
    def desktopMenuEntry(self, path: str) -> dict:
        """Context-menu entry for 'Add to desktop' / 'Remove from desktop'."""
        if os.path.normpath(path) == os.path.normpath(self.files.trashDir):
            return {}
        on = self.isPinned(path)
        full = self.pinnedCount() >= 3
        if on:
            return {"label": "Remove from desktop", "action": "desktop:toggle", "arg": path}
        return {"label": "Desktop is full (3 items)" if full else "Add to desktop",
                "disabled": full, "action": "desktop:toggle", "arg": path}

    @Slot(str)
    @Slot(str, int)
    def openPath(self, path: str, from_win: int = 0) -> None:  # noqa: N802
        if self.wm is None or not path:
            return
        if not os.path.exists(path):
            self.toastRequested.emit("That item no longer exists.")
            return
        if os.path.isdir(path):
            self.wm.open("files", {"path": path})
            return
        in_trash = path.startswith(self.files.trashDir + "/")
        kind, what = self.apps.resolveOpener(path, in_trash)
        if kind == "error":
            self.toastRequested.emit(what or "That item no longer exists.")
        elif kind == "builtin":
            self.wm.open(what, {"path": path})
        elif kind == "external":
            self.wm.open(what, {"path": path})
        else:
            parent = os.path.dirname(path) or self.files.home
            self.wm.open("files", {"path": parent, "info": path})

    @Slot(str, result="QVariantMap")
    def info(self, path: str) -> dict:  # noqa: N802
        st = self.files.statPath(path)
        if not st.get("ok"):
            return {"ok": False, "title": os.path.basename(path), "rows": [], "error": st.get("error", "Missing"),
                    "zip": False}
        rows = []
        unit = st.get("items", 0)
        size = self.files.fmtSize(st.get("size", 0)) + (f", {unit} {'item' if unit == 1 else 'items'}" if st["isDir"] else "")
        rows.append({"k": "Kind", "v": st.get("kind", "File")})
        rows.append({"k": "Size", "v": size})
        rows.append({"k": "Where", "v": self.files.shortPath(st.get("where", self.files.home))})
        rows.append({"k": "Modified", "v": self.files.fmtDate(st.get("mtime", 0))})
        z = bool(st.get("canExtract")) and bool(st.get("contains"))
        return {"ok": True, "title": st.get("name", ""), "rows": rows, "zip": z, "contains": st.get("contains", ""),
                "inTrash": bool(st.get("inTrash"))}
