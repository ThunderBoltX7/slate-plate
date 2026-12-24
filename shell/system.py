"""Core Slate desktop backend: persistent settings, session info and power."""
from __future__ import annotations

import getpass
import json
import os
import platform
try:
    import pwd
except ImportError:  # non-POSIX development hosts
    pwd = None  # type: ignore
import shutil
import socket
import subprocess
import sys
from pathlib import Path

from PySide6.QtCore import Property, QObject, QProcess, QUrl, Signal, Slot
from PySide6.QtGui import QGuiApplication

APP_VERSION = "4.1.3"
SHELL_DIR = Path(__file__).resolve().parent
CONFIG_PATH = SHELL_DIR / "config.json"


def load_config() -> dict:
    try:
        return json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
    except Exception:
        return {"defaults": {}, "builtinApps": [], "externalApps": [], "fileAssociations": {}}


def xdg_config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def xdg_data_home() -> Path:
    return Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share"))


def xdg_runtime_dir() -> Path:
    p = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
    return p


def settings_file() -> Path:
    return xdg_config_home() / "slate-shell" / "settings.json"


class ShellSettings(QObject):
    changed = Signal(str)
    themeChanged = Signal()
    accentChanged = Signal()
    wallChanged = Signal()
    iconsChanged = Signal()
    clock24Changed = Signal()
    secondsChanged = Signal()
    showDateChanged = Signal()
    volumeChanged = Signal()
    mutedChanged = Signal()
    saverChanged = Signal()
    stillChanged = Signal()
    pinsChanged = Signal()
    deskPinsChanged = Signal()
    clockChanged = Signal()

    _PROPS = {
        "theme": ("str", "themeChanged"), "accent": ("str", "accentChanged"), "wall": ("str", "wallChanged"),
        "icons": ("bool", "iconsChanged"), "clock24": ("bool", "clock24Changed"),
        "seconds": ("bool", "secondsChanged"), "showDate": ("bool", "showDateChanged"),
        "volume": ("int", "volumeChanged"), "muted": ("bool", "mutedChanged"),
        "saver": ("bool", "saverChanged"), "still": ("bool", "stillChanged"),
        "pins": ("list", "pinsChanged"), "deskPins": ("list", "deskPinsChanged"),
        "clock": ("str", "clockChanged"),
    }

    def __init__(self, parent=None):
        super().__init__(parent)
        self._config = load_config()
        defaults = dict(self._config.get("defaults", {}))
        defaults.setdefault("theme", "light")
        defaults.setdefault("accent", "blue")
        defaults.setdefault("wall", "dunes")
        defaults["clock"] = defaults.get("clock", "auto")
        home = str(Path.home())
        defaults["deskPins"] = [p.replace("{home}", home) for p in defaults.get("deskPins", [])]
        self._data = defaults
        self._load()
        # Remove shortcuts that vanished, but keep real directories such as Documents.
        self._data["deskPins"] = [p for p in self._data.get("deskPins", []) if os.path.exists(p)][:2]
        self._data["pins"] = [p for p in self._data.get("pins", []) if isinstance(p, str)]

    def _load(self) -> None:
        path = settings_file()
        try:
            saved = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(saved, dict):
                for k, v in saved.items():
                    if k in self._PROPS and k not in ("clock",):
                        self._data[k] = v
        except Exception:
            pass

    def _save(self) -> None:
        try:
            path = settings_file()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(self._data, indent=2), encoding="utf-8")
        except Exception as exc:
            print(f"[slate] could not save settings: {exc}", file=sys.stderr)

    theme = Property(str, lambda self: self._data.get("theme", "light"), notify=themeChanged)
    accent = Property(str, lambda self: self._data.get("accent", "blue"), notify=accentChanged)
    wall = Property(str, lambda self: self._data.get("wall", "dunes"), notify=wallChanged)
    icons = Property(bool, lambda self: bool(self._data.get("icons", True)), notify=iconsChanged)
    clock24 = Property(bool, lambda self: bool(self._data.get("clock24", True)), notify=clock24Changed)
    seconds = Property(bool, lambda self: bool(self._data.get("seconds", False)), notify=secondsChanged)
    showDate = Property(bool, lambda self: bool(self._data.get("showDate", True)), notify=showDateChanged)
    volume = Property(int, lambda self: int(self._data.get("volume", 60)), notify=volumeChanged)
    muted = Property(bool, lambda self: bool(self._data.get("muted", False)), notify=mutedChanged)
    saver = Property(bool, lambda self: bool(self._data.get("saver", False)), notify=saverChanged)
    still = Property(bool, lambda self: bool(self._data.get("still", False)), notify=stillChanged)
    pins = Property("QVariantList", lambda self: list(self._data.get("pins", [])), notify=pinsChanged)
    deskPins = Property("QVariantList", lambda self: list(self._data.get("deskPins", [])), notify=deskPinsChanged)
    clock = Property(str, lambda self: str(self._data.get("clock", "auto")), notify=clockChanged)

    def value(self, key: str, default=None):
        return self._data.get(key, default)

    @property
    def motion_enabled(self) -> bool:
        """Motion is off when Reduce motion or Battery saver is on."""
        return not (bool(self._data.get("still")) or bool(self._data.get("saver")))

    @Slot(str, "QVariant")
    def set(self, key: str, value) -> None:
        if key not in self._PROPS or key == "clock":
            return
        if key == "theme" and value not in ("light", "dark"):
            return
        if key == "accent" and value not in ("blue", "teal", "clay", "olive"):
            return
        if key == "wall" and value not in ("dunes", "coast", "meadow", "stone", "graphite"):
            return
        if key == "volume":
            try:
                value = max(0, min(100, int(value)))
            except Exception:
                return
        if key in ("icons", "clock24", "seconds", "showDate", "muted", "saver", "still"):
            value = bool(value)
        if key == "pins":
            value = [str(x) for x in (value or [])]
        if key == "deskPins":
            value = [str(x) for x in (value or [])][:2]
        if self._data.get(key) == value:
            return
        self._data[key] = value
        self._save()
        getattr(self, self._PROPS[key][1]).emit()
        self.changed.emit(key)

    @Slot(str, result=bool)
    def toggle(self, key: str) -> bool:
        cur = bool(self._data.get(key))
        self.set(key, not cur)
        return not cur

    @Slot()
    def reset(self) -> None:
        defaults = dict(self._config.get("defaults", {}))
        home = str(Path.home())
        defaults["deskPins"] = [p.replace("{home}", home) for p in defaults.get("deskPins", [])]
        defaults["clock"] = "auto"
        old = self._data
        self._data = defaults
        self._save()
        for k in ("theme", "accent", "wall", "icons", "clock24", "seconds", "showDate", "volume", "muted", "saver", "still", "pins", "deskPins"):
            if old.get(k) != defaults.get(k):
                getattr(self, self._PROPS[k][1]).emit()
                self.changed.emit(k)

    @Slot(result="QVariantMap")
    def defaults(self) -> dict:
        d = dict(self._config.get("defaults", {}))
        d["deskPins"] = [p.replace("{home}", str(Path.home())) for p in d.get("deskPins", [])]
        return d


class SystemBridge(QObject):
    toastRequested = Signal(str)
    updatesChecked = Signal(bool, str)
    powerFailed = Signal(str)

    def __init__(self, settings: ShellSettings, parent=None):
        super().__init__(parent)
        self.settings = settings
        self._upd_proc: QProcess | None = None
        self._power_proc: QProcess | None = None

    # ---------- identity ----------
    @Property(str, constant=True)
    def home(self) -> str:
        return str(Path.home())

    @Property(str, constant=True)
    def version(self) -> str:
        return APP_VERSION

    def _real_name(self) -> str:
        try:
            if pwd is not None and hasattr(os, "getuid"):
                gecos = pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0].strip()
                if gecos:
                    return gecos
        except Exception:
            pass
        return getpass.getuser()

    @Slot(result="QVariantMap")
    def info(self) -> dict:
        mem = 0
        try:
            for line in Path("/proc/meminfo").read_text().splitlines():
                if line.startswith("MemTotal:"):
                    mem = int(line.split()[1]) * 1024
                    break
        except Exception:
            pass
        try:
            os_name = platform.platform(terse=True)
        except Exception:
            os_name = "Linux"
        return {
            "user": getpass.getuser(), "realName": self._real_name(), "host": socket.gethostname(),
            "cores": os.cpu_count() or 0, "memory": f"{mem / 1e9:.1f} GB" if mem else "Unknown",
            "kernel": platform.release(), "os": os_name, "version": APP_VERSION,
            "session": os.environ.get("XDG_SESSION_TYPE", "x11"),
        }

    @Slot(result=str)
    def user_name(self) -> str:
        return self._real_name()

    # ---------- clipboard ----------
    @Slot(str)
    def copyText(self, text: str) -> None:  # noqa: N802
        cb = QGuiApplication.clipboard()
        if cb is not None:
            cb.setText(str(text or ""))

    @Slot(result=str)
    def clipboardText(self) -> str:  # noqa: N802
        cb = QGuiApplication.clipboard()
        return cb.text() if cb is not None else ""

    # ---------- locking (Light Locker / LightDM PAM) ----------
    @Slot(result=bool)
    def lock(self) -> bool:
        """Lock through the distribution screen locker. Slate never checks passwords."""
        commands = [
            ["light-locker-command", "-l"],
            ["xfce4-screensaver-command", "--lock"],
            ["xflock4"],
        ]
        for cmd in commands:
            if shutil.which(cmd[0]):
                try:
                    proc = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=8)
                    if proc.returncode == 0:
                        return True
                    err = proc.stderr.decode("utf-8", "replace").strip()
                    if err:
                        last = err
                        continue
                except Exception as exc:
                    last = str(exc)
                    continue
        self.toastRequested.emit("No secure screen locker is available.")
        return False

    # ---------- power ----------
    @Slot(str)
    def power(self, action: str) -> None:
        """Ask logind to reboot or power off. Errors come back asynchronously."""
        verb = {"restart": "reboot", "shutdown": "poweroff"}.get(action)
        if not verb:
            return
        if self._power_proc is not None and self._power_proc.state() != QProcess.NotRunning:
            return
        proc = QProcess(self)
        self._power_proc = proc
        proc.setProcessChannelMode(QProcess.MergedChannels)
        proc.finished.connect(lambda code, status, a=action: self._power_done(a, code, status))
        proc.errorOccurred.connect(lambda err, p=proc: self._power_error(err, p))
        proc.start("systemctl", [verb])
        if not proc.waitForStarted(1500):
            self.powerFailed.emit("Could not start systemctl.")

    def _power_done(self, action: str, code: int, status) -> None:
        p = self._power_proc
        out = bytes(p.readAll()).decode("utf-8", "replace").strip() if p else ""
        self._power_proc = None
        if code != 0:
            self.powerFailed.emit(out.splitlines()[-1] if out else f"Power action failed ({code}).")

    def _power_error(self, err, proc: QProcess) -> None:
        if err in (QProcess.FailedToStart,):
            self.powerFailed.emit("Power service is not available.")

    # ---------- updates (real apt check, authorised through polkit) ----------
    @Slot()
    def checkUpdates(self) -> None:  # noqa: N802
        if self._upd_proc is not None and self._upd_proc.state() != QProcess.NotRunning:
            return
        proc = QProcess(self)
        self._upd_proc = proc
        proc.setProcessChannelMode(QProcess.MergedChannels)
        proc.finished.connect(self._update_done)
        proc.errorOccurred.connect(lambda e: self._update_error(e))
        euid = os.geteuid() if hasattr(os, "geteuid") else 1
        if shutil.which("pkexec") and euid != 0:
            proc.start("pkexec", ["apt-get", "update"])
        else:
            proc.start("apt-get", ["update"])

    def _update_error(self, err) -> None:
        if err == QProcess.FailedToStart:
            self._upd_proc = None
            self.updatesChecked.emit(False, "Could not start the update check.")

    def _update_done(self, code: int, status) -> None:
        p = self._upd_proc
        out = bytes(p.readAll()).decode("utf-8", "replace") if p else ""
        self._upd_proc = None
        if code != 0:
            msg = "Update check was cancelled or failed."
            for line in reversed(out.splitlines()):
                if line.strip():
                    msg = line.strip()[:160]
                    break
            self.updatesChecked.emit(False, msg)
            return
        try:
            up = subprocess.run(["apt", "list", "--upgradable"], capture_output=True, text=True, timeout=30)
            lines = [l for l in (up.stdout or "").splitlines() if "/" in l and "upgradable" in l.lower()]
            n = len(lines)
        except Exception:
            n = 0
        from PySide6.QtCore import QTime
        stamp = QTime.currentTime().toString("HH:mm")
        msg = "Slate is up to date." if n == 0 else f"{n} package update{'s' if n != 1 else ''} available."
        self.updatesChecked.emit(True, f"{msg} Checked at {stamp}.")

    @Slot(str)
    def openExternalUrl(self, url: str) -> None:  # noqa: N802
        from PySide6.QtCore import QUrl
        if not QUrl(url).isValid():
            return
        QProcess.startDetached("xdg-open", [url])
