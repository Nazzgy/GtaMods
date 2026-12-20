"""Windows CLI output and short, isolated CMake build directories."""
from contextlib import contextmanager
import os
from pathlib import Path
import sys
import tempfile

import gtamods as gm


# Allow room for MSBuild FileTracker below CMakeFiles/<version>/CompilerIdCXX.
# This budget is in UTF-16 code units and varies in practice by toolchain.
BUILD_PATH_BUDGET = 144


def configure_stdio():
    """Keep redirected paths readable by PowerShell even on legacy code pages."""
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure") and not stream.isatty():
            stream.reconfigure(encoding="utf-8", errors="backslashreplace")


def _fits(path: Path) -> bool:
    return len(str(path).encode("utf-16-le")) // 2 <= BUILD_PATH_BUDGET


@contextmanager
def native_build(work: Path):
    """Keep ordinary builds in the run and shorten only the intermediate paths."""
    build = gm.external(work) / "build"
    override = os.environ.get("GTAMODS_BUILD_ROOT")
    if not override and _fits(build):
        build.mkdir()
        yield build
        return

    hint = "Set GTAMODS_BUILD_ROOT to a short, writable directory outside the checkout"
    try:
        root = gm.external(gm.configured_path(override) if override else tempfile.gettempdir())
        scratch = tempfile.TemporaryDirectory(prefix="gm", dir=root)
    except (OSError, ValueError) as err:
        raise ValueError(f"{hint} ({err})") from err
    with scratch as folder:
        build = Path(folder)
        gm.require(_fits(build), f"Build path too long: {build}. {hint}")
        yield build
