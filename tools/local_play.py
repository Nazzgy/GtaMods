"""Launch a disposable runner. No desktop capture, injected input or forced shutdown."""
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from gtamods import ROOT, dependencies, digest, require
import local_deploy
import local_profiles as profiles
from local_telemetry import analyze


def read_plan(settings, cfg, launcher):
    proc = subprocess.run([launcher, "--playtest-plan", settings], cwd=launcher.parent, capture_output=True,
                          timeout=45, check=True)
    plan = json.loads(proc.stdout)
    warm = plan["localWarm"]
    args = warm["args"]
    game = Path(cfg["paths"]["gameDir"]) / profiles.GAME_EXE
    require(Path(warm["program"]) == launcher.with_name("vodka.exe") and
            Path(warm["cwd"]) == launcher.parent and args[:3] == ["run", str(game), "--execute"],
            "Unexpected VODKA playtest plan")
    require(Path(warm["env"]["LARP_CACHE_DIR"]) == Path(cfg["paths"]["cacheDir"]),
            "Unexpected shader cache in plan")
    return plan["adapter"], warm


def environment(warm, run, frames, title_a=False):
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
    if env.get("LARP_MNK_BINDINGS") and Path(env["LARP_MNK_BINDINGS"]).is_file():
        shutil.copyfile(env["LARP_MNK_BINDINGS"], bindings)
    env["LARP_MNK_BINDINGS"] = str(bindings)
    if title_a:
        # A fixed test input through VODKA's own pad source. Never replay a supplied
        # input file and never send input to the desktop.
        script = run / "title-input.txt"
        with script.open("x", encoding="ascii", newline="\n") as out:
            out.write("f720 press A 150\n")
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


def await_ready(run, proc, metadata, args):
    started = time.monotonic()
    stable = first_counter = None
    last_progress = started
    last = last_message = None
    initial_requested = False
    previous_frames = final_frame = None
    while True:
        now = time.monotonic()
        evidence = observe(run, metadata)
        counter = (evidence["latest"] or {}).get("seq") if metadata["profile"] != "clean" else evidence["fps"]["count"]
        if counter != last:
            last_progress, last = now, counter
        if not evidence["passed"]:
            stable = None
            previous_frames = None
        elif stable is None:
            stable = now
            first_counter = counter
            if args.frames and not initial_requested:
                # VODKA consumes this flag to capture the next complete scene.
                (run / "frames/now").touch(exist_ok=False)
                initial_requested = True
        status = "waiting"
        if proc.poll() is not None or evidence["status"] in ("failed", "ended"):
            status = "failed"
        elif now - started >= args.timeout:
            status = "timeout"
        elif stable is not None:
            freshness = 12 if metadata["profile"] == "clean" else 4
            if now - last_progress > freshness:
                evidence["reasons"].append("Telemetry stopped progressing")
                status = "failed"
            elif now - stable >= args.hold and (not args.hold or first_counter != counter):
                if not args.frames:
                    status = "passed"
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
                   "final_frame": final_frame, "pixels_verified": False, "gameplay_inputs_verified": False}
        if status != "passed":
            profiles.save(run / "result.json", summary)
        message = (status, evidence["reasons"])
        if message != last_message:
            print(f'{summary["elapsed_seconds"]}s {status}: {", ".join(evidence["reasons"]) or "ready"}', flush=True)
            last_message = message
        if status != "waiting":
            return summary
        time.sleep(1)


def launch(home, args):
    require(5 <= args.timeout <= 1800 and 0 <= args.hold < args.timeout, "Invalid timeout or hold interval")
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
        if args.profile != "clean":
            require("scripts/GtaModsDevTools.luau" in files, "Deploy tested DevTools before launching")
        require(nightshift == ("plugins/NightshiftPocket.asi" in files), "Incomplete Nightshift deployment")
        hashes = copy_save(source, run / "data" / source.name)
        env = environment(warm, run, args.frames, args.title_a)
        exe = runner / "vodka.exe"
        meta = {"schema": "gtamods.play.v1", "started_utc": datetime.now(timezone.utc).isoformat(),
                "profile": args.profile, "nightshift": nightshift, "source": version(), "adapter": adapter,
                "console": cfg["launch"]["console"], "resolution": env.get("LARP_RESOLUTION", "auto"),
                "rt": env.get("LARP_RT"), "captures": args.frames, "hold": args.hold,
                "frame_gen_compat": "off" if args.hud_dx12 else "auto", "title_a": args.title_a,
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
        print(json.dumps({"snapshot": result["status"], "current_logs": observe(run, meta)}, indent=2))
    else:
        evidence = result.get("evidence", {})
        report = {"profile": meta["profile"], "source": meta["source"], "adapter": meta["adapter"],
                  "console": meta["console"], "resolution": meta["resolution"], "rt": meta["rt"],
                  "frame_gen_compat": meta.get("frame_gen_compat", "auto"),
                  "title_a": meta.get("title_a", False),
                  "status": result["status"], "shutdown": result.get("shutdown"), "exit_code": result.get("exit_code"),
                  "final_frame": result.get("final_frame"),
                  "hud_callbacks": (evidence.get("latest") or {}).get("hud_draws"),
                  "nightshift": meta["nightshift"], "samples": evidence.get("samples"),
                  "fps": evidence.get("fps"), "readiness": evidence.get("vise"),
                  "original_files_unchanged": result.get("original_files_unchanged"),
                  "elapsed_seconds": result.get("elapsed_seconds"), "reasons": evidence.get("reasons"),
                  "pixels_verified": False, "gameplay_inputs_verified": False}
        profiles.save(run / "report.json", report)
        print(json.dumps(report, indent=2))
    return 0 if result["status"] == "passed" else 1
