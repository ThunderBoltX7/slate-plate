"""Real quick settings: NetworkManager Wi-Fi, PipeWire/PulseAudio, battery, calendar."""
from __future__ import annotations

import calendar
import datetime as dt
import math
import os
import re
import shutil
import subprocess
import threading
import time
import wave
from pathlib import Path

from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot

try:
    from .system import ShellSettings, xdg_config_home
except ImportError:
    from system import ShellSettings, xdg_config_home  # type: ignore

MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
          "October", "November", "December"]
WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
WEEK_SHORT = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]


def run_cmd(args: list[str], timeout: float = 6.0) -> tuple[int, str, str]:
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout, errors="replace")
        return p.returncode, p.stdout or "", p.stderr or ""
    except FileNotFoundError:
        return 127, "", f"{args[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{args[0]}: timed out"
    except Exception as exc:
        return 1, "", str(exc)


def split_terse(line: str) -> list[str]:
    out, cur, esc = [], [], False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return out


class QuickSettings(QObject):
    toastRequested = Signal(str)
    wifiLoaded = Signal(object, object)
    wifiActionRaw = Signal(bool, str)
    connectRaw = Signal(bool, str, str)
    connectFinished = Signal(bool, str, str)
    audioChanged = Signal()
    batteryChanged = Signal()
    saverChanged = Signal()
    calendarChanged = Signal()
    networksChanged = Signal()
    wifiStateChanged = Signal()

    def __init__(self, settings: ShellSettings, parent=None):
        super().__init__(parent)
        self.settings = settings
        # Wi-Fi
        self._wifi_available = shutil.which("nmcli") is not None
        self._wifi_enabled = False
        self._networks: list[dict] = []
        self._connected = ""
        self._wifi_busy = False
        self._connecting = ""
        self._wifi_error = ""
        self._wifi_scanning = False
        self.wifiLoaded.connect(self._on_wifi_loaded)
        self.wifiActionRaw.connect(self._on_wifi_action)
        self.connectRaw.connect(self._on_connect_finished)
        self._init_wifi_sync()
        # Audio
        self._volume = int(settings.volume)
        self._muted = bool(settings.muted)
        self._output_name = "Speakers"
        self._outputs: list[dict] = []
        self._audio_available = shutil.which("pactl") is not None
        self._last_volume_set = 0.0
        self._init_audio_sync()
        # Battery + saver
        self._battery_present = False
        self._battery_percent = -1
        self._battery_charging = False
        self._battery_text = "No battery detected"
        self._saver_supported = shutil.which("powerprofilesctl") is not None
        self._init_power_sync()
        # Calendar
        today = dt.date.today()
        self._cal_year, self._cal_month = today.year, today.month - 1
        self._cal_selected: dt.date | None = None
        self._cal_title = ""
        self._cal_cells: list[dict] = []
        self._cal_sel_label = ""
        self._cal_relative = "Today"
        self._cal_last_today = today
        self._recompute_calendar()
        # Timers
        self._bat_timer = QTimer(self)
        self._bat_timer.timeout.connect(self.refreshBattery)
        self._bat_timer.start(10000)
        self._audio_timer = QTimer(self)
        self._audio_timer.timeout.connect(self.refreshAudio)
        self._audio_timer.start(5000)
        self._wifi_timer = QTimer(self)
        self._wifi_timer.timeout.connect(lambda: self.refreshWifi(False))
        self._wifi_timer.start(30000)

    # =====================================================================
    # Wi-Fi / NetworkManager
    # =====================================================================
    def _init_wifi_sync(self) -> None:
        if not self._wifi_available:
            self._wifi_error = "NetworkManager is not available."
            return
        try:
            rc, out, _ = run_cmd(["nmcli", "-t", "-f", "DEVICE,TYPE", "device", "status"], 2.0)
            has_wifi = rc == 0 and any("wifi" in split_terse(l)[1:2] for l in out.splitlines() if l)
            if not has_wifi:
                self._wifi_available = False
                self._wifi_error = "No Wi-Fi adapter found."
                return
            rc, out, _ = run_cmd(["nmcli", "radio", "wifi"], 2.0)
            self._wifi_enabled = rc == 0 and out.strip() == "enabled"
            self._connected = self._active_ssid()
        except Exception as exc:
            self._wifi_error = str(exc)

    def _active_ssid(self) -> str:
        rc, out, _ = run_cmd(["nmcli", "-t", "-f", "IN-USE,SSID", "device", "wifi", "list", "--rescan", "no"], 3.0)
        if rc != 0:
            return ""
        for line in out.splitlines():
            parts = split_terse(line)
            if len(parts) >= 2 and parts[0].strip() == "*" and parts[1].strip():
                return parts[1].strip()
        return ""

    @Property(bool, notify=wifiStateChanged)
    def wifiAvailable(self) -> bool:
        return self._wifi_available

    @Property(bool, notify=wifiStateChanged)
    def wifiEnabled(self) -> bool:
        return self._wifi_enabled

    @Property(bool, notify=wifiStateChanged)
    def wifiBusy(self) -> bool:
        return self._wifi_busy or self._wifi_scanning

    @Property("QVariantList", notify=networksChanged)
    def networks(self) -> list:
        return list(self._networks)

    @Property(str, notify=networksChanged)
    def networkName(self) -> str:
        return self._connected

    @Property(str, notify=wifiStateChanged)
    def connectingSsid(self) -> str:
        return self._connecting

    @Property(str, notify=wifiStateChanged)
    def wifiError(self) -> str:
        return self._wifi_error

    def _emit_wifi(self) -> None:
        self.wifiStateChanged.emit()
        self.networksChanged.emit()

    @Slot(bool)
    def refreshWifi(self, rescan: bool = False) -> None:  # noqa: N802
        if not self._wifi_available or self._wifi_scanning:
            return
        self._wifi_scanning = True
        self.wifiStateChanged.emit()

        def work():
            rc, out, _ = run_cmd(["nmcli", "radio", "wifi"], 2.5)
            enabled = rc == 0 and out.strip() == "enabled"
            rows = []
            if enabled:
                args = ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list"]
                if rescan:
                    args += ["--rescan", "yes"]
                rc, out, err = run_cmd(args, 15.0 if rescan else 5.0)
                if rc == 0:
                    seen, rows = set(), []
                    for line in out.splitlines():
                        p = split_terse(line)
                        if len(p) < 4:
                            continue
                        inuse, ssid, sig, sec = p[0].strip(), p[1], p[2], p[3]
                        ssid = ssid.strip()
                        if not ssid or ssid in seen:
                            continue
                        seen.add(ssid)
                        security = "Open" if sec.strip() in ("", "--") else "Secured"
                        try:
                            signal = int(sig)
                        except ValueError:
                            signal = 0
                        rows.append({"ssid": ssid, "security": security, "secured": security != "Open",
                                     "signal": signal, "connected": inuse == "*"})
                    rows.sort(key=lambda x: (not x["connected"], -x["signal"], x["ssid"].lower()))
            self.wifiLoaded.emit(enabled, rows)

        threading.Thread(target=work, daemon=True).start()

    @Slot(object, object)
    def _on_wifi_loaded(self, enabled, rows) -> None:
        self._wifi_scanning = False
        self._wifi_enabled = bool(enabled)
        self._networks = list(rows)
        active = next((n["ssid"] for n in self._networks if n["connected"]), "")
        if active:
            self._connected = active
        self._emit_wifi()

    @Slot(bool)
    def setWifiEnabled(self, on: bool) -> None:  # noqa: N802
        if not self._wifi_available or self._wifi_busy:
            return
        self._wifi_busy = True
        self._wifi_error = ""
        self.wifiStateChanged.emit()

        def work():
            rc, out, err = run_cmd(["nmcli", "radio", "wifi", "on" if on else "off"], 8.0)
            self.wifiActionRaw.emit(rc == 0, (err or out or "").strip())

        threading.Thread(target=work, daemon=True).start()

    @Slot(bool, str)
    def _on_wifi_action(self, ok: bool, err: str) -> None:
        self._wifi_busy = False
        if not ok:
            self._wifi_error = err.splitlines()[-1] if err else "Could not change Wi-Fi state."
            self.toastRequested.emit(self._wifi_error)
        self.wifiStateChanged.emit()
        self.refreshWifi(True)

    @Slot(str, str)
    def connectNetwork(self, ssid: str, password: str) -> None:  # noqa: N802
        ssid = str(ssid or "")
        password = str(password or "")
        if not ssid or self._wifi_busy:
            return
        if "\n" in ssid or "\x00" in ssid or "\x00" in password:
            self.connectFinished.emit(False, ssid, "Invalid network name or password.")
            return
        self._connecting = ssid
        self._wifi_error = ""
        self.wifiStateChanged.emit()

        def work():
            ok, msg = False, ""
            if password:
                rc, out, err = run_cmd(["nmcli", "-w", "30", "device", "wifi", "connect", ssid, "password", password], 35.0)
                ok = rc == 0
                if not ok:
                    msg = self._friendly_nm_error(err or out)
            else:
                # Saved profiles connect without asking for the secret again.
                rc, out, err = run_cmd(["nmcli", "-w", "25", "connection", "up", "id", ssid], 30.0)
                ok = rc == 0
                if not ok:
                    # Open networks have no profile yet.
                    rc2, out2, err2 = run_cmd(["nmcli", "-w", "25", "device", "wifi", "connect", ssid], 30.0)
                    ok = rc2 == 0
                    if not ok:
                        combined = (err2 or err or out2 or out or "")
                        low = combined.lower()
                        if "secrets were required" in low or "password" in low or "802-1x" in low:
                            msg = "This network requires a password."
                        else:
                            msg = self._friendly_nm_error(combined)
            self.connectRaw.emit(ok, ssid, msg)

        threading.Thread(target=work, daemon=True).start()

    @staticmethod
    def _friendly_nm_error(text: str) -> str:
        lines = [l.strip() for l in (text or "").splitlines() if l.strip()]
        msg = lines[-1] if lines else "Could not connect."
        msg = re.sub(r"^Error:\s*", "", msg)
        low = msg.lower()
        if "secrets were required" in low:
            return "Incorrect password or the network rejected it."
        if "no network with ssid" in low:
            return "That network is no longer in range."
        if "not authorized" in low:
            return "Not authorised to change network settings."
        return msg[:160]

    @Slot(bool, str, str)
    def _on_connect_finished(self, ok: bool, ssid: str, msg: str) -> None:
        self._connecting = ""
        if ok:
            self._connected = ssid
            self._wifi_error = ""
        else:
            self._wifi_error = msg
        self.connectFinished.emit(ok, ssid, msg)
        self.wifiStateChanged.emit()
        self.refreshWifi(False)

    # =====================================================================
    # Audio (pactl talks to PipeWire's Pulse server or PulseAudio)
    # =====================================================================
    def _init_audio_sync(self) -> None:
        if not self._audio_available:
            self._output_name = "No audio device"
            return
        rc, out, err = run_cmd(["pactl", "info"], 2.0)
        if rc != 0:
            self._audio_available = False
            self._output_name = "No audio device"
            return
        self._refresh_audio_sync()

    def _sink_blocks(self) -> list[dict]:
        rc, out, _ = run_cmd(["pactl", "list", "sinks"], 3.0)
        if rc != 0:
            return []
        sinks, cur = [], None
        for line in out.splitlines():
            if re.match(r"^Sink #\d+", line):
                if cur:
                    sinks.append(cur)
                cur = {"id": "", "name": "", "desc": "", "muted": False, "volume": 0, "default": False}
                m = re.match(r"^Sink #(\d+)", line)
                if m:
                    cur["id"] = m.group(1)
            elif cur is not None:
                s = line.strip()
                if s.startswith("Name:"):
                    cur["name"] = s.split(":", 1)[1].strip()
                elif s.startswith("Description:"):
                    cur["desc"] = s.split(":", 1)[1].strip()
                elif s.startswith("Mute:"):
                    cur["muted"] = s.split(":", 1)[1].strip() == "yes"
                elif s.startswith("Volume:") and not cur["volume"]:
                    mm = re.search(r"(\d+)%", s)
                    if mm:
                        cur["volume"] = int(mm.group(1))
        if cur:
            sinks.append(cur)
        return sinks

    def _refresh_audio_sync(self) -> None:
        if not self._audio_available:
            return
        rc, info, _ = run_cmd(["pactl", "info"], 2.0)
        if rc != 0:
            self._audio_available = False
            self._output_name = "No audio device"
            self.audioChanged.emit()
            return
        default_name, default_desc = "", "Speakers"
        for line in info.splitlines():
            if line.startswith("Default Sink:"):
                default_name = line.split(":", 1)[1].strip()
        sinks = self._sink_blocks()
        for s in sinks:
            s["default"] = s["name"] == default_name
            if s["default"]:
                default_desc = s["desc"] or s["name"] or default_desc
                if time.time() - self._last_volume_set > 1.2:
                    self._volume = int(max(0, min(100, s["volume"])))
                    self._muted = bool(s["muted"])
        self._output_name = default_desc or "Speakers"
        self._outputs = [{"id": s["name"], "name": s["desc"] or s["name"], "default": s["default"]} for s in sinks]
        self.audioChanged.emit()

    @Property(bool, notify=audioChanged)
    def audioAvailable(self) -> bool:
        return self._audio_available

    @Property(int, notify=audioChanged)
    def volume(self) -> int:
        return self._volume

    @Property(bool, notify=audioChanged)
    def muted(self) -> bool:
        return self._muted

    @Property(str, notify=audioChanged)
    def outputName(self) -> str:
        return self._output_name

    @Property("QVariantList", notify=audioChanged)
    def outputs(self) -> list:
        return list(self._outputs)

    @Slot()
    def refreshAudio(self) -> None:  # noqa: N802
        self._refresh_audio_sync()

    def _apply_volume(self, unmute: bool = False) -> None:
        if not self._audio_available:
            return
        self._last_volume_set = time.time()
        vol = self._volume
        cmds = [["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{vol}%"]]
        if unmute and self._muted:
            self._muted = False
            cmds.append(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "0"])
        try:
            subprocess.Popen(["sh", "-c", " ; ".join(" ".join(c) for c in cmds)],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
        self.audioChanged.emit()

    @Slot(int)
    def setVolume(self, value: int) -> None:  # noqa: N802
        if not self._audio_available:
            return
        v = max(0, min(100, int(value)))
        self._volume = v
        self._apply_volume(unmute=True)

    @Slot(int)
    def adjustVolume(self, delta: int) -> None:
        self.setVolume(self._volume + int(delta))

    @Slot()
    def toggleMute(self) -> None:
        if not self._audio_available:
            return
        self._muted = not self._muted
        self._last_volume_set = time.time()
        try:
            subprocess.Popen(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "1" if self._muted else "0"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
        self.settings.set("muted", self._muted)
        self.audioChanged.emit()

    @Slot(str)
    def setOutput(self, sink_name: str) -> None:  # noqa: N802
        if not self._audio_available or not sink_name:
            return
        rc, _, err = run_cmd(["pactl", "set-default-sink", sink_name], 3.0)
        if rc != 0:
            self.toastRequested.emit("Could not switch audio output.")
        self._refresh_audio_sync()

    @Slot()
    def playBeep(self) -> None:  # noqa: N802
        if self.settings.muted or not self._audio_available:
            return
        wav = xdg_config_home() / "slate-shell" / "beep.wav"
        try:
            if not wav.exists():
                wav.parent.mkdir(parents=True, exist_ok=True)
                rate = 44100
                dur = 0.20
                frames = bytearray()
                import struct
                for i in range(int(rate * dur)):
                    t = i / rate
                    env = 0.1 * math.exp(-t * 28.0)
                    sample = int(max(-1, min(1, math.sin(2 * math.pi * 660 * t) * env)) * 32767)
                    frames += struct.pack("<h", sample)
                with wave.open(str(wav), "wb") as w:
                    w.setnchannels(1)
                    w.setsampwidth(2)
                    w.setframerate(rate)
                    w.writeframes(bytes(frames))
        except Exception:
            return
        player = "paplay" if shutil.which("paplay") else ("pw-play" if shutil.which("pw-play") else "")
        if player:
            try:
                subprocess.Popen([player, str(wav)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except Exception:
                pass

    # =====================================================================
    # Battery and battery saver
    # =====================================================================
    def _init_power_sync(self) -> None:
        self._battery_present, self._battery_percent, self._battery_charging, self._battery_text = self._read_battery()
        if self._saver_supported:
            rc, out, _ = run_cmd(["powerprofilesctl", "get"], 2.0)
            if rc == 0:
                want = out.strip() == "power-saver"
                if bool(self.settings.saver) != want:
                    self.settings.set("saver", want)

    def _read_battery(self) -> tuple[bool, int, bool, str]:
        base = Path("/sys/class/power_supply")
        if not base.exists():
            return False, -1, False, "No battery detected"
        bats = []
        for d in sorted(base.glob("*")):
            try:
                if (d / "type").read_text().strip().lower() == "battery":
                    bats.append(d)
            except OSError:
                continue
        if not bats:
            return False, -1, False, "No battery detected"
        d = bats[0]

        def rd(name: str) -> str:
            try:
                return (d / name).read_text().strip()
            except OSError:
                return ""

        try:
            pct = int(float(rd("capacity") or "0"))
        except ValueError:
            pct = 0
        pct = max(0, min(100, pct))
        status = rd("status").lower()
        charging = status in ("charging", "full")
        if status == "full" or (charging and pct >= 99):
            text = "Fully charged"
        elif charging:
            text = "Charging"
        else:
            power = 0.0
            try:
                power = float(rd("power_now") or 0)
            except ValueError:
                pass
            if not power:
                try:
                    power = abs(float(rd("current_now") or 0) * float(rd("voltage_now") or 0))
                except ValueError:
                    power = 0.0
            energy = 0.0
            try:
                energy = float(rd("energy_now") or 0)
            except ValueError:
                pass
            if not energy:
                try:
                    energy = float(rd("charge_now") or 0) * float(rd("voltage_now") or 0)
                except ValueError:
                    energy = 0.0
            if power > 0 and energy > 0:
                mins = int(energy / power * 60.0)
                text = f"About {mins // 60} h {mins % 60} min left"
            else:
                text = "On battery"
        return True, pct, charging, text

    @Slot()
    def refreshBattery(self) -> None:  # noqa: N802
        present, pct, charging, text = self._read_battery()
        if (present, pct, charging, text) != (self._battery_present, self._battery_percent, self._battery_charging, self._battery_text):
            self._battery_present, self._battery_percent, self._battery_charging, self._battery_text = present, pct, charging, text
            self.batteryChanged.emit()

    @Property(bool, notify=batteryChanged)
    def batteryPresent(self) -> bool:
        return self._battery_present

    @Property(int, notify=batteryChanged)
    def batteryPercent(self) -> int:
        return self._battery_percent

    @Property(bool, notify=batteryChanged)
    def batteryCharging(self) -> bool:
        return self._battery_charging

    @Property(str, notify=batteryChanged)
    def batteryText(self) -> str:
        return self._battery_text

    @Property(bool, notify=saverChanged)
    def saver(self) -> bool:
        return bool(self.settings.saver) and self._saver_supported and self._battery_present

    @Property(bool, notify=saverChanged)
    def saverSupported(self) -> bool:
        return self._saver_supported and self._battery_present

    @Slot(bool)
    def setSaver(self, on: bool) -> None:  # noqa: N802
        if not self._saver_supported:
            self.settings.set("saver", False)
            self.toastRequested.emit("Battery saver is not available on this computer.")
            self.saverChanged.emit()
            return
        profile = "power-saver" if on else "balanced"
        rc, _, err = run_cmd(["powerprofilesctl", "set", profile], 4.0)
        if rc != 0:
            self.toastRequested.emit("Could not change the power profile.")
        else:
            self.settings.set("saver", bool(on))
        self.saverChanged.emit()

    # =====================================================================
    # Calendar
    # =====================================================================
    def _recompute_calendar(self) -> None:
        today = dt.date.today()
        y, m = self._cal_year, self._cal_month
        first = dt.date(y, m + 1, 1)
        monday_offset = first.weekday()
        start = first - dt.timedelta(days=monday_offset)
        sel = self._cal_selected or today
        cells = []
        for i in range(42):
            d = start + dt.timedelta(days=i)
            cells.append({"day": d.day, "iso": d.isoformat(), "other": d.month != m,
                          "today": d == today, "selected": self._cal_selected is not None and d == self._cal_selected})
        self._cal_title = f"{MONTHS[m]} {y}"
        self._cal_cells = cells
        self._cal_sel_label = f"{WEEKDAYS[sel.weekday()]}, {sel.day} {MONTHS[sel.month - 1]}"
        diff = (sel - today).days
        self._cal_relative = ("Today" if diff == 0 else "Tomorrow" if diff == 1 else "Yesterday" if diff == -1
                              else f"In {diff} days" if diff > 0 else f"{-diff} days ago")
        self._cal_last_today = today
        self.calendarChanged.emit()

    @Property(str, notify=calendarChanged)
    def calTitle(self) -> str:
        return self._cal_title

    @Property("QVariantList", notify=calendarChanged)
    def calCells(self) -> list:
        return list(self._cal_cells)

    @Property(str, notify=calendarChanged)
    def calSelectedLine(self) -> str:
        return self._cal_sel_label

    @Property(str, notify=calendarChanged)
    def calRelative(self) -> str:
        return self._cal_relative

    @Property("QVariantList", constant=True)
    def calWeekdays(self) -> list:
        return list(WEEK_SHORT)

    @Slot()
    def calendarReset(self) -> None:  # noqa: N802
        today = dt.date.today()
        self._cal_year, self._cal_month = today.year, today.month - 1
        self._cal_selected = None
        self._recompute_calendar()

    @Slot(int)
    def calendarMove(self, delta: int) -> None:
        if delta == 0:
            today = dt.date.today()
            self._cal_year, self._cal_month = today.year, today.month - 1
            self._cal_selected = None
        else:
            total = self._cal_year * 12 + self._cal_month + delta
            self._cal_year, self._cal_month = divmod(total, 12)
        self._recompute_calendar()

    @Slot(str)
    def calendarSelect(self, iso: str) -> None:
        try:
            d = dt.date.fromisoformat(iso)
        except ValueError:
            return
        self._cal_selected = d
        self._cal_year, self._cal_month = d.year, d.month - 1
        self._recompute_calendar()

    @Slot()
    def calendarTick(self) -> None:
        if dt.date.today() != self._cal_last_today:
            self._recompute_calendar()
