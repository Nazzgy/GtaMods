"""Commands for building and testing outside the regular installation."""
import json
from pathlib import Path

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


def sources(home, runs):
    files, hashes = {}, {}
    for run in runs:
        stage, record = receipt(home, run)
        lab = record["mod"] == "NightshiftLab"
        native = record.get("kind") in ("cpp", "hybrid")
        if native:
            import local_package
            gm.require(not lab and set(record["files"]) == local_package._members(record),
                       "Unexpected native stage")
        names = gm.required_files() if lab else record["files"].keys()
        gm.require(set(names) == set(record["files"]), "Unexpected stage inventory")
        for rel in names:
            if not (native or (rel.startswith("scripts/") and rel.endswith(".luau")) or
                    (lab and rel in ("licenses/KEROSENE-LICENSE.txt", "plugins/NightshiftPocket.asi"))):
                gm.require(lab, "Unexpected file in a script-only stage")
                continue
            if rel in files:
                # Two consumers can deliberately import the same shared helper.
                gm.require(rel.startswith("scripts/lib/gm_") and hashes[rel] == record["files"][rel],
                           f"Two stages provide conflicting files: {rel}")
                continue
            files[rel] = stage / rel
            hashes[rel] = record["files"][rel]
    return files, hashes


def _profile(home, args):
    profiles.create(home, args.profile, args.vodka_zip)


def _doctor(home, args):
    profiles.doctor(home, args.vodka_zip)


def _change(home, args):
    import local_deploy
    profiles.configuration(home)
    if args.apply:
        profiles.idle()
    profile = profiles.check_profile(home, args.profile)
    if args.action == "deploy":
        chosen, hashes = sources(home, args.run)
        reserved = profiles.load(profile / "profile.json")["files"]
        gm.require(not set(map(str.casefold, reserved)).intersection(map(str.casefold, chosen)),
                   "Cannot replace profile baseline files")
        report = local_deploy.deploy(profile, chosen, apply=args.apply, hashes=hashes)
    else:
        report = local_deploy.rollback(profile, apply=args.apply)
    print(json.dumps(report, indent=2))


def _build(home, args):
    gm.dependencies(home)
    gm.test_mod(home, gm.resolve_mod(args.mod))


def _live(home, args):
    import local_play
    if args.action == "launch":
        return local_play.launch(home, args)
    return local_play.review(home, args)


def _project(home, args):
    import local_package
    if args.action == "new" and args.kind != "luau":
        from local_native import new_project
        print(new_project(gm.ROOT, args.name, args.kind))
    elif args.action == "new":
        print(local_package.new_mod(gm.ROOT, args.name))
    else:
        print(local_package.package(home, args.run))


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
    regression = command("regress", _evidence, "Compare results from two isolated sessions")
    regression.add_argument("baseline", type=Path)
    regression.add_argument("candidate", type=Path)
    scene = command("scene", _evidence, "Check captured VODKA scene frames offline")
    scene.add_argument("run", type=Path)
    scene.add_argument("--reference", type=Path, help="Known good renderer PNG for this scene")
    command("package", _project, "Create a ZIP from a verified test run").add_argument("run", type=Path)
    doctor = command("doctor", _doctor, "Verify development dependencies, saved VODKA configuration and game build")
    init = command("profile", _profile, "Create or check an isolated profile from VODKA 0.8.1")
    init.add_argument("profile", choices=profiles.NAMES)
    for cmd in (doctor, init):
        cmd.add_argument("--vodka-zip", type=Path, help="Local original vodka-win64.zip for v0.8.1")
    build = command("build", _build, "Build and test a fresh stage, recording its file hashes")
    build.add_argument("mod", nargs="?", default="NightshiftLab")
    deploy = command("deploy", _change, "Preview the selected tested stages in an isolated profile")
    rollback = command("rollback", _change, "Preview restoring one profile deployment")
    for cmd in (deploy, rollback):
        cmd.add_argument("profile", choices=("development", "regression"))
        cmd.add_argument("--apply", action="store_true", help="Write the previewed profile changes")
    deploy.add_argument("run", nargs="+", type=Path, help="Run directories printed by test or build")
    launch = command("launch", _live, "Start a disposable copy with copied saves. Uses the GPU.")
    launch.add_argument("profile", choices=profiles.NAMES)
    launch.add_argument("--timeout", type=int, default=180, help="Seconds allowed for readiness")
    launch.add_argument("--hold", type=int, default=10, help="Seconds of stable evidence after readiness")
    launch.add_argument("--frames", action="store_true", help="Enable VODKA renderer captures in the private run")
    launch.add_argument("--hud-dx12", action="store_true", help="Force the VISE overlay in the disposable copy, which can disable frame generation")
    launch.add_argument("--title-a", action="store_true", help="Opt in to one virtual A press at frame 720 in this isolated VODKA session")
    launch.add_argument("--scenario", choices=("startup", "walk"), default="startup",
                        help="Walk uses a brief, timed virtual left-stick movement. Requires --title-a and --close")
    launch.add_argument("--ack-marker", nargs="?", const="r3", choices=("r3", "axis"),
                        help="Verify an Interaction marker by right-stick click or sustained walking input")
    launch.add_argument("--close", action="store_true", help="Request a normal exit of this test child after the check")
    for name in ("monitor", "report"):
        cmd = command(name, _live, "Read structured evidence for one isolated playtest")
        cmd.add_argument("run", type=Path)
