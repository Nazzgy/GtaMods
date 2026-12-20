"""Verify the LT/RT and stick-click sequence in a standalone SDL process."""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gtamods as gm
from local_profiles import check_profile, child, plain
from phase_one import step


def main():
    home = gm.tool_home()
    gm.dependencies(home)
    profile = check_profile(home, "development")
    library = plain(child(profile, "runner", "SDL3.dll"))
    cmake = gm.cmake_tools()[0]
    with tempfile.TemporaryDirectory(dir=home, prefix="pad-") as directory:
        root = Path(directory).resolve()
        source = gm.ROOT / "mods/PhaseOnePad/native"
        subprocess.run([cmake, "-S", source, "-B", root, "-A", "x64",
                        f"-DVISE_SDK={home / 'vendor' / gm.SDK}"], check=True)
        subprocess.run([cmake, "--build", root, "--config", "Release",
                        "--target", "PhaseOnePadCheck"], check=True)
        # A standalone fixture without a game, saved data or desktop input.
        (root / "session.json").write_text("{}", encoding="ascii")
        test = root / "check"
        test.mkdir()
        steps = ["lt:400", "lt+ls:320", "lt:200", "wait:240", "rt:270", "lt+rt:250"]
        (test / "phase1-pad.txt").write_text(
            f"1 {len(steps)}\n" + "\n".join(map(step, steps)) + "\n", encoding="ascii")
        subprocess.run([root / "Release/PhaseOnePadCheck.exe", library],
                       cwd=test, timeout=12, check=True)


if __name__ == "__main__":
    main()
