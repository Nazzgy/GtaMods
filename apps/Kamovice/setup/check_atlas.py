"""Run the prepared Atlas test binaries and report skipped GPU work separately."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys


HERE = Path(__file__).resolve().parent


def guest_environment(atlas, rustup_home):
    """Atlas's guest builds read its own Cargo config and need both nightly tools."""
    env = dict(os.environ, CARGO_NET_OFFLINE="true")
    if rustup_home:
        env["RUSTUP_HOME"] = str(rustup_home.resolve(strict=True))
    config = (atlas / "rust-toolchain.toml").read_text(encoding="utf-8")
    channel = re.search(r'^channel\s*=\s*"([^"]+)"', config, re.MULTILINE)
    if not channel:
        raise ValueError("Missing Atlas toolchain channel")
    env["RUSTUP_TOOLCHAIN"] = channel[1]
    for tool in ("cargo", "rustc"):
        path = subprocess.check_output(
            ["rustup", "which", "--toolchain", channel[1], tool], env=env, text=True
        ).strip()
        env[tool.upper()] = str(Path(path).resolve(strict=True))
    lib = subprocess.check_output(
        [env["RUSTC"], "--print", "target-libdir", "--target", "wasm32-unknown-unknown"],
        env=env, text=True,
    ).strip()
    if not any(Path(lib).glob("libstd-*.rlib")):
        raise ValueError(f"Missing wasm32-unknown-unknown standard library in {channel[1]}")
    return env


def ignored_cases(viewer, atlas, env):
    listing = subprocess.check_output(
        [viewer, "--ignored", "--list"], cwd=atlas, env=env, text=True, encoding="utf-8"
    )
    return [line.removesuffix(": test") for line in listing.splitlines() if line.endswith(": test")]


def outcome(code, log, *, single):
    """libtest reports success even when the renderer returned before an assertion."""
    if code:
        return code, f"process exited with {code}"
    summary = re.search(r"test result: ok\. (\d+) passed; 0 failed; (\d+) ignored;", log)
    if not summary or int(summary[1]) == 0 or (single and summary.groups() != ("1", "0")):
        return 1, "unexpected test count"
    skipped = re.findall(r"SKIP \[\w+\][^\n]*", log)
    if single and skipped:
        return None, skipped[0]
    detail = f", {len(skipped)} runtime skip notices" if skipped else ""
    return 0, f"{summary[1]} passed, {summary[2]} ignored{detail}"


def run(args):
    atlas = args.atlas.resolve(strict=True)
    viewer = args.viewer.resolve(strict=True)
    world = args.world.resolve(strict=True)
    output = args.output.resolve()
    if output.is_relative_to(HERE.parents[2]) or output.is_relative_to(atlas):
        raise ValueError("Use a new output directory outside both checkouts")
    env = guest_environment(atlas, args.rustup_home)
    env.update(MOTION_GAME=str(args.game.resolve(strict=True)),
               MOTION_READER=str((args.studio / "Engine/index.exe").resolve(strict=True)),
               MOTION_LIB=str((args.studio / "VISE/scripts/lib/interior_obj_remove.luau").resolve(strict=True)),
               OPENRAGE_CONFIG_DIR=str(output / "config"), OPENRAGE_SKIP_LEDGER=str(output / "ledger"),
               MOTION_CHECK=str(output / "rooms"))
    cases = ignored_cases(viewer, atlas, env)
    if not cases:
        raise ValueError("No ignored tests discovered in the viewer")
    output.mkdir(parents=True)
    (output / "rooms").mkdir()

    def check(label, exe, options, timeout, single=False):
        path = output / (label + ".log")
        try:
            with path.open("xb") as log:
                child = subprocess.run([exe, *options], cwd=atlas, env=env, timeout=timeout,
                                       stdout=log, stderr=subprocess.STDOUT)
        except subprocess.TimeoutExpired:
            print(f"{label} timed out after {timeout}s", flush=True)
            return 124
        code, message = outcome(child.returncode, path.read_text(encoding="utf-8", errors="replace"),
                                single=single)
        print(f"{label} | {message}", flush=True)
        return code

    # This producer writes the example project used by the panel and collision tests.
    code = check("world", world, ["motion_rooms", "--include-ignored", "--test-threads=1"], 600)
    if code or not (output / "rooms/example.motionroom").is_file():
        return code or 1
    result = 0 if args.extras_only else check("viewer", viewer, ["--test-threads=2"], 1200)
    incomplete = False
    for index, name in enumerate(cases, 1):
        gpu = name.startswith(("render::", "state::plugins::"))
        if gpu and not args.gpu:
            print(f"GPU not requested | {name}")
            continue
        label = f"extra-{index:02}"
        print(f"{label} | {name}", flush=True)
        code = check(label, viewer, ["--ignored", "--exact", name, "--nocapture"],
                     120 if gpu else 900, single=True)
        if code is None:
            incomplete = True
        elif code:
            result = result or code
    return result or (2 if incomplete else 0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("atlas", "viewer", "world", "studio", "game", "output"):
        parser.add_argument("--" + option, type=Path, required=True)
    parser.add_argument("--rustup-home", type=Path, help="Optional isolated Rust installation for guest builds")
    parser.add_argument("--extras-only", action="store_true", help="Omit the ordinary viewer suite on a repeat run")
    parser.add_argument("--gpu", action="store_true", help="Run each ignored device test in its own process")
    try:
        sys.exit(run(parser.parse_args()))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        sys.exit(getattr(error, "returncode", 1))
