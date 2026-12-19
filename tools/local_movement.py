"""Fixed VODKA input and a coordinate-free check of the matching DevTools samples."""
import math
from pathlib import Path
import re

from local_telemetry import BOOT, DEV, NS, RELOAD, _sample


START_SECONDS = 105
END_SECONDS = 106.5
_STICK = ((START_SECONDS, 0.22), (START_SECONDS + 0.1, 0.45), (START_SECONDS + 0.2, 0.65),
          (END_SECONDS - 0.2, 0.45), (END_SECONDS - 0.1, 0.22), (END_SECONDS, 0))
STICK_STEPS = len(_STICK)
_START = START_SECONDS * 1000
_END = int(END_SECONDS * 1000)
_PRE = _START - 5000
_POST = _END + 1500
_MAX_GAP = 1750


def script_text(title_a: bool) -> str:
    """Positive Y on the left stick only. The last step returns it to the host."""
    title = "f720 press A 150\n" if title_a else ""
    return title + "".join(f"{when:.1f}s stick l 0 {level}\n" for when, level in _STICK)


def _interrupted(line, in_window):
    if line.startswith(("vise_core shut", "unloaded plugin ", "[ERROR]", "[FATAL]")):
        return True
    if RELOAD.search(line) and any(k in line.lower() for k in ("luau", "script", "plugin", "gtamodsdev", "nightshift")):
        return True
    # Player and save readiness can change during loading, before the baseline.
    return in_window and line.startswith(("loaded plugin ", NS + "script loaded", NS + "waiting for player",
                                          NS + "save unavailable", NS + "player and save ready"))


def _observations(text, offset, events):
    """Read one launch. Never join evidence across script instances or save changes."""
    boot = False
    last = None
    for line in text.splitlines():
        if line.startswith(BOOT):
            if boot:
                raise ValueError("VISE restarted during walk check")
            boot = True
        if not boot:
            continue
        if line.startswith("[INFO] [Interaction] "):
            events.append(line.removeprefix("[INFO] [Interaction] "))
        line = line.removeprefix("[INFO] ")
        if not line.startswith(DEV):
            if _interrupted(line, last is not None and last["ms"] + offset >= _PRE):
                raise ValueError("VISE session or script state changed")
            continue
        try:
            sample = _sample(line[len(DEV):])
        except (ValueError, RecursionError):
            raise ValueError("Malformed walk telemetry") from None
        if type(sample.get("ms")) is not int or sample["ms"] < 0:
            raise ValueError("Missing or invalid VISE uptime")
        age = sample["ms"] + offset
        if last and (sample["seq"] != last["seq"] + 1 or sample["ms"] <= last["ms"]):
            raise ValueError("Discontinuous walk sample sequence or clock")
        if age >= _PRE:
            if (not sample["player"] or sample.get("car") is not False or sample["errors"]
                    or sample.get("loading") or not sample.get("native", True) or "pos" not in sample
                    or type(sample.get("ticks")) is not int or sample["ticks"] < 1):
                raise ValueError("Missing healthy on-foot telemetry")
            if last and last["ms"] + offset >= _PRE:
                if (sample["ms"] - last["ms"] > _MAX_GAP or sample["ticks"] <= last["ticks"]
                        or sample["hud_draws"] <= last["hud_draws"]):
                    raise ValueError("Stale walk telemetry or HUD callbacks")
                if math.dist(sample["pos"], last["pos"]) > 3:
                    raise ValueError("Abrupt position change during walk check")
            yield age, sample["pos"]
        last = sample


def _summary(rows):
    if not rows:
        return {"samples": 0}
    return {"samples": len(rows), "first_ms": rows[0][0], "last_ms": rows[-1][0],
            "max_from_first": round(_drift(rows), 3)}


def _drift(rows):
    return max(math.dist(rows[0][1], pos) for _, pos in rows)


def _interaction(events, ack_marker, offset):
    """Require one timed action followed by one outcome in the same VISE instance."""
    axis = ack_marker == "axis"
    action = "Axis" if axis else "R3"
    actions = [i for i, line in enumerate(events) if line.startswith(("Axis acknowledged", "R3 acknowledged"))]
    markers = [i for i, line in enumerate(events) if line == "Marker acknowledged"]
    event = held = None
    if len(actions) == 1:
        pattern = action + r" acknowledged ms=(\d{1,12})" + (r" held_ms=(\d{1,12})" if axis else "")
        if match := re.fullmatch(pattern, events[actions[0]]):
            event = int(match[1]) + offset
            if axis:
                held = int(match[2])
    ok = event is not None and len(markers) == 1 and markers[0] > actions[0]
    if axis:
        # A previous, interrupted attempt can precede this hold by many seconds.
        ok = ok and 300 <= held <= 1700 and 104500 <= event - held and event <= 107500
    else:
        ok = ok and 100000 <= event <= 102500
    result = dict(passed=ok, action=action, events=len(actions), time_ms=event, acknowledged_once=len(markers) == 1)
    if axis:
        result["held_ms"] = held
    return result


def evaluate(vise: Path, *, clock_offset_ms: int, ack_marker=False) -> dict:
    """Check correlation with process time. The launcher checks process and log liveness."""
    pre, motion, post, events = [], [], [], []
    result = {}

    def finish(status, reason=None):
        return dict(result, status=status, passed=status == "passed", reasons=[reason] if reason else [],
                    pre=_summary(pre), motion=_summary(motion), post=_summary(post))

    if type(clock_offset_ms) is not int or not 0 <= clock_offset_ms <= _PRE:
        return finish("failed", "Invalid VISE bootstrap time for walk check")
    result["clock_offset_ms"] = clock_offset_ms
    try:
        text = vise.read_text(encoding="utf-8-sig", errors="replace")
    except OSError:
        return finish("waiting", "Waiting for VISE walk log")
    if text and not text.endswith("\n"):
        return finish("waiting", "Waiting for complete VISE log line")
    try:
        for age, pos in _observations(text, clock_offset_ms, events):
            if age < _START:
                pre.append((age, pos))
            elif age < _POST:
                motion.append((age, pos))
            else:
                post.append((age, pos))
    except ValueError as exc:
        return finish("failed", str(exc))

    if not motion and not post:
        return finish("waiting", "Waiting for scheduled walk")
    if len(pre) < 3 or pre[-1][0] - pre[0][0] < 1800 or _drift(pre) > 0.15:
        return finish("failed", "Insufficient stationary on-foot baseline")
    if not post:
        return finish("waiting", "Waiting for post-walk observations")
    if not motion or motion[0][0] >= _END:
        return finish("failed", "No sample during stick input")

    origin = pre[-1][1][:2]
    response = max(math.dist(origin, pos[:2]) for age, pos in motion if age <= _END + 1000)
    distance = math.dist(origin, post[0][1][:2])
    result.update(response=round(response, 3), displacement=round(distance, 3))
    if response < 0.25 or not 0.5 <= distance <= 5:
        return finish("failed", "Expected short horizontal displacement near scheduled input")
    if _drift(post) > 0.20:
        return finish("failed", "Player did not settle after stick release")
    if len(post) < 3 or post[-1][0] - post[0][0] < 1800:
        return finish("waiting", "Waiting for stationary post-walk samples")
    if ack_marker:
        result["interaction"] = _interaction(events, ack_marker, clock_offset_ms)
        if not result["interaction"]["passed"]:
            return finish("failed", "No unique in-window marker acknowledgment")
    return finish("passed")
