"""Taskbar state: pinned + running apps, tray icons and the clock."""
from __future__ import annotations

import datetime as dt

from PySide6.QtCore import Property, QObject, QTime, QTimer, Signal, Slot

try:
    from .apps import AppRegistry
    from .quicksettings import QuickSettings
    from .system import ShellSettings
except ImportError:
    from apps import AppRegistry  # type: ignore
    from quicksettings import QuickSettings  # type: ignore
    from system import ShellSettings  # type: ignore

MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
WD = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]


class TaskbarBridge(QObject):
    itemsChanged = Signal()
    clockChanged = Signal()

    def __init__(self, settings: ShellSettings, apps: AppRegistry, quick: QuickSettings, wm, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.apps = apps
        self.quick = quick
        self.wm = wm
        settings.pinsChanged.connect(self.itemsChanged)
        if wm is not None:
            wm.listChanged.connect(self.itemsChanged)
            wm.changed.connect(self.itemsChanged)
            wm.externalChanged.connect(self.itemsChanged)
        quick.audioChanged.connect(self.clockChanged)
        quick.wifiStateChanged.connect(self.clockChanged)
        quick.batteryChanged.connect(self.clockChanged)
        self._timer = QTimer(self)
        self._timer.timeout.connect(self._tick)
        self._timer.start(1000)
        self._last_day = dt.date.today()

    def _tick(self) -> None:
        self.clockChanged.emit()
        today = dt.date.today()
        if today != self._last_day:
            self._last_day = today
            self.quick.calendarTick()

    # ------------------------------------------------------------------
    @Property("QVariantList", notify=itemsChanged)
    def items(self) -> list:
        pins = [p for p in list(self.settings.pins) if self.apps.app(p)] if self.settings.pins is not None else []
        running: list[str] = []
        if self.wm is not None:
            for w in self.wm.model.items:
                if not w.closing and w.appId not in running:
                    running.append(w.appId)
            for e in self.wm.externalWindows:
                if e["appId"] not in running:
                    running.append(e["appId"])
        ids = list(dict.fromkeys(pins + running))
        out = []
        for app_id in ids:
            a = self.apps.app(app_id)
            if not a:
                continue
            wins = [w for w in (self.wm.model.items if self.wm is not None else []) if w.appId == app_id and not w.closing]
            ext = [e for e in (self.wm.externalWindows if self.wm is not None else []) if e["appId"] == app_id]
            out.append({
                "id": app_id, "name": a["name"], "icon": a.get("icon", "file"), "tile": a.get("tile", "slate"),
                "pinned": app_id in pins, "running": bool(wins or ext), "focused": bool(wins and self.wm.activeApp == app_id),
                "count": len(wins) + len(ext), "builtin": self.apps.is_builtin(app_id),
            })
        return out

    @Slot(result=str)
    def clockTime(self) -> str:
        t = QTime.currentTime()
        s = self.settings
        if bool(s.clock24):
            fmt = "HH:mm:ss" if s.seconds else "HH:mm"
            return t.toString(fmt)
        fmt = "h:mm:ss AP" if s.seconds else "h:mm AP"
        return t.toString(fmt)

    @Slot(result=str)
    def clockDate(self) -> str:
        d = dt.date.today()
        return f"{WD[d.weekday()][:3]} {d.day} {MON[d.month - 1]}"

    @Property(str, notify=clockChanged)
    def clockTimeProp(self) -> str:  # noqa: N802
        return self.clockTime()

    @Property(str, notify=clockChanged)
    def clockDateProp(self) -> str:  # noqa: N802
        return self.clockDate()

    @Property(str, notify=clockChanged)
    def volumeIcon(self) -> str:
        if bool(self.quick.muted) or int(self.quick.volume) == 0:
            return "mute"
        return "vol1" if int(self.quick.volume) < 50 else "vol"

    @Property(str, notify=clockChanged)
    def networkIcon(self) -> str:
        return "wifi" if self.quick.wifiEnabled else "wifioff"

    @Property(str, notify=clockChanged)
    def netTitle(self) -> str:
        if self.quick.wifiEnabled:
            name = self.quick.networkName
            return "Connected to " + name if name else "Wi-Fi on"
        return "Wi-Fi off"

    @Property(str, notify=clockChanged)
    def volTitle(self) -> str:
        if self.quick.muted:
            return "Muted"
        return f"Volume {self.quick.volume}%"

    @Property(str, notify=clockChanged)
    def batTitle(self) -> str:
        if self.quick.batteryPresent:
            return f"Battery {self.quick.batteryPercent}%"
        return "No battery"
