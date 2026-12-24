"""Overlay controller: popovers, menus, toast, snap preview and cover."""
from __future__ import annotations

from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot

try:
    from .quicksettings import QuickSettings
    from .system import SystemBridge
except ImportError:
    from quicksettings import QuickSettings  # type: ignore
    from system import SystemBridge  # type: ignore


class UiController(QObject):
    overlayChanged = Signal()
    menuChanged = Signal()
    menuAction = Signal(str, str)
    taskMenuRequested = Signal(str, "QVariantList")
    toastChanged = Signal()
    coverChanged = Signal()
    screenChanged = Signal()

    def __init__(self, quick: QuickSettings, system: SystemBridge, parent=None):
        super().__init__(parent)
        self.quick = quick
        self.system = system
        self.wm = None
        self._overlay = "none"
        self._menu_open = False
        self._menu_items: list[dict] = []
        self._menu_raw: list = []
        self._menu_x = 0
        self._menu_y = 0
        self._toast_text = ""
        self._toast_seq = 0
        self._toast_visible = False
        self._toast_timer = QTimer(self)
        self._toast_timer.setSingleShot(True)
        self._toast_timer.timeout.connect(self.hideToast)
        self._cover_visible = False
        self._cover_mode = "none"
        self._screen_w = 1280
        self._screen_h = 800
        self._power_pending = ""
        self._power_timer = QTimer(self)
        self._power_timer.setSingleShot(True)
        self._power_timer.timeout.connect(self._run_power)
        system.powerFailed.connect(self._power_failed)

    def attach_wm(self, wm) -> None:
        self.wm = wm

    # ---------- screen ----------
    @Property(int, notify=screenChanged)
    def screenW(self) -> int:
        return self._screen_w

    @Property(int, notify=screenChanged)
    def screenH(self) -> int:
        return self._screen_h

    @Property(int, constant=True)
    def taskbarH(self) -> int:
        return 48

    @Property(int, notify=screenChanged)
    def areaH(self) -> int:
        return max(0, self._screen_h - 48)

    def update_screen(self, w: int, h: int) -> None:
        if (w, h) != (self._screen_w, self._screen_h):
            self._screen_w, self._screen_h = w, h
            self.screenChanged.emit()

    # ---------- popovers ----------
    @Property(str, notify=overlayChanged)
    def overlayType(self) -> str:
        return self._overlay

    @Property(bool, notify=overlayChanged)
    def overlayVisible(self) -> bool:
        return self._overlay != "none"

    def _close_overlay(self, restore: bool) -> None:
        if self._overlay != "none":
            self._overlay = "none"
            self.overlayChanged.emit()
        if restore and self.wm is not None:
            self.wm.restoreFocus()

    @Slot()
    def closePopover(self) -> None:  # noqa: N802
        self._close_overlay(True)

    @Slot(str)
    def togglePopover(self, kind: str) -> None:  # noqa: N802
        if kind not in ("launcher", "net", "vol", "bat", "cal"):
            return
        was = self._overlay
        self.closeMenu(False)
        self.hideToast()
        if kind == "cal":
            self.quick.calendarReset()
        if was == kind:
            self._close_overlay(True)
            return
        if was == "none":
            # opened from taskbar: no focus restoration wanted
            pass
        self._overlay = kind
        self.overlayChanged.emit()
        if kind == "net":
            self.quick.refreshWifi(False)
        elif kind == "vol":
            self.quick.refreshAudio()
        elif kind == "bat":
            self.quick.refreshBattery()

    @Slot()
    def openLauncher(self) -> None:  # noqa: N802
        if self._overlay == "launcher":
            self.togglePopover("launcher")
        else:
            self.togglePopover("launcher")

    @Slot()
    def openNetwork(self) -> None:  # noqa: N802
        if self._overlay != "net":
            self.togglePopover("net")

    @Slot()
    def openSound(self) -> None:  # noqa: N802
        if self._overlay != "vol":
            self.togglePopover("vol")

    @Slot()
    def openBattery(self) -> None:  # noqa: N802
        if self._overlay != "bat":
            self.togglePopover("bat")

    @Slot()
    def openCalendar(self) -> None:  # noqa: N802
        if self._overlay != "cal":
            self.togglePopover("cal")

    # ---------- menus ----------
    @Property(bool, notify=menuChanged)
    def menuOpen(self) -> bool:
        return self._menu_open

    @Property("QVariantList", notify=menuChanged)
    def menuItems(self) -> list:
        out = []
        for it in self._menu_items:
            out.append({k: v for k, v in it.items() if k != "run"})
        return out

    @Property(int, notify=menuChanged)
    def menuX(self) -> int:
        return self._menu_x

    @Property(int, notify=menuChanged)
    def menuY(self) -> int:
        return self._menu_y

    @Slot(float, float, "QVariantList")
    def openMenu(self, x: float, y: float, items) -> None:  # noqa: N802
        self.closeMenu(False)
        self._close_overlay(False)
        self.hideToast()
        clean, raw = [], []
        for it in items or []:
            if isinstance(it, str):
                if it == "-":
                    clean.append({"separator": True, "label": "", "icon": "", "key": "", "checked": False,
                                  "disabled": False, "action": "", "arg": "", "hasAction": False})
                    raw.append(None)
                continue
            if not isinstance(it, dict):
                continue
            if it.get("separator"):
                clean.append({"separator": True, "label": "", "icon": "", "key": "", "checked": False,
                              "disabled": False, "action": "", "arg": "", "hasAction": False})
                raw.append(None)
                continue
            clean.append({
                "separator": False, "label": str(it.get("label", "")), "icon": str(it.get("icon", "") or ""),
                "key": str(it.get("key", "") or ""), "checked": bool(it.get("checked", False)),
                "disabled": bool(it.get("disabled", False)),
                "action": str(it.get("action", "") or ""), "arg": str(it.get("arg", "") or ""),
                "hasAction": bool(it.get("action") or it.get("run") is not None),
            })
            raw.append(it)
        self._menu_items = clean
        self._menu_raw = raw
        self._menu_x, self._menu_y = int(round(x)), int(round(y))
        self._menu_open = True
        self.menuChanged.emit()

    @Slot()
    def closeMenu(self, refocus: bool = False) -> None:  # noqa: N802
        if not self._menu_open:
            return
        self._menu_open = False
        self._menu_items = []
        self._menu_raw = []
        self.menuChanged.emit()
        if refocus and self.wm is not None:
            self.wm.restoreFocus()

    @Slot(int)
    def activateMenuItem(self, index: int) -> None:  # noqa: N802
        if not self._menu_open or index < 0 or index >= len(self._menu_raw):
            return
        it = self._menu_raw[index]
        if it is None or self._menu_items[index].get("disabled"):
            return
        self.closeMenu(False)
        run = it.get("run")
        try:
            if run is not None:
                if callable(run):
                    run()
                elif hasattr(run, "call"):
                    try:
                        run.call([])
                    except TypeError:
                        run.call(self)
            elif it.get("action"):
                self.menuAction.emit(str(it.get("action")), str(it.get("arg", "") or ""))
        except Exception as exc:
            print(f"[slate] menu action failed: {exc}")
        if self.wm is not None and not self._menu_open and self._overlay == "none" and run is not None:
            self.wm.restoreFocus()

    @Slot(str, "QVariantList")
    def openMenuFromTaskbar(self, app_id: str, items) -> None:  # noqa: N802
        """Called by the window manager when a taskbar button has several windows."""
        self.taskMenuRequested.emit(app_id, list(items or []))

    # ---------- toast ----------
    @Property(str, notify=toastChanged)
    def toastText(self) -> str:
        return self._toast_text

    @Property(bool, notify=toastChanged)
    def toastVisible(self) -> bool:
        return self._toast_visible

    @Property(int, notify=toastChanged)
    def toastSeq(self) -> int:
        return self._toast_seq

    @Slot(str)
    def showToast(self, msg: str) -> None:  # noqa: N802
        msg = str(msg or "")
        if not msg:
            return
        self._toast_text = msg
        self._toast_visible = True
        self._toast_seq += 1
        self._toast_timer.start(2600)
        self.toastChanged.emit()

    @Slot()
    def hideToast(self) -> None:  # noqa: N802
        self._toast_timer.stop()
        if self._toast_visible:
            self._toast_visible = False
            self.toastChanged.emit()

    # ---------- cover / power ----------
    @Property(bool, notify=coverChanged)
    def coverVisible(self) -> bool:
        return self._cover_visible

    @Property(str, notify=coverChanged)
    def coverMode(self) -> str:
        return self._cover_mode

    @Slot(str)
    def startPower(self, action: str) -> None:  # noqa: N802
        if action not in ("restart", "shutdown"):
            return
        self.closeMenu(False)
        self._close_overlay(False)
        self.hideToast()
        self._cover_mode = action
        self._cover_visible = True
        self._power_pending = action
        self.coverChanged.emit()
        delay = 1200 if action == "restart" else 900
        self._power_timer.start(delay)

    @Slot()
    def _run_power(self) -> None:
        action = self._power_pending
        if action:
            self.system.power(action)

    @Slot(str)
    def _power_failed(self, msg: str) -> None:
        self._power_pending = ""
        self._power_timer.stop()
        self._cover_visible = False
        self.coverChanged.emit()
        self.showToast(msg or "The power action failed.")

    @Slot()
    def cancelCover(self) -> None:  # noqa: N802
        """Cancel a power action that has not reached logind yet.

        The real ``systemctl reboot``/``poweroff`` runs after a short cover
        delay so the transition is visible.  Clicking "Start up" before that
        fires cancels the pending request; once it has fired this does nothing.
        """
        if not self._cover_visible:
            return
        if not self._power_timer.isActive():
            # systemctl is already running; a real shutdown cannot be undone here.
            self.showToast("Shutting down…")
            return
        self._power_timer.stop()
        self._power_pending = ""
        self._cover_visible = False
        self.coverChanged.emit()
        if self.wm is not None:
            self.wm.restoreFocus()
