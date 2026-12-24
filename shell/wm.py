"""Slate window manager.

Built-in apps are QML surfaces managed here (geometry, z-order, focus, snap,
minimise, close).  External X11 apps (Chromium, AbiWord, games, ...) run as
real processes and are tracked through wmctrl so they show up in the taskbar.
"""
from __future__ import annotations

import json
import re
import os
import shutil
import subprocess
import sys
import time

from PySide6.QtCore import Property, QAbstractListModel, QModelIndex, QObject, QProcess, QTimer, Qt, Signal, Slot

try:
    from .apps import AppRegistry
    from .files import FileBackend, norm
    from .system import ShellSettings, xdg_data_home
except ImportError:  # plain script
    from apps import AppRegistry  # type: ignore
    from files import FileBackend, norm  # type: ignore
    from system import ShellSettings, xdg_data_home  # type: ignore

ZONES = ("normal", "max", "left", "right", "tl", "tr", "bl", "br")
EXTERNAL_PLACE = "0,104,64,1048,640"  # x,y,w,h that leaves the 48px taskbar visible


class WindowObject(QObject):
    changed = Signal()
    titleChanged = Signal()
    stateChanged = Signal()
    minimizedChanged = Signal()
    focusedChanged = Signal()
    closingChanged = Signal()
    glidingChanged = Signal()
    argsChanged = Signal()
    minSizeChanged = Signal()
    received = Signal(object)
    shortcut = Signal(str)

    def __init__(self, win_id: int, app: dict, args: dict, parent=None):
        super().__init__(parent)
        self._win_id = win_id
        self._app_id = app["id"]
        self._app = app
        self._title = app["name"]
        self._args = dict(args or {})
        self._x, self._y, self._w, self._h = 0, 0, int(app.get("w", 640)), int(app.get("h", 400))
        self._state = "normal"
        self._minimized = False
        self._focused = False
        self._closing = False
        self._gliding = False
        self._z = 0
        self._tile = app.get("tile", "slate")
        self._icon = app.get("icon", "file")
        self.single = bool(app.get("single", False))
        self._minW = int(app.get("minW", 320))
        self._minH = int(app.get("minH", 200))

    # ---- properties ----
    # QML only sees declared Qt properties, not plain Python attributes.
    @Property(int, constant=True)
    def winId(self) -> int:  # noqa: N802
        return self._win_id

    @Property(str, constant=True)
    def appId(self) -> str:  # noqa: N802
        return self._app_id

    @Property(int, notify=minSizeChanged)
    def minW(self) -> int:  # noqa: N802
        return self._minW

    @Property(int, notify=minSizeChanged)
    def minH(self) -> int:  # noqa: N802
        return self._minH

    @Property(int, constant=True)
    def winIdProp(self) -> int:  # noqa: N802
        return self.winId

    @Property(str, constant=True)
    def appIdProp(self) -> str:  # noqa: N802
        return self.appId

    @Property(str, constant=True)
    def iconName(self) -> str:  # noqa: N802
        return self._icon

    @Property(str, constant=True)
    def tileName(self) -> str:  # noqa: N802
        return self._tile

    @Property(str, notify=titleChanged)
    def title(self) -> str:
        return self._title

    @Property(int, notify=changed)
    def x(self) -> int:
        return self._x

    @Property(int, notify=changed)
    def y(self) -> int:
        return self._y

    @Property(int, notify=changed)
    def w(self) -> int:
        return self._w

    @Property(int, notify=changed)
    def h(self) -> int:
        return self._h

    @Property(str, notify=stateChanged)
    def state(self) -> str:
        return self._state

    @Property(bool, notify=minimizedChanged)
    def minimized(self) -> bool:
        return self._minimized

    @Property(bool, notify=focusedChanged)
    def focused(self) -> bool:
        return self._focused

    @Property(bool, notify=closingChanged)
    def closing(self) -> bool:
        return self._closing

    @Property(bool, notify=glidingChanged)
    def gliding(self) -> bool:
        return self._gliding

    @Property(int, notify=changed)
    def z(self) -> int:
        return self._z

    @Property("QVariantMap", notify=argsChanged)
    def args(self) -> dict:
        return dict(self._args)

    @Property(bool, constant=True)
    def singleWindow(self) -> bool:  # noqa: N802
        return self.single

    # ---- updates ----
    def set_title(self, title: str) -> None:
        if title and title != self._title:
            self._title = title
            self.titleChanged.emit()

    def set_rect(self, x: int, y: int, w: int, h: int) -> None:
        x, y, w, h = int(x), int(y), max(1, int(w)), max(1, int(h))
        if (x, y, w, h) != (self._x, self._y, self._w, self._h):
            self._x, self._y, self._w, self._h = x, y, w, h
            self.changed.emit()

    def set_z(self, z: int) -> None:
        if z != self._z:
            self._z = z
            self.changed.emit()

    def set_state(self, state: str, gliding: bool = False) -> None:
        if state not in ZONES:
            return
        if gliding and state != self._state and not self._gliding:
            self._gliding = True
            self.glidingChanged.emit()
        changed = state != self._state
        self._state = state
        if changed:
            self.stateChanged.emit()
            self.changed.emit()

    def set_focused(self, on: bool) -> None:
        if bool(on) != self._focused:
            self._focused = bool(on)
            self.focusedChanged.emit()

    def set_minimized(self, on: bool) -> None:
        if bool(on) != self._minimized:
            self._minimized = bool(on)
            self.minimizedChanged.emit()

    def set_closing(self, on: bool) -> None:
        if bool(on) != self._closing:
            self._closing = bool(on)
            self.closingChanged.emit()

    def receive(self, args: dict) -> None:
        if args:
            self._args = dict(args)
            self.argsChanged.emit()
            self.received.emit(dict(args))

    @Slot(str)
    def setTitle(self, title: str) -> None:  # noqa: N802
        self.set_title(str(title or ""))

    @Slot()
    def markNormal(self) -> None:
        """Used when a snapped/maximised window is pulled free by dragging."""
        if self._state != "normal":
            self._state = "normal"
            self.stateChanged.emit()
            self.changed.emit()


class WindowModel(QAbstractListModel):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.items: list[WindowObject] = []

    def rowCount(self, parent=QModelIndex()) -> int:  # noqa: N802
        return 0 if parent.isValid() else len(self.items)

    def data(self, index, role=Qt.UserRole):
        if not index.isValid() or not (0 <= index.row() < len(self.items)):
            return None
        if role == Qt.UserRole:
            return self.items[index.row()]
        return None

    def roleNames(self):  # noqa: N802
        return {Qt.UserRole: b"win"}

    def add(self, win: WindowObject) -> None:
        n = len(self.items)
        self.beginInsertRows(QModelIndex(), n, n)
        self.items.append(win)
        self.endInsertRows()

    def remove(self, win: WindowObject) -> None:
        try:
            i = self.items.index(win)
        except ValueError:
            return
        self.beginRemoveRows(QModelIndex(), i, i)
        self.items.pop(i)
        self.endRemoveRows()


class WindowManager(QObject):
    changed = Signal()               # active / counts changed
    listChanged = Signal()
    externalChanged = Signal()
    snapZoneChanged = Signal()
    toastRequested = Signal(str)
    shortcutsRequested = Signal()
    focusRestored = Signal()         # shell focus returned to the active Slate window
    shellCommand = Signal(str)       # raise, lower, region

    def __init__(self, settings: ShellSettings, apps: AppRegistry, files: FileBackend, quick, ui=None, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.apps = apps
        self.files = files
        self.quick = quick
        self.ui = ui
        self.model = WindowModel(self)
        self._seq = 0
        self._z = 10
        self._active: WindowObject | None = None
        self._hidden: list[WindowObject] = []
        self._screen_w, self._screen_h = 1280, 800
        self._shell_win = 0
        self._external: list[dict] = []
        self._snap_zone = ""
        self._ext_timer = QTimer(self)
        self._ext_timer.timeout.connect(self._poll_external)
        self._ext_timer.start(2200)
        self.settings.changed.connect(self._settings_changed)

    # ------------------------------------------------------------------
    # screen + shell window
    # ------------------------------------------------------------------
    def set_screen(self, w: int, h: int) -> None:
        w, h = max(640, int(w)), max(360, int(h))
        if (w, h) != (self._screen_w, self._screen_h):
            self._screen_w, self._screen_h = w, h
            self.reflow()

    @Property(int)
    def areaW(self) -> int:
        return self._screen_w

    @Property(int)
    def areaH(self) -> int:
        return max(0, self._screen_h - 48)

    @Slot(int)
    def setShellWindowId(self, wid: int) -> None:  # noqa: N802
        self._shell_win = int(wid or 0)

    @Slot()
    def raiseShell(self) -> None:  # noqa: N802
        """Bring Slate above external windows so the taskbar can be reached."""
        self.shellCommand.emit("raise")
        # If an external app is focused, move the launcher target here.

    @Slot()
    def lowerShell(self) -> None:  # noqa: N802
        self.shellCommand.emit("lower")

    # ------------------------------------------------------------------
    # model helpers
    # ------------------------------------------------------------------
    @Property("QVariantList", notify=listChanged)
    def windows(self) -> list:
        return list(self.model.items)

    @Property(QObject, constant=True)
    def windowModel(self):  # noqa: N802
        return self.model

    @Property(str, notify=snapZoneChanged)
    def snapZone(self) -> str:  # noqa: N802
        return self._snap_zone

    @Slot(str)
    def setSnapZone(self, zone: str) -> None:  # noqa: N802
        zone = zone if zone in ZONES and zone != "normal" else ""
        if zone != self._snap_zone:
            self._snap_zone = zone
            self.snapZoneChanged.emit()

    @Property("QVariantList", notify=externalChanged)
    def externalWindows(self) -> list:
        return list(self._external)

    @Property(int, notify=changed)
    def activeId(self) -> int:
        return self._active.winId if self._active else 0

    @Property(str, notify=changed)
    def activeApp(self) -> str:
        return self._active.appId if self._active else ""

    @Property(bool, notify=changed)
    def anyNormal(self) -> bool:
        return any(not w.minimized and not w.closing for w in self.model.items)

    def _of(self, app_id: str) -> list[WindowObject]:
        return [w for w in self.model.items if w.appId == app_id]

    @Slot(str, result=int)
    def countFor(self, app_id: str) -> int:  # noqa: N802
        return len(self._of(app_id))

    @Slot(str, result=bool)
    def isFocusedApp(self, app_id: str) -> bool:  # noqa: N802
        return self._active is not None and self._active.appId == app_id and not self._active.minimized

    @Slot(str, result=bool)
    def isRunning(self, app_id: str) -> bool:  # noqa: N802
        return bool(self._of(app_id)) or any(e["appId"] == app_id for e in self._external)

    @Slot(int, result=str)
    def titleForId(self, win_id: int) -> str:  # noqa: N802
        w = self._find(win_id)
        return w.title if w else ""

    def _find(self, win_id: int) -> WindowObject | None:
        for w in self.model.items:
            if w.winId == int(win_id):
                return w
        return None

    # ------------------------------------------------------------------
    # geometry
    # ------------------------------------------------------------------
    def rect_for(self, zone: str) -> tuple[int, int, int, int]:
        w, h = self.areaW, self.areaH
        hw, hh = round(w / 2), round(h / 2)
        return {
            "max": (0, 0, w, h), "left": (0, 0, hw, h), "right": (hw, 0, w - hw, h),
            "tl": (0, 0, hw, hh), "tr": (hw, 0, w - hw, hh),
            "bl": (0, hh, hw, h - hh), "br": (hw, hh, w - hw, h - hh),
        }.get(zone, (0, 0, w, h))

    def _apply(self, win: WindowObject) -> None:
        if win.state == "normal":
            r = (win.x, win.y, win.w, win.h)
        else:
            r = self.rect_for(win.state)
        win.set_rect(*r)

    def _glide(self, win: WindowObject, zone: str, animate: bool = True) -> None:
        win.set_state(zone, gliding=bool(animate and self.settings.motion_enabled))
        self._apply(win)
        if win._gliding:
            def finish():
                if win._gliding:
                    win._gliding = False
                    win.glidingChanged.emit()
            QTimer.singleShot(270, finish)

    @Slot(int)
    def toggleMax(self, win_id: int) -> None:  # noqa: N802
        w = self._find(win_id)
        if w:
            self._focus(w, False)
            self._glide(w, "normal" if w.state == "max" else "max")

    @Slot(int)
    def restore(self, win_id: int) -> None:
        w = self._find(win_id)
        if w:
            self._glide(w, "normal")

    @Slot(int, str)
    def snap(self, win_id: int, zone: str) -> None:  # noqa: N802
        w = self._find(win_id)
        if w and zone in ZONES:
            self._focus(w, False)
            self._glide(w, zone)

    @Slot(int, int, int, int, int)
    def setRect(self, win_id: int, x: int, y: int, w: int, h: int) -> None:  # noqa: N802
        win = self._find(win_id)
        if win is None:
            return
        win.set_rect(x, y, w, h)

    @Slot(int, int, int, int, int)
    def dragTo(self, win_id: int, x: int, y: int, w: int, h: int) -> None:  # noqa: N802
        win = self._find(win_id)
        if win is None:
            return
        a_w, a_h = self.areaW, self.areaH
        x = max(80 - w, min(x, a_w - 80))
        y = max(0, min(y, a_h - 32))
        win.set_rect(x, y, w, h)

    @Slot(int)
    def zoneAt(self, win_id: int) -> str:  # noqa: N802
        """Return the snap zone for the current pointer position."""
        win = self._find(win_id)
        if win is None:
            return ""
        # QCursor is not available in QML; the frame passes pointer position
        # through zoneFor() instead.  Kept for API symmetry.
        return ""

    @Slot(int, float, float, result=str)
    def zoneFor(self, win_id: int, gx: float, gy: float) -> str:  # noqa: N802
        w, h, edge, corner = self.areaW, self.areaH, 8, 64
        x, y = float(gx), float(gy)
        L, R, T = x <= edge, x >= w - edge, y <= edge
        B = y >= h - edge
        if (L and y < corner) or (T and x < corner):
            return "tl"
        if (R and y < corner) or (T and x > w - corner):
            return "tr"
        if L and y > h - corner:
            return "bl"
        if R and y > h - corner:
            return "br"
        if L:
            return "left"
        if R:
            return "right"
        if T:
            return "max"
        return ""

    @Slot(int, float, float, float, float, str)
    def finishDrag(self, win_id: int, gx: float, gy: float, gx2: float, gy2: float) -> None:  # noqa: N802
        win = self._find(win_id)
        if win is None:
            return
        self.setSnapZone("")
        zone = self.zoneFor(win_id, gx2, gy2)
        if zone:
            win.set_rect(win.x, max(24, min(win.y, max(24, self.areaH - win.h))), win.w, win.h)
            self._glide(win, zone)

    @Slot(int, float, float)
    def requestWindowMenu(self, win_id: int, x: float, y: float) -> None:  # noqa: N802
        w = self._find(win_id)
        if w is None or self.ui is None:
            return
        self._focus(w, False)
        arg = str(w.winId)
        items = [
            {"label": "Minimize", "icon": "min", "key": "Alt+M", "action": "win:minimize", "arg": arg},
            {"label": "Restore" if w.state != "normal" else "Maximize",
             "icon": "restore" if w.state != "normal" else "max",
             "action": "win:restore" if w.state != "normal" else "win:togglemax", "arg": arg},
            {"label": "Snap left", "key": "Alt+←", "action": "win:snapleft", "arg": arg},
            {"label": "Snap right", "key": "Alt+→", "action": "win:snapright", "arg": arg},
            "-",
            {"label": "Close window", "icon": "close", "key": "Alt+W", "action": "win:close", "arg": arg},
        ]
        self.ui.openMenu(x, y, items)

    @Slot(int)
    def reflow(self) -> None:
        a_w, a_h = self.areaW, self.areaH
        for w in self.model.items:
            x, y, ww, hh = w.x, w.y, w.w, w.h
            ww = min(ww, a_w)
            hh = min(hh, a_h)
            x = max(0, min(x, max(0, a_w - ww)))
            y = max(0, min(y, max(0, a_h - hh)))
            if w.state == "normal":
                w.set_rect(x, y, ww, hh)
            else:
                w.set_rect(*self.rect_for(w.state))

    # ------------------------------------------------------------------
    # open / close / focus
    # ------------------------------------------------------------------
    @Slot(str)
    @Slot(str, "QVariantMap")
    def open(self, app_id: str, args=None) -> None:  # noqa: N802
        args = dict(args or {})
        # Slate's built-in terminal cannot take keyboard input; use the real one.
        if app_id == "terminal" and shutil.which("xfce4-terminal"):
            app_id = "xfce4-terminal"
            folder = str(args.pop("path", ""))
            app = self.apps.app(app_id)
            if app and os.path.isdir(folder):
                app = dict(app, args=[f"--working-directory={folder}"])
            if app:
                self._launch_external(app, [])
                return
        app = self.apps.app(app_id)
        if not app:
            self.toastRequested.emit("That app is not installed.")
            return
        if not self.apps.is_builtin(app_id):
            extra_args = []
            if args.get("path"):
                extra_args.append(str(args["path"]))
            self._launch_external(app, extra_args)
            return
        wins = self._of(app_id)
        if app.get("single") and wins:
            w = wins[0]
            self._focus(w, True)
            w.receive(args)
            return
        a_w, a_h = self.areaW, self.areaH
        n = self._seq % 6
        self._seq += 1
        wid = self._seq
        ww = min(int(app.get("w", 640)), a_w - 16)
        hh = min(int(app.get("h", 400)), a_h - 16)
        x = max(0, min(round((a_w - ww) / 2 / 4) * 4 + n * 24 - 24, a_w - ww))
        y = max(0, min(round((a_h - hh) / 3 / 4) * 4 + n * 24, a_h - hh))
        win = WindowObject(wid, app, args, self)
        win.set_rect(x, y, ww, hh)
        self.model.add(win)
        self.listChanged.emit()
        self._focus(win, True)

    def _launch_external(self, app: dict, extra: list[str]) -> None:
        cmd = app.get("command", "")
        args = [str(x) for x in app.get("args", [])] + extra
        if shutil.which(cmd) is None:
            self.toastRequested.emit(f"{app.get('name', cmd)} is not installed.")
            return
        if app.get("id") in ("chatgpt", "claude"):
            args.insert(0, f"--class={app.get('class', 'SlateWebApp')}")
        if app.get("id") in ("chromium", "chatgpt", "claude"):
            if not any(a.startswith("--window-size") for a in args):
                args += ["--window-size=1064,656", "--window-position=108,12"]
            if not any(a.startswith("--user-data-dir") for a in args) and app.get("id") != "chromium":
                # Distinct profile per web app keeps logins separate and still real.
                prof = xdg_data_home() / "slate-shell" / "webapps" / app.get("id", "web")
                prof.mkdir(parents=True, exist_ok=True)
                args.append(f"--user-data-dir={prof}")
        try:
            ok, _pid = QProcess.startDetached(cmd, args)
        except Exception as exc:
            ok = False
            print(f"[slate] launch failed: {exc}", file=sys.stderr)
        if not ok:
            self.toastRequested.emit(f"Could not launch {app.get('name', cmd)}.")
            return
        QTimer.singleShot(1800, lambda a=app: self._place_external(a))
        QTimer.singleShot(3500, self._poll_external)

    def _place_external(self, app: dict) -> None:
        if not shutil.which("wmctrl"):
            return
        cls = str(app.get("class", "")).lower()
        if not cls:
            return
        for e in self._external_windows():
            if e["cls"].lower() == cls or cls in e["cls"].lower():
                try:
                    subprocess.run(["wmctrl", "-i", "-r", e["wid"], "-e", EXTERNAL_PLACE],
                                   capture_output=True, timeout=3)
                except Exception:
                    pass

    # ------------------------------------------------------------------
    # external window tracking
    # ------------------------------------------------------------------
    def _external_windows(self) -> list[dict]:
        if not shutil.which("wmctrl"):
            return []
        try:
            p = subprocess.run(["wmctrl", "-lx"], capture_output=True, text=True, timeout=2.5, errors="replace")
        except Exception:
            return []
        out = []
        shell = f"0x{self._shell_win:08x}".lower() if self._shell_win else ""
        for line in (p.stdout or "").splitlines():
            parts = line.split(None, 4)
            if len(parts) < 5:
                continue
            wid = parts[0].lower()
            if shell and wid == shell:
                continue
            cls_full = parts[2]
            cls = cls_full.split(".")[-1] if "." in cls_full else cls_full
            title = parts[4].strip()
            if not title or cls.lower() in ("slate", "slate-shell"):
                continue
            out.append({"wid": wid, "cls": cls, "title": title})
        return out

    def _app_for_class(self, cls: str) -> str:
        low = cls.lower()
        for a in self.apps.external:
            if str(a.get("class", "")).lower() == low:
                return a["id"]
        return ""

    def _poll_external(self) -> None:
        wins = self._external_windows()
        # Only apps that Slate knows about become taskbar entries.
        entries = []
        for e in wins:
            app_id = self._app_for_class(e["cls"])
            if not app_id:
                continue
            # Chromium web-app windows all report class Chromium in some setups;
            # use the window title as a secondary signal only when classes collide.
            entries.append({"wid": e["wid"], "appId": app_id, "title": e["title"], "class": e["cls"]})
        if entries == self._external:
            return
        self._external = entries
        self.externalChanged.emit()
        self.changed.emit()

    @Slot(str)
    def externalAction(self, wid: str) -> None:  # noqa: N802
        """Activate (or minimise when already active) an external window."""
        if not wid or not shutil.which("wmctrl"):
            return
        try:
            cur = subprocess.run(["xdotool", "getactivewindow"], capture_output=True, text=True, timeout=1.5, errors="replace")
            if cur.returncode == 0 and cur.stdout.strip().lower() in (wid.lower(), str(int(wid, 16))):
                subprocess.run(["wmctrl", "-i", "-r", wid, "-b", "add,hidden"], capture_output=True, timeout=2)
                self.raiseShell()
                return
        except Exception:
            pass
        subprocess.run(["wmctrl", "-i", "-a", wid], capture_output=True, timeout=2)
        self.lowerShell()

    @Slot(str)
    def closeExternal(self, wid: str) -> None:  # noqa: N802
        if wid and shutil.which("wmctrl"):
            subprocess.run(["wmctrl", "-i", "-c", wid], capture_output=True, timeout=2)
            QTimer.singleShot(700, self._poll_external)

    @Slot(str)
    def minimizeExternal(self, wid: str) -> None:  # noqa: N802
        if wid and shutil.which("wmctrl"):
            subprocess.run(["wmctrl", "-i", "-r", wid, "-b", "add,hidden"], capture_output=True, timeout=2)

    # ------------------------------------------------------------------
    # focus
    # ------------------------------------------------------------------
    def _focus(self, win: WindowObject, dom: bool = True) -> None:
        if win not in self.model.items:
            return
        if win.minimized:
            win.set_minimized(False)
            if win in self._hidden:
                self._hidden.remove(win)
        if self._active is not win:
            self._z += 1
            win.set_z(self._z)
            self._active = win
            for other in self.model.items:
                other.set_focused(other is win)
            self.changed.emit()
        if dom:
            self.shellCommand.emit("raise")
        self._last_focus = time.monotonic()

    @Slot(int)
    def focus(self, win_id: int) -> None:
        w = self._find(win_id)
        if w:
            self._focus(w, True)

    @Slot()
    def restoreFocus(self) -> None:  # noqa: N802
        if self._active is not None:
            self._focus(self._active, True)
        elif self.model.items:
            self._focusTop()
        self.shellCommand.emit("raise")
        self.focusRestored.emit()

    def _focusTop(self) -> None:
        top = None
        for w in self.model.items:
            if not w.minimized and not w.closing and (top is None or w.z > top.z):
                top = w
        if top is not None:
            self._focus(top, True)
        else:
            self.blur()

    @Slot()
    def blur(self) -> None:  # noqa: N802
        if self._active is not None:
            self._active = None
            for w in self.model.items:
                w.set_focused(False)
            self.changed.emit()

    @Slot(int)
    def minimize(self, win_id: int) -> None:
        w = self._find(win_id)
        if w is None or w.minimized:
            return
        w.set_minimized(True)
        w.set_focused(False)
        if self._active is w:
            self._active = None
            self.changed.emit()
        self._focusTop()

    @Slot(int)
    def toggleMinimize(self, win_id: int) -> None:  # noqa: N802
        w = self._find(win_id)
        if w is None:
            return
        if w.minimized or self._active is not w:
            self._focus(w, True)
        else:
            self.minimize(win_id)

    @Slot(int)
    def close(self, win_id: int) -> None:
        w = self._find(win_id)
        if w is None or w.closing:
            return
        if self._active is w:
            w.set_focused(False)
            self._active = None
        w.set_closing(True)
        self.changed.emit()

        def finish():
            if w not in self.model.items:
                return
            self.model.remove(w)
            self.listChanged.emit()
            if self._active is None:
                self._focusTop()
            self.changed.emit()
            w.deleteLater()
        QTimer.singleShot(150 if not w.minimized else 0, finish)

    @Slot()
    def closeActive(self) -> None:  # noqa: N802
        if self._active is not None:
            self.close(self._active.winId)

    @Slot(int)
    def cycle(self, direction: int = 1) -> None:
        wins = [w for w in self.model.items if not w.closing]
        if not wins:
            return
        i = wins.index(self._active) if self._active in wins else -1
        self._focus(wins[(i + direction + len(wins)) % len(wins)], True)

    @Slot()
    def showDesktop(self) -> None:  # noqa: N802
        open_wins = [w for w in self.model.items if not w.minimized and not w.closing]
        if open_wins:
            self._hidden = open_wins
            for w in open_wins:
                w.set_minimized(True)
                w.set_focused(False)
            self._active = None
            self.changed.emit()
        else:
            targets = [w for w in (self._hidden or list(self.model.items)) if w in self.model.items and not w.closing]
            self._hidden = []
            if targets:
                self._focus(max(targets, key=lambda w: w.z), True)

    # ------------------------------------------------------------------
    # taskbar clicks
    # ------------------------------------------------------------------
    @Slot(str)
    def taskClick(self, app_id: str) -> None:
        wins = self._of(app_id)
        ext = [e for e in self._external if e["appId"] == app_id]
        if not wins and not ext:
            self.open(app_id)
            return
        if len(wins) == 1 and not ext:
            w = wins[0]
            if self._active is w and not w.minimized:
                self.minimize(w.winId)
            else:
                self._focus(w, True)
            return
        if not wins and len(ext) == 1:
            self.externalAction(ext[0]["wid"])
            return
        # Several windows: show a chooser menu at the taskbar button.
        items = []
        for w in wins:
            items.append({"label": w.title + (" (minimized)" if w.minimized else ""), "icon": w.iconName,
                          "checked": self._active is w, "action": "task:focus", "arg": str(w.winId)})
        for e in ext:
            items.append({"label": e["title"], "icon": "browser",
                          "action": "task:extfocus", "arg": e["wid"]})
        self.ui.openMenuFromTaskbar(app_id, items)

    @Slot(str)
    def taskMenu(self, app_id: str) -> None:  # noqa: N802
        app = self.apps.app(app_id)
        if not app or self.ui is None:
            return
        wins = self._of(app_id)
        ext = [e for e in self._external if e["appId"] == app_id]
        pinned = app_id in list(self.settings.pins)
        items = []
        if self.apps.is_builtin(app_id):
            items.append({"label": "Show window" if (app.get("single") and wins) else "New window" if wins else "Open",
                          "icon": app_id, "action": "task:open", "arg": app_id})
        else:
            items.append({"label": "New window", "icon": app_id, "action": "task:open", "arg": app_id})
        for w in wins:
            items.append({"label": w.title, "icon": w.iconName, "checked": self._active is w,
                          "action": "task:focus", "arg": str(w.winId)})
        for e in ext:
            items.append({"label": e["title"], "icon": "browser", "action": "task:extfocus", "arg": e["wid"]})
        items.append("-")
        items.append({"label": "Unpin from taskbar" if pinned else "Pin to taskbar",
                      "action": "task:pin", "arg": app_id})
        total = len(wins) + len(ext)
        if total:
            items.append({"label": "Close all windows" if total > 1 else "Close window", "icon": "close",
                          "action": "task:closeapp", "arg": app_id})
        self.ui.openMenuFromTaskbar(app_id, items)

    @Slot(str, str)
    def runMenuAction(self, action: str, arg: str) -> None:  # noqa: N802
        """Taskbar chooser/context menu commands (routed from ui.menuAction)."""
        if action == "task:open":
            self.open(arg)
        elif action == "task:focus":
            try:
                w = self._find(int(arg))
            except ValueError:
                w = None
            if w is not None:
                self._focus(w, True)
        elif action == "task:extfocus":
            self.externalAction(arg)
        elif action == "task:pin":
            self._togglePin(arg, arg in list(self.settings.pins))
        elif action == "task:closeapp":
            self._closeApp(arg)

    def _togglePin(self, app_id: str, pinned: bool) -> None:  # noqa: N802
        pins = list(self.settings.pins)
        if pinned:
            pins = [p for p in pins if p != app_id]
        elif app_id not in pins:
            pins.append(app_id)
        self.settings.set("pins", pins)

    def _closeApp(self, app_id: str) -> None:
        for w in list(self._of(app_id)):
            self.close(w.winId)
        for e in list(self._external):
            if e["appId"] == app_id:
                self.closeExternal(e["wid"])
        # Unpinned apps leave the taskbar by themselves once their last window
        # is gone; pinned apps stay, exactly like the prototype.

    # ------------------------------------------------------------------
    # shortcuts
    # ------------------------------------------------------------------
    def handleShortcut(self, action: str) -> None:
        if action == "launcher":
            if self.ui is not None:
                self.ui.togglePopover("launcher")
            self.shellCommand.emit("raise")
            return
        if action == "cycle":
            self.cycle(1)
            return
        if action == "cycleback":
            self.cycle(-1)
            return
        if action == "showdesktop":
            self.showDesktop()
            return
        if action == "shortcuts":
            self.open("settings", {"page": "keyboard"})
            return
        if action.startswith("pin:"):
            try:
                idx = int(action.split(":", 1)[1]) - 1
            except ValueError:
                return
            pins = [p for p in self.settings.pins if self.apps.app(p)]
            if 0 <= idx < len(pins):
                app_id = pins[idx]
                wins = self._of(app_id)
                if wins:
                    self._focus(wins[-1], True)
                else:
                    self.open(app_id)
            return
        w = self._active
        if w is None:
            return
        if action == "close":
            self.close(w.winId)
        elif action == "minimize":
            self.minimize(w.winId)
        elif action == "max":
            self.snap(w.winId, "max")
        elif action == "minimizedown":
            if w.state == "normal":
                self.minimize(w.winId)
            else:
                self.restore(w.winId)
        elif action == "snapleft":
            self.snap(w.winId, "left")
        elif action == "snapright":
            self.snap(w.winId, "right")
        elif action == "new":
            w.shortcut.emit("new")

    # ------------------------------------------------------------------
    # settings reactions
    # ------------------------------------------------------------------
    def _settings_changed(self, key: str) -> None:
        if key in ("still", "saver", "theme", "accent"):
            self.changed.emit()
        if key == "pins":
            self.listChanged.emit()

    @Slot(str, result=str)
    def appName(self, app_id: str) -> str:
        a = self.apps.app(app_id)
        return a["name"] if a else app_id
