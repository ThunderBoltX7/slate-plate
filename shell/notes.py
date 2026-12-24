"""Notes backend. Notes are ordinary .md/.txt files in ~/Documents/Notes."""
from __future__ import annotations

import os
import re
import time
from pathlib import Path

from PySide6.QtCore import QObject, Signal, Slot

try:
    from .files import FileBackend, ext_of
except ImportError:
    from files import FileBackend, ext_of  # type: ignore

NOTE_EXT = {"md", "txt"}
STRIP = re.compile(r"^[#\-*\s]+(\[.\])?\s*")


class NotesBackend(QObject):
    notesChanged = Signal()
    error = Signal(str)

    def __init__(self, files: FileBackend, parent=None):
        super().__init__(parent)
        self.files = files
        self.notes_dir = os.path.join(files.home, "Documents", "Notes")
        os.makedirs(self.notes_dir, exist_ok=True)

    def _title(self, name: str) -> str:
        return re.sub(r"\.(md|txt)$", "", name, flags=re.I)

    @Slot(str, result="QVariantList")
    def listNotes(self, query: str = "") -> list:  # noqa: N802
        q = (query or "").strip().lower()
        out = []
        try:
            names = os.listdir(self.notes_dir)
        except OSError:
            return []
        for name in names:
            if name.startswith(".") or ext_of(name) not in NOTE_EXT:
                continue
            p = os.path.join(self.notes_dir, name)
            try:
                st = os.stat(p)
                text = Path(p).read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            title = self._title(name)
            if q and q not in (name + "\n" + text).lower():
                continue
            lines = [STRIP.sub("", l) for l in text.splitlines()]
            lines = [l for l in lines if l]
            snippet = next((l for l in lines if l != title), "Empty note")
            out.append({"path": p, "name": name, "title": title, "mtime": int(st.st_mtime * 1000),
                        "snippet": snippet[:200], "size": st.st_size})
        out.sort(key=lambda x: x["mtime"], reverse=True)
        return out

    @Slot(result=str)
    def createNote(self) -> str:  # noqa: N802
        try:
            os.makedirs(self.notes_dir, exist_ok=True)
            name = self.files._unique(self.notes_dir, "Untitled.md")
            p = os.path.join(self.notes_dir, name)
            Path(p).write_text("", encoding="utf-8")
        except Exception as exc:
            self.error.emit(f"Could not create note: {exc}")
            return ""
        self.notesChanged.emit()
        self.files.filesChanged.emit()
        return p

    @Slot(str, result="QVariantMap")
    def readNote(self, path: str) -> dict:  # noqa: N802
        return self.files.readText(path)

    @Slot(str, str, result=bool)
    def writeNote(self, path: str, text: str) -> bool:  # noqa: N802
        if not path:
            return False
        try:
            Path(path).write_text(str(text), encoding="utf-8")
        except Exception as exc:
            self.error.emit(f"Could not save note: {exc}")
            return False
        self.notesChanged.emit()
        return True

    @Slot(str, str, result="QVariantMap")
    def renameNote(self, path: str, new_name: str) -> dict:  # noqa: N802
        name = str(new_name or "").strip()
        if not ext_of(name):
            name += ".md"
        res = self.files.renamePath(path, name)
        self.notesChanged.emit()
        return res

    @Slot(str, result="QVariantMap")
    def duplicateNote(self, path: str) -> dict:  # noqa: N802
        res = self.files.duplicatePaths([path])
        made = res.get("made", [])
        self.notesChanged.emit()
        return {"ok": bool(made), "path": made[0] if made else path, "error": ""}

    @Slot(str, result="QVariantMap")
    def trashNote(self, path: str) -> dict:  # noqa: N802
        res = self.files.trashPaths([path])
        self.notesChanged.emit()
        return res
