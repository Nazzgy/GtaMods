"""Send a bounded SDL gamepad sequence to one isolated VODKA test session."""
from pathlib import Path
import argparse
import os
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gtamods as gm
from local_profiles import child, load, plain

PLUGIN = "plugins/PhaseOnePad.asi"
CONTROL = "phase1-pad.txt"
BUTTONS = "a b x y back guide menu ls rs lb rb up down left right lt rt".split()


def step(spec):
    name, *params = spec.lower().split(":")
    duration = int(params.pop(0)) if params else 160
    gm.require(30 <= duration <= 6500, "Use 30 to 6500 ms per step")
    axes = [0] * 4
    mask = 0
    if name == "stick":
        axes = [int(x) for x in params]
        gm.require(len(axes) == 4 and all(abs(x) <= 32767 for x in axes),
                   "Use stick:ms:lx:ly:rx:ry with axes from -32767 to 32767")
    else:
        gm.require(not params, "Use button+button:ms or wait:ms")
        if name != "wait":
            for key in name.split("+"):
                mask |= 1 << BUTTONS.index(key)
    return " ".join(map(str, (duration, mask, *axes)))


def runner_for(home, run):
    run = Path(run).resolve(strict=True)
    gm.require(run.parent == child(home, "private", "runs"), "Expected an isolated run directory")
    session = load(plain(child(run, "session.json")))
    runner = plain(child(run, "runner"))
    gm.require(session["schema"] == "gtamods.play.v1" and session["profile"] in
               ("development", "regression", "authoring") and session["builds"].get(PLUGIN)
               == gm.digest(plain(child(runner, PLUGIN))), "Expected the tested PhaseOnePad plugin")
    return runner


def send(home, run, steps):
    runner = runner_for(home, run)
    gm.require(len(steps) <= 32, "At most 32 steps")
    lines = [step(s) for s in steps]
    target = child(runner, CONTROL)
    if target.exists():
        plain(target)
    with tempfile.NamedTemporaryFile("w", dir=runner, encoding="ascii", delete=False) as out:
        print(time.time_ns() if steps else 0, len(lines), file=out)
        for line in lines:
            print(line, file=out)
    try:
        os.replace(out.name, target)
    finally:
        Path(out.name).unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path, help="Exact run directory printed by launch")
    parser.add_argument("steps", nargs="*", help="No steps enables the pad. Example: lt:850 lt+ls:600 lt:200 wait:170")
    args = parser.parse_args()
    try:
        send(gm.tool_home(), args.run, args.steps)
    except (ValueError, KeyError, OSError) as exc:
        parser.error(str(exc))
