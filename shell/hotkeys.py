"""Global X11 shortcuts for the Slate window manager.

XGrabKey is installed on the root window through python-xlib.  Keys that a
running window manager already owns (Xfwm4 defaults) cannot be grabbed; the
image disables those conflicts in the Xfce shortcut channel.
"""
from __future__ import annotations

import select
import sys
import threading
import time
from typing import Callable


class HotkeyListener(threading.Thread):
    def __init__(self, callback: Callable[[str], None]):
        super().__init__(name="slate-hotkeys", daemon=True)
        self.callback = callback
        self._stop = threading.Event()
        self.grabbed: list[str] = []
        self.failed: list[str] = []

    def stop(self) -> None:
        self._stop.set()

    def run(self) -> None:
        try:
            from Xlib import X, XK, display
        except Exception as exc:
            print(f"[slate] global shortcuts need python3-xlib: {exc}", file=sys.stderr)
            return
        try:
            disp = display.Display()
        except Exception as exc:
            print(f"[slate] no X display for global shortcuts: {exc}", file=sys.stderr)
            return
        disp.set_error_handler(lambda *args: None)
        root = disp.screen().root
        binds = [
            ("space", X.Mod1Mask, "launcher"), ("space", X.ControlMask, "launcher"),
            ("grave", X.Mod1Mask, "cycle"), ("grave", X.Mod1Mask | X.ShiftMask, "cycleback"),
            ("d", X.Mod1Mask, "showdesktop"), ("slash", X.Mod1Mask, "shortcuts"),
            ("w", X.Mod1Mask, "close"), ("m", X.Mod1Mask, "minimize"), ("n", X.Mod1Mask, "new"),
            ("Up", X.Mod1Mask, "max"), ("Down", X.Mod1Mask, "minimizedown"),
            ("Left", X.Mod1Mask, "snapleft"), ("Right", X.Mod1Mask, "snapright"),
        ]
        for i in range(1, 10):
            binds.append((str(i), X.Mod1Mask, f"pin:{i}"))
        table: dict[tuple[int, int], str] = {}
        lock_variants = [0, X.LockMask, X.Mod2Mask, X.LockMask | X.Mod2Mask]
        for name, mods, action in binds:
            keysym = XK.string_to_keysym(name)
            code = disp.keysym_to_keycode(keysym)
            if not code:
                continue
            ok = False
            for extra in lock_variants:
                try:
                    root.grab_key(code, mods | extra, False, X.GrabModeAsync, X.GrabModeAsync)
                    ok = True
                except Exception:
                    pass
                table[(code, mods)] = action
            (self.grabbed if ok else self.failed).append(f"{name}:{action}")
        try:
            disp.sync()
        except Exception:
            pass
        fd = disp.fileno()
        last_key, last_at = None, 0.0
        while not self._stop.is_set():
            try:
                r, _, _ = select.select([fd], [], [], 0.25)
                if not r:
                    continue
                while r:
                    ev = disp.next_event()
                    if ev.type == X.KeyPress:
                        now = time.monotonic()
                        if ev.detail == last_key and now - last_at < 0.09:
                            r, _, _ = select.select([fd], [], [], 0)
                            continue
                        last_at, last_key = now, ev.detail
                        mods = ev.state & ~(X.LockMask | X.Mod2Mask) & 0xFF
                        action = table.get((ev.detail, mods))
                        if action:
                            self.callback(action)
                    r, _, _ = select.select([fd], [], [], 0)
            except Exception:
                break
        try:
            disp.close()
        except Exception:
            pass
