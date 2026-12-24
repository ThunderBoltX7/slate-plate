"""Slate icon, battery and wallpaper image providers.

All glyphs use the 24-unit grid and constant 1.25px final stroke from
slate.html.  The painter takes an SVG path and renders it at the requested
pixel size, so the same glyph stays crisp at 12, 16, 20, 28 and 48 px.
"""
from __future__ import annotations

import html
import math
from urllib.parse import unquote

from PySide6.QtCore import QByteArray, QRectF, Qt
from PySide6.QtGui import QColor, QImage, QPainter
from PySide6.QtQuick import QQuickImageProvider
from PySide6.QtSvg import QSvgRenderer

# Paths are copied verbatim from slate.html.  Extra glyphs for the real apps
# that slate.html did not have to render (browser, chat, documents, games,
# installer) follow the same 24-unit grid.
ICONS = {
    "photos": "M4 4h16v16H4zM4 16l5-5 5 5 2.5-2.5L20 17M15.5 9h.01",
    "pdf": "M6 3h8l4 4v14H6zM14 3v4h4M9 12h6M9 15h6M9 18h3",
    "launcher": "M5 5h5v5H5zM14 5h5v5h-5zM5 14h5v5H5zM14 14h5v5h-5z",
    "files": "M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2.5h8.5A1.5 1.5 0 0 1 21 9v8.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z",
    "terminal": "M3 5h18v14H3zM7 9.5l3 2.5-3 2.5M12.5 15H17",
    "notes": "M5 3h14v18H5zM8.5 8h7M8.5 12h7M8.5 16h4",
    "settings": "M4 7h9M17 7h3M15 5v4M4 17h3M11 17h9M9 15v4",
    "file": "M6 3h8l4 4v14H6zM14 3v4h4",
    "text": "M6 3h8l4 4v14H6zM14 3v4h4M9 12h6M9 16h6",
    "image": "M4 4h16v16H4zM4 16l5-5 5 5 2.5-2.5L20 17M15.5 9h.01",
    "archive": "M5 3h14v18H5zM12 3v3M12 8v2M12 12v2M10.5 16h3v2h-3z",
    "trash": "M4 7h16M9.5 7V4h5v3M6 7l1 13h10l1-13M10 11v5M14 11v5",
    "home": "M4 11l8-7 8 7M6 9.5V20h12V9.5",
    "doc": "M6 3h8l4 4v14H6zM14 3v4h4",
    "download": "M12 4v11M7.5 11l4.5 4.5L16.5 11M5 20h14",
    "projects": "M4 5h4v14H4zM10 5h4v9h-4zM16 5h4v12h-4z",
    "back": "M14.5 6l-6 6 6 6",
    "fwd": "M9.5 6l6 6-6 6",
    "up": "M12 19V5M6 11l6-6 6 6",
    "down": "M6 9.5l6 6 6-6",
    "search": "M10.5 4a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13zM15.5 15.5L20 20",
    "list": "M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01",
    "gridv": "M5 5h5v5H5zM14 5h5v5h-5zM5 14h5v5H5zM14 14h5v5h-5z",
    "plus": "M12 5v14M5 12h14",
    "newfolder": "M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2.5h8.5A1.5 1.5 0 0 1 21 9v8.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5zM12 10.5v5M9.5 13h5",
    "min": "M7 12h10",
    "max": "M7 7h10v10H7z",
    "restore": "M7 9.5h7.5V17H7zM9.5 9.5V7H17v7.5h-2.5",
    "close": "M7 7l10 10M17 7L7 17",
    "check": "M5 12.5l4.5 4.5L19 7.5",
    "wifi": "M3 9.5a13 13 0 0 1 18 0M6 13a8.5 8.5 0 0 1 12 0M9 16.5a4.2 4.2 0 0 1 6 0M12 19.5h.01",
    "wifioff": "M3 9.5a13 13 0 0 1 18 0M6 13a8.5 8.5 0 0 1 12 0M9 16.5a4.2 4.2 0 0 1 6 0M12 19.5h.01M4 3l16 18",
    "vol": "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4.5 4.5 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11",
    "vol1": "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4.5 4.5 0 0 1 0 6",
    "mute": "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM16 9.5l5 5M21 9.5l-5 5",
    "lock": "M6 10.5h12V20H6zM8.5 10.5V7.5a3.5 3.5 0 0 1 7 0v3",
    "restart": "M19 12a7 7 0 1 1-2.1-5M19 4v4h-4",
    "power": "M12 3v8M7 6.5a8 8 0 1 0 10 0",
    "keyboard": "M3 6.5h18v11H3zM7 10h.01M11 10h.01M15 10h.01M17 10h.01M7 14h10",
    "eye": "M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z",
    "info": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 11v5M12 8h.01",
    "appearance": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 3.5v17M12 8h7M12 12h8.5M12 16h7",
    "desktop": "M3 4.5h18v12H3zM9 20h6M12 16.5V20",
    "disk": "M4 14h16v5H4zM4 14l3-9h10l3 9M16.5 16.5h.01",
    # Extra glyphs for real applications (same grid and stroke system).
    "browser": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM3.5 12h17M12 3.5c2.5 2.5 3.5 5.5 3.5 8.5s-1 6-3.5 8.5c-2.5-2.5-3.5-5.5-3.5-8.5s1-6 3.5-8.5z",
    "chat": "M4 5h16v11H9l-5 4zM8 9h8M8 12h5",
    "spark": "M12 3v18M4.2 7.5l15.6 9M19.8 7.5l-15.6 9",
    "table": "M4 5h16v14H4zM4 10h16M4 15h16M10 5v14",
    "games": "M7 8h10a4 4 0 0 1 4 4v2a3 3 0 0 1-5.2 2L14.5 15h-5L8.2 16A3 3 0 0 1 3 14v-2a4 4 0 0 1 4-4zM8 10.5v3M6.5 12h3M15.5 11h.01M17.5 13h.01",
    "package": "M4 8l8-4 8 4v8l-8 4-8-4zM4 8l8 4 8-4M12 12v8",
    "speaker": "M4 9.5h3.5L12 5.5v13l-4.5-4H4z",
    "headphones": "M4 14v-2a8 8 0 0 1 16 0v2M4 14h3v6H5a1 1 0 0 1-1-1zM20 14h-3v6h2a1 1 0 0 0 1-1z",
    "monitor": "M3 4.5h18v12H3zM9 20h6M12 16.5V20",
    "bomb": "M12 8.5a5.5 5.5 0 1 0 0 11 5.5 5.5 0 0 0 0-11zM15.8 7.2l1.7-1.7M17.5 5.5l2 2M14.5 8.5l3-3M9 12h.01",
}

# File manager tint colours from slate.html.
TINT = {
    "home": "#2f86d8", "files": "#2f86d8", "projects": "#2f86d8",
    "doc": "#5b7fa6", "text": "#5b7fa6",
    "download": "#2f9a6a", "image": "#3f9e55", "file": "#d9534f",
    "archive": "#c2861a", "trash": "#7c828a",
}
DESKTOP_STYLE = {
    "files": ("#1f6fc0", "#62b2f2"), "home": ("#1f6fc0", "#62b2f2"),
    "projects": ("#1f6fc0", "#62b2f2"), "text": ("#4d6f96", "#ffffff"),
    "doc": ("#4d6f96", "#ffffff"), "trash": ("#5d646d", "#e4e7ea"),
    "file": ("#d9534f", "#ffffff"), "image": ("#3f9e55", "#d8f0dc"),
    "archive": ("#c2861a", "#f8e2b0"),
}

SCENES = {
    "dunes": {
        "name": "Dunes",
        "light": ["#8ec5e8", "#fbe3c2", "#fff1cf", "#eeb47c", "#dd8f62", "#c26a52", "#94495a", "#5f3450"],
        "dark": ["#0f1c33", "#4a4260", "#f3e9d2", "#8a5560", "#6c3f50", "#522f45", "#3a2239", "#24162c"],
    },
    "coast": {
        "name": "Coast",
        "light": ["#7fc4dc", "#e4f4ee", "#fffbe6", "#8fc9c2", "#5aaaad", "#35868f", "#1f6473", "#134554"],
        "dark": ["#071a26", "#1d4a58", "#e6f0e8", "#24606a", "#1a4c58", "#123a47", "#0c2a36", "#071c26"],
    },
    "meadow": {
        "name": "Meadow",
        "light": ["#9fd0ee", "#f3f6dc", "#fff6c9", "#b9d58a", "#93bd6a", "#6b9f55", "#477d47", "#2d5b3b"],
        "dark": ["#0c1a2a", "#2c4a4c", "#eef0d8", "#3b5c42", "#2f4c38", "#243d2f", "#1a2f26", "#11211c"],
    },
}
PLAIN = {"stone": ("Stone", "#c9c9c6", "#2a2a29"), "graphite": ("Graphite", "#5a5b5a", "#161616")}
RIDGES = [
    "M0 560C220 470 380 520 600 560S1040 470 1260 500S1500 530 1600 500V1000H0Z",
    "M0 650C200 690 360 560 640 610S980 720 1200 640S1480 570 1600 600V1000H0Z",
    "M0 760C260 640 520 700 760 750S1200 700 1360 720S1540 770 1600 750V1000H0Z",
    "M0 830C180 800 420 890 700 850S1100 760 1340 830S1540 860 1600 840V1000H0Z",
    "M0 930C300 860 560 950 900 930S1350 880 1600 935V1000H0Z",
]


def _fill_alpha(color: str, alpha: int = 56) -> str:
    c = QColor("#" + color)
    return f"rgba({c.red()},{c.green()},{c.blue()},{alpha / 255:.3f})"


def icon_svg(name: str, px: float, hex_color: str, style: str = "s") -> str:
    d = ICONS.get(name, ICONS["file"])
    color = "#" + hex_color.lstrip("#")
    fill, stroke = "none", color
    if style == "t":
        fill = _fill_alpha(hex_color)
    elif style == "d":
        stroke, fill = DESKTOP_STYLE.get(name, (color, _fill_alpha(hex_color)))
    elif style == "g" and name == "files":
        stroke, fill = "#2374c4", "#8cc8f7"
    elif style == "w":
        stroke, fill = "#ffffff", "rgba(255,255,255,0.22)"
    sw = 30.0 / max(1.0, px)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{px}" height="{px}" viewBox="0 0 24 24" '
        f'fill="{fill}" stroke="{stroke}" stroke-width="{sw:.3f}" stroke-linecap="round" '
        f'stroke-linejoin="round"><path d="{d}"/></svg>'
    )


def battery_svg(pct: float, charging: bool, hex_color: str) -> str:
    color = "#" + hex_color.lstrip("#")
    pct = max(0, min(100, pct))
    inner = (
        '<path d="M9.5 5.5L7 8.5h3L7.5 11.5"/>'
        if charging
        else f'<rect x="3" y="6" width="{11 * pct / 100:.1f}" height="4" fill="{color}" stroke="none"/>'
    )
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="16" viewBox="0 0 20 16" '
        f'fill="none" stroke="{color}" stroke-width="1.25"><rect x="1" y="4" width="15" height="8" rx="1.5"/>'
        f'<path d="M18 6.5v3"/>{inner}</svg>'
    )


def _render(svg: str, w: int, h: int, crop_aspect: float | None = None) -> QImage:
    w, h = max(1, int(w)), max(1, int(h))
    img = QImage(w, h, QImage.Format_ARGB32_Premultiplied)
    img.fill(Qt.transparent)
    r = QSvgRenderer(QByteArray(svg.encode("utf-8")))
    if not r.isValid():
        return img
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing, True)
    if crop_aspect:
        vw, vh = 1600.0, 1000.0
        target = w / float(h)
        if target > crop_aspect:
            ch = vw / target
            r.setViewBox(QRectF(0, (vh - ch) / 2.0, vw, ch))
        else:
            cw = vh * target
            r.setViewBox(QRectF((vw - cw) / 2.0, 0, cw, vh))
    r.render(p, QRectF(0, 0, w, h))
    p.end()
    return img


class SlateImageProvider(QQuickImageProvider):
    """image://slate/<kind>/... for icons, battery and wallpapers."""

    def __init__(self) -> None:
        super().__init__(QQuickImageProvider.Image)

    def requestImage(self, id: str, size, requestedSize):  # noqa: N802
        parts = [unquote(p) for p in id.split("/")]
        try:
            kind = parts[0]
            rw = requestedSize.width() if requestedSize.width() > 0 else 0
            rh = requestedSize.height() if requestedSize.height() > 0 else 0
            if kind == "icons" and len(parts) >= 4:
                name, px, color = parts[1], float(parts[2]), parts[3]
                style = parts[4] if len(parts) > 4 else "s"
                w = rw or int(px)
                h = rh or int(px)
                svg = icon_svg(name, px, color, style)
                return _render(svg, w, h)
            if kind == "batt" and len(parts) >= 4:
                svg = battery_svg(float(parts[1]), parts[2] == "1", parts[3])
                return _render(svg, rw or 40, rh or 32)
            if kind == "wall" and len(parts) >= 3:
                key, dark = parts[1], parts[2] == "dark"
                if key in PLAIN:
                    c = QColor(PLAIN[key][2 if dark else 1])
                    img = QImage(rw or 80, rh or 52, QImage.Format_ARGB32_Premultiplied)
                    img.fill(c)
                    return img
                scene = SCENES.get(key, SCENES["dunes"])
                c = scene["dark" if dark else "light"]
                ridges = "".join(f'<path d="{d}" fill="{c[i + 3]}"/>' for i, d in enumerate(RIDGES))
                svg = (
                    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 1000" preserveAspectRatio="xMidYMid slice">'
                    '<defs><linearGradient id="s" x1="0" y1="0" x2="0" y2="1">'
                    f'<stop offset="0" stop-color="{c[0]}"/><stop offset=".62" stop-color="{c[1]}"/></linearGradient></defs>'
                    '<rect width="1600" height="1000" fill="url(#s)"/>'
                    f'<circle cx="1180" cy="300" r="{46 if dark else 72}" fill="{c[2]}"/>{ridges}</svg>'
                )
                return _render(svg, rw or 1600, rh or 1000, crop_aspect=1.6)
        except Exception:
            pass
        img = QImage(16, 16, QImage.Format_ARGB32_Premultiplied)
        img.fill(Qt.transparent)
        return img
