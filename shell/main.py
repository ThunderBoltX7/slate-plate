#!/usr/bin/env python3
"""Slate shell entry point.

Creates every backend, registers it with QML and loads the single Slate shell
window.  This process replaces xfce4-panel/xfdesktop while it runs; the
session supervisor restores them if Slate cannot start or keeps crashing.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtCore import QObject, QTimer, QUrl, Qt, Signal, Slot  # noqa: E402
from PySide6.QtGui import QFont, QGuiApplication  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow  # noqa: E402

from apps import AppRegistry  # noqa: E402
from desktop import DesktopBridge  # noqa: E402
from files import FileBackend  # noqa: E402
from hotkeys import HotkeyListener  # noqa: E402
from icons import SlateImageProvider  # noqa: E402
from launcher import LauncherController  # noqa: E402
from notes import NotesBackend  # noqa: E402
from notifications import NotificationService  # noqa: E402
from quicksettings import QuickSettings  # noqa: E402
from settings import SettingsBridge  # noqa: E402
from system import ShellSettings, SystemBridge  # noqa: E402
from taskbar import TaskbarBridge  # noqa: E402
from terminal import TerminalBackend  # noqa: E402
from theme import Theme  # noqa: E402
from ui import UiController  # noqa: E402
from viewers import ViewerBackend  # noqa: E402
from wm import WindowManager  # noqa: E402


class HotkeyBridge(QObject):
    triggered = Signal(str)


class ShellController(QObject):
    """Small glue object: notifications, hotkeys, X11 shell stacking, reset."""

    def __init__(self, ui: UiController, wm: WindowManager, system: SystemBridge, desktop: DesktopBridge, parent=None):
        super().__init__(parent)
        self.ui = ui
        self.wm = wm
        self.system = system
        self.desktop = desktop
        self._x_display = None
        system.toastRequested.connect(ui.showToast)

    @Slot(str, str, str)
    def on_notification(self, app: str, summary: str, body: str) -> None:
        text = summary.strip()
        if body.strip():
            text = f"{text} — {body.strip()}" if text else body.strip()
        if not text:
            text = app or "Notification"
        self.ui.showToast(text)

    @Slot(str)
    def on_hotkey(self, action: str) -> None:
        self.wm.handleShortcut(action)

    # ---- X11 stacking of the override-redirect shell window ----
    def _x(self):
        if self._x_display is not None:
            return self._x_display
        try:
            from Xlib import display
            self._x_display = display.Display()
        except Exception as exc:
            print(f"[slate] X11 shell raising unavailable: {exc}", file=sys.stderr)
            self._x_display = False
        return self._x_display or None

    @Slot(str)
    def on_shell_command(self, cmd: str) -> None:
        wid = int(self.wm._shell_win or 0)
        if wid <= 0:
            return
        d = self._x()
        if d is None:
            return
        try:
            from Xlib import X
            win = d.create_resource_object("window", wid)
            if cmd == "raise":
                win.configure(stack_mode=X.Above)
                try:
                    win.set_input_focus(X.RevertToParent, X.CurrentTime)
                except Exception:
                    pass
            elif cmd == "lower":
                win.configure(stack_mode=X.Below)
            d.sync()
        except Exception as exc:
            print(f"[slate] shell stacking failed: {exc}", file=sys.stderr)

    @Slot()
    def on_reset(self) -> None:
        def after():
            self.wm.open("files", {"path": str(Path.home() / "Documents")})
            self.ui.showToast("Slate has been reset")
        QTimer.singleShot(180, after)


def main() -> int:
    app = QGuiApplication(sys.argv)
    app.setApplicationName("slate-shell")
    app.setApplicationDisplayName("Slate")
    app.setDesktopFileName("slate-shell")
    app.setQuitOnLastWindowClosed(False)

    font = QFont("Inter")
    font.setPixelSize(13)
    font.setWeight(QFont.Normal)
    app.setFont(font)

    # Backends ------------------------------------------------------------
    theme = Theme()
    settings = ShellSettings()
    system = SystemBridge(settings)
    quick = QuickSettings(settings)
    files = FileBackend(settings)
    notes = NotesBackend(files)
    apps = AppRegistry()
    launcher = LauncherController(apps, files)
    ui = UiController(quick, system)
    wm = WindowManager(settings, apps, files, quick, ui)
    ui.attach_wm(wm)
    desktop = DesktopBridge(settings, files, apps)
    desktop.attach(wm, ui)
    terminal = TerminalBackend(files, apps)
    terminal.attach_wm(wm)
    viewers = ViewerBackend(files)
    taskbar = TaskbarBridge(settings, apps, quick, wm)
    prefs = SettingsBridge(settings, system, files, desktop)
    prefs.attach_wm(wm)
    notifs = NotificationService()
    controller = ShellController(ui, wm, system, desktop)

    # theme mirrors settings
    def sync_theme(*_):
        theme.set(str(settings.theme), str(settings.accent), bool(settings.motion_enabled))
        theme.set_motion(bool(settings.motion_enabled))
    settings.changed.connect(sync_theme)
    sync_theme()

    quick.toastRequested.connect(ui.showToast)
    quick.connectFinished.connect(lambda ok, ssid, msg: (
        ui.showToast(f"Connected to {ssid}" if ok else (msg or "Could not connect."))))
    desktop.toastRequested.connect(ui.showToast)
    wm.toastRequested.connect(ui.showToast)
    notes.error.connect(ui.showToast)
    files.error.connect(ui.showToast)
    notifs.incoming.connect(controller.on_notification)
    prefs.resetDone.connect(controller.on_reset)
    wm.shellCommand.connect(controller.on_shell_command)
    if os.environ.get("SLATE_NO_NOTIFY") != "1":
        notifs.start()

    # Global hotkeys --------------------------------------------------------
    hk_bridge = HotkeyBridge()
    hk_bridge.triggered.connect(controller.on_hotkey)
    listener = None
    if os.environ.get("SLATE_NO_HOTKEYS") != "1" and os.environ.get("DISPLAY"):
        listener = HotkeyListener(lambda action: hk_bridge.triggered.emit(action))
        listener.start()

    # QML -------------------------------------------------------------------
    engine = QQmlApplicationEngine()
    engine.addImageProvider("slate", SlateImageProvider())
    ctx = engine.rootContext()
    for name, obj in (
        ("theme", theme), ("settings", settings), ("system", system), ("quick", quick),
        ("files", files), ("notes", notes), ("apps", apps), ("launcher", launcher),
        ("ui", ui), ("wm", wm), ("desktop", desktop), ("terminal", terminal),
        ("viewers", viewers), ("taskbar", taskbar), ("prefs", prefs), ("notifs", notifs),
        ("shell", controller),
    ):
        ctx.setContextProperty(name, obj)
    def on_qml_warnings(ws):
        for w in ws:
            print(f"[slate] QML: {w.toString()}", file=sys.stderr, flush=True)
    engine.warnings.connect(on_qml_warnings)
    try:
        engine.load(QUrl.fromLocalFile(str(HERE / "qml" / "Main.qml")))
    except Exception as exc:  # pragma: no cover - diagnostic path
        print(f"[slate] QML load raised: {exc!r}", file=sys.stderr, flush=True)
    if not engine.rootObjects():
        print("[slate] QML failed to load", file=sys.stderr)
        return 1

    def screen_changed(*_):
        scr = app.primaryScreen()
        if scr is None:
            return
        g = scr.geometry()
        ui.update_screen(g.width(), g.height())
        wm.set_screen(g.width(), g.height())
    screen_changed()
    scr = app.primaryScreen()
    if scr is not None:
        scr.geometryChanged.connect(screen_changed)

    # Give keyboard focus to the shell once it is on screen.
    def initial_focus():
        root = engine.rootObjects()[0]
        try:
            wid = int(root.winId())
        except Exception:
            wid = 0
        if wid:
            wm.setShellWindowId(wid)
        wm.restoreFocus()
    QTimer.singleShot(350, initial_focus)

    # Offscreen / CI smoke test: SLATE_SMOKE=1 exits cleanly after the shell
    # has loaded and painted its first frames.
    if os.environ.get("SLATE_SMOKE") == "1":
        QTimer.singleShot(int(os.environ.get("SLATE_SMOKE_MS", "2500")), app.quit)

    def cleanup(*_):
        try:
            if listener is not None:
                listener.stop()
        except Exception:
            pass
    app.aboutToQuit.connect(cleanup)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
