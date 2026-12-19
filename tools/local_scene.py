"""Read-only checks on two VODKA renderer captures. No desktop or input access."""
from pathlib import Path
import re
from statistics import pstdev
import struct
import zlib

import local_profiles as profiles


FRAME = re.compile(r"frame-([1-9][0-9]{0,18})\.png")
MAX_BYTES = 40 * 1024 * 1024
MIN_CONTRAST = 0.02
MIN_CHANGE = 0.005
MAX_REFERENCE_ERROR = 0.08


class SceneError(ValueError):
    """Only fixed, path-free diagnostics are safe to include in a report."""


def _check(condition, reason):
    if not condition:
        raise SceneError(reason)


def _decode(data):
    """Accept the pinned VODKA 0.8.1 RGB layout only. Bound the inflated size by IHDR."""
    data = memoryview(data)
    _check(data[:8] == b"\x89PNG\r\n\x1a\n" and len(data) <= MAX_BYTES, "invalid PNG signature or size")
    offset = 8
    compressed = bytearray()
    while True:
        _check(offset + 12 <= len(data), "truncated PNG")
        length, kind = struct.unpack_from(">I4s", data, offset)
        end = offset + 8 + length
        _check(end + 4 <= len(data), "truncated PNG chunk")
        crc, = struct.unpack_from(">I", data, end)
        _check(zlib.crc32(data[offset + 4:end]) == crc, "PNG checksum mismatch")
        payload = data[offset + 8:end]
        if offset == 8:
            _check(kind == b"IHDR" and length == 13, "invalid PNG header")
            width, height, depth, color, compression, filtering, interlace = struct.unpack(">IIBBBBB", payload)
            _check(0 < width <= 8192 and 0 < height <= 8192 and width * height <= 4096 * 2304,
                   "unsupported dimensions")
            _check((depth, color, compression, filtering, interlace) == (8, 2, 0, 0, 0),
                   "expected a VODKA RGB capture")
        elif kind == b"IDAT":
            compressed.extend(payload)
        elif kind == b"IEND":
            _check(length == 0 and end + 4 == len(data), "invalid PNG ending")
            break
        else:
            raise SceneError("unexpected chunk in VODKA capture")
        offset = end + 4
    stride = 3 * width + 1
    expected = stride * height
    stream = zlib.decompressobj()
    rows = stream.decompress(compressed, expected + 1)
    _check(len(rows) == expected and stream.eof and not stream.unused_data, "invalid PNG data length")
    _check(not any(rows[::stride]), "expected unfiltered VODKA rows")
    return width, height, rows


def _grid(width, height, rows):
    """Area means on a 16 by 9 grid, three values per cell in the range [0, 1]."""
    stride = 3 * width + 1
    cells = []
    for y in range(9):
        top, bottom = y * height // 9, (y + 1) * height // 9
        lines = max(1, bottom - top)
        for x in range(16):
            left, right = x * width // 16, (x + 1) * width // 16
            pixels = max(1, right - left)
            start = top * stride + 1 + left * 3
            for channel in range(3):
                offsets = range(start + channel, start + channel + lines * stride, stride)
                total = sum(sum(rows[i:i + 3 * pixels:3]) for i in offsets)
                cells.append(total / (255 * lines * pixels))
    return cells


def _read(path):
    with path.open("rb") as source:
        return source.read(MAX_BYTES + 1)


def _measure(path, report, role):
    width, height, rows = _decode(_read(profiles.plain(path)))
    grid = _grid(width, height, rows)
    contrast = max(pstdev(grid[c::3]) for c in range(3))
    report[role] = {"width": width, "height": height, "contrast": round(contrast, 6)}
    _check(contrast >= MIN_CONTRAST, "blank or low-contrast frame")
    return grid


def _number(name):
    match = isinstance(name, str) and FRAME.fullmatch(name)
    _check(match, "missing or invalid recorded frame name")
    return int(match[1])


def _legacy_initial(folder, last):
    # Older result files recorded only the final capture. Exclude automatic
    # power-of-two captures so an unrelated startup frame cannot prove change.
    numbers = (int(m[1]) for path in folder.iterdir() if (m := FRAME.fullmatch(path.name)))
    choices = [n for n in numbers if n < last and n & (n - 1)]
    _check(len(choices) == 1, "no unambiguous earlier requested frame")
    return f"frame-{choices[0]}.png"


def _mae(first, second):
    return sum(abs(a - b) for a, b in zip(first, second)) / len(first)


def inspect_scene(run: Path, reference: Path | None = None) -> dict:
    report = {
        "schema": "gtamods.scene.v1", "passed": False, "status": "failed", "reasons": [],
        "thresholds": {"min_contrast": MIN_CONTRAST, "min_change_mae": MIN_CHANGE,
                       "max_reference_mae": MAX_REFERENCE_ERROR},
        "reference_similar": None, "gameplay_inputs_verified": False, "hud_visibility_verified": False,
    }
    role = "session"
    try:
        profiles.plain(run)
        session = profiles.load(profiles.plain(run / "session.json"))
        _check(isinstance(session, dict) and session.get("schema") == "gtamods.play.v1", "unknown session")
        _check(session.get("captures") is True, "renderer captures were disabled")
        role = "result"
        result = profiles.load(profiles.plain(run / "result.json"))
        _check(isinstance(result, dict) and result.get("schema") == "gtamods.result.v1", "unknown result")
        _check(result.get("status") != "timeout", "session timed out")
        evidence = result.get("evidence")
        _check(result.get("status") == "passed" and isinstance(evidence, dict) and evidence.get("passed") is True
               and result.get("original_files_unchanged") is True and result.get("exit_code") in (0, None),
               "session checks did not pass")
        role = "final"
        last = _number(result.get("final_frame"))
        folder = profiles.plain(run / "frames")
        final_path = folder / result["final_frame"]
        report["final_frame"] = last
        final = _measure(final_path, report, role)
        role = "initial"
        recorded = "initial_frame" in result
        name = result["initial_frame"] if recorded else _legacy_initial(folder, last)
        first = _number(name)
        _check(first < last, "expected an earlier frame")
        report.update(initial_frame=first, initial_source="recorded" if recorded else "inferred")
        initial = _measure(folder / name, report, role)
        change = _mae(initial, final)
        report["change_mae"] = round(change, 6)
        if change < MIN_CHANGE:
            report["reasons"].append("Static or nearly static captures")
        if reference is not None:
            role = "reference"
            _check(not reference.samefile(final_path), "use a separate known capture")
            known = _measure(reference, report, role)
            error = _mae(final, known)
            report.update(reference_mae=round(error, 6), reference_similar=error <= MAX_REFERENCE_ERROR)
            _check(report["reference_similar"], "scene differs from reference")
    except SceneError as exc:
        report["reasons"].append(f"{role}: {exc}")
    except FileNotFoundError:
        report["reasons"].append(f"{role}: missing file")
    except (OSError, ValueError, RecursionError, zlib.error):
        report["reasons"].append(f"{role}: invalid or unreadable file")
    if not report["reasons"]:
        report.update(status="passed", passed=True)
    return report
