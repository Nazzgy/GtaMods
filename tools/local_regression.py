"""Compare two completed playtest snapshots without opening logs or starting VODKA."""
from datetime import datetime
import math
from pathlib import Path
import re

import local_native
import local_profiles as profiles


MATCH = ("scenario", "nightshift", "adapter", "console", "resolution", "rt", "captures",
         "hold", "timeout", "frame_gen_compat", "title_a", "input_sha256", "save_sha256")
POCKET = "plugins/NightshiftPocket.asi"
LAB = "scripts/NightshiftLab.luau"
PROBE = "scripts/GtaModsDevTools.luau"


class _Incomplete(Exception):
    """Only raise with fixed diagnostic text. Session values are private."""


def _check(condition, reason="Invalid or missing evidence"):
    if not condition:
        raise _Incomplete(reason)


def _count(value):
    _check(type(value) is int and 0 <= value < 2**53)
    return value


def _flag(value):
    _check(type(value) is bool)
    return value


def _digest(value):
    return isinstance(value, str) and re.fullmatch("[a-f0-9]{64}", value)


def _session(meta):
    _check(meta["schema"] == "gtamods.play.v1", "Unknown session schema")
    _check(all(field in meta for field in MATCH), "Incomplete launch settings or input identity")
    started = datetime.fromisoformat(meta["started_utc"].replace("Z", "+00:00"))
    _check(started.utcoffset() is not None)
    clean = meta["profile"] == "clean"
    _check(meta["profile"] in profiles.NAMES and meta["scenario"] in ("startup", "walk"))
    _check(meta["frame_gen_compat"] in ("auto", "off"))
    _check(not clean or (meta["scenario"] == "startup" and meta["frame_gen_compat"] == "auto"))
    _check(_count(meta["hold"]) < _count(meta["timeout"]) and 5 <= meta["timeout"] <= 1800)
    for field in ("nightshift", "captures", "title_a"):
        _flag(meta[field])
    for field in ("adapter", "console", "resolution"):
        _check(isinstance(meta[field], str) and meta[field].strip())
    _check(meta["rt"] is None or isinstance(meta["rt"], str))
    scripted = meta["title_a"] or meta["scenario"] == "walk"
    _check(_digest(meta["input_sha256"]) if scripted else meta["input_sha256"] is None)
    _check(_digest(meta["save_sha256"]))

    builds = meta["builds"]
    _check(isinstance(builds, dict) and "vodka.exe" in builds and all(map(_digest, builds.values())))
    _check(len(set(map(str.casefold, builds))) == len(builds), "Ambiguous build paths")
    _check((LAB in builds) == (POCKET in builds) == meta["nightshift"])
    _check((PROBE in builds) != clean and not (clean and meta["nightshift"]))
    if not clean:
        _check({"vise.ini", "vise_core.dll", "plugins/vise-luau.asi"} <= builds.keys())
    plugins = meta.get("deployed_plugins", {})
    _check(isinstance(plugins, dict) and not (clean and plugins), "Invalid plugin deployment record")
    for path, sha in plugins.items():
        _check(path in builds and builds[path] == sha, "Plugin deployment does not match recorded build")
        _check(path.startswith("plugins/") and path.endswith(".asi"), "Invalid deployed plugin path")
        if path != POCKET:
            try:
                local_native.check_name(path.removeprefix("plugins/").removesuffix(".asi"))
            except ValueError:
                raise _Incomplete("Invalid or reserved deployed plugin name") from None

    # Keep every native hash until both sessions establish the same deployment.
    host = {name: sha for name, sha in builds.items()
            if not (name.startswith("scripts/") and name.endswith(".luau"))}
    return started, host


def _observe(meta, result):
    _check(result["schema"] == "gtamods.result.v1", "Unknown result schema")
    _check(result["status"] in ("passed", "failed", "timeout"), "Run has no final decision")
    _check(result["shutdown"] in ("closed", "already-exited", "close-error", "close-refused", "close-timeout"),
           "Run needs a recorded shutdown attempt")
    code = result["exit_code"]
    _check(type(code) is int or (code is None and result["shutdown"] != "closed"))
    elapsed = result["elapsed_seconds"]
    _check(type(elapsed) in (float, int) and math.isfinite(elapsed) and elapsed >= 0)
    evidence = result["evidence"]
    _check(evidence["status"] in ("waiting", "failed", "ended", "passed"))
    _check(_flag(evidence["passed"]) == (evidence["status"] == "passed"))
    failures = []
    if result["status"] != "passed":
        failures.append("Launch " + result["status"])
    if result["shutdown"] != "closed" or code != 0:
        failures.append("Shutdown or exit failed")
    if "final_logs" in result:
        final = result["final_logs"]["status"]
        _check(final in ("passed", "ended", "failed", "waiting"), "Invalid final log check")
        if final not in ("passed", "ended"):
            failures.append("Final log check failed")
    if not _flag(result["original_files_unchanged"]):
        failures.append("Original profile changed")
    if not evidence["passed"]:
        failures.append("Readiness failed")
    if result["status"] == "passed":
        _check(elapsed >= meta["hold"], "Hold did not complete")
        if meta["captures"]:
            _check(isinstance(result["final_frame"], str) and re.fullmatch(r"frame-[^/\\]+\.png", result["final_frame"]),
                   "Missing final capture record")
    if meta["scenario"] == "walk":
        if result["status"] == "passed":
            _check(result.get("movement") is not None, "Missing movement check")
        if result.get("movement") is not None and not _flag(result["movement"]["passed"]):
            failures.append("Movement check failed")
        if meta.get("ack_marker") and result["status"] == "passed" and not _flag(result["movement"]["interaction"]["passed"]):
            failures.append("Interaction check failed")

    host = evidence["vodka"]
    clean = meta["profile"] == "clean"
    flags = {key: _flag(host[key]) for key in ("started", "version", "crashed", "ended")}
    if not flags["started"] or not flags["version"] or flags["crashed"] or flags["ended"] or _count(host["errors"]):
        failures.append("VODKA startup or runtime failure")
    if _count(evidence["fps"]["count"]) < (2 if clean else 1):
        failures.append("Missing host intervals")
    summary = {"profile": meta["profile"], "scenario": meta["scenario"], "status": result["status"],
               "elapsed_seconds": elapsed, "shutdown": result["shutdown"], "exit_code": code}
    if clean:
        return summary, failures

    vise = evidence["vise"]
    required = ("vise", "target", "luau", "passed")
    if meta["nightshift"]:
        required += ("pocket", "entry", "player_ready")
        services = vise["services"]
        if services is None or not (all(_flag(services[k]) for k in ("phone", "wallet", "map"))
                                    and _count(services["contacts"]) == 5):
            failures.append("Nightshift services unavailable")
    if not all(_flag(vise[k]) for k in required) or _flag(vise["ended"]):
        failures.append("VISE or script readiness lost")
    _check(not _flag(vise["incomplete"]), "Partial telemetry record")
    if "diagnostic_errors" in vise:
        summary["diagnostic_errors"] = _count(vise["diagnostic_errors"])
        summary["diagnostic_samples"] = _count(vise["diagnostic_samples"])
    for field in ("errors", "tick_errors", "malformed", "read_errors"):
        summary[field] = _count(vise[field])
        if field != "read_errors" and summary[field]:
            failures.append("VISE " + field.replace("_", " "))

    samples = summary["samples"] = _count(evidence["samples"])
    streak = summary["consecutive"] = _count(evidence["consecutive"])
    latest = evidence["latest"]
    _check(streak <= samples and (latest is None) == (samples == 0))
    if latest is not None:
        _check(type(latest["schema"]) is int and latest["schema"] == 1 and latest["event"] == "sample")
        _check(_count(latest["seq"]) >= samples and _count(latest["errors"]) <= summary["read_errors"])
        if not _flag(latest["player"]) or _flag(latest.get("loading", False)) or not _flag(latest.get("native", True)):
            failures.append("Player unavailable")
    summary["hud_callbacks"] = _count(latest["hud_draws"]) if latest else 0
    if streak < 3 or summary["hud_callbacks"] < streak - 1:
        failures.append("Player sample streak or HUD activity lost")
    return summary, failures


def compare_runs(baseline: Path, candidate: Path) -> dict:
    """Return sanitized diagnostics. A pass requires two independent, comparable runs."""
    report = {"schema": "gtamods.regression.v1"}

    def finish(status, reasons):
        return {**report, "status": status, "passed": status == "stable", "reasons": reasons}

    sessions = []
    for label, run in (("baseline", baseline), ("candidate", candidate)):
        try:
            meta = profiles.load(profiles.plain(run / "session.json"))
            start, host = _session(meta)
            result = profiles.load(profiles.plain(run / "result.json"))
            report[label], failures = _observe(meta, result)
        except _Incomplete as exc:
            return finish("inconclusive", [f"{exc} ({label})"])
        except (OSError, ValueError, KeyError, TypeError, AttributeError, RecursionError, OverflowError):
            return finish("inconclusive", [f"Unreadable or incomplete {label} records"])
        sessions.append((meta, start, host, failures))
    (old, start, host, prior), (new, other, runtime, failures) = sessions
    if start == other:
        return finish("inconclusive", ["Expected two independent launches"])
    mismatches = [f"Different {key}" for key in MATCH if old[key] != new[key]]
    if (old.get("ack_marker") or None) != (new.get("ack_marker") or None):
        mismatches.append("Different interaction checks")
    if (old["profile"] == "clean") != (new["profile"] == "clean"):
        mismatches.append("Different profile types")
    if "deployed_plugins" in old and "deployed_plugins" in new:
        if old["deployed_plugins"].keys() != new["deployed_plugins"].keys():
            mismatches.append("Different native plugin ownership")
        else:
            for path in old["deployed_plugins"]:
                del host[path], runtime[path]
    if host != runtime:
        mismatches.append("Different runner, runtime or configuration")
    if mismatches:
        return finish("incompatible", mismatches)
    if host["vodka.exe"] != profiles.RUNNER_SHA:
        return finish("inconclusive", ["Unexpected VODKA runner build"])
    if prior:
        return finish("inconclusive", [reason + " (baseline)" for reason in prior])

    if old["profile"] != "clean":
        before, after = report["baseline"], report["candidate"]
        delta = report["delta"] = {key: after[key] - before[key] for key in
                                   ("samples", "consecutive", "hud_callbacks", "read_errors")}
        if delta["read_errors"] > 0:
            failures.append("Probe read errors increased")
        if "diagnostic_errors" in before and "diagnostic_errors" in after:
            delta["diagnostic_errors"] = after["diagnostic_errors"] - before["diagnostic_errors"]
            if delta["diagnostic_errors"] > 0:
                failures.append("Diagnostic read errors increased")
            if before["diagnostic_samples"] and not after["diagnostic_samples"]:
                failures.append("Diagnostic stream missing")
        elif not failures and ("diagnostic_errors" in before or "diagnostic_errors" in after):
            return finish("inconclusive", ["Different diagnostic coverage"])
        counters = {"samples": "samples", "consecutive": "consecutive samples", "hud_callbacks": "HUD callbacks"}
        drops = [f"At least 50% fewer {label}" for key, label in counters.items() if 2 * after[key] <= before[key]]
        if drops and not failures:
            return finish("inconclusive", drops)
    return finish("regression" if failures else "stable", failures)
