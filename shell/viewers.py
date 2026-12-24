"""PDF rendering for the built-in viewer (pages rendered with Qt PDF)."""
from __future__ import annotations

import hashlib
from pathlib import Path

import os
import time

from PySide6.QtCore import QObject, QSize, QStandardPaths, Slot
from PySide6.QtGui import QImage

try:
    from .files import FileBackend
except ImportError:
    from files import FileBackend  # type: ignore


class ViewerBackend(QObject):
    def __init__(self, files: FileBackend, parent=None):
        super().__init__(parent)
        self.files = files
        self._cache: Path | None = None
        self._docs: dict[str, object] = {}

    def _cache_dir(self) -> Path:
        base = QStandardPaths.writableLocation(QStandardPaths.CacheLocation) or str(Path.home() / ".cache" / "slate-shell")
        # QStandardPaths uses the app name; keep PDFs in a stable shared folder.
        p = Path.home() / ".cache" / "slate-shell" / "pdf"
        p.mkdir(parents=True, exist_ok=True)
        return p

    def _load_doc(self, path: str):
        try:
            from PySide6.QtPdf import QPdfDocument
        except Exception:
            return None, "The Qt PDF module (PySide6.QtPdf) is not installed."
        import os
        try:
            st = os.stat(path)
            key = f"{path}:{st.st_mtime_ns}:{st.st_size}"
        except OSError:
            return None, "That PDF no longer exists."
        doc = self._docs.get(key)
        if doc is not None:
            return doc, ""
        doc = QPdfDocument(self)
        try:
            doc.load(path)
        except Exception as exc:
            return None, f"This PDF could not be opened: {exc}"
        if doc.status() != QPdfDocument.Status.Ready:
            return None, "This PDF could not be opened."
        self._docs[key] = doc
        self._doc_keys = getattr(self, "_doc_keys", {})
        self._doc_keys[id(doc)] = key
        # Keep the cache small.
        while len(self._docs) > 4:
            old = next(iter(self._docs))
            d = self._docs.pop(old)
            self._doc_keys.pop(id(d), None)
            try:
                d.close()
                d.deleteLater()
            except Exception:
                pass
        return doc, ""

    @Slot(str, result="QVariantList")
    def listFiles(self, kind: str) -> list:  # noqa: N802
        """Real image/PDF files under the home folder, newest first."""
        exts = {"pdf"} if kind == "pdf" else {"png", "jpg", "jpeg", "gif", "webp", "bmp"}
        home = self.files.home
        trash = self.files.trashDir
        out: list[tuple[float, str]] = []
        deadline = time.monotonic() + 1.5
        for root, dirs, names in os.walk(home, followlinks=False):
            if time.monotonic() > deadline or len(out) >= 800:
                break
            dirs[:] = [d for d in dirs if not d.startswith(".") and os.path.join(root, d) != trash]
            for name in names:
                if name.startswith("."):
                    continue
                ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
                if ext not in exts:
                    continue
                p = os.path.join(root, name)
                try:
                    out.append((os.stat(p).st_mtime, p))
                except OSError:
                    pass
        # Stable ordering for prev/next, with recently changed files grouped nearby.
        out.sort(key=lambda x: (-x[0], x[1].lower()))
        return [p for _m, p in out]

    @Slot(str, result="QVariantMap")
    def pdfInfo(self, path: str) -> dict:  # noqa: N802
        doc, err = self._load_doc(str(path))
        if doc is None:
            return {"ok": False, "pages": 0, "error": err}
        return {"ok": True, "pages": int(doc.pageCount()), "error": ""}

    @Slot(str, int, int, result="QVariantMap")
    def renderPdf(self, path: str, page: int = 0, width: int = 900) -> dict:  # noqa: N802
        doc, err = self._load_doc(str(path))
        if doc is None:
            return {"ok": False, "url": "", "pages": 0, "error": err}
        pages = int(doc.pageCount())
        if pages <= 0:
            return {"ok": False, "url": "", "pages": 0, "error": "This PDF has no pages."}
        page = max(0, min(pages - 1, int(page)))
        width = max(200, min(2200, int(width)))
        try:
            pt = doc.pagePointSize(page)
            ratio = (pt.height() / pt.width()) if pt.width() > 0 else 1.414
            size = QSize(width, max(1, int(round(width * ratio))))
        except Exception:
            size = QSize(width, int(width * 1.414))
        key = hashlib.sha1(f"{path}:{page}:{size.width()}x{size.height()}".encode("utf-8", "replace")).hexdigest()[:20]
        out = self._cache_dir() / f"{key}.png"
        if not out.exists():
            try:
                img = doc.render(page, size)
                if img is None or img.isNull():
                    return {"ok": False, "url": "", "pages": pages, "error": "This page could not be rendered."}
                img.save(str(out), "PNG")
            except Exception as exc:
                return {"ok": False, "url": "", "pages": pages, "error": f"PDF render failed: {exc}"}
        return {"ok": True, "url": out.as_uri(), "pages": pages, "error": "", "width": size.width(),
                "height": size.height()}
