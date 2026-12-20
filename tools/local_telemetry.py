"""Read per-launch VISE and VODKA logs. The caller checks process and sample liveness."""
import json
import re
from pathlib import Path
from statistics import fmean

from gtamods import VISE_VERSION, inspect_log_text


BOOT = "[INFO] vise_core bootstrap started;"
DEV = "[GtaModsDev] "
DIAG = "[GtaModsDiag] "
NS = "Nightshift 0.4 | "
RELOAD = re.compile(r"\b(?:un|re)load(?:ing|ed)?\b", re.I)
BUILD = re.compile(r'\bvodka: vodka build version=(?:"([^"]*)")?')
INPUT = re.compile(r"\binput script: played on pad slot 0,.*\bsteps=(\d{1,5})\b")
FPS = re.compile(r"\blarp_gpu::host: (\d{1,5}(?:\.\d{1,8})?) fps\b")
CRASH = re.compile(r"\b(?:panicked|unhandled exception|access violation|DXGI_ERROR_DEVICE_\w+|crashed)\b", re.I)


def _sample(payload):
    """Only copy validated fields. A malformed record must never enter a report."""
    if len(payload) > 1024:
        raise ValueError
    data = json.loads(payload)
    if (not isinstance(data, dict) or type(data.get("schema")) is not int or data["schema"] != 1
            or data.get("event") != "sample" or type(data.get("player")) is not bool):
        raise ValueError
    result = {"schema": 1, "event": "sample", "player": data["player"]}
    for key, minimum in (("seq", 1), ("hud_draws", 0), ("errors", 0)):
        value = data.get(key, 0 if key == "errors" else None)
        if type(value) is not int or not minimum <= value < 2**53:
            raise ValueError
        result[key] = value

    def number(x):
        return type(x) in (float, int) and abs(x) < 2**53

    for key in ("ms", "ticks"):
        if key in data:
            if type(data[key]) is not int or not 0 <= data[key] < 2**53:
                raise ValueError
            result[key] = data[key]
    for key in ("heading", "hp", "int", "wx"):
        if number(data.get(key)):
            result[key] = data[key]
    for key in ("loading", "car", "native"):
        if key in data:
            if type(data[key]) is not bool:
                raise ValueError
            result[key] = data[key]
    for key, size in (("pos", 3), ("clock", 2)):
        value = data.get(key)
        if isinstance(value, list) and len(value) == size and all(map(number, value)):
            result[key] = value
    return result


def _diagnostic(payload):
    if len(payload.encode("utf-8")) + len(DIAG) > 255:
        raise ValueError("Oversized diagnostics")
    data = json.loads(payload)
    if (not isinstance(data, dict) or type(data.get("schema")) is not int or data["schema"] != 1
            or data.get("event") != "diag" or data.get("model") != "banshee"):
        raise ValueError("Unexpected diagnostic")
    result = {"model": "banshee"}
    for key in ("native", "ui", "perf", "valid", "loaded"):
        if key in data or key in ("native", "ui", "perf"):
            if type(data.get(key)) is not bool:
                raise ValueError("Invalid flag")
            result[key] = data[key]
    for key in ("seq", "errors", "avg_us", "max_us"):
        if key in data or key in ("seq", "errors"):
            if type(data.get(key)) is not int or not int(key == "seq") <= data[key] < 2**53:
                raise ValueError("Invalid counter")
            result[key] = data[key]
    for key in ("ped", "vehicle"):
        if key in data:
            if not isinstance(data[key], str) or not re.fullmatch("0x[0-9A-F]{16}", data[key]):
                raise ValueError("Invalid model")
            result[key] = data[key]
    if "mps" in data:
        if type(data["mps"]) not in (int, float) or not 0 <= data["mps"] < 2**53:
            raise ValueError("Invalid speed")
        result["mps"] = data["mps"]
    return result


def _vise(text, nightshift, require_hud):
    starts = [match.start() for match in re.finditer("^" + re.escape(BOOT), text, re.M)]
    text = text[starts[-1]:] if starts else ""
    records = text.splitlines(keepends=True)
    # Free-form developer fields must not supply startup or player-ready markers.
    flags = inspect_log_text("".join(r for r in records if not r.removeprefix("[INFO] ").startswith((DEV, DIAG))))
    flags.update(malformed=0, read_errors=0, incomplete=False, ended=False, services=None,
                 fg_safe_mode=False, overlay_installed=False, diagnostics=None, diagnostic_samples=0,
                 diagnostic_errors=0, boots=len(starts), instance=0)
    latest = None
    samples = consecutive = 0
    needs_entry = False
    for record in records:
        line = record.removeprefix("[INFO] ").rstrip("\r\n")
        # A writer may have flushed a JSON object before its line terminator.
        if line.startswith((DEV.rstrip(), DIAG.rstrip())):
            if not record.endswith(("\n", "\r")):
                flags["incomplete"] = True
                continue
            if not line.startswith((DEV, DIAG)):
                flags["malformed"] += 1
                continue
        if line.startswith(DIAG):
            try:
                diag = _diagnostic(line[len(DIAG):])
            except (ValueError, RecursionError):
                flags["malformed"] += 1
                continue
            flags["diagnostics"] = diag
            flags["diagnostic_samples"] += 1
            flags["diagnostic_errors"] += diag["errors"]
            continue
        if line.startswith("Frame generation safe mode:"):
            flags["fg_safe_mode"] = True
        if line.startswith("DX12 ImGui overlay installed"):
            flags["overlay_installed"] = True
        if line.startswith(NS + "script loaded"):
            flags["services"] = None
        if match := re.fullmatch(r"Nightshift 0\.4 \| phone=(true|false) contacts=(\d{1,3}) wallet=(true|false) map=(true|false)", line):
            flags["services"] = {"phone": match[1] == "true", "contacts": int(match[2]),
                                 "wallet": match[3] == "true", "map": match[4] == "true"}
        if line.startswith(("vise_core shutdown", "vise_core shutting down")):
            flags["ended"] = True
        if line.startswith("unloaded plugin 'vise-luau.asi'"):
            flags["luau"] = False
        elif line.startswith("loaded plugin 'vise-luau.asi'"):
            flags["luau"] = True
        reloaded = not line.startswith(DEV) and RELOAD.search(line) and any(
            k in line.lower() for k in ("luau", "script", "gtamodsdev", "nightshiftlab"))
        if reloaded and ("scripts" in line.lower() or "nightshiftlab" in line.lower()):
            needs_entry = True
        elif line.startswith(NS + "script loaded"):
            needs_entry = False
        if (reloaded or line.startswith(("unloaded plugin ", "loaded plugin ")) or
                nightshift and line.startswith(NS + "player and save ready")):
            flags["instance"] += 1
            latest = None
            samples = consecutive = 0
            flags["diagnostics"] = None
            flags["diagnostic_samples"] = 0
        if not line.startswith(DEV):
            continue
        try:
            sample = _sample(line[len(DEV):])
        except (ValueError, RecursionError):
            flags["malformed"] += 1
            consecutive = 0
            continue
        flags["read_errors"] += sample["errors"]
        if latest and sample["seq"] <= latest["seq"]:
            flags["instance"] += 1
            samples = 0
        if (not latest or sample["seq"] != latest["seq"] + 1
                or require_hud and sample["hud_draws"] <= latest["hud_draws"]):
            consecutive = 0
        active = sample["player"] and not sample.get("loading") and sample.get("native", True)
        consecutive = consecutive + 1 if active else 0
        latest = sample
        samples += 1
    if needs_entry:
        flags["entry"] = flags["player_ready"] = False
    return flags, latest, samples, consecutive


def _vodka(lines):
    flags = dict(started=False, version=False, errors=0, crashed=False, ended=False, boots=0, input_steps=None)
    values = []
    for line in lines:
        if build := BUILD.search(line):
            flags.update(started=build[1] is not None, version=build[1] == "0.8.1",
                         errors=0, crashed=False, ended=False, boots=flags["boots"] + 1, input_steps=None)
            values.clear()
        if flags["started"] and line.endswith(("\n", "\r")) and (played := INPUT.search(line)):
            # A launch must have a single unambiguous plan.
            flags["input_steps"] = int(played[1]) if flags["input_steps"] is None else 0
        if re.search(r"^(?:\S+Z\s+)?\s*\[?(?:ERROR|FATAL)\b", line):
            flags["errors"] += 1
        if CRASH.search(line):
            flags["crashed"] = True
        if "title: ending" in line or "title: suspending (window closed)" in line:
            flags["ended"] = True
        if match := FPS.search(line):
            values.append(float(match[1]))
    return flags, dict(count=len(values), min=min(values, default=None), max=max(values, default=None),
                       mean=round(fmean(values), 2) if values else None, latest=values[-1] if values else None)


def read_vodka(vodka: Path):
    with vodka.open(encoding="utf-8-sig", errors="replace") as stream:
        return _vodka(stream)


def analyze(vise: Path, vodka: Path, *, nightshift: bool = True, require_hud: bool = True) -> dict:
    """Report observed startup and callback activity, never raw lines or visual claims."""
    waiting, failures = [], []
    try:
        text = vise.read_text(encoding="utf-8-sig", errors="replace")
    except OSError as exc:
        if not isinstance(exc, FileNotFoundError):
            waiting.append("Cannot read VISE log")
        text = ""
    v, latest, samples, consecutive = _vise(text, nightshift, require_hud)
    try:
        host, fps = read_vodka(vodka)
    except OSError as exc:
        if not isinstance(exc, FileNotFoundError):
            waiting.append("Cannot read VODKA log")
        host, fps = _vodka(())

    if not host["started"]:
        waiting.append("Waiting for VODKA startup")
    elif not host["version"]:
        failures.append("Expected VODKA 0.8.1")
    if not fps["count"]:
        waiting.append("Waiting for host FPS")
    if re.match(r" version=[^;]*;", text.rpartition(BOOT)[2]) and not v["vise"]:
        failures.append(f"Expected VISE {VISE_VERSION}")
    required = {"vise": "VISE", "target": "game 1.0.2.1", "luau": "vise-luau"}
    if nightshift:
        required.update(pocket="Nightshift Pocket 0.4.1", entry="Nightshift script", player_ready="player and save")
    missing = [name for key, name in required.items() if not v[key]]
    if missing:
        waiting.append("Waiting for " + ", ".join(missing))
    for key, message in (("errors", "VISE errors"), ("tick_errors", "Nightshift tick errors"),
                         ("malformed", "Malformed telemetry records")):
        if v[key]:
            failures.append(f"{message} ({v[key]})")
    if v["incomplete"]:
        waiting.append("Waiting for a complete telemetry record")
    v["passed"] = not missing and not (v["errors"] or v["tick_errors"] or v["malformed"] or v["ended"]
                                       or v["incomplete"])
    if host["crashed"] or host["errors"]:
        failures.append("VODKA crash or error recorded")
    if consecutive < 3:
        waiting.append("Need three consecutive player samples" + (" with increasing HUD draws" if require_hud else ""))
        if v["fg_safe_mode"] and require_hud:
            waiting.append("VISE frame generation safe mode skipped the HUD. Retry with --hud-dx12.")
    ended = ["Session ended"] if host["ended"] or v["ended"] else []
    status = "failed" if failures else "ended" if ended else "waiting" if waiting else "passed"
    return dict(passed=status == "passed", status=status, reasons=failures + ended + waiting,
                latest=latest, samples=samples, consecutive=consecutive, fps=fps, vise=v, vodka=host)
