"""Freedesktop notification daemon + Slate toast bridge.

The daemon lives on the session D-Bus (no TCP listener).  It implements
org.freedesktop.Notifications using the distribution's dbus-python and GLib;
if another daemon already owns the name, Slate silently keeps working with
its own in-shell toasts.
"""
from __future__ import annotations

import sys
import threading

from PySide6.QtCore import QObject, Signal


class NotificationService(QObject):
    incoming = Signal(str, str, str)          # app name, summary, body
    availableChanged = Signal(bool)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._available = False
        self._loop = None
        self._thread = None
        self._seq = 0
        self._counter = 1
        self._titles = []

    @property
    def available(self) -> bool:
        return self._available

    def start(self) -> None:
        self._thread = threading.Thread(target=self._run, name="slate-notifications", daemon=True)
        self._thread.start()

    def _run(self) -> None:
        try:
            import dbus
            import dbus.mainloop.glib
            import dbus.service
            from gi.repository import GLib
        except Exception as exc:
            print(f"[slate] desktop notification daemon unavailable: {exc}", file=sys.stderr)
            self.availableChanged.emit(False)
            return
        try:
            dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
            bus = dbus.SessionBus()
            service = self

            class Notifications(dbus.service.Object):
                def __init__(self):
                    dbus.service.Object.__init__(self, bus, "/org/freedesktop/Notifications")
                    self.loop = GLib.MainLoop()
                    self.timers = {}
                    self.ids = 1

                @dbus.service.method("org.freedesktop.Notifications", in_signature="", out_signature="as")
                def GetCapabilities(self):
                    return ["body"]

                @dbus.service.method("org.freedesktop.Notifications", in_signature="", out_signature="ssss")
                def GetServerInformation(self):
                    return ("Slate", "Slate", "4.1.3", "1.2")

                @dbus.service.method("org.freedesktop.Notifications", in_signature="", out_signature="u")
                def GetServerVersion(self):
                    return dbus.UInt32(1)

                @dbus.service.method("org.freedesktop.Notifications", in_signature="susssasa{sv}i", out_signature="u",
                                     sender_keyword="sender")
                def Notify(self, app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout, sender=None):
                    nid = int(replaces_id) if int(replaces_id) else self.ids
                    if nid >= self.ids:
                        self.ids = nid + 1
                    old = self.timers.pop(nid, None)
                    if old:
                        GLib.source_remove(old)
                    # Keep the UI safe: plain text only, bounded length.
                    app_s = str(app_name or "")[:80]
                    sum_s = str(summary or "")[:160]
                    body_s = str(body or "")[:400]
                    service.incoming.emit(app_s, sum_s, body_s)

                    def expire():
                        self.timers.pop(nid, None)
                        try:
                            self.NotificationClosed(dbus.UInt32(nid), dbus.UInt32(1))
                        except Exception:
                            pass
                        return False

                    self.timers[nid] = GLib.timeout_add(2600, expire)
                    return dbus.UInt32(nid)

                @dbus.service.method("org.freedesktop.Notifications", in_signature="u", out_signature="")
                def CloseNotification(self, nid):
                    nid = int(nid)
                    src = self.timers.pop(nid, None)
                    if src:
                        GLib.source_remove(src)
                    try:
                        self.NotificationClosed(dbus.UInt32(nid), dbus.UInt32(3))
                    except Exception:
                        pass

                @dbus.service.signal("org.freedesktop.Notifications", signature="uu")
                def NotificationClosed(self, nid, reason):
                    pass

                @dbus.service.signal("org.freedesktop.Notifications", signature="us")
                def ActionInvoked(self, nid, action_key):
                    pass

            obj = Notifications()
            try:
                _bus_name = dbus.service.BusName("org.freedesktop.Notifications", bus, allow_replacement=False,
                                                 replace_existing=False, do_not_queue=True)
            except Exception as exc:
                print(f"[slate] another notification daemon owns org.freedesktop.Notifications: {exc}", file=sys.stderr)
                self.availableChanged.emit(False)
                return
            service._available = True
            service._loop = obj.loop
            service.availableChanged.emit(True)
            obj.loop.run()
        except Exception as exc:
            print(f"[slate] notification daemon failed: {exc}", file=sys.stderr)
            self.availableChanged.emit(False)
