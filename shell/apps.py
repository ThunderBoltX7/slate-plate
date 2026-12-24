"""Application registry and external app launching."""
from __future__ import annotations

import os
import shutil

from PySide6.QtCore import QObject, QProcess, QUrl, Signal, Slot

try:
    from .files import ext_of
    from .system import load_config
except ImportError:
    from files import ext_of  # type: ignore
    from system import load_config  # type: ignore

TEXT_OPEN = {"md", "txt", "csv", "html", "htm", "css", "rs", "toml", "js", "json", "svg", "py", "sh",
             "xml", "yml", "yaml", "ini", "conf", "log", "qml", "c", "h", "cpp", "ts", "tsx", "jsx", "desktop", ""}
IMAGE_OPEN = {"png", "jpg", "jpeg", "gif", "webp", "bmp"}


class AppRegistry(QObject):
    launchFailed = Signal(str)

    def __init__(self, parent=None):
        super().__init__(parent)
        self.config = load_config()
        self.builtin = [dict(a) for a in self.config.get("builtinApps", [])]
        self.external = [dict(a) for a in self.config.get("externalApps", [])]
        self.assoc = dict(self.config.get("fileAssociations", {}))
        self._by_id = {a["id"]: a for a in self.builtin + self.external}

    def app(self, app_id: str) -> dict | None:
        return self._by_id.get(app_id)

    def is_builtin(self, app_id: str) -> bool:
        return any(a["id"] == app_id for a in self.builtin)

    @Slot(result="QVariantList")
    def allApps(self) -> list:  # noqa: N802
        out = []
        for a in self.builtin + self.external:
            out.append({"id": a["id"], "name": a["name"], "icon": a.get("icon", "file"),
                        "tile": a.get("tile", "slate"), "builtin": a["id"] in [b["id"] for b in self.builtin],
                        "category": a.get("category", "Desktop")})
        return out

    @Slot(str, result="QVariantMap")
    def appInfo(self, app_id: str) -> dict:
        a = self._by_id.get(app_id, {})
        return dict(a)

    @Slot(str, result=bool)
    def available(self, app_id: str) -> bool:
        a = self._by_id.get(app_id)
        if not a:
            return False
        if self.is_builtin(app_id):
            return True
        return shutil.which(a.get("command", "")) is not None

    @Slot(str, result=bool)
    def launchExternal(self, app_id: str, extra: str = "") -> bool:  # noqa: N802
        a = self._by_id.get(app_id)
        if not a or self.is_builtin(app_id):
            return False
        cmd = a.get("command", "")
        args = [str(x) for x in a.get("args", [])]
        if extra:
            args.append(extra)
        if not cmd or shutil.which(cmd) is None:
            self.launchFailed.emit(f"{a.get('name', cmd)} is not installed.")
            return False
        if a.get("id") in ("chatgpt", "claude"):
            # Give the Chromium web app its own WM_CLASS and isolated app window.
            args.insert(0, f"--class={a.get('class', 'SlateWebApp')}")
        try:
            ok, _pid = QProcess.startDetached(cmd, args)
            if not ok:
                self.launchFailed.emit(f"Could not launch {a.get('name', cmd)}.")
            return bool(ok)
        except Exception as exc:
            self.launchFailed.emit(f"Could not launch {a.get('name', cmd)}: {exc}")
            return False

    def resolveOpener(self, path: str, in_trash: bool = False) -> tuple[str, str]:  # noqa: N802
        if not os.path.exists(path):
            return ("error", "That item no longer exists.")
        if os.path.isdir(path):
            return ("builtin", "files")
        if in_trash:
            return ("info", "")
        e = ext_of(os.path.basename(path))
        if e in IMAGE_OPEN:
            return ("builtin", "photos")
        if e == "pdf":
            return ("builtin", "pdf")
        if e in self.assoc and e not in TEXT_OPEN:
            return ("external", self.assoc[e])
        if e in self.assoc and e in ("doc", "docx", "odt", "rtf", "xls", "xlsx", "ods"):
            return ("external", self.assoc[e])
        if e in TEXT_OPEN:
            return ("builtin", "notes")
        return ("info", "")
