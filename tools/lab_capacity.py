"""One supervised workbench cycle, using only the isolated pad and movement controls."""
import argparse
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gtamods as gm
import phase_one as pad
from local_profiles import plain, child

BENCH = (3.55, 1.21)
RACK = (1.04, -1.46)


def at(state, target):
    return (float(state["d"]) - target[0])**2 + (float(state["v"]) - target[1])**2 < 1.17**2


def sample(text):
    gm.require(not any(k in text for k in ("NSQA stop", "NSQA error:", "new generation",
                                          "Nightshift 0.4 | tick error:", "waiting for player")),
               "Test interrupted. Check the game.")
    lines = [line for line in text.splitlines() if "NSQA gen=" in line]
    gm.require(lines, "Missing a fresh LabInventoryProbe reading")
    state = dict(re.findall(r"(\w+)=([^ ]+)", lines[-1]))
    gm.require(state.get("phone") == "false" and state.get("inside") == "true", "Check lab and phone")
    return state


def outcome(before, after):
    delta = int(after["bricks"]) - int(before["bricks"])
    if after["ready"] != "nil" and delta == 0:
        return "inspect"
    gm.require(after["ready"] == "nil" and delta == 1, "Unconfirmed pickup. Do not retry.")
    return "collected"


def cycle(home, run, buy):
    runner = pad.runner_for(home, run)
    log = plain(child(runner, "vise.log"))
    start = log.stat().st_size

    def trace():
        with log.open("rb") as stream:
            stream.seek(start)
            return stream.read(1024 * 1024).decode("utf8", "replace")

    time.sleep(1.25)
    before = sample(trace())

    def available():
        data = trace()
        state = sample(data)
        gm.require(all(state[k] == before[k] for k in ("gen", "actor")) and
                   time.time() - log.stat().st_mtime < 2.8 and
                   data.split("NSQA gen=")[-1].count("[GtaModsDev]") < 3, "Stale actor or save")
        return state

    def walk(d, v):
        available()
        template = (gm.LAB / "tools/BenchWalk.luau.in").read_text(encoding="utf-8")
        script = template.replace("DEPTH", str(d)).replace("LATERAL", str(v))
        target = child(runner, "scripts", "BenchWalk.luau")
        with target.open("x", encoding="utf-8", newline="\n") as out:
            out.write(script)
        try:
            time.sleep(4.9)
        finally:
            if target.is_file() and plain(target).read_bytes() == script.encode():
                target.unlink()

    def press(expected):
        available()
        offset = len(trace())
        pad.send(home, run, ["y:205"])
        deadline = time.monotonic() + 2.5
        while time.monotonic() < deadline:
            time.sleep(.14)
            if "interaction " + expected + " accepted=true" in trace()[offset:]:
                return
        raise ValueError(f"Unconfirmed {expected}. Inspect the game before retrying.")

    gm.require(before["ready"] == "nil" and (at(before, BENCH) or at(before, RACK)),
               "Start at an idle workbench or cooler")
    gm.require(before["bricks"].isdigit() and before["cash"].isdigit(), "Inventory unavailable")
    needs_kit = int(before["kits"]) == 0
    gm.require(not needs_kit or (buy and int(before["cash"]) >= 80), "Need a kit or --buy-one and $80")
    if not at(before, RACK):
        walk(1.38, -.55)
    gm.require(at(available(), RACK), "Cooler out of reach")
    if needs_kit:
        press("order")
        time.sleep(1.1)
        paid = available()
        gm.require(int(paid["cash"]) == int(before["cash"]) - 80 and paid["kits"] == "1",
                   "Unconfirmed purchase. Do not retry.")
    press("take")
    time.sleep(.25)
    walk(3.18, .27)
    gm.require(at(available(), BENCH), "Workbench out of reach")
    press("start")
    time.sleep(2.94)
    press("stop")
    time.sleep(1.6)
    ready = available()
    gm.require(int(ready["batch"]) == int(before["batch"]) + 1 and ready["ready"] != "nil",
               "Missing ready batch")
    pad.send(home, run, ["y:290"])
    time.sleep(4.6)
    after = available()
    if outcome(before, after) == "inspect":
        print("Brick still waiting. Check for Cocaine (Full) in the game.")
        return 2
    print(f"Pickup confirmed. Bags {after['bags']}, bricks {after['bricks']}.")
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("--buy-one", action="store_true", help="Allow one $80 kit if stock is empty")
    args = parser.parse_args()
    try:
        sys.exit(cycle(gm.tool_home(), args.run, args.buy_one))
    except (ValueError, KeyError, OSError) as exc:
        parser.error(str(exc))
