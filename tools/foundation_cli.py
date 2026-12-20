"""Commands for building and testing outside the regular installation."""
import json
from contextlib import redirect_stdout
from pathlib import Path
import sys

import gtamods as gm
import local_profiles as profiles


def receipt(home, run):
    work = Path(run).resolve(strict=True)
    gm.require(work.parent == profiles.child(home, "runs"), "Use a direct child of the local runs directory")
    record = profiles.load(profiles.plain(work / "tested.json"))
    gm.require(record["schema"] == "gtamods.test.v1" and record["passed"] > 0, "Not a passed test run")
    stage = profiles.plain(work / "stage")
    gm.require(record["files"] == profiles.inventory(stage), "Staged files changed since testing")
    if record["mod"] == "NightshiftLab":
        gm.stage_files(stage)
    return stage, record


class Sources(dict):
    """The union of paths to install, plus each consumer's complete inventory."""

    def __init__(self):
        super().__init__()
        self.owners = {}
        self.manifests = {}


def sources(home, runs):
    import local_package
    from local_manifest import LICENSES

    files, hashes = Sources(), {}
    for run in runs:
        stage, record = receipt(home, run)
        project = record["mod"]
        gm.require(project not in files.owners, f"Duplicate project: {project}")
        if project != "NightshiftLab" and "kind" not in record:
            gm.require(all(p.startswith("scripts/") or p in LICENSES for p in record["files"]),
                       "Unexpected file in a script-only stage")
        # Profile baseline already owns the VISE and Luau licenses.
        names = local_package._members(record) - LICENSES
        if "manifest" in record:
            files.manifests[project] = record["manifest"]
        files.owners[project] = {rel: record["files"][rel] for rel in sorted(names)}
        for rel, digest in files.owners[project].items():
            if rel in files:
                gm.require(rel.startswith("scripts/lib/") and hashes[rel] == digest,
                           f"Two stages provide conflicting files: {rel}")
                continue
            files[rel] = stage / rel
            hashes[rel] = digest
    return files, hashes


def _profile(home, args):
    profiles.create(home, args.profile, args.vodka_zip)


def _doctor(home, args):
    profiles.doctor(home, args.vodka_zip, mode=args.mode)


def _paths(home, args):
    """Show the same locations used by setup, build and launch without creating files."""
    paths = dict(checkout=gm.ROOT, home=home, profiles=home / "profiles",
                 sdk=home / "vendor" / gm.SDK, bundle=home / "vendor" / gm.BUNDLE,
                 runner_zip=home / "downloads" / gm.RUNNER_ZIP)
    if args.live:
        settings, cfg, launcher = profiles.configuration(home)
        paths.update(settings=settings, runner=launcher.parent, game=cfg["paths"]["gameDir"],
                     data=cfg["paths"]["dataDir"], cache=cfg["paths"]["cacheDir"])
    if args.json:
        print(json.dumps({key: str(path) for key, path in paths.items()}))
    else:
        for key, path in paths.items():
            print(f"{key} = {path}")


def _upgrade(home, args):
    import local_upgrade
    with redirect_stdout(sys.stderr):
        result = local_upgrade.upgrade(home, args.profile, args.run, apply=args.apply)
    print(json.dumps(result, indent=2))


def _change(home, args):
    import local_deploy
    profiles.configuration(home)
    if args.apply:
        profiles.idle()
    profile = profiles.check_profile(home, args.profile, for_rollback=args.action == "rollback")
    if args.action == "deploy":
        chosen, hashes = sources(home, args.run)
        reserved = profiles.load(profile / "profile.json")["files"]
        gm.require(not set(map(str.casefold, reserved)).intersection(map(str.casefold, chosen)),
                   "Cannot replace profile baseline files")
        report = local_deploy.deploy(profile, chosen, apply=args.apply, hashes=hashes,
                                     adopt_legacy=args.adopt_legacy)
    else:
        report = local_deploy.rollback(profile, apply=args.apply)
    print(json.dumps(report, indent=2))


def _build(home, args):
    names = (args.mod,) if args.mod else gm.PLATFORM_PROJECTS
    runs = {}
    with redirect_stdout(sys.stderr if args.json else sys.stdout):
        gm.dependencies(home)
        for name in names:
            run = gm.test_mod(home, gm.resolve_mod(name))
            _, tested = receipt(home, run)
            runs[tested["mod"]] = {"run": str(run), "passed": tested["passed"]}
    total = sum(item["passed"] for item in runs.values())
    if args.json:
        print(json.dumps({"schema": "gtamods.tests.v1", "passed": total, "projects": runs}))
    elif not args.mod:
        print(f"Platform | {total} passed across {len(runs)} projects")


def _live(home, args):
    import local_play
    if args.action == "launch":
        return local_play.launch(home, args)
    return local_play.review(home, args)


def _project(home, args):
    import local_package
    if args.action == "new" and args.kind != "luau":
        from local_native import new_project
        print(new_project(gm.ROOT, args.name, args.kind, args.author, args.version))
    elif args.action == "new":
        print(local_package.new_mod(gm.ROOT, args.name, args.author, args.version))
    else:
        with redirect_stdout(sys.stderr):
            archive = local_package.package(home, args.run)
        print(archive)


def _evidence(home, args):
    base = profiles.child(home, "private", "runs")

    def checked(folder):
        run = folder.resolve(strict=True)
        gm.require(run.parent == base, "Select an isolated playtest run from the current tool home")
        return profiles.plain(run)

    if args.action == "regress":
        from local_regression import compare_runs
        result = compare_runs(checked(args.baseline), checked(args.candidate))
    else:
        from local_scene import inspect_scene
        result = inspect_scene(checked(args.run), args.reference)
    print(json.dumps(result, indent=2, allow_nan=False))
    return 0 if result["passed"] else 1


def register(commands):
    def command(name, handler, help_text):
        parser = commands.add_parser(name, help=help_text)
        parser.set_defaults(handler=handler)
        return parser

    new = command("new", _project, "Create a Luau, native C++ or hybrid project")
    new.add_argument("name")
    new.add_argument("--kind", choices=("luau", "cpp", "hybrid"), default="luau")
    new.add_argument("--author", default="GtaMods contributors")
    new.add_argument("--version", default="0.1.0")
    regression = command("regress", _evidence, "Compare results from two isolated sessions")
    regression.add_argument("baseline", type=Path)
    regression.add_argument("candidate", type=Path)
    scene = command("scene", _evidence, "Check captured VODKA scene frames offline")
    scene.add_argument("run", type=Path)
    scene.add_argument("--reference", type=Path, help="Known good renderer PNG for this scene")
    command("package", _project, "Create a ZIP from a verified test run").add_argument("run", type=Path)
    doctor = command("doctor", _doctor, "Verify development dependencies, saved VODKA configuration and game build")
    doctor.add_argument("--mode", choices=("luau", "native", "live"), default="live")
    paths = command("paths", _paths, "Show local locations without creating files or starting VODKA")
    paths.add_argument("--json", action="store_true", help="Return absolute paths for local automation")
    paths.add_argument("--live", action="store_true", help="Include local paths from the verified launcher configuration")
    upgrade = command("upgrade-profile", _upgrade, "Upgrade a managed VISE baseline and its tested mods")
    upgrade.add_argument("profile", choices=tuple(name for name in profiles.NAMES if name != "clean"))
    upgrade.add_argument("run", nargs="*", type=Path, help="One current build run per installed project")
    upgrade.add_argument("--apply", action="store_true", help="Archive the old profile and activate the new one")
    init = command("profile", _profile, "Create or check an isolated profile from VODKA 0.8.1")
    init.add_argument("profile", choices=profiles.NAMES)
    for cmd in (doctor, init):
        cmd.add_argument("--vodka-zip", type=Path, help="Local original vodka-win64.zip for v0.8.1")
    test = command("test", _build, "Run the offline platform suite or a single named project")
    test.add_argument("mod", nargs="?", help="Project name, e.g. NightshiftLab or LabDebug. Omit to test the four platform examples")
    build = command("build", _build, "Build and test one named project, recording its file hashes")
    build.add_argument("mod")
    for cmd in (test, build):
        cmd.add_argument("--json", action="store_true", help="Return tested run paths as JSON on stdout")
    deploy = command("deploy", _change, "Preview the selected tested stages in an isolated profile")
    rollback = command("rollback", _change, "Preview restoring one profile deployment")
    for cmd in (deploy, rollback):
        cmd.add_argument("profile", choices=tuple(name for name in profiles.NAMES if name != "clean"))
        cmd.add_argument("--apply", action="store_true", help="Write the previewed profile changes")
    deploy.add_argument("run", nargs="+", type=Path, help="Run directories printed by test or build")
    deploy.add_argument("--adopt-legacy", action="store_true",
                        help="Claim a complete matching deployment made before ownership was recorded")
    launch = command("launch", _live, "Start a disposable copy with copied saves. Uses the GPU.")
    launch.add_argument("profile", choices=profiles.NAMES)
    launch.add_argument("--timeout", type=int, default=180, help="Seconds allowed for readiness")
    launch.add_argument("--hold", type=int, default=10, help="Seconds of stable evidence after readiness")
    launch.add_argument("--frames", action="store_true", help="Enable VODKA renderer captures in the private run")
    launch.add_argument("--hud-dx12", action="store_true", help="Force the VISE overlay in the disposable copy, which can disable frame generation")
    launch.add_argument("--title-a", action="store_true", help="Opt in to one virtual A press at frame 720 in this isolated VODKA session")
    launch.add_argument("--scenario", choices=("startup", "walk", "carry", "trunk", "trunk-cycle", "passenger", "front-seat", "trunk-drive", "drive-wake"), default="startup",
                        help="Timed input needs --title-a and --close. CarryLab scenarios require authoring and --frames.")
    launch.add_argument("--ack-marker", nargs="?", const="r3", choices=("r3", "axis"),
                        help="Verify an Interaction marker by right-stick click or sustained walking input")
    launch.add_argument("--release-idle", action="store_true",
                        help="Walk only. Nudge the left stick right for 200 ms at 96.6 s before the baseline")
    launch.add_argument("--close", action="store_true", help="Request a normal exit of this test child after the check")
    for name in ("monitor", "report"):
        cmd = command(name, _live, "Read structured evidence for one isolated playtest")
        cmd.add_argument("run", type=Path)
