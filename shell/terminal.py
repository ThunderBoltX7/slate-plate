"""Slate Terminal command runner.

Each command runs in a real login-less bash process in the session's current
folder.  Shell-state built-ins (cd, clear, exit, history, open, trash) are
handled here so the prompt state survives between commands.  This is a
deliberate line-oriented terminal, not a PTY: interactive full-screen programs
(vim, top, fewer) and password prompts are not supported.
"""
from __future__ import annotations

import json
import os
import shlex
import shutil
import subprocess
from pathlib import Path

from PySide6.QtCore import QObject, Signal, Slot

try:
    from .apps import AppRegistry
    from .files import FileBackend, norm
    from .system import settings_file
except ImportError:
    from apps import AppRegistry  # type: ignore
    from files import FileBackend, norm  # type: ignore
    from system import settings_file  # type: ignore

HISTORY_FILE = settings_file().parent / "terminal-history.json"
MAX_LINES = 240
MAX_COLS = 400

HELP = [
    ("ls [-l] [-a] [path]", "List a folder"), ("cd [path]", "Change folder"), ("pwd", "Print current folder"),
    ("tree [path]", "Show folders as a tree"), ("cat file…", "Print files"), ("head, tail [-n N] file", "First or last lines"),
    ("wc file", "Count lines, words, bytes"), ("grep text file…", "Find text in files"), ("find name", "Find files by name"),
    ("echo text [> file]", "Print or write text"), ("mkdir name", "Make a folder"), ("touch name", "Make a file"),
    ("cp [-r] from to", "Copy"), ("mv from to", "Move or rename"), ("rm [-r] path", "Delete permanently"),
    ("trash path", "Move to Trash"), ("open path", "Open in an app"), ("du [path], df", "Disk use"),
    ("date, whoami, uname, uptime", "System information"), ("history", "Earlier commands"),
    ("clear", "Clear the screen"), ("exit", "Close this window"),
]


def tokenize(line: str) -> list[str] | None:
    """Shell-like word splitting; returns None for unterminated quotes."""
    out: list[str] = []
    cur: list[str] = []
    quote: str | None = None
    has = False
    i = 0
    while i < len(line):
        c = line[i]
        if quote:
            if c == quote:
                quote = None
            else:
                cur.append(c)
        elif c in ("'", '"'):
            quote = c
            has = True
        elif c == "\\" and i + 1 < len(line):
            i += 1
            cur.append(line[i])
            has = True
        elif c.isspace():
            if has or cur:
                out.append("".join(cur))
                cur, has = [], False
        else:
            cur.append(c)
        i += 1
    if quote:
        return None
    if has or cur:
        out.append("".join(cur))
    return out


def short_path(cwd: str, home: str) -> str:
    if cwd == home:
        return "~"
    if cwd.startswith(home + "/"):
        return "~" + cwd[len(home):]
    return cwd


class TerminalBackend(QObject):
    historyChanged = Signal()
    cwdRequested = Signal(int, str)  # window id, folder (set by `cd` after open etc.)

    def __init__(self, files: FileBackend, apps: AppRegistry, parent=None):
        super().__init__(parent)
        self.files = files
        self.apps = apps
        self.wm = None
        self._extra: dict[int, str] = {}  # reserved for per-window session state
        self._history: list[str] = []
        self._load_history()

    def attach_wm(self, wm) -> None:
        self.wm = wm

    def _load_history(self) -> None:
        try:
            data = json.loads(HISTORY_FILE.read_text(encoding="utf-8"))
            if isinstance(data, list):
                self._history = [str(x)[:500] for x in data[-300:]]
        except Exception:
            self._history = []

    def _save_history(self) -> None:
        try:
            HISTORY_FILE.parent.mkdir(parents=True, exist_ok=True)
            HISTORY_FILE.write_text(json.dumps(self._history[-300:]), encoding="utf-8")
        except Exception:
            pass

    @Slot(result="QVariantList")
    def history(self) -> list:
        return list(self._history)

    def _line(self, text: str, cls: str = "") -> dict:
        return {"text": text, "cls": cls}

    def _lines(self, text: str, cls: str = "", limit: int = MAX_LINES) -> list[dict]:
        rows = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        if rows and rows[-1] == "":
            rows.pop()
        out = []
        for r in rows[:limit]:
            r = r.replace("\t", "    ")
            while len(r) > MAX_COLS:
                out.append(self._line(r[:MAX_COLS], cls))
                r = "    " + r[MAX_COLS:]
            out.append(self._line(r, cls))
        if len(rows) > limit:
            out.append(self._line(f"… {len(rows) - limit} more lines not shown", "muted"))
        return out

    def _resolve(self, cwd: str, p: str) -> str:
        p = os.path.expanduser(p)
        return norm(p if os.path.isabs(p) else os.path.join(cwd, p))

    @Slot(int, str, str, result="QVariantMap")
    def run(self, win_id: int, cwd: str, line: str) -> dict:  # noqa: N802
        home = self.files.home
        cwd = cwd if os.path.isdir(cwd) else home
        raw = str(line or "").strip()
        res = {"cwd": cwd, "lines": [], "clear": False, "exit": False, "title": short_path(cwd, home)}
        if not raw:
            return res
        self._history.append(raw[:500])
        self._history = self._history[-300:]
        self._save_history()
        self.historyChanged.emit()
        try:
            argv = tokenize(raw)
        except Exception:
            argv = None
        if argv is None:
            res["lines"] = [self._line("Unterminated quote.", "err")]
            return res
        if not argv:
            return res
        cmd, args = argv[0], argv[1:]
        # ---- stateful built-ins ------------------------------------------------
        if cmd == "cd":
            target = args[0] if args else "~"
            if target == "-":
                target = self._extra.get(win_id, home)
            new = self._resolve(cwd, target)
            if os.path.isdir(new):
                self._extra[win_id] = cwd
                res["cwd"] = new
                res["title"] = short_path(new, home)
            else:
                res["lines"] = [self._line(f"cd: {target}: No such folder", "err")]
        elif cmd == "clear":
            res["clear"] = True
        elif cmd == "exit":
            res["exit"] = True
        elif cmd == "history":
            res["lines"] = [self._line(f"{i + 1:4d}  {h}") for i, h in enumerate(self._history)]
        elif cmd == "help":
            width = max(len(h[0]) for h in HELP) + 4
            res["lines"] = [self._line(h[0].ljust(width) + h[1]) for h in HELP]
        elif cmd == "open":
            if not args:
                res["lines"] = [self._line("usage: open path", "err")]
            else:
                path = self._resolve(cwd, args[0])
                if not os.path.exists(path):
                    res["lines"] = [self._line(f"open: {args[0]}: No such file or folder", "err")]
                else:
                    kind, what = self.apps.resolveOpener(path, False)
                    if kind == "error":
                        res["lines"] = [self._line(what, "err")]
                    elif kind == "builtin" and self.wm is not None:
                        if what == "files":
                            self.wm.open("files", {"path": path})
                        else:
                            self.wm.open(what, {"path": path})
                    elif kind == "external":
                        self.wm.open(what, {"path": path}) if self.wm is not None else None
                    else:
                        res["lines"] = [self._line("No app is registered for this file type.")]
        elif cmd == "trash":
            if not args:
                res["lines"] = [self._line("usage: trash path…", "err")]
            else:
                paths = [self._resolve(cwd, a) for a in args]
                out = self.files.trashPaths(paths)
                n = out.get("count", 0)
                if n:
                    res["lines"] = [self._line(f"Moved {n} item{'s' if n != 1 else ''} to Trash")]
                if n < len(paths):
                    res["lines"].append(self._line("Some items could not be moved (missing or protected).", "err"))
        elif cmd == "cd":
            pass
        else:
            # ---- real command through bash ------------------------------------
            # Commands that could lock up the shell review are refused or guarded.
            env = dict(os.environ)
            env.update({"TERM": "dumb", "PAGER": "cat", "GIT_PAGER": "cat", "SYSTEMD_PAGER": "cat"})
            try:
                proc = subprocess.run(
                    ["/bin/bash", "-c", raw], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20,
                )
                text = proc.stdout.decode("utf-8", "replace")
                res["lines"] = self._lines(text, "")
            except subprocess.TimeoutExpired as exc:
                partial = (exc.stdout or b"").decode("utf-8", "replace") if isinstance(exc.stdout, (bytes, bytearray)) else ""
                res["lines"] = self._lines(partial) + [self._line("Command stopped after 20 seconds. Interactive programs are not supported.", "err")]
            except FileNotFoundError:
                res["lines"] = [self._line("/bin/bash is not available.", "err")]
            except Exception as exc:
                res["lines"] = [self._line(f"Could not run command: {exc}", "err")]
        return res
