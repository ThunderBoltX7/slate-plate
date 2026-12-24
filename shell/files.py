"""Real file manager backend (local filesystem + FreeDesktop Trash)."""
from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import time
import urllib.parse
import zipfile
from datetime import datetime
from pathlib import Path

from PySide6.QtCore import Property, QObject, QUrl, Signal, Slot

try:
    from .system import ShellSettings, xdg_data_home
except ImportError:  # running as a plain script
    from system import ShellSettings, xdg_data_home  # type: ignore

TYPES = {
    "md": "Markdown", "txt": "Plain text", "pdf": "PDF document", "png": "PNG image",
    "jpg": "JPEG image", "jpeg": "JPEG image", "gif": "GIF image", "webp": "WEBP image",
    "svg": "SVG image", "zip": "ZIP archive", "xlsx": "Spreadsheet", "csv": "CSV table",
    "html": "HTML", "htm": "HTML", "css": "Stylesheet", "rs": "Rust source", "toml": "TOML",
    "dmg": "Disk image", "m4a": "Audio", "mp3": "Audio", "ogg": "Audio", "wav": "Audio",
    "mp4": "Video", "mkv": "Video", "webm": "Video", "doc": "Word document",
    "docx": "Word document", "odt": "OpenDocument text", "rtf": "Rich text",
    "xls": "Excel spreadsheet", "ods": "OpenDocument spreadsheet", "py": "Python source",
    "sh": "Shell script", "js": "JavaScript", "json": "JSON", "xml": "XML", "yml": "YAML",
    "yaml": "YAML", "ini": "Configuration", "conf": "Configuration", "log": "Log file",
    "gz": "Gzip archive", "tar": "Tar archive", "xz": "XZ archive", "7z": "7z archive",
    "rar": "RAR archive", "deb": "Debian package", "iso": "Disk image",
}
IMAGE_EXT = {"png", "jpg", "jpeg", "gif", "webp", "bmp", "svg"}
ARCHIVE_EXT = {"zip", "dmg", "tar", "gz", "xz", "7z", "rar"}
TEXT_EXT = {"md", "txt", "csv", "html", "htm", "css", "rs", "toml", "js", "json", "svg", "py",
            "sh", "xml", "yml", "yaml", "ini", "conf", "log", "qml", "c", "h", "cpp", "ts", "tsx",
            "jsx", "lock", "gitignore", "desktop", "service", "rules", ""}


def ext_of(name: str) -> str:
    if "." not in name:
        return ""
    return name.rsplit(".", 1)[-1].lower()


def type_of(name: str, is_dir: bool) -> str:
    if is_dir:
        return "Folder"
    return TYPES.get(ext_of(name), "Document")


def norm(path: str) -> str:
    return os.path.normpath(os.path.abspath(os.path.expanduser(str(path or ""))))


def _inside(child: str, parent: str) -> bool:
    return child == parent or child.startswith(parent.rstrip("/") + "/")


def _remove_any(path: str) -> None:
    if os.path.islink(path) or os.path.isfile(path):
        os.unlink(path)
    elif os.path.isdir(path):
        def onerr(func, p, exc):
            try:
                os.chmod(p, os.stat(p).st_mode | stat.S_IWUSR | stat.S_IXUSR)
                func(p)
            except Exception:
                pass
        shutil.rmtree(path, onerror=onerr)


class FileBackend(QObject):
    filesChanged = Signal()
    clipChanged = Signal()
    error = Signal(str)

    def __init__(self, settings: ShellSettings, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.home = norm(str(Path.home()))
        self.trashDir = norm(str(xdg_data_home() / "Trash" / "files"))
        self.trashInfo = norm(str(xdg_data_home() / "Trash" / "info"))
        os.makedirs(self.trashDir, exist_ok=True)
        os.makedirs(self.trashInfo, exist_ok=True)
        xdg_dirs = [self.home + "/" + d for d in ("Documents", "Downloads", "Pictures", "Projects", "Documents/Notes")]
        self.protected = {"/", "/home", self.home, self.trashDir, *xdg_dirs}
        self._clip: list[str] = []
        self._clip_cut = False

    # ---------- properties ----------
    @Property(str, constant=True)
    def homePath(self) -> str:
        return self.home

    @Property(str, constant=True)
    def trashPath(self) -> str:
        return self.trashDir

    @Property("QVariantList", notify=clipChanged)
    def clipFiles(self):
        return list(self._clip)

    @Property(bool, notify=clipChanged)
    def clipCut(self) -> bool:
        return self._clip_cut

    @Slot(str)
    def setClip(self, paths, cut: bool) -> None:  # noqa: N802
        self._clip = [norm(p) for p in (paths or []) if os.path.exists(norm(p))]
        self._clip_cut = bool(cut) and bool(self._clip)
        self.clipChanged.emit()

    @Slot()
    def clearClip(self) -> None:  # noqa: N802
        self._clip, self._clip_cut = [], False
        self.clipChanged.emit()

    # ---------- helpers ----------
    def _notify(self) -> None:
        self.filesChanged.emit()

    def _fail(self, msg: str) -> None:
        self.error.emit(msg)

    def _canon(self, path: str) -> str:
        p = norm(path)
        if p in ("trash://", "trash:", "trash:///"):
            return self.trashDir
        return p

    def _is_protected(self, path: str) -> bool:
        return self._canon(path) in self.protected

    def _valid_name(self, name: str) -> bool:
        name = str(name or "")
        return bool(name) and name not in (".", "..") and "/" not in name and "\x00" not in name and name != "__proto__"

    def _unique(self, directory: str, name: str) -> str:
        if not os.path.exists(os.path.join(directory, name)):
            return name
        dot = name.rfind(".")
        if dot > 0:
            a, b = name[:dot], name[dot:]
        else:
            a, b = name, ""
        i = 2
        while os.path.exists(os.path.join(directory, f"{a} {i}{b}")):
            i += 1
        return f"{a} {i}{b}"

    def _icon_for(self, path: str, is_dir: bool) -> str:
        if path == self.trashDir:
            return "trash"
        if is_dir:
            return "files"
        e = ext_of(os.path.basename(path))
        if e in IMAGE_EXT:
            return "image"
        if e in ARCHIVE_EXT:
            return "archive"
        if self._is_text_name(os.path.basename(path)):
            return "text"
        return "file"

    def _is_text_name(self, name: str) -> bool:
        return ext_of(name) in TEXT_EXT or "." not in name

    def _entry(self, path: str, st: os.stat_result | None = None, is_dir: bool | None = None) -> dict:
        name = os.path.basename(path.rstrip("/")) or "/"
        try:
            st = st or os.stat(path)
            if is_dir is None:
                is_dir = stat.S_ISDIR(st.st_mode)
        except OSError:
            is_dir = bool(is_dir)
        return {
            "name": name, "path": path, "isDir": bool(is_dir),
            "size": 0 if is_dir or st is None else int(st.st_size),
            "mtime": int((st.st_mtime if st else time.time()) * 1000),
            "ext": ext_of(name), "kind": type_of(name, bool(is_dir)),
            "icon": self._icon_for(path, bool(is_dir)), "protected": path in self.protected,
            "inTrash": _inside(path, self.trashDir),
        }

    # ---------- read ----------
    @Slot(str, result="QVariantMap")
    def listDir(self, path: str) -> dict:  # noqa: N802
        p = self._canon(path)
        if not os.path.isdir(p):
            return {"ok": False, "path": p, "entries": [], "error": "That folder no longer exists."}
        out = []
        try:
            with os.scandir(p) as it:
                for e in it:
                    if e.name.startswith("."):
                        continue
                    q = os.path.join(p, e.name)
                    try:
                        st = e.stat(follow_symlinks=True)
                        is_dir = stat.S_ISDIR(st.st_mode)
                    except OSError:
                        try:
                            st = e.stat(follow_symlinks=False)
                        except OSError:
                            continue
                        is_dir = False
                    out.append(self._entry(q, st, is_dir))
        except OSError as exc:
            return {"ok": False, "path": p, "entries": [], "error": str(exc)}
        out.sort(key=lambda x: x["name"].lower())
        return {"ok": True, "path": p, "entries": out, "error": ""}

    @Slot(str, result="QVariantMap")
    def statPath(self, path: str) -> dict:  # noqa: N802
        p = self._canon(path)
        try:
            st = os.stat(p)
        except OSError:
            return {"ok": False, "error": "That item no longer exists."}
        is_dir = stat.S_ISDIR(st.st_mode)
        e = self._entry(p, st, is_dir)
        items = 0
        if is_dir:
            try:
                items = sum(1 for n in os.listdir(p) if not n.startswith("."))
            except OSError:
                items = 0
        contains = ""
        if not is_dir and ext_of(e["name"]) == "zip":
            try:
                with zipfile.ZipFile(p) as z:
                    contains = "\n".join(z.namelist()[:40])
            except Exception:
                contains = ""
        e.update({"ok": True, "items": items, "where": os.path.dirname(p) or "/", "contains": contains,
                  "url": Path(p).as_uri(), "canExtract": not is_dir and ext_of(e["name"]) == "zip" and not _inside(p, self.trashDir)})
        return e

    @Slot(str, result=str)
    def fileUrl(self, path: str) -> str:  # noqa: N802
        try:
            return Path(path).as_uri()
        except Exception:
            return ""

    @Slot(str, result=str)
    def localPath(self, url: str) -> str:  # noqa: N802
        try:
            return norm(QUrl(str(url)).toLocalFile())
        except Exception:
            return ""

    @Slot(str, result="QVariantMap")
    def readText(self, path: str) -> dict:  # noqa: N802
        p = self._canon(path)
        try:
            if os.path.getsize(p) > 16 * 1024 * 1024:
                return {"ok": False, "text": "", "error": "This file is too large to edit as text."}
            data = Path(p).read_bytes()
            if b"\x00" in data[:4096]:
                return {"ok": False, "text": "", "error": "This is a binary file."}
            return {"ok": True, "text": data.decode("utf-8", "replace"), "error": ""}
        except Exception as exc:
            return {"ok": False, "text": "", "error": str(exc)}

    @Slot(str, str, result=bool)
    def writeText(self, path: str, text: str) -> bool:  # noqa: N802
        p = self._canon(path)
        try:
            Path(p).write_text(str(text), encoding="utf-8")
            self._notify()
            return True
        except Exception as exc:
            self._fail(f"Could not save: {exc}")
            return False

    @Slot(str, str, int, result="QVariantList")
    def searchFiles(self, base: str, query: str, limit: int = 400) -> list:  # noqa: N802
        base = self._canon(base)
        q = (query or "").strip().lower()
        if not q or not os.path.isdir(base):
            return []
        out: list[dict] = []
        skip = {"node_modules", "__pycache__", ".git", ".cache", ".local"}
        for root, dirs, files in os.walk(base, topdown=True, followlinks=False):
            dirs[:] = sorted([d for d in dirs if not d.startswith(".") and d not in skip
                              and norm(os.path.join(root, d)) != self.trashDir])
            for name in sorted(dirs + files):
                if name.startswith("."):
                    continue
                p = os.path.join(root, name)
                if p == self.trashDir:
                    continue
                if q in name.lower():
                    try:
                        is_dir = os.path.isdir(p)
                        out.append(self._entry(p, os.stat(p), is_dir))
                    except OSError:
                        continue
                    if len(out) >= limit:
                        return out
        return out

    @Slot(int, result="QVariantList")
    def recentFiles(self, limit: int = 4) -> list:  # noqa: N802
        found: list[tuple[float, str]] = []
        xbel = xdg_data_home() / "recently-used.xbel"
        if xbel.exists():
            import xml.etree.ElementTree as ET
            try:
                tree = ET.parse(xbel)
                for b in tree.getroot().iter("{http://www.freedesktop.org/standards/desktop-bookmarks}bookmark"):
                    href = b.get("href", "")
                    if not href.startswith("file://"):
                        continue
                    p = urllib.parse.unquote(urllib.parse.urlparse(href).path)
                    if os.path.isfile(p) and not _inside(p, self.trashDir):
                        found.append((os.path.getmtime(p), p))
            except Exception:
                found = []
        if not found:
            # Real fallback: newest visible files in the user's common folders.
            for sub in ("Documents", "Downloads", "Pictures", "Projects", "Desktop"):
                d = os.path.join(self.home, sub)
                for root, dirs, files in os.walk(d, topdown=True):
                    dirs[:] = [x for x in dirs if not x.startswith(".")][:8]
                    for f in files:
                        if f.startswith(".") or f == ".trashinfo":
                            continue
                        p = os.path.join(root, f)
                        try:
                            found.append((os.path.getmtime(p), p))
                        except OSError:
                            pass
        seen, out = set(), []
        for mtime, p in sorted(found, reverse=True):
            if p in seen:
                continue
            seen.add(p)
            try:
                out.append(self._entry(p, os.stat(p), False))
            except OSError:
                continue
            if len(out) >= limit:
                break
        return out

    # ---------- disk ----------
    @Slot(result="QVariantMap")
    def diskInfo(self) -> dict:
        try:
            u = shutil.disk_usage(self.home)
            return {"ok": True, "total": u.total, "used": u.used, "free": u.free,
                    "percent": (u.used / u.total * 100.0) if u.total else 0.0}
        except Exception:
            return {"ok": False, "total": 0, "used": 0, "free": 0, "percent": 0.0}

    def _dir_size(self, path: str, cap: int = 80_000) -> int:
        total, n = 0, 0
        try:
            for root, dirs, files in os.walk(path, followlinks=False):
                for f in files:
                    try:
                        st = os.lstat(os.path.join(root, f))
                        if stat.S_ISREG(st.st_mode):
                            total += st.st_size
                    except OSError:
                        pass
                    n += 1
                    if n > cap:
                        return total
        except OSError:
            pass
        return total

    @Slot(result="QVariantMap")
    def storageInfo(self) -> dict:
        disk = self.diskInfo()
        sizes = {}
        for key in ("Documents", "Downloads", "Pictures", "Projects"):
            sizes[key] = self._dir_size(os.path.join(self.home, key))
        trash = sum(self._dir_size(os.path.join(self.trashDir, n)) if os.path.isdir(os.path.join(self.trashDir, n))
                    else (os.path.getsize(os.path.join(self.trashDir, n)) if os.path.exists(os.path.join(self.trashDir, n)) else 0)
                    for n in os.listdir(self.trashDir))
        try:
            trash_count = len([n for n in os.listdir(self.trashDir) if not n.startswith(".")])
        except OSError:
            trash_count = 0
        tracked = sum(sizes.values()) + trash
        sizes["Trash"] = trash
        sizes["System"] = max(0, disk["used"] - tracked)
        sizes["TrashCount"] = trash_count
        return {"ok": disk["ok"], "total": disk["total"], "used": disk["used"], "free": disk["free"],
                "percent": disk["percent"], "sizes": sizes}

    # ---------- create / rename / copy / move ----------
    @Slot(str, result=str)
    def mkdir(self, directory: str, name: str = "New folder") -> str:
        d = self._canon(directory)
        if d == self.trashDir:
            self._fail("New folders cannot be created in Trash.")
            return ""
        if not os.path.isdir(d) or not self._valid_name(name):
            self._fail("Names cannot be empty or contain \"/\".")
            return ""
        p = os.path.join(d, self._unique(d, name))
        try:
            os.mkdir(p)
        except Exception as exc:
            self._fail(f"Could not create folder: {exc}")
            return ""
        self._notify()
        return p

    @Slot(str, str, result=str)
    def newFile(self, directory: str, name: str = "Untitled.txt") -> str:  # noqa: N802
        d = self._canon(directory)
        if d == self.trashDir or not os.path.isdir(d) or not self._valid_name(name):
            return ""
        p = os.path.join(d, self._unique(d, name))
        try:
            Path(p).write_text("", encoding="utf-8")
        except Exception as exc:
            self._fail(f"Could not create file: {exc}")
            return ""
        self._notify()
        return p

    @Slot(str, str, result="QVariantMap")
    def renamePath(self, path: str, new_name: str) -> dict:  # noqa: N802
        p = self._canon(path)
        new_name = str(new_name or "").strip()
        if self._is_protected(p):
            self._fail(f"\"{os.path.basename(p)}\" is a system folder.")
            return {"ok": False, "path": p, "error": "protected"}
        if not self._valid_name(new_name):
            self._fail("Names cannot be empty or contain \"/\".")
            return {"ok": False, "path": p, "error": "invalid"}
        if not os.path.lexists(p):
            return {"ok": False, "path": p, "error": "missing"}
        parent = os.path.dirname(p)
        target = os.path.join(parent, new_name)
        if target == p:
            return {"ok": True, "path": p, "error": ""}
        if os.path.lexists(target):
            self._fail(f"\"{new_name}\" already exists here.")
            return {"ok": False, "path": p, "error": "exists"}
        try:
            os.rename(p, target)
        except Exception as exc:
            self._fail(f"Could not rename: {exc}")
            return {"ok": False, "path": p, "error": str(exc)}
        self._map_pins(p, target)
        if _inside(p, self.trashDir) and os.path.exists(os.path.join(self.trashInfo, os.path.basename(p) + ".trashinfo")):
            try:
                os.rename(os.path.join(self.trashInfo, os.path.basename(p) + ".trashinfo"),
                          os.path.join(self.trashInfo, new_name + ".trashinfo"))
            except OSError:
                pass
        self._notify()
        return {"ok": True, "path": target, "error": ""}

    @Slot(str, str, result=str)
    def extractZip(self, path: str, destination: str = "") -> str:  # noqa: N802
        p = self._canon(path)
        if not os.path.isfile(p) or ext_of(p) != "zip":
            self._fail("That is not a ZIP archive.")
            return ""
        parent = self._canon(destination) if destination else os.path.dirname(p)
        out = os.path.join(parent, self._unique(parent, os.path.splitext(os.path.basename(p))[0]))
        try:
            os.makedirs(out, exist_ok=True)
            with zipfile.ZipFile(p) as z:
                for info in z.infolist():
                    target = os.path.normpath(os.path.join(out, info.filename))
                    if not _inside(target, out):
                        continue  # refuse zip-slip paths
                    z.extract(info, out)
        except Exception as exc:
            self._fail(f"Could not extract archive: {exc}")
            return ""
        self._notify()
        return out

    def _map_pins(self, src: str, dst: str) -> None:
        pins = list(self.settings.deskPins)
        changed = False
        out = []
        for pin in pins:
            if _inside(pin, src):
                pin = dst + pin[len(src):]
                changed = True
            out.append(pin)
        if changed:
            self.settings.set("deskPins", out)

    def _drop_pins_inside(self, src: str) -> None:
        pins = list(self.settings.deskPins)
        out = [p for p in pins if not _inside(p, src)]
        if len(out) != len(pins):
            self.settings.set("deskPins", out)

    def _move_one(self, src: str, dest_dir: str, name: str | None = None, quiet: bool = False) -> str:
        src = self._canon(src)
        dest_dir = self._canon(dest_dir)
        if not os.path.lexists(src):
            return ""
        if _inside(dest_dir, src):
            if not quiet:
                self._fail("A folder cannot be placed inside itself.")
            return ""
        if os.path.isdir(dest_dir) is False:
            return ""
        base = name or os.path.basename(src)
        if norm(os.path.join(dest_dir, base)) == src:
            return src
        target = os.path.join(dest_dir, self._unique(dest_dir, base))
        shutil.move(src, target)
        self._map_pins(src, target)
        return target

    @Slot("QVariantList", str, result="QVariantMap")
    def movePaths(self, paths, dest_dir: str) -> dict:  # noqa: N802
        dest = self._canon(dest_dir)
        if dest == self.trashDir:
            return self.trashPaths(paths)
        if not os.path.isdir(dest):
            self._fail("The destination folder no longer exists.")
            return {"ok": False, "moved": [], "count": 0}
        moved = []
        for raw in paths or []:
            src = self._canon(raw)
            if self._is_protected(src):
                self._fail(f"\"{os.path.basename(src)}\" is a system folder.")
                continue
            if os.path.dirname(src) == dest:
                continue
            try:
                t = self._move_one(src, dest)
                if t:
                    moved.append(t)
            except Exception as exc:
                self._fail(f"Could not move \"{os.path.basename(src)}\": {exc}")
        if moved:
            self._notify()
        return {"ok": bool(moved), "moved": moved, "count": len(moved)}

    @Slot("QVariantList", result="QVariantMap")
    def duplicatePaths(self, paths) -> dict:
        made = []
        for raw in paths or []:
            src = self._canon(raw)
            if self._is_protected(src) or not os.path.lexists(src):
                continue
            parent = os.path.dirname(src)
            base = os.path.basename(src)
            target = os.path.join(parent, self._unique(parent, base))
            try:
                if os.path.isdir(src) and not os.path.islink(src):
                    shutil.copytree(src, target, symlinks=True)
                else:
                    shutil.copy2(src, target, follow_symlinks=False)
                made.append(target)
            except Exception as exc:
                self._fail(f"Could not duplicate \"{base}\": {exc}")
        if made:
            self._notify()
        return {"ok": bool(made), "made": made, "count": len(made)}

    @Slot("QVariantList", str, result="QVariantMap")
    def copyPaths(self, paths, dest_dir: str) -> dict:  # noqa: N802
        dest = self._canon(dest_dir)
        if dest == self.trashDir or not os.path.isdir(dest):
            self._fail("Paste is not available here.")
            return {"ok": False, "made": [], "count": 0}
        made = []
        for raw in paths or []:
            src = self._canon(raw)
            if not os.path.lexists(src):
                continue
            if _inside(dest, src):
                self._fail("A folder cannot be placed inside itself.")
                continue
            base = os.path.basename(src)
            target = os.path.join(dest, self._unique(dest, base))
            try:
                if os.path.isdir(src) and not os.path.islink(src):
                    shutil.copytree(src, target, symlinks=True)
                else:
                    shutil.copy2(src, target, follow_symlinks=False)
                made.append(target)
            except Exception as exc:
                self._fail(f"Could not copy \"{base}\": {exc}")
        if made:
            self._notify()
        return {"ok": bool(made), "made": made, "count": len(made)}

    @Slot(result="QVariantMap")
    def paste(self) -> dict:
        files = list(self._clip)
        if not files:
            return {"ok": False, "made": [], "count": 0}
        if self._clip_cut:
            res = self.movePaths(files, self._current_dir) if hasattr(self, "_current_dir") else {"ok": False, "moved": []}
            self._clip, self._clip_cut = [], False
            self.clipChanged.emit()
            return {"ok": res.get("ok", False), "made": res.get("moved", []), "count": res.get("count", 0)}
        return self.copyPaths(files, self._current_dir) if hasattr(self, "_current_dir") else {"ok": False, "made": [], "count": 0}

    # paste needs a target; QML calls copy/move directly with destination.

    # ---------- Trash ----------
    def _unique_trash(self, name: str) -> str:
        candidate, i = name, 2
        stem, dot, ext = name.rpartition(".")
        while os.path.lexists(os.path.join(self.trashDir, candidate)) or os.path.exists(os.path.join(self.trashInfo, candidate + ".trashinfo")):
            if dot and stem:
                candidate = f"{stem} {i}.{ext}"
            else:
                candidate = f"{name} {i}"
            i += 1
        return candidate

    @Slot("QVariantList", result="QVariantMap")
    def trashPaths(self, paths) -> dict:
        moved = []
        for raw in paths or []:
            src = self._canon(raw)
            if not os.path.lexists(src):
                continue
            if self._is_protected(src):
                self._fail(f"\"{os.path.basename(src)}\" is a system folder.")
                continue
            if _inside(src, self.trashDir):
                continue
            name = self._unique_trash(os.path.basename(src))
            target = os.path.join(self.trashDir, name)
            try:
                shutil.move(src, target)
                info = os.path.join(self.trashInfo, name + ".trashinfo")
                Path(info).write_text("[Trash Info]\nPath=" + urllib.parse.quote(src, safe="/") +
                                      "\nDeletionDate=" + datetime.now().strftime("%Y-%m-%dT%H:%M:%S") + "\n", encoding="utf-8")
                self._drop_pins_inside(src)
                moved.append(target)
            except Exception as exc:
                self._fail(f"Could not move \"{os.path.basename(src)}\" to Trash: {exc}")
        if moved:
            self._notify()
        return {"ok": bool(moved), "moved": moved, "count": len(moved)}

    @Slot("QVariantList", result="QVariantMap")
    def restorePaths(self, paths) -> dict:  # noqa: N802
        restored = []
        for raw in paths or []:
            src = self._canon(raw)
            if os.path.dirname(src) != self.trashDir or not os.path.lexists(src):
                continue
            name = os.path.basename(src)
            info = os.path.join(self.trashInfo, name + ".trashinfo")
            original = None
            try:
                for line in Path(info).read_text(encoding="utf-8", errors="replace").splitlines():
                    if line.startswith("Path="):
                        original = urllib.parse.unquote(line[5:].strip())
                        break
            except Exception:
                pass
            if not original:
                original = os.path.join(self.home, name)
            dest = os.path.dirname(original)
            if not os.path.isdir(dest):
                dest = self.home
            base = os.path.basename(original) or name
            if _inside(dest, src):
                dest = self.home
            target = os.path.join(dest, self._unique(dest, base))
            try:
                shutil.move(src, target)
                try:
                    os.unlink(info)
                except OSError:
                    pass
                restored.append(target)
            except Exception as exc:
                self._fail(f"Could not restore \"{name}\": {exc}")
        if restored:
            self._notify()
        return {"ok": bool(restored), "restored": restored, "count": len(restored)}

    @Slot("QVariantList", result="QVariantMap")
    def deletePaths(self, paths) -> dict:
        deleted = 0
        for raw in paths or []:
            p = self._canon(raw)
            if not _inside(p, self.trashDir) or p == self.trashDir:
                continue
            try:
                _remove_any(p)
                info = os.path.join(self.trashInfo, os.path.basename(p) + ".trashinfo")
                if os.path.exists(info):
                    os.unlink(info)
                deleted += 1
            except Exception as exc:
                self._fail(f"Could not delete \"{os.path.basename(p)}\": {exc}")
        if deleted:
            self._notify()
        return {"ok": deleted > 0, "count": deleted}

    @Slot(result="QVariantMap")
    def emptyTrash(self) -> dict:  # noqa: N802
        count = 0
        for d in (self.trashDir, self.trashInfo):
            if not os.path.isdir(d):
                continue
            for name in os.listdir(d):
                try:
                    _remove_any(os.path.join(d, name))
                    if d == self.trashDir:
                        count += 1
                except Exception:
                    pass
        if count:
            self._notify()
        return {"ok": count > 0, "count": count}

    @Slot(int, result=int)
    def trashCount(self, dummy: int = 0) -> int:
        try:
            return len([n for n in os.listdir(self.trashDir) if not n.startswith(".")])
        except OSError:
            return 0

    # ---------- import ----------
    @Slot("QVariantList", result="QVariantList")
    def importFiles(self, urls, destination: str = "") -> list:  # noqa: N802
        dest = self._canon(destination) if destination else os.path.join(self.home, "Downloads")
        os.makedirs(dest, exist_ok=True)
        out = []
        for u in urls or []:
            try:
                if isinstance(u, str) and u.startswith("file://"):
                    src = urllib.parse.unquote(urllib.parse.urlparse(u).path)
                else:
                    src = str(u.path() if hasattr(u, "path") else u)
                    if src.startswith("file://"):
                        src = urllib.parse.unquote(urllib.parse.urlparse(src).path)
                src = norm(src)
                if not os.path.isfile(src):
                    continue
                target = os.path.join(dest, self._unique(dest, os.path.basename(src)))
                shutil.copy2(src, target)
                out.append(target)
            except Exception as exc:
                self._fail(f"Could not import file: {exc}")
        if out:
            self._notify()
        return out

    @Slot(float, result=str)
    def fmtSize(self, n: float) -> str:  # noqa: N802
        """Decimal units, matching fmtSize() in slate.html."""
        b = float(n or 0)
        if b < 1000:
            return f"{int(b)} B"
        units = ["KB", "MB", "GB", "TB"]
        i = -1
        while True:
            b /= 1000.0
            i += 1
            if not (b >= 999.5 and i < 3):
                break
        return f"{b:.1f} {units[i]}" if b < 10 else f"{round(b)} {units[i]}"

    def _fmt_time(self, dt) -> str:
        if bool(self.settings.clock24):
            return dt.strftime("%H:%M")
        return dt.strftime("%I:%M %p").lstrip("0")

    @Slot(float, result=str)
    def fmtDate(self, ms: float) -> str:  # noqa: N802
        try:
            dt = datetime.fromtimestamp(float(ms) / 1000.0)
        except Exception:
            return ""
        months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        now = datetime.now()
        days = (now.date() - dt.date()).days
        if days == 0:
            return "Today, " + self._fmt_time(dt)
        if days == 1:
            return "Yesterday, " + self._fmt_time(dt)
        return f"{dt.day} {months[dt.month - 1]} {dt.year}"

    @Slot(str, result=str)
    def shortPath(self, path: str) -> str:  # noqa: N802
        p = self._canon(path)
        if p == self.home:
            return "~"
        if p.startswith(self.home + "/"):
            return "~" + p[len(self.home):]
        return p

    @Slot(float, result=str)
    def formatDate(self, ms: float) -> str:  # noqa: N802
        return self.fmtDate(ms)

    @Slot(str, result=str)
    def baseName(self, path: str) -> str:  # noqa: N802
        return os.path.basename(str(path or "").rstrip("/")) or "/"

    @Slot(str, result=str)
    def parentPath(self, path: str) -> str:  # noqa: N802
        p = self._canon(path)
        parent = os.path.dirname(p)
        return parent if parent and parent != p else "/"

    @Slot()
    def notifyChanged(self) -> None:  # noqa: N802
        self._notify()
