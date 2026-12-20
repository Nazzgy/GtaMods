"""Launch a disposable runner. No desktop capture, injected input or forced shutdown."""
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from gtamods import ROOT, dependencies, digest, require
import local_deploy
import local_carry
import local_movement
import local_profiles as profiles
from local_telemetry import analyze, read_vodka


def read_plan(settings, cfg, launcher):
    proc = subprocess.run([launcher, "--playtest-plan", settings], cwd=launcher.parent, capture_output=True,
                          timeout=45, check=True)
    plan = json.loads(proc.stdout)
    warm = plan["localWarm"]
    args = warm["args"]
    game = Path(cfg["paths"]["gameDir"]) / profiles.GAME_EXE
    require(Path(warm["program"]) == launcher.with_name("vodka.exe") and
            Path(warm["cwd"]) == launcher.parent and len(args) >= 3 and args[0] == "run"
            and isinstance(args[1], str) and Path(args[1]) == game and args[2] == "--execute",
            "Unexpected VODKA playtest plan")
    require(Path(warm["env"]["LARP_CACHE_DIR"]) == Path(cfg["paths"]["cacheDir"]),
            "Unexpected shader cache in plan")
    return plan["adapter"], warm


# Leave an ambient pose before the measured walk without touching its vertical axis.
RELEASE_IDLE = "96.6s stick l 0.65 0\n96.8s stick l 0 0\n"


def environment(warm, run, frames, title_a=False, scenario="startup", ack_marker=False, release_idle=False):
    # Reuse the saved console, graphics settings and compatible shader cache. No
    # inherited LARP diagnostics, alternate mods, scripted input or profile overrides.
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("LARP_", "VISE_"))}
    for key, value in warm["env"].items():
        if value is not None and (key.startswith("LARP_") or key == "NO_COLOR"):
            env[key] = value
    for key in list(env):
        if key.startswith(("LARP_CAPTURE", "LARP_DUMP_")) or key in (
                "LARP_MODS_DIR", "LARP_MFG_UNLOCKER", "LARP_INPUT_SCRIPT"):
            env.pop(key, None)
    runner = run / "runner"
    for key, sub in (("LARP_SHADER_REPLACE", "shader-replace"), ("LARP_DLSS_PATH", "dlss"),
                     ("LARP_STREAMLINE_DIR", "streamline"), ("LARP_FSR_PATH", "fsr"),
                     ("LARP_XESS_PATH", "xess")):
        env[key] = str(runner / sub)
    env.update(LARP_DATA_DIR=str(run / "data"), LARP_LOG_FILE=str(run / "vodka.log"),
               LARP_NO_MODS="1", LARP_LOG="info")
    bindings = run / "bindings.ini"
    if env.get("LARP_MNK_BINDINGS"):
        source = Path(env["LARP_MNK_BINDINGS"])
        if not source.is_absolute():
            require(not source.anchor, "Ambiguous launcher bindings path")
            source = Path(warm["cwd"]) / source
        if source.is_file():
            shutil.copyfile(source, bindings)
    env["LARP_MNK_BINDINGS"] = str(bindings)
    if title_a:
        # All steps are fixed and process-local. Never replay arbitrary input files.
        script = run / "title-input.txt"
        steps = "f720 press A 150\n"
        if scenario in local_carry.SCENARIOS:
            steps += local_carry.script_text(scenario)
        if scenario == "walk":
            if release_idle:
                steps += RELEASE_IDLE
            steps += ("101s press RIGHT_STICK 350\n" if ack_marker and ack_marker != "axis" else "")
            steps += local_movement.script_text(False)
        with script.open("x", encoding="ascii", newline="\n") as out:
            out.write(steps)
        env["LARP_INPUT_SCRIPT"] = str(script)
    if frames:
        folder = run / "frames"
        folder.mkdir()
        env["LARP_CAPTURE"] = str(folder)
    return env


def save_hashes(source):
    result = {"settings.ini": digest(profiles.plain(source / "settings.ini"))}
    for part in ("saves", "storage"):
        result.update({part + "/" + rel: sha for rel, sha in profiles.inventory(source / part).items()})
    return result


def verify_originals(source, hashes):
    try:
        return save_hashes(source) == hashes
    except (OSError, ValueError):
        return False


def copy_save(source, dest):
    hashes = save_hashes(source)
    dest.mkdir(parents=True)
    for part in ("saves", "storage"):
        (dest / part).mkdir()
    for rel in hashes:
        target = dest / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / rel, target)
    require(save_hashes(dest) == hashes == save_hashes(source), "Profile changed during snapshot")
    return hashes


def copy_runner(profile, destination):
    local_deploy.check_pending(profile)
    expected = profiles.load(profile / "profile.json")["files"].copy()
    expected.update(local_deploy.expected_changes(profile))
    require(expected == profiles.inventory(profile / "runner"), "Unexpected or modified profile files")
    shutil.copytree(profile / "runner", destination, copy_function=shutil.copyfile)
    require(profiles.inventory(destination) == expected, "Profile changed during copy")
    local_deploy.check_pending(profile)
    return expected


def deployment_provenance(profile, files, ack):
    """Bind the required scripts and mod plugins to the verified runner copy."""
    projects = local_deploy.deployed_projects(profile)
    required = {"DevTools": "scripts/GtaModsDevTools.luau"}
    if ack:
        required["examples/Interaction"] = "scripts/Interaction.luau"
    for name, entry in required.items():
        owned = projects.get(name, {})
        require(entry in owned and owned.items() <= files.items(),
                f"Deploy tested {name} with verified ownership before launching")
    plugins = local_deploy.deployed_plugins(profile)
    require(plugins.items() <= files.items(), "Deployed plugins changed during copy")
    return plugins


def version():
    proc = subprocess.run(["git", "-C", ROOT, "rev-parse", "HEAD"], capture_output=True, text=True)
    if proc.returncode:
        return {"commit": None}
    dirty = subprocess.check_output(["git", "-C", ROOT, "status", "--porcelain"])
    return {"commit": proc.stdout.strip(), "dirty": bool(dirty)}


@contextmanager
def session_lock(home):
    # The OS releases byte-range locks on process exit, including interruption.
    import msvcrt
    with profiles.child(home, "profiles", "live.lock").open("a+b") as f:
        f.seek(0)
        msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        yield


def close_owned(proc, executable):
    """Ask the exact child to exit via its normal close handler. Never kill it."""
    if proc.poll() is not None:
        return "already-exited"
    shell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    code = ("$p=Get-Process -Id " + str(proc.pid) + " -ErrorAction Stop; "
            "if($p.Path -ne $env:GTAMODS_CHILD -or !$p.CloseMainWindow()){exit 2}")
    request = subprocess.run([shell, "-NoProfile", "-NonInteractive", "-Command", code],
                             env={**os.environ, "GTAMODS_CHILD": str(executable)}, timeout=15)
    if request.returncode and proc.poll() is None:
        return "close-refused"
    try:
        proc.wait(timeout=45)
    except subprocess.TimeoutExpired:
        return "close-timeout"
    return "closed"


def observe(run, metadata):
    clean = metadata["profile"] == "clean"
    state = analyze(run / "runner/vise.log", run / "vodka.log", nightshift=metadata["nightshift"])
    if metadata["nightshift"] and state["passed"] and state["vise"]["services"] != {
            "phone": True, "contacts": 5, "wallet": True, "map": True}:
        state.update(status="waiting", passed=False, reasons=["Waiting for phone, five contacts, wallet and map"])
    if clean:
        # The clean baseline is deliberately VODKA-only. No claim about player readiness.
        host = state["vodka"]
        passed = host["version"] and state["fps"]["count"] >= 2 and state["status"] == "waiting"
        if passed:
            state.update(status="passed", passed=True, reasons=[])
        elif state["status"] == "waiting":
            state["reasons"] = ["Waiting for VODKA and two FPS intervals"]
    return state


def final_capture(folder, previous):
    """Wait for VODKA to consume 'now' and finish writing a new frame."""
    marker = folder / "now"
    if marker.exists():
        return None
    for frame in sorted(folder.glob("frame-*.png"), key=lambda f: f.stat().st_mtime_ns, reverse=True):
        if frame.name in previous or frame.stat().st_size < 32:
            continue
        try:
            with frame.open("rb") as stream:
                if stream.read(8) != b"\x89PNG\r\n\x1a\n":
                    continue
                stream.seek(-12, os.SEEK_END)
                if stream.read() == b"\x00\x00\x00\x00IEND\xaeB`\x82":
                    return frame.name
        except PermissionError:
            continue
    return None


def check_walk(run, elapsed, metadata, evidence, offsets):
    """Keep process time and VISE uptime separate. Estimate lag from live samples."""
    latest = evidence.get("latest") or {}
    ms = latest.get("ms")
    if elapsed < 100 and type(ms) is int and evidence["passed"]:
        offsets.setdefault(latest["seq"], max(0, round(elapsed * 1000) - ms))
    if elapsed < 96:
        return {"status": "waiting", "passed": False, "reasons": ["Waiting for walk baseline"]}

    def failed(reason):
        return {"status": "failed", "passed": False, "reasons": [reason]}

    if evidence.get("vise", {}).get("incomplete") and offsets and type(ms) is int:
        if abs(elapsed * 1000 - ms - min(list(offsets.values())[-10:])) <= 4000:
            return {"status": "waiting", "passed": False, "reasons": ["Waiting for a complete sample"]}
    if len(offsets) < 3 or not evidence["passed"] or latest.get("car") is not False or type(ms) is not int:
        return failed("Missing current on-foot player or VISE clock")
    offset = min(list(offsets.values())[-10:])
    if abs(elapsed * 1000 - ms - offset) > 4000:
        return failed("VISE sample clock stalled or changed")
    host = evidence.get("vodka")
    if host is None:
        try:
            host, _ = read_vodka(run / "vodka.log")
        except OSError:
            return failed("Cannot read the runner input plan")
    ack = metadata["ack_marker"]
    steps = 1 + local_movement.STICK_STEPS + int(bool(ack) and ack != "axis")
    if metadata.get("release_idle"):
        steps += len(RELEASE_IDLE.splitlines())
    if not host["version"] or host["ended"] or host["errors"] or host["crashed"] or host["input_steps"] != steps:
        return failed("The runner did not confirm the expected input plan")
    return local_movement.evaluate(run / "runner/vise.log", clock_offset_ms=offset, ack_marker=ack)


def poll_seconds(metadata, age):
    # A one-second polling interval aliases the ~1 Hz game samples. Bound the
    # observation delay while estimating the clock offset before the walk.
    return 0.08 if metadata.get("scenario") == "walk" and 90 <= age < 100 else 1.0


def await_ready(run, proc, metadata, args):
    started = time.monotonic()
    clean = metadata["profile"] == "clean"
    freshness = 12 if clean else 4
    stable = first_counter = None
    last_progress = last_poll = started
    last = last_message = last_instance = last_ms = None
    initial_files = initial_frame = movement = None
    offsets = {}
    previous_frames = final_frame = None
    capture_second = -1
    while True:
        now = time.monotonic()
        evidence = observe(run, metadata)
        latest = evidence.get("latest") or {}
        counter = evidence["fps"]["count"] if clean else latest.get("seq")
        ms = latest.get("ms")
        instance = (evidence.get("vodka", {}).get("boots"),)
        if not clean:
            vise = evidence.get("vise", {})
            # A reload or a lost readiness streak can be hidden between polls,
            # even if the latest sequence number already exceeds the old one.
            streak_start = counter - evidence.get("consecutive", counter) if counter is not None else None
            instance += (vise.get("boots"), vise.get("instance"), streak_start)
        changed = (last_instance is not None and instance != last_instance or
                   last is not None and counter is not None and counter < last)
        if last_ms is not None and ms is not None:
            same_sample = counter == last and ms == last_ms
            advanced = counter != last and 0 < ms - last_ms <= freshness * 1000
            changed = changed or not (same_sample or advanced)
        gap = now - last_poll > freshness or counter != last and now - last_progress > freshness
        if changed or gap:
            offsets.clear()
        if changed or gap or not evidence["passed"]:
            stable = None
            previous_frames = final_frame = None
            initial_files = initial_frame = None
        if changed or counter != last:
            last_progress = now
        last_poll, last, last_ms, last_instance = now, counter, ms, instance
        if metadata.get("scenario") in local_carry.SCENARIOS and initial_frame:
            age = int(now - started)
            end = 161 if metadata["scenario"] == "carry" else 191
            if metadata["scenario"] in local_carry.DRIVES:
                end = 248
            if 105 <= age <= end and age != capture_second and previous_frames is None:
                (run / "frames" / "now").touch(exist_ok=True)
                capture_second = age
        if metadata.get("scenario") == "walk":
            movement = check_walk(run, now - started, metadata, evidence, offsets)
        if initial_files is not None and not initial_frame:
            initial_frame = final_capture(run / "frames", initial_files)
        if evidence["passed"]:
            if stable is None:
                stable = now
                first_counter = counter
            if args.frames and initial_files is None and not (run / "frames/now").exists():
                # VODKA consumes this flag to capture the next complete scene.
                initial_files = {p.name for p in (run / "frames").glob("frame-*.png")}
                (run / "frames/now").touch(exist_ok=False)
        status = "waiting"
        if proc.poll() is not None or evidence["status"] in ("failed", "ended"):
            status = "failed"
        elif movement and movement["status"] == "failed":
            status = "failed"
            evidence["reasons"].extend(movement["reasons"])
        elif now - started >= args.timeout:
            status = "timeout"
        elif stable is not None:
            if now - last_progress > freshness:
                evidence["reasons"].append("Telemetry stopped progressing")
                status = "failed"
            elif now - stable >= args.hold and (not args.hold or counter > first_counter):
                if movement and not movement["passed"]:
                    evidence["reasons"].extend(movement["reasons"])
                elif not args.frames:
                    status = "passed"
                elif not initial_frame:
                    evidence["reasons"].append("Waiting for the initial renderer frame")
                else:
                    folder = run / "frames"
                    if previous_frames is None:
                        if not (folder / "now").exists():
                            previous_frames = {p.name for p in folder.glob("frame-*.png")}
                            (folder / "now").touch(exist_ok=False)
                    else:
                        final_frame = final_capture(folder, previous_frames)
                    if final_frame:
                        status = "passed"
                    else:
                        evidence["reasons"].append("Waiting for a complete post-hold renderer frame")
        summary = {"schema": "gtamods.result.v1", "status": status, "pid": proc.pid,
                   "elapsed_seconds": round(now - started, 1), "evidence": evidence,
                   "initial_frame": initial_frame, "final_frame": final_frame, "movement": movement,
                   "pixels_verified": False, "gameplay_inputs_verified": bool(movement and movement["passed"])}
        if metadata.get("scenario") in local_carry.SCENARIOS and status != "waiting":
            path = run / "runner" / "vise.log"
            summary["carry"] = local_carry.inspect(path.read_text(encoding="utf-8", errors="replace")
                                                   if path.is_file() else "", metadata["scenario"])
            if status == "passed" and not summary["carry"].get("signals_passed"):
                status = summary["status"] = "failed"
                evidence["reasons"].append("CarryLab trial incomplete or missing required gameplay signals")
        if status != "passed":
            profiles.save(run / "result.json", summary)
        message = (status, evidence["reasons"])
        if message != last_message:
            print(f'{summary["elapsed_seconds"]}s {status}: {", ".join(evidence["reasons"]) or "ready"}', flush=True)
            last_message = message
        if status != "waiting":
            return summary
        time.sleep(poll_seconds(metadata, now - started))


def final_log_check(current, evidence):
    """Keep the live readiness snapshot separate from shutdown evidence."""
    status, reasons = current["status"], current["reasons"]
    if status in ("passed", "ended"):
        for source in ("vodka", "vise"):
            boots = evidence.get(source, {}).get("boots")
            if boots is not None and current.get(source, {}).get("boots") != boots:
                return {"status": "failed", "reasons": ["Launch logs changed or disappeared"]}
        if current.get("vise", {}).get("incomplete"):
            return {"status": "failed", "reasons": ["Incomplete telemetry at shutdown"]}
        if status == "ended":
            reasons = ["Session ended"]
    return {"status": status, "reasons": reasons}


def launch(home, args):
    require(5 <= args.timeout <= 1800 and 0 <= args.hold < args.timeout, "Invalid timeout or hold interval")
    scenario = getattr(args, "scenario", "startup")
    ack = getattr(args, "ack_marker", False)
    release_idle = getattr(args, "release_idle", False)
    require(not release_idle or scenario == "walk", "Use --release-idle only with --scenario walk")
    require(not ack or scenario == "walk", "Use --ack-marker only for the walk check")
    if scenario == "walk":
        require(args.profile != "clean" and args.title_a and args.close and args.timeout >= 120,
                "Walk requires a mod profile, --title-a --close and at least 120 seconds")
    if scenario in local_carry.SCENARIOS:
        if scenario in local_carry.DRIVES:
            require(args.hold >= 185 and args.timeout >= 285, "Driving requires --hold 185 and --timeout 285 or more")
        if scenario == "trunk-cycle":
            require(args.hold >= 130, "Use --hold 130 or more for trunk-cycle")
        require(args.profile == "authoring" and args.title_a and args.close and args.frames
                and 110 <= args.hold and args.timeout >= 215,
                "Carry requires authoring --title-a --frames --close --hold 110 or more --timeout 215 or more")
    dependencies(home)
    settings, cfg, launcher = profiles.configuration(home)
    profile = profiles.check_profile(home, args.profile)
    with session_lock(home):
        profiles.idle()
        adapter, warm = read_plan(settings, cfg, launcher)
        source = profiles.save_source(cfg)
        require(shutil.disk_usage(home).free >= 2**30, "Insufficient free space on the test volume")
        root = profiles.child(home, "private", "runs")
        root.mkdir(parents=True, exist_ok=True)
        run = Path(tempfile.mkdtemp(prefix=datetime.now().strftime("%Y%m%d-%H%M%S-"), dir=root))
        runner = run / "runner"
        files = copy_runner(profile, runner)
        if args.hud_dx12:
            require(args.profile != "clean", "A clean runner has no VISE HUD")
            # Only the disposable child's ini changes. Keep the saved launch options intact.
            ini = runner / "vise.ini"
            ini.write_text(profiles.INI.replace("[vise]", "[vise]\nframe_gen_compat = off"),
                           encoding="ascii")
            files["vise.ini"] = digest(ini)
        nightshift = "scripts/NightshiftLab.luau" in files
        plugins = {} if args.profile == "clean" else deployment_provenance(profile, files, ack)
        require(nightshift == ("plugins/NightshiftPocket.asi" in files), "Incomplete Nightshift deployment")
        if scenario in local_carry.SCENARIOS:
            owned = local_deploy.deployed_projects(profile).get("CarryLab", {})
            require("scripts/CarryLab.luau" in owned and owned.items() <= files.items(),
                    "Deploy a verified CarryLab build first")
        hashes = copy_save(source, run / "data" / source.name)
        env = environment(warm, run, args.frames, args.title_a, scenario, ack, release_idle)
        inputs = env.get("LARP_INPUT_SCRIPT")
        exe = runner / "vodka.exe"
        meta = {"schema": "gtamods.play.v1", "started_utc": datetime.now(timezone.utc).isoformat(),
                "profile": args.profile, "nightshift": nightshift, "source": version(), "adapter": adapter,
                "console": cfg["launch"]["console"], "resolution": env.get("LARP_RESOLUTION", "auto"),
                "rt": env.get("LARP_RT"), "captures": args.frames, "hold": args.hold,
                "frame_gen_compat": "off" if args.hud_dx12 else "auto", "title_a": args.title_a,
                "scenario": scenario, "ack_marker": ack, "release_idle": release_idle, "timeout": args.timeout,
                "input_sha256": digest(Path(inputs)) if inputs else None,
                "deployed_plugins": plugins,
                "save_sha256": hashlib.sha256(json.dumps(hashes, sort_keys=True).encode()).hexdigest(),
                "builds": {k: v for k, v in files.items() if k.endswith((".exe", ".dll", ".asi", ".luau", ".ini"))}}
        profiles.save(run / "session.json", meta)
        print(f"Isolated run: {run}", flush=True)
        profiles.idle()
        with (run / "console.log").open("xb") as log:
            proc = subprocess.Popen([exe, *warm["args"]], cwd=runner, env=env, stdin=subprocess.DEVNULL,
                                    stdout=log, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        result = {"status": "interrupted", "pid": proc.pid}
        try:
            result = await_ready(run, proc, meta, args)
        finally:
            try:
                result["shutdown"] = close_owned(proc, exe) if args.close else "not-requested"
            except (OSError, subprocess.SubprocessError) as err:
                result["shutdown"] = "close-error"
                print(f"Could not request shutdown: {err}", flush=True)
            result["exit_code"] = proc.poll()
            result["original_files_unchanged"] = verify_originals(source, hashes)
            if result["exit_code"] is not None:
                final = final_log_check(observe(run, meta), result.get("evidence", {}))
                result["final_logs"] = final
                if final["status"] == "failed" or (final["status"] == "waiting" and result["status"] == "passed"):
                    result["status"] = "failed"
            if (not result["original_files_unchanged"] or result["exit_code"] not in (0, None) or
                    args.close and (result["shutdown"] != "closed" or result["exit_code"] != 0)):
                result["status"] = "failed"
            profiles.save(run / "result.json", result)
            print(f'Session {result["status"]} | {result["shutdown"]} | original files unchanged: '
                  f'{result["original_files_unchanged"]}', flush=True)
            if result["exit_code"] is None:
                print("Exit the isolated game manually. Test progress stays in this run.")
        return 0 if result["status"] == "passed" else 1


def review(home, args):
    run = args.run.resolve(strict=True)
    require(run.parent == profiles.child(home, "private", "runs"), "Expected an isolated run directory")
    meta = profiles.load(run / "session.json")
    require(meta["schema"] == "gtamods.play.v1", "Unknown session")
    result = profiles.load(run / "result.json")
    if args.action == "monitor":
        current = observe(run, meta)
        print(json.dumps({"snapshot": result["status"], "current_logs": current}, indent=2))
        checked = final_log_check(current, result.get("evidence", {}))
        closed = result.get("shutdown") == "closed" and result.get("exit_code") == 0
        if checked["status"] != "passed" and not (closed and checked["status"] == "ended"):
            return 1
    else:
        evidence = result.get("evidence", {})
        report = {"profile": meta["profile"], "source": meta["source"], "adapter": meta["adapter"],
                  "console": meta["console"], "resolution": meta["resolution"], "rt": meta["rt"],
                  "frame_gen_compat": meta.get("frame_gen_compat", "auto"),
                  "title_a": meta.get("title_a", False),
                  "status": result["status"], "shutdown": result.get("shutdown"), "exit_code": result.get("exit_code"),
                  "final_logs": result.get("final_logs"),
                  "final_frame": result.get("final_frame"),
                  "hud_callbacks": (evidence.get("latest") or {}).get("hud_draws"),
                  "nightshift": meta["nightshift"], "samples": evidence.get("samples"),
                  "fps": evidence.get("fps"), "readiness": evidence.get("vise"),
                  "original_files_unchanged": result.get("original_files_unchanged"),
                  "elapsed_seconds": result.get("elapsed_seconds"), "reasons": evidence.get("reasons"),
                  "scenario": meta.get("scenario", "startup"), "release_idle": meta.get("release_idle", False),
                  "movement": result.get("movement"),
                  "pixels_verified": False, "gameplay_inputs_verified": result.get("gameplay_inputs_verified", False)}
        if meta.get("scenario") in local_carry.SCENARIOS:
            report["carry"] = result.get("carry")
        profiles.save(run / "report.json", report)
        print(json.dumps(report, indent=2))
    return 0 if result["status"] == "passed" else 1
